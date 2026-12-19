import asyncio
import base64
import json
import os
import re
import sqlite3
import tempfile
import time
import edge_tts

from contextlib import asynccontextmanager
from io import BytesIO
from pathlib import Path
from typing import Optional
from urllib.parse import quote

import numpy as np
from fastapi import FastAPI, Request, HTTPException
from fastapi import Query as FastAPIQuery
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import HTMLResponse, JSONResponse, StreamingResponse, Response
from fastapi.staticfiles import StaticFiles
from PIL import Image
from pydantic import BaseModel
from qdrant_client import QdrantClient

from agent.graph import _get_mcp_tools, run_agentic_rag, stream_agentic_rag
from agent.nodes import _unwrap_mcp_list
from config import settings
from telegram_bot import build_telegram_app


@asynccontextmanager
async def lifespan(app: FastAPI):
    tg_app = build_telegram_app()
    if tg_app:
        await tg_app.initialize()
        await tg_app.start()
        await tg_app.updater.start_polling()
        print("Bot Telegram EMSI démarré dans FastAPI")
    yield
    if tg_app:
        await tg_app.updater.stop()
        await tg_app.stop()
        await tg_app.shutdown()


app = FastAPI(
    title="EMSI Agentic Multimodal RAG API (LangGraph + MCP + Judge)",
    lifespan=lifespan,
)
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

settings.extracted_images_dir.mkdir(parents=True, exist_ok=True)
app.mount("/images", StaticFiles(directory=str(settings.extracted_images_dir)), name="images")

settings.user_uploads_dir.mkdir(parents=True, exist_ok=True)
app.mount("/uploads", StaticFiles(directory=str(settings.user_uploads_dir)), name="uploads")

extracted_images_dir = str(settings.extracted_images_dir)
user_uploads_dir = str(settings.user_uploads_dir)

qdrant_client = QdrantClient(host=settings.qdrant_host, port=settings.qdrant_port)

DEFAULT_TTS_VOICE = "fr-FR-DeniseNeural" # ou "fr-FR-HenriNeural" pour une voix masculine

class TtsRequest(BaseModel):
    text: str
    voice: str = DEFAULT_TTS_VOICE

class Query(BaseModel):
    """Modèle de requête unifié pour Flutter et Telegram."""

    question: str = ""
    image_base64: Optional[str] = None
    session_id: str = "flutter_default"
    channel: str = "flutter"


def _resolve_memory_db_path() -> str:
    cfg_path = getattr(settings, "sqlite_db_path", "data/chat_memory.db")
    if os.path.isabs(cfg_path):
        return cfg_path
    root_candidate = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", cfg_path))
    if os.path.exists(root_candidate):
        return root_candidate
    if os.path.exists(cfg_path):
        return os.path.abspath(cfg_path)
    return root_candidate


def _init_upload_history_table(db_path: str) -> None:
    os.makedirs(os.path.dirname(db_path) or ".", exist_ok=True)
    conn = sqlite3.connect(db_path)
    try:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS user_upload_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                session_id TEXT NOT NULL,
                filename TEXT DEFAULT '',
                response_image TEXT DEFAULT '',
                created_at REAL NOT NULL
            )
            """
        )
        # Migration douce si la table existait sans la colonne response_image
        cur = conn.cursor()
        cur.execute("PRAGMA table_info(user_upload_history);")
        existing_cols = {r[1] for r in cur.fetchall()}
        if "response_image" not in existing_cols:
            conn.execute("ALTER TABLE user_upload_history ADD COLUMN response_image TEXT DEFAULT ''")

        conn.execute(
            "CREATE INDEX IF NOT EXISTS idx_upload_session ON user_upload_history(session_id, id)"
        )
        conn.commit()
    finally:
        conn.close()


def _record_turn_media(
    session_id: str,
    user_filename: str = "",
    response_image: str = "",
) -> None:
    """Enregistre les médias exacts (upload utilisateur + image de réponse) pour chaque tour."""
    if not session_id:
        return
    db_path = _resolve_memory_db_path()
    _init_upload_history_table(db_path)

    conn = sqlite3.connect(db_path)
    try:
        conn.execute(
            """
            INSERT INTO user_upload_history (session_id, filename, response_image, created_at)
            VALUES (?, ?, ?, ?)
            """,
            (session_id, user_filename or "", response_image or "", time.time()),
        )
        conn.commit()
    finally:
        conn.close()


def _persist_user_upload(session_id: str, pil_img: Image.Image) -> Optional[str]:
    """Sauvegarde une copie compressée de l'image envoyée par l'utilisateur."""
    safe_session = re.sub(r"[^A-Za-z0-9_-]", "_", session_id)[:60]
    filename = f"{safe_session}_{int(time.time() * 1000)}.jpg"
    out_path = os.path.join(user_uploads_dir, filename)

    try:
        img_copy = pil_img.convert("RGB")
        img_copy.thumbnail((1024, 1024))
        img_copy.save(out_path, format="JPEG", quality=85)
        return filename
    except Exception as exc:
        print(f"[Erreur Sauvegarde Upload Utilisateur] {exc}")
        return None


def _save_temp_image(
    image_base64: str,
    session_id: Optional[str] = None,
) -> tuple[Optional[str], Optional[str]]:
    """Décode une image Base64 pour CLIP et la persiste sur disque pour l'historique."""
    try:
        raw_b64 = image_base64.split(",")[-1]
        img_bytes = base64.b64decode(raw_b64)
        pil_img = Image.open(BytesIO(img_bytes)).convert("RGB")

        tmp = tempfile.NamedTemporaryFile(delete=False, suffix=".jpg")
        pil_img.save(tmp.name, format="JPEG", quality=90)
        tmp.close()

        uploaded_name = _persist_user_upload(session_id, pil_img) if session_id else None
        return tmp.name, uploaded_name
    except Exception as exc:
        print(f"[Erreur Image Utilisateur] {exc}")
        return None, None


