# Backend RAG Agentique Multimodal — FastAPI, LangGraph, MCP & Qdrant

Ce dossier contient le moteur backend de l'assistant **EMSI Assistant**. Il orchestre un pipeline agentique **LangGraph** connecté à des serveurs **MCP (Model Context Protocol)** en `stdio`, une base vectorielle **Qdrant** double-vecteur (**BGE-M3** + **CLIP**), une mémoire conversationnelle **SQLite**, les modèles locaux **Ollama**, ainsi qu'un **Bot Telegram**.

---

## Composants principaux

- **API FastAPI (`src/main.py`)** :
  - `POST /ask` : exécution synchrone/streamée pour `flutter` et réponse JSON structurée pour `telegram`.
  - `POST /ask/stream` : diffusion temps réel des étapes `[[STEP]]` vers l'application Flutter.
  - `GET /sessions` & `GET /history/{session_id}` : persistance des sessions et des médias associés.
  - `GET /visualize` : graphe interactif **Vis-Network** inspectant les vecteurs et payloads Qdrant.
  - `/images` & `/uploads` : exposition statique des visuels extraits et des photos envoyées.
- **Pipeline LangGraph (`src/agent/`)** :
  - `guardrails.py` : filtrage des injections de prompt, contrôle du périmètre EMSI et assainissement des sorties.
  - `nodes.py` : 6 nœuds (`guardrail`, `planner`, `grader`, `generator`, `judge`, `finalize`) avec **LLM-as-a-Judge** (1 tentative de régénération maximum).
  - `graph.py` : construction du graphe LangGraph et connexion aux serveurs MCP via `langchain-mcp-adapters`.
- **Serveurs MCP `stdio` (`src/mcp_servers/`)** :
  - `rag_server.py` (`emsi-rag-tools`) : `search_text_docs`, `search_visual_match`, `get_full_page`.
  - `memory_server.py` (`emsi-session-memory`) : `get_chat_history`, `save_interaction` (SQLite `data/chat_memory.db`).
- **Ingestion Multimodale (`src/ingestion.py`)** :
  - Parsing PyMuPDF de `data/Brochure-EMSI.pdf` (`general`) et `data/Option-IIR.pdf` (`iir`), rendu de pages complètes, extraction de photos et double indexation `text` (`bge-m3`) + `image` (`clip-ViT-B-32`) dans Qdrant.
- **Bot Telegram (`src/telegram_bot.py`)** :
  - Polling asynchrone intégré au `lifespan` FastAPI lorsque `TELEGRAM_BOT_TOKEN` est défini (questions texte, photos et boutons de feedback inline).

---

## Configuration (`.env`)

Créez `backend_rag/.env` à partir de [`.env.example`](./.env.example) :

```bash
cp .env.example .env
```

Variables principales chargées par `src/config.py` :

| Variable | Rôle | Valeur par défaut / exemple |
| :--- | :--- | :--- |
| `OLLAMA_BASE_URL` | URL du serveur Ollama local | `http://localhost:11434` |
| `EMBEDDING_MODEL` | Modèle d'embedding texte | `bge-m3` |
| `LLM_MODEL` | Modèle LLM / VLM Ollama | `qwen3.5:4b` |
| `CLIP_IMAGE_MODEL` | Modèle CLIP image→image | `clip-ViT-B-32` |
| `CLIP_TEXT_MODEL` | Modèle CLIP texte→image multilingue | `clip-ViT-B-32-multilingual-v1` |
| `QDRANT_HOST` / `QDRANT_PORT` | Hôte et port Qdrant | `localhost` / `6333` |
| `QDRANT_COLLECTION_NAME` | Nom de la collection Qdrant | `emsi_multimodal_rag` |
| `QDRANT_TEXT_VECTOR` / `QDRANT_IMAGE_VECTOR` | Noms des vecteurs Qdrant | `text` / `image` |
| `RAG_K_NEIGHBORS` | Nombre de voisins récupérés | `8` |
| `API_HOST` / `API_PORT` / `RAG_API_URL` | Paramètres FastAPI & tests | `127.0.0.1` / `8000` / `http://127.0.0.1:8000/ask` |
| `TELEGRAM_BOT_TOKEN` | Token `@BotFather` (laisser vide pour désactiver) | `""` |

---

## Démarrage rapide

1. **Démarrer Qdrant** (depuis la racine `aitlahcen_app/`) :
   ```bash
   docker compose up -d
   ```
2. **Installer les dépendances Python** (Python 3.13+ avec `uv`) :
   ```bash
   cd backend_rag
   uv sync
   ```
3. **Indexer les brochures PDF** (depuis `backend_rag/`, après avoir placé les PDFs dans `data/`) :
   ```bash
   uv run python src/ingestion.py
   ```
4. **Lancer le serveur FastAPI** :
   ```bash
   cd src
   uv run uvicorn main:app --host 0.0.0.0 --port 8000
   ```

Pour la vue d'ensemble complète et le frontend Flutter, consultez le [README principal à la racine du projet](../README.md).
