import asyncio
import base64
import json
import os
import re
import tempfile
import time
from io import BytesIO
from pathlib import Path
from typing import Optional
from urllib.parse import quote

import numpy as np
from PIL import Image
from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import HTMLResponse, JSONResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel
from qdrant_client import QdrantClient

from config import settings
from agent.graph import run_agentic_rag

from contextlib import asynccontextmanager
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

extracted_images_dir = os.path.join("data", "extracted_images")
os.makedirs(extracted_images_dir, exist_ok=True)
app.mount("/images", StaticFiles(directory=extracted_images_dir), name="images")

qdrant_client = QdrantClient(host=settings.qdrant_host, port=settings.qdrant_port)


class Query(BaseModel):
    """Modèle de requête unifié pour Flutter et Telegram."""

    question: str = ""
    image_base64: Optional[str] = None
    session_id: str = "flutter_default"
    channel: str = "flutter"


def _save_temp_image(image_base64: str) -> Optional[str]:
    """Décode une image Base64 entrante et l'enregistre temporairement sur disque pour CLIP."""
    try:
        raw_b64 = image_base64.split(",")[-1]
        img_bytes = base64.b64decode(raw_b64)
        pil_img = Image.open(BytesIO(img_bytes)).convert("RGB")
        tmp = tempfile.NamedTemporaryFile(delete=False, suffix=".jpg")
        pil_img.save(tmp.name, format="JPEG", quality=90)
        tmp.close()
        return tmp.name
    except Exception as exc:
        print(f"[Erreur Image Utilisateur] {exc}")
        return None


def _clean_answer_for_flutter(raw_answer: str) -> str:
    """Retire la balise technique SOURCE_REF tout en conservant une citation lisible."""
    match = re.search(r"SOURCE_REF:\s*(.+?)\s*\|\s*(\d+)", raw_answer)
    cleaned = re.sub(r"\n?SOURCE_REF:.*", "", raw_answer).strip()
    if match:
        cleaned += f"\n\n*Source : {match.group(1)} (Page {match.group(2)})*"
    return cleaned


@app.post("/ask")
async def ask_agentic_rag(query: Query, request: Request):
    """Point d'entrée principal exécutant le graphe LangGraph + MCP + LLM-as-a-Judge."""
    t0 = time.time()
    base_url = str(request.base_url).rstrip("/")
    raw_question = query.question.strip() or "Qui est cette personne ou que représente ce schéma ?"

    temp_img_path = _save_temp_image(query.image_base64) if query.image_base64 else None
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
    image_url = f"{base_url}/images/{quote(str(img_filename))}" if img_filename and not str(img_filename).startswith("data:") else ""

    # Mode Telegram : réponse JSON structurée directe
    if query.channel == "telegram":
        return JSONResponse(
            content={
                "answer": raw_answer,
                "image_url": image_url,
                "traces": traces,
                "latency_sec": elapsed,
            }
        )

    # Mode Flutter : StreamingResponse compatible avec RagChatScreen
    formatted_text = _clean_answer_for_flutter(raw_answer)
    if image_url:
        formatted_text += f"\n\n![Image]({image_url})"

    async def stream_response():
        # Envoi progressif fluide pour l'UI Flutter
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