def _get_session_turn_media(session_id: str) -> list[tuple[str, str]]:
    """Retourne chronologiquement [(user_filename, response_image), ...] pour une session."""
    db_path = _resolve_memory_db_path()
    if not os.path.exists(db_path):
        return []
    conn = sqlite3.connect(db_path)
    try:
        cur = conn.cursor()
        cur.execute(
            "SELECT name FROM sqlite_master WHERE type='table' AND name='user_upload_history'"
        )
        if not cur.fetchone():
            return []
        cur.execute("PRAGMA table_info(user_upload_history);")
        cols = {r[1] for r in cur.fetchall()}
        if "response_image" in cols:
            cur.execute(
                "SELECT filename, response_image FROM user_upload_history WHERE session_id = ? ORDER BY id ASC",
                (session_id,),
            )
            return [(r[0] or "", r[1] or "") for r in cur.fetchall()]
        cur.execute(
            "SELECT filename FROM user_upload_history WHERE session_id = ? ORDER BY id ASC",
            (session_id,),
        )
        return [(r[0] or "", "") for r in cur.fetchall()]
    finally:
        conn.close()


def _clean_answer_for_flutter(raw_answer: str) -> str:
    """Retire la balise technique SOURCE_REF tout en conservant une citation lisible."""
    if "SOURCE_REF:" not in raw_answer:
        return raw_answer.strip()
    body, ref_tail = raw_answer.split("SOURCE_REF:", 1)
    cleaned = body.strip()
    ref_line = ref_tail.strip().splitlines()[0]
    if "|" in ref_line:
        src_part, page_part = ref_line.split("|", 1)
        digits = "".join(c for c in page_part if c.isdigit())
        if digits:
            cleaned += f"\n\n*Source : {src_part.strip()} (Page {digits})*"
    return cleaned


def _find_page_image_filename(source_pdf: str, page_num: int) -> Optional[str]:
    """Secours uniquement pour anciens messages sans response_image enregistrée."""
    stem = Path(source_pdf).stem
    prefix = f"{stem}_p{page_num}_"
    try:
        for fname in sorted(os.listdir(extracted_images_dir)):
            if fname.startswith(prefix) and fname.lower().endswith((".jpg", ".jpeg", ".png", ".webp")):
                return fname
    except OSError:
        pass
    return None

async def _edge_tts_stream(text: str, voice: str):
    """Stream les chunks MP3 générés par edge-tts au fil de l'eau."""
    communicate = edge_tts.Communicate(text, voice)
    async for chunk in communicate.stream():
        if chunk["type"] == "audio":
            yield chunk["data"]


