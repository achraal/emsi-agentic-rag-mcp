# EMSI Assistant — Multimodal Agentic RAG (Flutter + LangGraph + MCP + Qdrant)

A full-stack **Multimodal Agentic RAG** assistant for **EMSI (École Marocaine des Sciences de l'Ingénieur)** combining a **Flutter** mobile/cross-platform client (with **Supabase Auth**), a **FastAPI + LangGraph** agentic backend, **Model Context Protocol (MCP)** tool servers, **Qdrant** dual-vector search (**BGE-M3** + **CLIP**), **Ollama** local LLM inference, and an integrated **Telegram Bot**.

---

## Architecture

```text
┌───────────────────────────┐        ┌─────────────────────────────────────────┐
│     Flutter Frontend      │        │              Telegram Bot               │
│  - Supabase Auth          │        │  - Text & photo queries (polling)       │
│  - Streaming Chat + Image │        │  - Inline feedback buttons              │
│  - Qdrant Graph WebView   │        └────────────────────┬────────────────────┘
└─────────────┬─────────────┘                             │
              │ POST /ask (stream)                        │ POST /ask (JSON)
              │ GET /visualize                            ▼
              └─────────────────────────► ┌────────────────────────────────────┐
                                          │         FastAPI Backend            │
                                          │  - /ask, /visualize, /images       │
                                          └─────────────────┬──────────────────┘
                                                            │
                                                            ▼
                                          ┌────────────────────────────────────┐
                                          │        LangGraph Workflow          │
                                          │ 1. Guardrail & Query Rewrite       │
                                          │ 2. Multimodal Planner (BGE + CLIP) │
                                          │ 3. CRAG Retrieval Grader           │
                                          │ 4. Grounded Generator (Ollama)     │
                                          │ 5. LLM-as-a-Judge (max 1 retry)    │
                                          │ 6. Finalize & Save Memory          │
                                          └─────────┬─────────────────┬────────┘
                                                    │ stdio MCP       │ stdio MCP
                                                    ▼                 ▼
                                          ┌──────────────────┐ ┌───────────────┐
                                          │  MCP RAG Server  │ │  MCP Memory   │
                                          │  (Qdrant + CLIP  │ │   Server      │
                                          │   + BGE-M3)      │ │  (SQLite DB)  │
                                          └──────────────────┘ └───────────────┘
```

---

## Features

### Backend (`backend_rag/`)
- **LangGraph Agentic Pipeline (`src/agent/`)**:
  - **Input Guardrails & Query Rewriting**: Detects prompt-injection patterns and oversized inputs, loads conversation history via MCP, and rewrites follow-up questions into standalone French queries.
  - **Multimodal Planner**: Extracts sub-queries and visual intent via LLM; runs semantic text search (`bge-m3`) and visual search (`clip-ViT-B-32` image-to-image / `clip-ViT-B-32-multilingual-v1` text-to-image).
  - **CRAG Retrieval Grader**: Filters retrieved chunks by similarity score (`>= 0.25`) and triggers a fallback query if relevance is too low.
  - **Grounded Generator & LLM-as-a-Judge**: Generates French answers strictly from retrieved brochure context with mandatory `SOURCE_REF: <file>.pdf | <page>` citations, audited by a Judge node (up to 1 regeneration retry before safe fallback).
- **MCP Servers over `stdio` (`src/mcp_servers/`)**:
  - `rag_server.py` (`emsi-rag-tools`): `search_text_docs`, `search_visual_match`, `get_full_page`.
  - `memory_server.py` (`emsi-session-memory`): `get_chat_history`, `save_interaction` persisted in `data/chat_memory.db`.
- **Multimodal PDF Ingestion (`src/ingestion.py`)**:
  - Extracts page text, full-page renders, and deduplicated embedded photos from `data/Brochure-EMSI.pdf` (`general`) and `data/Option-IIR.pdf` (`iir`) using **PyMuPDF**, indexing dual named vectors (`text`, `image`) into **Qdrant**.
- **Interactive Qdrant Graph (`/visualize`)**:
  - Serves an interactive **Vis-Network** cosine-similarity graph inspecting Qdrant payloads and extracted page images.
- **Telegram Bot (`src/telegram_bot.py`)**:
  - Runs inside FastAPI's lifespan (or standalone) when `TELEGRAM_BOT_TOKEN` is set, supporting text questions, brochure photo identification, and inline feedback buttons.

### Frontend (`frontend/`)
- **Supabase Authentication**: Email/password sign-up, login, session persistence (`AuthGate`), and logout (`login_page.dart`, `register_page.dart`, `home_page.dart`).
- **Multimodal RAG Chat (`rag_chat_screen.dart`)**:
  - Real-time streamed responses from `/ask` with Markdown rendering, inline extracted images, response timer, agent trace headers (`X-RAG-Mode`, `X-RAG-Retrieved`), copy-to-clipboard, and image attachment via `image_picker`.
- **Embedded Vector Graph (`qdrant_visualizer_screen.dart`)**:
  - In-app `webview_flutter` viewer for `/visualize` (with external browser launch support on web).

---

## Project Structure

```text
aitlahcen_app/
├── backend_rag/
│   ├── data/
│   │   ├── Brochure-EMSI.pdf
│   │   └── Option-IIR.pdf
│   ├── src/
│   │   ├── agent/
│   │   │   ├── graph.py          # LangGraph workflow & MCP client wiring
│   │   │   ├── guardrails.py     # Prompt-injection checks & output sanitization
│   │   │   ├── nodes.py          # Guardrail, planner, grader, generator, judge, finalize
│   │   │   └── state.py          # AgentState TypedDict
│   │   ├── mcp_servers/
│   │   │   ├── rag_server.py     # Qdrant BGE-M3 + CLIP MCP tools
│   │   │   └── memory_server.py  # SQLite session memory MCP tools
│   │   ├── config.py             # Pydantic settings loaded from .env
│   │   ├── ingestion.py          # PyMuPDF -> Qdrant dual-vector indexing
│   │   ├── main.py               # FastAPI app (/ask, /visualize, /images, Telegram lifespan)
│   │   └── telegram_bot.py       # Telegram polling bot
│   ├── docker-compose.yml        # Qdrant vector database service
│   └── pyproject.toml            # Python >= 3.13 dependencies (uv)
└── frontend/
    ├── lib/
    │   ├── screens/
    │   │   ├── home_page.dart
    │   │   ├── login_page.dart
    │   │   ├── register_page.dart
    │   │   ├── rag_chat_screen.dart
    │   │   └── qdrant_visualizer_screen.dart
    │   ├── main.dart
    │   └── supabase_config.dart
    ├── .env.example
    └── pubspec.yaml
```

---

## Prerequisites

- **Docker & Docker Compose** (for Qdrant)
- **Ollama** running locally with the required models:
  ```bash
  ollama pull bge-m3
  ollama pull qwen3.5:4b
  ```
- **Python 3.13+** (recommended: [`uv`](https://docs.astral.sh/uv/))
- **Flutter SDK** (`>= 3.3.0 < 4.0.0`)
- A **Supabase** project (URL + Publishable/Anon Key)
- *(Optional)* A **Telegram Bot Token** from `@BotFather`

---

## Setup & Running

### 1. Start Qdrant Vector Database

```bash
cd backend_rag
docker compose up -d
```
Qdrant dashboard will be available at `http://localhost:6333/dashboard`.

### 2. Configure & Run the Backend

Create `backend_rag/.env` with all required settings from `src/config.py`:

```env
# Ollama & Models
OLLAMA_BASE_URL=http://localhost:11434
EMBEDDING_MODEL=bge-m3
LLM_MODEL=qwen3.5:4b
CLIP_IMAGE_MODEL=clip-ViT-B-32
CLIP_TEXT_MODEL=clip-ViT-B-32-multilingual-v1

# Qdrant
QDRANT_HOST=localhost
QDRANT_PORT=6333
QDRANT_COLLECTION_NAME=emsi_multimodal_rag
QDRANT_TEXT_VECTOR=text
QDRANT_IMAGE_VECTOR=image
RAG_K_NEIGHBORS=8

# FastAPI & Telegram
API_HOST=0.0.0.0
API_PORT=8000
RAG_API_URL=http://127.0.0.1:8000/ask
TELEGRAM_BOT_TOKEN=
```

Install dependencies, run PDF ingestion, and launch FastAPI:

```bash
cd backend_rag
uv sync

# Index PDFs and extract images into Qdrant (run from backend_rag/)
uv run python src/ingestion.py

# Start FastAPI server (and Telegram bot if TELEGRAM_BOT_TOKEN is set)
cd src
uv run uvicorn main:app --host 0.0.0.0 --port 8000
```

### 3. Configure & Run the Flutter App

Create `frontend/.env` from `frontend/.env.example`:

```env
# Use 10.0.2.2 for Android Emulator, or your machine's LAN IP for a physical device
RAG_API_URL=http://10.0.2.2:8000

SUPABASE_URL=https://your-project.supabase.co
SUPABASE_PUBLISHABLE_KEY=your_supabase_publishable_key
```

Install packages and run Flutter:

```bash
cd frontend
flutter pub get
flutter run
```

---

## API Endpoints

| Method | Endpoint | Description |
| :--- | :--- | :--- |
| `POST` | `/ask` | Runs the LangGraph + MCP pipeline (`question`, `image_base64`, `session_id`, `channel`). Streams plain text for `flutter` or returns structured JSON for `telegram`. |
| `GET` | `/visualize` | Returns an interactive Vis-Network HTML graph of the Qdrant collection. |
| `GET` | `/images/<filename>` | Serves extracted PDF page renders and photos from `backend_rag/data/extracted_images/`. |