import os

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"
os.environ["TOKENIZERS_PARALLELISM"] = "false"

import sys
import time
import unicodedata
from pathlib import Path
from PIL import Image
from langchain_ollama import OllamaEmbeddings
from qdrant_client import QdrantClient, models
from sentence_transformers import SentenceTransformer
from mcp.server.fastmcp import FastMCP
from config import settings


def _log(msg: str) -> None:
    print(f"[MCP-RAG] {msg}", file=sys.stderr, flush=True)


def _norm(text: str) -> str:
    nfkd = unicodedata.normalize("NFKD", text.lower())
    return "".join(c for c in nfkd if not unicodedata.combining(c))


t_boot = time.time()
_log("Initialisation Qdrant, BGE-M3 et CLIP...")
qdrant = QdrantClient(host=settings.qdrant_host, port=settings.qdrant_port)
text_embeddings = OllamaEmbeddings(
    model=settings.embedding_model,
    base_url=settings.ollama_base_url,
    keep_alive=-1,
)
clip_img_model = SentenceTransformer(settings.clip_image_model, local_files_only=True)
_clip_txt_model = None
_log(f"Modèles prêts en {time.time() - t_boot:.2f}s")

IIR_KEYWORDS = (
    "iir", "informatique", "reseaux", "developpement", "ia", "intelligence artificielle",
    "cybersecurite", "miage", "dsi", "devops", "big data", "data science", "cloud",
    "s8", "s9", "s10", "option", "filiere"
)

STOP_WORDS = {
    "quel", "quelle", "quels", "quelles", "qui", "est", "sont", "les", "des",
    "dans", "pour", "avec", "emsi", "l'emsi", "sur", "par", "une", "comment",
    "donne", "moi", "son", "ses", "leur", "leurs", "image", "photo", "proposees", "proposes"
}


def _get_clip_text_encoder():
    global _clip_txt_model
    if _clip_txt_model is None:
        _clip_txt_model = SentenceTransformer(settings.clip_text_model, local_files_only=True)
    return _clip_txt_model


mcp = FastMCP("emsi-rag-tools")


def _build_text_filter(category: str | None = None) -> models.Filter:
    must_conds = []
    if category:
        must_conds.append(
            models.FieldCondition(key="metadata.category", match=models.MatchValue(value=category))
        )
    must_not_conds = [
        models.FieldCondition(key="metadata.type", match=models.MatchValue(value="photo"))
    ]
    return models.Filter(must=must_conds, must_not=must_not_conds)


def _format_hit(payload: dict, score: float) -> dict:
    md = payload.get("metadata", {})
    return {
        "text": payload.get("page_content", ""),
        "source": md.get("source", "Brochure-EMSI.pdf"),
        "page": int(md.get("page", 1)),
        "category": md.get("category", "general"),
        "image_filename": str(md.get("image_filename") or ""),
        "page_image_filename": str(md.get("page_image_filename") or ""),
        "score": round(float(score), 3),
    }