@app.get("/tts")
async def synthesize_speech_stream(
    text: str = FastAPIQuery(..., min_length=1),
    voice: str = FastAPIQuery(DEFAULT_TTS_VOICE),
):
    """Streaming audio MP3 direct (utilisé par UrlSource côté Flutter)."""
    cleaned = text.strip()
    if not cleaned:
        raise HTTPException(status_code=400, detail="Texte vide.")

    return StreamingResponse(
        _edge_tts_stream(cleaned, voice),
        media_type="audio/mpeg",
        headers={
            "Cache-Control": "no-cache",
            "X-Accel-Buffering": "no",
        },
    )


@app.post("/tts")
async def synthesize_speech(payload: TtsRequest):
    """Endpoint POST conservé en streaming MP3."""
    text = payload.text.strip()
    if not text:
        raise HTTPException(status_code=400, detail="Texte vide.")

    return StreamingResponse(
        _edge_tts_stream(text, payload.voice),
        media_type="audio/mpeg",
        headers={
            "Cache-Control": "no-cache",
            "X-Accel-Buffering": "no",
        },
    )

@app.get("/sessions")
async def list_chat_sessions(prefix: str = "flutter_"):
    """Liste les sessions enregistrées dans chat_memory.db (table messages)."""
    db_path = _resolve_memory_db_path()
    if not os.path.exists(db_path):
        return {"sessions": []}
    conn = sqlite3.connect(db_path)
    cur = conn.cursor()
    cur.execute("PRAGMA table_info(messages);")
    cols = {r[1] for r in cur.fetchall()}
    if not cols:
        conn.close()
        return {"sessions": []}
    time_col = next((c for c in ("created_at", "timestamp", "updated_at", "id") if c in cols), "rowid")

    cur.execute(
        f"""
        SELECT session_id, MIN(content), MAX({time_col})
        FROM messages
        WHERE session_id LIKE ? AND role = 'user'
        GROUP BY session_id
        ORDER BY MAX({time_col}) DESC
        LIMIT 30
        """,
        (f"{prefix}%",),
    )
    rows = cur.fetchall()
    conn.close()
    return {
        "sessions": [
            {
                "id": r[0],
                "title": (str(r[1])[:42] + "...") if r[1] and len(str(r[1])) > 42 else (str(r[1]) or "Discussion EMSI"),
                "updatedAt": str(r[2] or ""),
            }
            for r in rows
        ]
    }


@app.get("/history/{session_id}")
async def get_session_history(session_id: str, request: Request, limit: int = 20):
    """Retourne l'historique de session avec les images exactes alignées sur les derniers tours."""
    base_url = str(request.base_url).rstrip("/")
    mcp_tools = await _get_mcp_tools()
    raw = await mcp_tools["get_chat_history"].ainvoke({"session_id": session_id, "limit": limit})
    messages = _unwrap_mcp_list(raw)

    valid_msgs = [m for m in messages if isinstance(m, dict) and m.get("content")]
    user_count = sum(1 for m in valid_msgs if m.get("role", "user") == "user")

    turn_media = _get_session_turn_media(session_id)
    if user_count > 0 and len(turn_media) > user_count:
        turn_media = turn_media[-user_count:]

    offset = max(0, user_count - len(turn_media))
    turn_idx = -1
    cleaned_messages = []

    for m in valid_msgs:
        role = m.get("role", "user")
        raw_content = m.get("content", "")

        if role == "user":
            turn_idx += 1
            media_pos = turn_idx - offset
            img_url = ""
            if 0 <= media_pos < len(turn_media):
                user_fn = turn_media[media_pos][0]
                if user_fn and os.path.exists(os.path.join(user_uploads_dir, user_fn)):
                    img_url = f"{base_url}/uploads/{quote(user_fn)}"
            cleaned_messages.append({
                "role": "user",
                "content": raw_content,
                "image_url": img_url,
            })
        else:
            text = _clean_answer_for_flutter(raw_content)
            media_pos = turn_idx - offset
            img_url = ""

            saved_resp_img = turn_media[media_pos][1] if 0 <= media_pos < len(turn_media) else ""
            if saved_resp_img and os.path.exists(os.path.join(extracted_images_dir, saved_resp_img)):
                img_url = f"{base_url}/images/{quote(saved_resp_img)}"
            else:
                ref_match = re.search(
                    r"SOURCE_REF:\s*(.+?)\s*\|\s*(?:page\s*|p\.?\s*)?(\d+)",
                    raw_content,
                    re.IGNORECASE,
                )
                if ref_match:
                    img_fn = _find_page_image_filename(
                        ref_match.group(1).strip(),
                        int(ref_match.group(2)),
                    )
                    if img_fn:
                        img_url = f"{base_url}/images/{quote(img_fn)}"

            if img_url and "![Image](" not in text:
                text += f"\n\n![Image]({img_url})"

            cleaned_messages.append({
                "role": "assistant",
                "content": text,
                "image_url": img_url,
            })

    return {"session_id": session_id, "messages": cleaned_messages}



