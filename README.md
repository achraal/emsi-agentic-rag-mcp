# EMSI Assistant — RAG Agentique Multimodal (Flutter + LangGraph + MCP + Qdrant)

Assistant **RAG Agentique Multimodal** complet pour l'**EMSI (École Marocaine des Sciences de l'Ingénieur)**, associant une application mobile/multiplateforme **Flutter** (authentification **Supabase**), un backend **FastAPI + LangGraph**, des serveurs d'outils **Model Context Protocol (MCP)**, une base vectorielle **Qdrant** double-vecteur (**BGE-M3** + **CLIP**), une inférence LLM locale via **Ollama** et un **Bot Telegram** intégré.

---

## Architecture

```text
┌───────────────────────────────────┐     ┌────────────────────────────────────────┐
│         Frontend Flutter          │     │              Bot Telegram              │
│  - Auth Supabase                  │     │  - Questions texte & photo (polling)   │
│  - Chat stream (/ask/stream)      │     │  - Boutons inline de feedback          │
│  - Historique SQLite (/sessions)  │     └───────────────────┬────────────────────┘
│  - Graphe Qdrant WebView          │                         │ POST /ask (JSON)
└────────────────┬──────────────────┘                         ▼
                 │ POST /ask/stream       ┌────────────────────────────────────────┐
                 │ GET  /sessions         │            Backend FastAPI             │
                 │ GET  /history/{id}     │  /ask, /ask/stream, /sessions,         │
                 │ GET  /visualize        │  /history/{id}, /visualize,            │
                 └──────────────────────► │  /images, /uploads                     │
                                          └───────────────────┬────────────────────┘
                                                              │
                                                              ▼
                                          ┌────────────────────────────────────────┐
                                          │          Workflow LangGraph            │
                                          │  1. Guardrail & Réécriture de requête  │
                                          │  2. Planner Multimodal (BGE + CLIP)    │
                                          │  3. CRAG Retrieval Grader              │
                                          │  4. Générateur Ancré (Ollama)          │
                                          │  5. LLM-as-a-Judge (max 1 retry)       │
                                          │  6. Finalisation & Mémoire             │
                                          └──────────┬─────────────────┬───────────┘
                                                     │ stdio MCP       │ stdio MCP
                                                     ▼                 ▼
                                          ┌──────────────────┐ ┌───────────────────┐
                                          │  MCP RAG Server  │ │ MCP Memory Server │
                                          │  (Qdrant + CLIP  │ │   (SQLite DB)     │
                                          │   + BGE-M3)      │ │                   │
                                          └──────────────────┘ └───────────────────┘
```

---

## Fonctionnalités principales

