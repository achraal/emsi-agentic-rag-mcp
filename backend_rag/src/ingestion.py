import os
import shutil
import hashlib
from io import BytesIO

import fitz  # PyMuPDF
from dotenv import load_dotenv
from PIL import Image
from sentence_transformers import SentenceTransformer
from langchain_ollama import OllamaEmbeddings
from qdrant_client import QdrantClient
from qdrant_client.http.models import Distance, VectorParams, PointStruct

load_dotenv()

qdrant_host = os.getenv("QDRANT_HOST")
qdrant_port = int(os.getenv("QDRANT_PORT"))
collection_name = os.getenv("QDRANT_COLLECTION_NAME")
embedding_model_name = os.getenv("EMBEDDING_MODEL")
clip_image_model_name = os.getenv("CLIP_IMAGE_MODEL")
ollama_base_url = os.getenv("OLLAMA_BASE_URL")

MIN_IMG_SIZE = 160          # ignore les petits logos et icônes (< 160px)
MAX_ASPECT_RATIO = 3.5      # ignore les bandeaux et lignes décoratives
EMBED_BATCH = 32

print(f"Chargement du modèle CLIP Image ({clip_image_model_name})...")
clip_model = SentenceTransformer(clip_image_model_name)

client = QdrantClient(host=qdrant_host, port=qdrant_port)
if client.collection_exists(collection_name):
    client.delete_collection(collection_name)
    print(f"Collection '{collection_name}' supprimée et réinitialisée.")

embeddings_text = OllamaEmbeddings(
    model=embedding_model_name,
    base_url=ollama_base_url,
    keep_alive=10,
)

text_dim = len(embeddings_text.embed_query("test"))
clip_dim = clip_model.get_sentence_embedding_dimension() or 512

client.create_collection(
    collection_name=collection_name,
    vectors_config={
        "text": VectorParams(size=text_dim, distance=Distance.COSINE),
        "image": VectorParams(size=clip_dim, distance=Distance.COSINE),
    },
)

extracted_dir = os.path.join("data", "extracted_images")
if os.path.exists(extracted_dir):
    shutil.rmtree(extracted_dir)
os.makedirs(extracted_dir, exist_ok=True)


# ---------------------------------------------------------------------
# Fonctions utilitaires
# ---------------------------------------------------------------------
def render_page_as_pil(page: fitz.Page, dpi: int = 150) -> Image.Image:
    """Rend une page PDF complète en image PIL RGB."""
    pix = page.get_pixmap(dpi=dpi, alpha=False)
    return Image.open(BytesIO(pix.tobytes("png"))).convert("RGB")


def load_pil_from_pdf(doc: fitz.Document, xref: int, base_image: dict):
    """Charge une photo intégrée en PIL RGB en gérant la transparence (SMask) et le CMYK."""
    try:
        if base_image.get("smask"):
            pix = fitz.Pixmap(doc, xref)
            mask = fitz.Pixmap(doc, base_image["smask"])
            pix = fitz.Pixmap(pix, mask)
            img = Image.open(BytesIO(pix.tobytes("png"))).convert("RGBA")
            bg = Image.new("RGB", img.size, "white")
            bg.paste(img, mask=img.split()[3])
            return bg
        return Image.open(BytesIO(base_image["image"])).convert("RGB")
    except Exception:
        try:
            pix = fitz.Pixmap(doc, xref)
            if pix.n - pix.alpha >= 4:
                pix = fitz.Pixmap(fitz.csRGB, pix)
            return Image.open(BytesIO(pix.tobytes("png"))).convert("RGB")
        except Exception as e:
            print(f"    [Warning] Image xref {xref} illisible : {e}")
            return None


def extract_clean_page_text(page: fitz.Page) -> str:
    """Extrait tout le texte de la page trié en ordre de lecture naturel (haut->bas, gauche->droite)."""
    blocks = [b for b in page.get_text("blocks") if b[6] == 0 and b[4].strip()]
    blocks.sort(key=lambda b: (round(b[1] / 25), b[0]))
    return "\n".join(" ".join(b[4].split()) for b in blocks)


points = []
point_id = 1
seen_hashes = set()

pdf_files = {
    "Brochure-EMSI.pdf": "general",
    "Option-IIR.pdf": "iir",
}