@app.post("/ask")
async def ask_agentic_rag(query: Query, request: Request):
    """Point d'entrée principal exécutant le graphe LangGraph + MCP + LLM-as-a-Judge."""
    t0 = time.time()
    base_url = str(request.base_url).rstrip("/")
    raw_question = query.question.strip() or "Qui est cette personne ou que représente ce schéma ?"

    temp_img_path, uploaded_filename = (
        _save_temp_image(query.image_base64, session_id=query.session_id)
        if query.image_base64
        else (None, None)
    )
    has_user_image = temp_img_path is not None

    print(f"\n[Agentic RAG] Canal: {query.channel} | Session: {query.session_id} | Image: {has_user_image}")
    print(f"[Question] {raw_question}")

    try:
        result = await run_agentic_rag(
            question=raw_question,
            session_id=query.session_id,
            channel=query.channel,
            temp_image_path=temp_img_path,
        )
    finally:
        if temp_img_path and Path(temp_img_path).exists():
            os.remove(temp_img_path)

    elapsed = round(time.time() - t0, 2)
    traces = result.get("traces", [])
    print(f"[Traces] {' -> '.join(traces)} ({elapsed}s)")

    raw_answer = result.get("answer", "")
    img_filename = result.get("image_filename") or result.get("image_base64")
    clean_img_fn = (
        str(img_filename)
        if img_filename and not str(img_filename).startswith("data:")
        else ""
    )

    if not result.get("is_blocked"):
        _record_turn_media(
            session_id=query.session_id,
            user_filename=uploaded_filename or "",
            response_image=clean_img_fn,
        )

    image_url = f"{base_url}/images/{quote(clean_img_fn)}" if clean_img_fn else ""

    if query.channel == "telegram":
        return JSONResponse(
            content={
                "answer": raw_answer,
                "image_url": image_url,
                "traces": traces,
                "latency_sec": elapsed,
            }
        )

    formatted_text = _clean_answer_for_flutter(raw_answer)
    if image_url:
        formatted_text += f"\n\n![Image]({image_url})"

    async def stream_response():
        words = formatted_text.split(" ")
        for idx, word in enumerate(words):
            suffix = " " if idx < len(words) - 1 else ""
            yield word + suffix
            await asyncio.sleep(0.012)

    headers = {
        "Cache-Control": "no-cache",
        "Connection": "keep-alive",
        "X-Accel-Buffering": "no",
        "X-RAG-Mode": "AGENTIC_MCP_CLIP" if has_user_image else "AGENTIC_MCP_BGE",
        "X-RAG-Retrieved": " | ".join(traces[-3:]),
        "X-RAG-Top-Score": "1.0",
    }
    return StreamingResponse(stream_response(), media_type="text/plain; charset=utf-8", headers=headers)