### Backend (`backend_rag/`)
- **Pipeline Agentique LangGraph (`src/agent/`)** :
  - **Guardrails & Réécriture** : détection des injections de prompt, contrôle du périmètre hors-sujet, chargement de l'historique via MCP et reformulation contextuelle en français.
  - **Planner Multimodal** : extraction des sous-requêtes et de l'intention visuelle ; recherche textuelle sémantique (`bge-m3`) et visuelle (`clip-ViT-B-32` image→image / `clip-ViT-B-32-multilingual-v1` texte→image).
  - **CRAG Retrieval Grader** : filtrage des extraits par score de pertinence et requête de repli si le contexte est insuffisant.
  - **Générateur Ancré & LLM-as-a-Judge** : réponses en français basées strictement sur les brochures indexées avec traçabilité `SOURCE_REF`, vérifiées par un nœud Judge (jusqu'à 1 régénération avant repli sécurisé).
- **Serveurs MCP en `stdio` (`src/mcp_servers/`)** :
  - `rag_server.py` (`emsi-rag-tools`) : `search_text_docs`, `search_visual_match`, `get_full_page`.
  - `memory_server.py` (`emsi-session-memory`) : `get_chat_history`, `save_interaction` dans `data/chat_memory.db`.
- **Ingestion PDF Multimodale (`src/ingestion.py`)** :
  - Extraction du texte, rendu des pages complètes et extraction des photos depuis `data/Brochure-EMSI.pdf` (`general`) et `data/Option-IIR.pdf` (`iir`) avec **PyMuPDF**, puis indexation double-vecteur (`text`, `image`) dans **Qdrant**.
- **Supervision Qdrant (`/visualize`)** :
  - Graphe interactif **Vis-Network** basé sur la similarité cosinus pour inspecter les payloads Qdrant et les visuels extraits.
- **Bot Telegram (`src/telegram_bot.py`)** :
  - Démarré automatiquement dans le `lifespan` FastAPI si `TELEGRAM_BOT_TOKEN` est renseigné, avec support texte, photo et boutons de feedback inline.

### Frontend (`frontend/`)
- **Authentification Supabase** : inscription, connexion, persistance de session (`AuthGate`) et déconnexion (`login_page.dart`, `register_page.dart`, `home_page.dart`).
- **Chat RAG Multimodal (`rag_chat_screen.dart`)** :
  - Streaming temps réel via `/ask/stream` avec étapes `[[STEP]]`, rendu Markdown, affichage des visuels extraits et pièces jointes photo (`image_picker`).
  - Persistance multi-sessions via `ChatHistoryService` (`/sessions`, `/history/{session_id}`) et tiroir d'historique.
- **Visualiseur vectoriel intégré (`qdrant_visualizer_screen.dart`)** :
  - Vue WebView embarquée sur `/visualize` (avec ouverture navigateur externe sur le Web).

---

## Structure du projet

```text
aitlahcen_app/
├── backend_rag/
│   ├── data/                              # Non versionné (PDFs, SQLite, uploads, images extraites)
│   ├── src/
│   │   ├── agent/
│   │   │   ├── graph.py                   # Orchestration LangGraph & client MCP
│   │   │   ├── guardrails.py              # Sécurité entrée/sortie & détection d'injections
│   │   │   ├── nodes.py                   # Guardrail, Planner, Grader, Generator, Judge, Finalize
│   │   │   └── state.py                   # TypedDict AgentState
│   │   ├── mcp_servers/
│   │   │   ├── rag_server.py              # Serveur MCP Qdrant (BGE-M3 + CLIP)
│   │   │   └── memory_server.py           # Serveur MCP mémoire SQLite
│   │   ├── config.py                      # Configuration Pydantic (.env)
│   │   ├── ingestion.py                   # Indexation PyMuPDF -> Qdrant
│   │   ├── main.py                        # API FastAPI + lifespan Bot Telegram
│   │   └── telegram_bot.py                # Bot Telegram en polling
│   ├── .env.example                       # Modèle des variables d'environnement backend
│   ├── pyproject.toml                     # Dépendances Python >= 3.13 (uv)
│   └── README.md                          # Documentation détaillée du backend
├── frontend/
│   ├── lib/
│   │   ├── screens/
│   │   │   ├── home_page.dart
│   │   │   ├── login_page.dart
│   │   │   ├── register_page.dart
│   │   │   ├── rag_chat_screen.dart
│   │   │   └── qdrant_visualizer_screen.dart
│   │   ├── services/
│   │   │   └── chat_history_service.dart  # Client HTTP /sessions & /history/{id}
│   │   ├── main.dart
│   │   └── supabase_config.dart
│   ├── .env.example                       # Modèle des variables d'environnement frontend
│   ├── pubspec.yaml                       # Dépendances Flutter
│   └── README.md                          # Documentation détaillée du frontend
├── CAHIER_DE_TESTS.md                     # Scénarios de validation (factuel, sécurité, multimodal, E2E)
├── docker-compose.yml                     # Service Qdrant (ports 6333 & 6334)
└── .gitignore
```

---

## Prérequis

- **Docker & Docker Compose** (pour Qdrant)
- **Ollama** installé localement avec les modèles requis :
  ```bash
  ollama pull bge-m3
  ollama pull qwen3.5:4b
  ```
- **Python 3.13+** (recommandé : [`uv`](https://docs.astral.sh/uv/))
- **Flutter SDK** (`>= 3.3.0 < 4.0.0`)
- Un projet **Supabase** (URL + Publishable/Anon Key)
- *(Optionnel)* Un **Token Bot Telegram** via `@BotFather`

---

## Installation et lancement

### 1. Démarrer la base vectorielle Qdrant

Depuis la racine `aitlahcen_app/` :

```bash
docker compose up -d
```

Le tableau de bord Qdrant est accessible sur `http://localhost:6333/dashboard`.

### 2. Configurer et lancer le Backend (`backend_rag/`)

Copiez `backend_rag/.env.example` vers `backend_rag/.env` puis complétez vos valeurs (notamment `TELEGRAM_BOT_TOKEN` si vous activez le bot) :

```bash
cd backend_rag
cp .env.example .env
uv sync
```

Placez `Brochure-EMSI.pdf` et `Option-IIR.pdf` dans `backend_rag/data/`, lancez l'ingestion puis démarrez FastAPI :

```bash
# Indexation des PDFs et extraction des visuels dans Qdrant (depuis backend_rag/)
uv run python src/ingestion.py

# Démarrage du serveur FastAPI (et du Bot Telegram si TELEGRAM_BOT_TOKEN est défini)
cd src
uv run uvicorn main:app --host 0.0.0.0 --port 8000
```

### 3. Configurer et lancer le Frontend (`frontend/`)

Copiez `frontend/.env.example` vers `frontend/.env` et renseignez votre URL backend et vos clés Supabase :

```bash
cd frontend
cp .env.example .env
flutter pub get
flutter run
```

---

## Endpoints API principaux

| Méthode | Endpoint | Description |
| :--- | :--- | :--- |
| `POST` | `/ask` | Exécute le pipeline LangGraph + MCP (`question`, `image_base64`, `session_id`, `channel`). Retourne un flux texte pour `flutter` ou du JSON structuré pour `telegram`. |
| `POST` | `/ask/stream` | Diffuse les étapes d'exécution en temps réel (`[[STEP]] ...`) puis la réponse finale vers l'application Flutter. |
| `GET` | `/sessions` | Liste les sessions de chat enregistrées dans SQLite (`prefix` optionnel). |
| `GET` | `/history/{session_id}` | Retourne les messages d'une session avec les URLs des images utilisateur (`/uploads/...`) et assistant (`/images/...`). |
| `GET` | `/visualize` | Génère le graphe HTML interactif Vis-Network de la collection Qdrant. |
| `GET` | `/images/<fichier>` | Sert les rendus de pages et photos extraites depuis `backend_rag/data/extracted_images/`. |
| `GET` | `/uploads/<fichier>` | Sert les images envoyées par les utilisateurs depuis `backend_rag/data/user_uploads/`. |

---

## Documentation complémentaire

- [Documentation Backend (`backend_rag/README.md`)](./backend_rag/README.md)
- [Documentation Frontend (`frontend/README.md`)](./frontend/README.md)
- [Cahier de Tests (`CAHIER_DE_TESTS.md`)](./CAHIER_DE_TESTS.md)