# =====================================================================
# 1. INGESTION DES PDF (POINTS "PAGE" + POINTS "PHOTO" CLIP DÉDIÉS)
# =====================================================================
for pdf, category in pdf_files.items():
    path = os.path.join("data", pdf)
    if not os.path.exists(path):
        print(f"Fichier non trouvé : {path}")
        continue

    print(f"--- Traitement complet de {pdf} (catégorie: {category}) ---")
    doc_fitz = fitz.open(path)
    safe_pdf_name = os.path.splitext(pdf)[0]

    page_texts = []
    page_images_pil = []
    page_meta = []
    page_extracted_photos = []

    for page_index in range(len(doc_fitz)):
        page = doc_fitz[page_index]
        page_num = page_index + 1
        page_w, page_h = page.rect.width, page.rect.height

        # A. Capture complète de la page en image (100% des schémas, organigrammes filières, cartes, tableaux)
        full_pil = render_page_as_pil(page, dpi=150)
        full_filename = f"{safe_pdf_name}_page_{page_num}.jpg"
        full_path = os.path.join(extracted_dir, full_filename)
        full_pil.save(full_path, format="JPEG", quality=88)

        # B. Extraction des photos/portraits (en ignorant les arrière-plans pleine page)
        best_embedded_path = None
        best_area = 0
        photos_on_this_page = []

        for img_index, img in enumerate(page.get_images(full=True)):
            xref = img[0]
            try:
                base_image = doc_fitz.extract_image(xref)
            except Exception:
                continue
            if not base_image:
                continue

            w, h = base_image["width"], base_image["height"]
            if w < MIN_IMG_SIZE or h < MIN_IMG_SIZE or max(w / h, h / w) > MAX_ASPECT_RATIO:
                continue

            # Ignorer les images qui couvrent >85% de la page (fonds décoratifs)
            rects = page.get_image_rects(xref)
            if rects:
                r = rects[0]
                if (r.width / page_w) > 0.85 and (r.height / page_h) > 0.85:
                    continue

            digest = hashlib.md5(base_image["image"]).hexdigest()
            if digest in seen_hashes:
                continue
            seen_hashes.add(digest)

            pil_emb = load_pil_from_pdf(doc_fitz, xref, base_image)
            if pil_emb is not None:
                emb_filename = f"{safe_pdf_name}_p{page_num}_photo{img_index + 1}.jpg"
                emb_path = os.path.join(extracted_dir, emb_filename)
                pil_emb.save(emb_path, format="JPEG", quality=90)
                photos_on_this_page.append((pil_emb, emb_path, emb_filename))

                if w * h > best_area:
                    best_area = w * h
                    best_embedded_path = emb_path

        # C. Texte complet de la page
        clean_text = extract_clean_page_text(page)
        enriched_text = f"[{pdf} - Page {page_num}]\n{clean_text}"

        page_texts.append(enriched_text)
        page_images_pil.append(full_pil)
        page_extracted_photos.append(photos_on_this_page)
        page_meta.append({
            "type": "page",
            "category": category,
            "source": pdf,
            "page": page_num,
            "page_image_path": full_path,
            "page_image_filename": full_filename,
            "image_path": best_embedded_path or full_path,
            "image_filename": os.path.basename(best_embedded_path or full_filename),
        })

    # D. Calcul rapide des vecteurs en batch
    print(f"  Génération des embeddings pour {len(page_texts)} pages...")
    text_vectors = []
    for i in range(0, len(page_texts), EMBED_BATCH):
        text_vectors.extend(embeddings_text.embed_documents(page_texts[i:i + EMBED_BATCH]))

    image_vectors = clip_model.encode(page_images_pil, batch_size=16, show_progress_bar=False).tolist()

    for txt, t_vec, i_vec, meta, photos_list in zip(
        page_texts, text_vectors, image_vectors, page_meta, page_extracted_photos
    ):
        # 1) Point principal de la PAGE (recherche texte + schéma pleine page)
        points.append(PointStruct(
            id=point_id,
            vector={"text": t_vec, "image": i_vec},
            payload={
                "page_content": txt,
                "metadata": meta,
            },
        ))
        point_id += 1

        # 2) Points dédiés aux PHOTOS extraites (recherche visuelle CLIP portrait -> portrait)
        for pil_emb, emb_path, emb_filename in photos_list:
            emb_clip_vec = clip_model.encode(pil_emb).tolist()
            points.append(PointStruct(
                id=point_id,
                vector={"text": t_vec, "image": emb_clip_vec},
                payload={
                    "page_content": txt,
                    "metadata": {
                        "type": "photo",
                        "category": category,
                        "source": pdf,
                        "page": meta["page"],
                        "page_image_path": meta["page_image_path"],
                        "page_image_filename": meta["page_image_filename"],
                        "image_path": emb_path,
                        "image_filename": emb_filename,
                    },
                },
            ))
            point_id += 1

    doc_fitz.close()
    print(f"  {len(page_texts)} pages et leurs portraits indexés.")

# =====================================================================
# 2. IMAGES EXTERNES (data/images/)
# =====================================================================
images_dir = os.path.join("data", "images")
if os.path.exists(images_dir):
    for img_name in sorted(os.listdir(images_dir)):
        if not img_name.lower().endswith((".png", ".jpg", ".jpeg", ".webp")):
            continue

        src_path = os.path.join(images_dir, img_name)
        try:
            with open(src_path, "rb") as f:
                digest = hashlib.md5(f.read()).hexdigest()
            if digest in seen_hashes:
                print(f"  [Image Externe] {img_name} ignorée (doublon)")
                continue
            seen_hashes.add(digest)

            pil_img = Image.open(src_path).convert("RGB")
        except Exception as e:
            print(f"  [Warning] {img_name} illisible : {e}")
            continue

        dst_path = os.path.join(extracted_dir, img_name)
        shutil.copy2(src_path, dst_path)

        clip_image_vector = clip_model.encode(pil_img).tolist()
        clean_name = os.path.splitext(img_name)[0].replace("_", " ").replace("-", " ")
        rich_desc = f"Image/Schéma EMSI : {clean_name}"

        points.append(PointStruct(
            id=point_id,
            vector={
                "text": embeddings_text.embed_query(rich_desc),
                "image": clip_image_vector,
            },
            payload={
                "page_content": rich_desc,
                "metadata": {
                    "type": "image",
                    "category": "general",
                    "image_path": dst_path,
                    "image_filename": img_name,
                    "source": img_name,
                },
            },
        ))
        point_id += 1

# =====================================================================
# 3. UPSERT DANS QDRANT
# =====================================================================
if points:
    for i in range(0, len(points), 50):
        client.upsert(collection_name=collection_name, points=points[i:i + 50])
    print(f"\nBase Multimodale Qdrant créée avec succès ({len(points)} points indexés : pages + portraits).")
else:
    print("\nAucun document ou image n'a été trouvé pour l'indexation.")