@app.post("/ask/stream")
async def ask_agentic_rag_stream(query: Query, request: Request):
    """Diffuse les étapes d'exécution en temps réel ([[STEP]] ...) puis la réponse finale."""
    t0 = time.time()
    base_url = str(request.base_url).rstrip("/")
    raw_question = query.question.strip() or "Qui est cette personne ou que représente ce schéma ?"
    temp_img_path, uploaded_filename = (
        _save_temp_image(query.image_base64, session_id=query.session_id)
        if query.image_base64
        else (None, None)
    )

    async def event_generator():
        try:
            yield "[[STEP]] Vérification sécurité & chargement de l'historique...\n"

            result: dict = {}
            media_saved = False
            async for event in stream_agentic_rag(
                question=raw_question,
                session_id=query.session_id,
                channel=query.channel,
                temp_image_path=temp_img_path,
            ):
                if event["type"] == "step":
                    yield f"[[STEP]] {event['step']}\n"
                elif event["type"] == "result":
                    result = event["data"]
                    if not result.get("is_blocked") and not media_saved:
                        img_fn = result.get("image_filename") or result.get("image_base64")
                        clean_fn = (
                            str(img_fn)
                            if img_fn and not str(img_fn).startswith("data:")
                            else ""
                        )
                        _record_turn_media(
                            session_id=query.session_id,
                            user_filename=uploaded_filename or "",
                            response_image=clean_fn,
                        )
                        media_saved = True


            elapsed = round(time.time() - t0, 2)
            traces = result.get("traces", [])
            raw_answer = result.get("answer", "")
            img_filename = result.get("image_filename") or result.get("image_base64")
            clean_img_fn = (
                str(img_filename)
                if img_filename and not str(img_filename).startswith("data:")
                else ""
            )

            image_url = f"{base_url}/images/{quote(clean_img_fn)}" if clean_img_fn else ""


            if query.channel == "telegram":
                payload = json.dumps(
                    {
                        "answer": _clean_answer_for_flutter(raw_answer),
                        "image_url": image_url,
                        "traces": traces,
                        "latency_sec": elapsed,
                    },
                    ensure_ascii=False,
                )
                yield f"[[JSON]] {payload}\n"
                return

            formatted_text = _clean_answer_for_flutter(raw_answer)
            if image_url:
                formatted_text += f"\n\n![Image]({image_url})"

            yield f"[[ANSWER]] {formatted_text}"
        finally:
            if temp_img_path and Path(temp_img_path).exists():
                os.remove(temp_img_path)

    return StreamingResponse(
        event_generator(),
        media_type="text/plain; charset=utf-8",
        headers={
            "Cache-Control": "no-cache",
            "Connection": "keep-alive",
            "X-Accel-Buffering": "no",
        },
    )