@mcp.tool()
def search_text_docs(query: str, category: str | None = None, top_k: int = settings.rag_k_neighbors) -> list[dict]:
    """Recherche hybride (Lexicale sans accents + BGE-M3 avec routage IIR/Général)."""
    _log(f"search_text_docs(query='{query}', top_k={top_k})")
    q_norm = _norm(query)
    is_iir_query = category == "iir" or any(kw in q_norm for kw in IIR_KEYWORDS)

    seen = set()
    results = []

    # 1. Recherche lexicale normalisée sur toutes les pages
    keywords = [
        _norm(w.strip("?.,!\"'()"))
        for w in query.split()
        if len(w.strip("?.,!\"'()")) >= 4 and _norm(w.strip("?.,!\"'()")) not in STOP_WORDS
    ]
    keywords = [kw[:-1] if kw.endswith("s") and len(kw) > 5 else kw for kw in keywords]

    if keywords:
        all_pages, _ = qdrant.scroll(
            collection_name=settings.qdrant_collection_name,
            scroll_filter=_build_text_filter(None),
            limit=200,
            with_payload=True,
        )
        lex_hits = []
        for p in all_pages:
            payload = p.payload or {}
            norm_txt = _norm(payload.get("page_content", ""))
            matched = sum(1 for kw in keywords if kw in norm_txt)
            if matched > 0:
                lex_hits.append((matched / len(keywords), payload))

        lex_hits.sort(key=lambda x: x[0], reverse=True)
        for ratio, payload in lex_hits[:4]:
            md = payload.get("metadata", {})
            key = (md.get("source"), md.get("page"))
            if key not in seen:
                seen.add(key)
                results.append(_format_hit(payload, 0.55 + 0.45 * ratio))

    # 2. Recherche vectorielle BGE-M3 (avec double recherche IIR + Général si pertinent)
    qvec = text_embeddings.embed_query(query)
    if is_iir_query:
        half_k = max(1, top_k // 2)
        iir_pts = qdrant.query_points(
            collection_name=settings.qdrant_collection_name,
            query=qvec,
            using=settings.qdrant_text_vector,
            query_filter=_build_text_filter("iir"),
            limit=half_k,
            with_payload=True,
        ).points
        gen_pts = qdrant.query_points(
            collection_name=settings.qdrant_collection_name,
            query=qvec,
            using=settings.qdrant_text_vector,
            query_filter=_build_text_filter("general"),
            limit=half_k,
            with_payload=True,
        ).points
        vec_hits = iir_pts + gen_pts
    else:
        vec_hits = qdrant.query_points(
            collection_name=settings.qdrant_collection_name,
            query=qvec,
            using=settings.qdrant_text_vector,
            query_filter=_build_text_filter(category),
            limit=top_k,
            with_payload=True,
        ).points

    for h in vec_hits:
        payload = h.payload or {}
        md = payload.get("metadata", {})
        key = (md.get("source"), md.get("page"))
        if key not in seen:
            seen.add(key)
            results.append(_format_hit(payload, h.score))

    _log(f"-> Pages retournées : {[(r['source'], r['page'], r['score']) for r in results[:top_k]]}")
    return results[:top_k]


@mcp.tool()
def search_visual_match(image_path: str | None = None, text_query: str | None = None) -> dict:
    """Recherche multimodale via CLIP dans Qdrant."""
    t0 = time.time()
    _log(f"search_visual_match(image_path={image_path}, text_query={text_query})")

    if image_path and Path(image_path).exists():
        img = Image.open(image_path).convert("RGB")
        vec = clip_img_model.encode(img).tolist()
        threshold = 0.52
    elif text_query:
        vec = _get_clip_text_encoder().encode(text_query).tolist()
        threshold = 0.22
    else:
        return {"found": False, "score": 0.0}

    hits = qdrant.query_points(
        collection_name=settings.qdrant_collection_name,
        query=vec,
        using=settings.qdrant_image_vector,
        limit=3,
        with_payload=True,
    ).points

    _log(
        f"Scores CLIP ({time.time() - t0:.2f}s) : "
        f"{[(h.payload.get('metadata', {}).get('source'), h.payload.get('metadata', {}).get('page'), round(float(h.score), 3)) for h in hits]}"
    )

    if not hits or hits[0].score < threshold:
        return {"found": False, "score": round(float(hits[0].score), 3) if hits else 0.0}

    best = hits[0]
    payload = best.payload or {}
    md = payload.get("metadata", {})
    return {
        "found": True,
        "score": round(float(best.score), 3),
        "source": md.get("source", "Brochure-EMSI.pdf"),
        "page": int(md.get("page", 1)),
        "page_text": payload.get("page_content", ""),
        "image_filename": str(md.get("image_filename") or ""),
        "page_image_filename": str(md.get("page_image_filename") or ""),
    }


@mcp.tool()
def get_full_page(doc_name: str, page_num: int) -> dict:
    """Récupère le texte et les fichiers images d'une page précise d'un document PDF."""
    scroll_res, _ = qdrant.scroll(
        collection_name=settings.qdrant_collection_name,
        scroll_filter=models.Filter(
            must=[
                models.FieldCondition(key="metadata.source", match=models.MatchValue(value=doc_name)),
                models.FieldCondition(key="metadata.page", match=models.MatchValue(value=page_num)),
            ]
        ),
        limit=5,
        with_payload=True,
    )
    full_text = "\n".join(p.payload.get("page_content", "") for p in scroll_res if p.payload)
    md = (scroll_res[0].payload or {}).get("metadata", {}) if scroll_res else {}
    return {
        "source": doc_name,
        "page": page_num,
        "text": full_text,
        "image_filename": str(md.get("image_filename") or ""),
        "page_image_filename": str(md.get("page_image_filename") or ""),
    }


if __name__ == "__main__":
    _log("Serveur MCP RAG prêt (stdio)")
    mcp.run(transport="stdio")
