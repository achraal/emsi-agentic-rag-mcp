from pathlib import Path
from PIL import Image
from langchain_ollama import OllamaEmbeddings
from qdrant_client import QdrantClient, models
from sentence_transformers import SentenceTransformer
from mcp.server.fastmcp import FastMCP
from config import settings

qdrant = QdrantClient(host=settings.qdrant_host, port=settings.qdrant_port)
text_embeddings = OllamaEmbeddings(
    model=settings.embedding_model,
    base_url=settings.ollama_base_url,
    keep_alive=10,
)
clip_image_encoder = SentenceTransformer(settings.clip_image_model, local_files_only=True)
clip_text_encoder = SentenceTransformer(settings.clip_text_model, local_files_only=True)

mcp = FastMCP("emsi-rag-tools")


def _build_text_filter(category: str | None = None) -> models.Filter:
    """Filtre par catégorie (general / iir) et exclut les points photo isolés."""
    must_conds = []
    if category:
        must_conds.append(
            models.FieldCondition(key="metadata.category", match=models.MatchValue(value=category))
        )
    must_not_conds = [
        models.FieldCondition(key="metadata.type", match=models.MatchValue(value="photo"))
    ]
    return models.Filter(must=must_conds, must_not=must_not_conds)


def _extract_image_filename(metadata: dict, prefer_full_page: bool = False) -> str:
    """Retourne le nom du fichier image extrait dans data/extracted_images."""
    if prefer_full_page and metadata.get("page_image_filename"):
        return str(metadata["page_image_filename"])
    return str(metadata.get("image_filename") or metadata.get("page_image_filename") or "")


@mcp.tool()
def search_text_docs(query: str, category: str | None = None, top_k: int = 5) -> list[dict]:
    """
    Recherche sémantique dans les brochures de l'EMSI (BGE-M3 + Qdrant).
    Utilise category='iir' pour les questions liées à la filière Informatique et Réseaux, ou None pour global.
    """
    qvec = text_embeddings.embed_query(query)
    hits = qdrant.query_points(
        collection_name=settings.qdrant_collection_name,
        query=qvec,
        using=settings.qdrant_text_vector,
        query_filter=_build_text_filter(category),
        limit=top_k,
        score_threshold=0.20,
        with_payload=True,
    ).points

    results = []
    for h in hits:
        payload = h.payload or {}
        md = payload.get("metadata", {})
        results.append(
            {
                "text": payload.get("page_content", ""),
                "source": md.get("source", "Brochure-EMSI.pdf"),
                "page": md.get("page", 1),
                "category": md.get("category", "general"),
                "image_filename": _extract_image_filename(md, prefer_full_page=False),
                "page_image_filename": md.get("page_image_filename", ""),
                "score": round(float(h.score), 3),
            }
        )
    return results


@mcp.tool()
def search_visual_match(image_path: str | None = None, text_query: str | None = None) -> dict:
    """
    Recherche multimodale via CLIP dans Qdrant :
    - Si image_path est fourni : recherche image -> image.
    - Si text_query est fourni : recherche texte -> image.
    """
    if image_path and Path(image_path).exists():
        img = Image.open(image_path).convert("RGB")
        vec = clip_image_encoder.encode(img).tolist()
        threshold = 0.52
    elif text_query:
        vec = clip_text_encoder.encode(text_query).tolist()
        threshold = 0.22
    else:
        return {"found": False, "score": 0.0}

    hits = qdrant.query_points(
        collection_name=settings.qdrant_collection_name,
        query=vec,
        using=settings.qdrant_image_vector,
        limit=2,
        with_payload=True,
    ).points

    if not hits or hits[0].score < threshold:
        return {"found": False, "score": round(float(hits[0].score), 3) if hits else 0.0}

    best = hits[0]
    payload = best.payload or {}
    md = payload.get("metadata", {})
    return {
        "found": True,
        "score": round(float(best.score), 3),
        "source": md.get("source", "Brochure-EMSI.pdf"),
        "page": md.get("page", 1),
        "page_text": payload.get("page_content", ""),
        "image_filename": _extract_image_filename(md, prefer_full_page=False),
        "page_image_filename": md.get("page_image_filename", ""),
    }


@mcp.tool()
def get_full_page(doc_name: str, page_num: int) -> dict:
    """Récupère l'intégralité du texte d'une page précise d'un document PDF."""
    scroll_res, _ = qdrant.scroll(
        collection_name=settings.qdrant_collection_name,
        scroll_filter=models.Filter(
            must=[
                models.FieldCondition(key="metadata.source", match=models.MatchValue(value=doc_name)),
                models.FieldCondition(key="metadata.page", match=models.MatchValue(value=page_num)),
            ]
        ),
        limit=10,
        with_payload=True,
    )
    full_text = "\n".join(p.payload.get("page_content", "") for p in scroll_res if p.payload)
    return {"source": doc_name, "page": page_num, "text": full_text}


if __name__ == "__main__":
    mcp.run(transport="stdio")