# ---------------------------------------------------------------------
# Visualisation (Dashboard Graphe Qdrant Pro — Inchangé)
# ---------------------------------------------------------------------
@app.get("/visualize", response_class=HTMLResponse)
async def visualize_db(request: Request):
    """Génère le graphe interactif Vis-Network de la collection Qdrant."""
    base_url = str(request.base_url).rstrip("/")
    collection_name = settings.qdrant_collection_name
    try:
        points, _ = qdrant_client.scroll(
            collection_name=collection_name,
            limit=300,
            with_payload=True,
            with_vectors=True,
        )
    except Exception as e:
        return HTMLResponse(content=f"<h3>Erreur Qdrant : {e}</h3>", status_code=500)

    nodes, edges, vectors_list = [], [], []
    general_count = 0
    iir_count = 0

    for p in points:
        try:
            payload = p.payload or {}
            md = payload.get("metadata", {})
            if md.get("type") == "photo":
                continue

            vector_dict = p.vector
            if isinstance(vector_dict, dict):
                vec = vector_dict.get(settings.qdrant_text_vector)
            elif isinstance(vector_dict, list):
                vec = vector_dict
            else:
                vec = None

            if vec is None:
                continue

            fn = md.get("image_filename") or md.get("page_image_filename")
            cat = md.get("category", "general")

            if cat == "general":
                general_count += 1
                color = "#007A3D"
            else:
                iir_count += 1
                color = "#2563EB"

            source_name = md.get("source", "Brochure-EMSI.pdf")
            page_num = md.get("page", "?")

            nodes.append(
                {
                    "id": str(p.id),
                    "label": f"{source_name} p.{page_num}",
                    "title": f"<b>{source_name}</b><br>Page : {page_num}<br>Catégorie : {cat}",
                    "color": color,
                    "category": cat,
                    "img_url": f"{base_url}/images/{quote(str(fn))}" if fn else "",
                    "full_payload": json.dumps(payload, indent=2, ensure_ascii=False, default=str),
                }
            )
            vectors_list.append((str(p.id), np.array(vec, dtype=float)))
        except Exception:
            continue

    for i, (id_a, vec_a) in enumerate(vectors_list):
        norm_a = np.linalg.norm(vec_a)
        if norm_a == 0:
            continue
        sims = []
        for j, (id_b, vec_b) in enumerate(vectors_list):
            if i == j or vec_a.shape != vec_b.shape:
                continue
            norm_b = np.linalg.norm(vec_b)
            if norm_b == 0:
                continue
            sims.append((float(np.dot(vec_a, vec_b) / (norm_a * norm_b)), id_b))
        sims.sort(reverse=True)
        for sim, id_b in sims[:3]:
            if sim > 0.52:
                edges.append({"from": id_a, "to": id_b, "value": float(sim)})

    nodes_json = json.dumps(nodes, ensure_ascii=False).replace("</", "<\\/")
    edges_json = json.dumps(edges, ensure_ascii=False).replace("</", "<\\/")

    if not nodes:
        return HTMLResponse(content="<h3>⚠️ Aucun point valide trouvé dans la base Qdrant.</h3>")

    return f"""<!DOCTYPE html>
<html lang="fr" class="h-full bg-slate-50">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>EMSI RAG — Supervision Qdrant</title>
<script src="https://cdn.tailwindcss.com"></script>
<script type="text/javascript" src="https://cdnjs.cloudflare.com/ajax/libs/vis-network/9.1.6/dist/vis-network.min.js"></script>
<link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@400;500;600;700&display=swap" rel="stylesheet">
<link href="https://fonts.googleapis.com/css2?family=Material+Symbols+Outlined:wght@400;600&display=swap" rel="stylesheet">
<style>
  body {{ font-family: 'Plus Jakarta Sans', sans-serif; }}
</style>
</head>
<body class="h-full flex flex-col text-slate-900 overflow-hidden">
  <header class="bg-white border-b border-slate-200 px-6 py-3.5 flex items-center justify-between shadow-xs z-10">
    <div class="flex items-center gap-3">
      <div class="w-10 h-10 rounded-xl bg-emerald-50 border border-emerald-200 flex items-center justify-center text-emerald-700 font-bold shadow-xs">
        <span class="material-symbols-outlined">hub</span>
      </div>
      <div>
        <h1 class="text-base font-bold text-slate-900 flex items-center gap-2">
          {collection_name}
          <span class="px-2 py-0.5 text-[11px] font-semibold bg-emerald-100 text-emerald-800 rounded-full">Actif & Vectorisé</span>
        </h1>
        <p class="text-xs text-slate-500">Supervision de la base vectorielle Qdrant & Similarités sémantiques</p>
      </div>
    </div>
    <div class="flex items-center gap-4">
      <div class="hidden md:flex items-center gap-2 bg-slate-100 px-3 py-1.5 rounded-xl border border-slate-200 text-xs font-semibold text-slate-700">
        <span class="w-2.5 h-2.5 rounded-full bg-emerald-600"></span> Brochure Générale ({general_count})
        <span class="mx-1 text-slate-300">|</span>
        <span class="w-2.5 h-2.5 rounded-full bg-blue-600"></span> Option IIR ({iir_count})
      </div>
      <div class="relative">
        <span class="material-symbols-outlined absolute left-3 top-2.5 text-slate-400 text-sm">search</span>
        <input type="text" id="search-input" placeholder="Filtrer un nœud..." class="pl-9 pr-4 py-1.5 bg-slate-100 border border-slate-200 rounded-xl text-xs text-slate-800 placeholder:text-slate-400 focus:bg-white focus:border-emerald-600 focus:outline-none w-48 sm:w-64 transition">
      </div>
    </div>
  </header>
  <div class="flex-1 flex flex-col md:flex-row relative overflow-hidden">
    <div class="flex-1 relative bg-white" id="network-container">
      <div id="network" class="w-full h-full"></div>
      <div class="absolute bottom-4 left-4 bg-white/90 backdrop-blur border border-slate-200 shadow-md rounded-2xl p-1.5 flex items-center gap-1 z-10">
        <button onclick="network.fit()" title="Recentrer la vue" class="p-2 hover:bg-slate-100 rounded-xl text-slate-600 transition flex items-center gap-1 text-xs font-medium">
          <span class="material-symbols-outlined text-sm">fit_screen</span> Recadrer
        </button>
        <div class="w-px h-5 bg-slate-200 mx-0.5"></div>
        <button onclick="togglePhysics()" id="physics-btn" title="Activer/Désactiver physique" class="p-2 hover:bg-slate-100 rounded-xl text-emerald-700 bg-emerald-50 transition flex items-center gap-1 text-xs font-semibold">
          <span class="material-symbols-outlined text-sm">toys</span> Physique: ON
        </button>
      </div>
    </div>
    <div class="w-full md:w-[420px] bg-white border-t md:border-t-0 md:border-l border-slate-200 flex flex-col shadow-lg z-10">
      <div class="p-4 border-b border-slate-200 bg-slate-50 flex items-center justify-between">
        <div class="flex items-center gap-2">
          <span class="material-symbols-outlined text-emerald-700 text-lg">code</span>
          <h2 id="panel-title" class="text-sm font-bold text-slate-900">Inspecteur de Nœud</h2>
        </div>
        <button onclick="copyPayload()" class="px-2.5 py-1 bg-white border border-slate-200 hover:bg-slate-100 rounded-lg text-xs font-semibold text-slate-700 transition flex items-center gap-1 shadow-2xs">
          <span class="material-symbols-outlined text-xs">content_copy</span> Copier
        </button>
      </div>
      <div id="image-container" class="hidden p-4 border-b border-slate-200 bg-slate-900 text-center">
        <img id="panel-img" src="" alt="Aperçu document" class="max-h-40 mx-auto rounded-lg border border-slate-700 shadow-sm object-contain">
        <span class="text-[11px] text-slate-400 mt-1 block">Visuel extrait de la page indexée</span>
      </div>
      <div class="flex-1 p-4 overflow-y-auto bg-slate-900 text-emerald-400 font-mono text-xs">
        <pre id="panel-content" class="whitespace-pre-wrap leading-relaxed">{{
  "status": "Cliquez sur un nœud dans le graphe pour inspecter son payload complet"
}}</pre>
      </div>
      <div class="p-3 bg-slate-50 border-t border-slate-200 text-center">
        <p class="text-[11px] text-slate-500">EMSI Multimodal RAG Engine • Qdrant Vector DB</p>
      </div>
    </div>
  </div>
<script>
  const rawNodes = {nodes_json};
  const rawEdges = {edges_json};
  const nodes = new vis.DataSet(rawNodes);
  const edges = new vis.DataSet(rawEdges);
  const container = document.getElementById('network');
  const options = {{
    nodes: {{ shape: 'dot', size: 18, font: {{ size: 12, face: 'Plus Jakarta Sans', color: '#0f172a', bold: true }}, borderWidth: 2, shadow: true }},
    edges: {{ color: {{ color: '#cbd5e1', highlight: '#007A3D' }}, width: 1.5, smooth: {{ type: 'continuous' }} }},
    physics: {{ stabilization: true, barnesHut: {{ gravitationalConstant: -3000, springLength: 140, springConstant: 0.04 }} }},
    interaction: {{ hover: true, tooltipDelay: 200 }}
  }};
  const network = new vis.Network(container, {{ nodes, edges }}, options);
  let physicsEnabled = true;
  function togglePhysics() {{
    physicsEnabled = !physicsEnabled;
    network.setOptions({{ physics: physicsEnabled }});
    const btn = document.getElementById('physics-btn');
    btn.className = physicsEnabled
      ? "p-2 hover:bg-slate-100 rounded-xl text-emerald-700 bg-emerald-50 transition flex items-center gap-1 text-xs font-semibold"
      : "p-2 hover:bg-slate-100 rounded-xl text-slate-600 transition flex items-center gap-1 text-xs font-semibold";
    btn.innerHTML = `<span class="material-symbols-outlined text-sm">toys</span> Physique: ${{physicsEnabled ? 'ON' : 'OFF'}}`;
  }}
  network.on("click", p => {{
    if (!p.nodes.length) return;
    const n = nodes.get(p.nodes[0]);
    document.getElementById('panel-title').innerText = n.label;
    document.getElementById('panel-content').innerText = n.full_payload;
    const imgBox = document.getElementById('image-container');
    const imgEl = document.getElementById('panel-img');
    if (n.img_url && n.img_url.trim() !== '') {{ imgEl.src = n.img_url; imgBox.classList.remove('hidden'); }}
    else {{ imgBox.classList.add('hidden'); }}
  }});
  document.getElementById('search-input').addEventListener('input', function(e) {{
    const term = e.target.value.toLowerCase();
    if (!term) {{
      nodes.forEach(node => nodes.update({{id: node.id, color: node.category === 'general' ? '#007A3D' : '#2563EB', opacity: 1}}));
      return;
    }}
    nodes.forEach(node => {{
      const match = node.label.toLowerCase().includes(term) || node.full_payload.toLowerCase().includes(term);
      nodes.update({{ id: node.id, color: match ? '#D97706' : '#cbd5e1', opacity: match ? 1 : 0.3 }});
    }});
  }});
  function copyPayload() {{
    navigator.clipboard.writeText(document.getElementById('panel-content').innerText);
    alert('Payload JSON copié dans le presse-papiers !');
  }}
</script>
</body>
</html>"""
