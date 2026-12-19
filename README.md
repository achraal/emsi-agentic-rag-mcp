# EMSI Assistant — RAG Agentique Multimodal (Flutter + LangGraph + MCP + Qdrant)

Assistant **RAG Agentique Multimodal** complet pour l'**EMSI (École Marocaine des Sciences de l'Ingénieur)**, associant une application multiplateforme **Flutter** (authentification et profil **Supabase**, capteurs **GPS/Maps**, **BLE**, **NFC**, **Caméra**, **STT/TTS**), un backend **FastAPI + LangGraph**, des serveurs d'outils **Model Context Protocol (MCP)**, une base vectorielle **Qdrant** double-vecteur (**BGE-M3** + **CLIP**), une inférence LLM locale via **Ollama**, une synthèse vocale streaming **edge-tts** et un **Bot Telegram** intégré.

---

## Architecture

```text
┌───────────────────────────────────┐     ┌────────────────────────────────────────┐
│         Frontend Flutter          │     │              Bot Telegram              │
│  - Auth & Profil Supabase         │     │  - Questions texte & photo (polling)   │
│  - Chat stream (/ask/stream)      │     │  - Boutons inline de feedback          │
│  - Caméra, Dictée STT & TTS (/tts)│     └───────────────────┬────────────────────┘
│  - GPS/Maps (18 campus), BLE, NFC │                         │ POST /ask (JSON)
│  - Historique SQLite (/sessions)  │                         ▼
│  - Graphe Qdrant WebView          │     ┌────────────────────────────────────────┐
└────────────────┬──────────────────┘     │            Backend FastAPI             │
                 │ POST /ask/stream       │  /ask, /ask/stream, /tts (GET/POST),   │
                 │ GET  /tts              │  /sessions, /history/{id}, /visualize, │
                 │ GET  /sessions         │  /images, /uploads                     │
                 │ GET  /history/{id}     └───────────────────┬────────────────────┘
                 │ GET  /visualize                            │
                 └────────────────────────────────────────────┤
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
- **Synthèse Vocale Streaming (`GET/POST /tts`)** :
  - Streaming audio MP3 en direct via **`edge-tts`** (voix neurale française `fr-FR-HenriNeural` par défaut, compatible Windows/CPU sans GPU dédié ni modèle local lourd).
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
- **Authentification & Profil Étudiant Supabase** :
  - Inscription, connexion, persistance de session (`AuthGate`) et déconnexion (`login_page.dart`, `register_page.dart`, `home_page.dart`).
  - Synchronisation du profil (`public.profiles`) via `StudentProfileService` : `cin`, `nom`, `prenom`, `matricule`, `filiere`, `niveau`, `nfc_activated`, `nfc_tag_uid`, `nfc_activated_at`, `preferred_campus` et `auto_tts`.
- **Navigation Unifiée (`home_page.dart`)** :
  - Synchronisation entre `BottomNavigationBar` (Accueil, Campus, NFC, Bluetooth) et `Drawer` (accès complet aux modules + déconnexion).
- **Chat RAG Multimodal & Vocal (`rag_chat_screen.dart` + `widgets/chat/`)** :
  - Architecture modulaire (modèle, helpers Markdown, thème et widgets dédiés).
  - Streaming temps réel via `/ask/stream` avec étapes `[[STEP]]`, rendu Markdown, affichage des visuels extraits et lightbox.
  - **Caméra en direct (`CameraCaptureDialog`)** + galerie (`image_picker`) pour l'analyse visuelle CLIP.
  - **Dictée vocale (STT)** en français via `speech_to_text`.
  - **Lecture vocale (TTS) streaming phrase par phrase** via `GET /tts` (`UrlSource` + file d'attente), bouton manuel *Écouter / Stop* et toggle `auto_tts` persisté dans Supabase.
  - Persistance multi-sessions **cloisonnée par compte Supabase** (`flutter_${userId}_`) via `ChatHistoryService` (`/sessions`, `/history/{session_id}`).
  - **Pont UI NFC** : badge vérifié et suggestions rapides ciblées sur la filière de l'étudiant lorsque la carte NFC est activée.
- **Géolocalisation & Carte Google Maps (`campus_map_screen.dart`)** :
  - Localisation GPS de l'utilisateur (marqueur étoile personnalisé), affichage des **18 campus EMSI**, calcul du campus le plus proche, filtres par ville, bascule Plan / Satellite et sauvegarde automatique de `preferred_campus` dans Supabase.
- **Badge Étudiant NFC (`nfc_screen.dart`)** :
  - Lecture / écriture de tags NDEF (et mode émulateur sur PC) avec données étudiant (`cin`, `nom`, `prenom`, `matricule`, `filiere`, `niveau`) et activation persistée dans Supabase.
- **Scanner Bluetooth BLE (`bt_screen.dart`)** :
  - Scan des balises EMSI (mode simulateur intégré sur Web/PC).
- **Visualiseur vectoriel intégré (`qdrant_visualizer_screen.dart`)** :
  - Vue WebView embarquée sur `/visualize` (avec ouverture navigateur externe sur le Web).

---

## Structure du projet

```text
aitlahcen_app/
├── backend_rag/
│   ├── data/                                # Non versionné (PDFs, SQLite, uploads, images extraites)
│   ├── src/
│   │   ├── agent/
│   │   │   ├── graph.py                     # Orchestration LangGraph & client MCP
│   │   │   ├── guardrails.py                # Sécurité entrée/sortie & détection d'injections
│   │   │   ├── nodes.py                     # Guardrail, Planner, Grader, Generator, Judge, Finalize
│   │   │   └── state.py                     # TypedDict AgentState
│   │   ├── mcp_servers/
│   │   │   ├── rag_server.py                # Serveur MCP Qdrant (BGE-M3 + CLIP)
│   │   │   └── memory_server.py             # Serveur MCP mémoire SQLite
│   │   ├── config.py                        # Configuration Pydantic (.env)
│   │   ├── ingestion.py                     # Indexation PyMuPDF -> Qdrant
│   │   ├── main.py                          # API FastAPI + TTS streaming (edge-tts) + Bot Telegram
│   │   └── telegram_bot.py                  # Bot Telegram en polling
│   ├── .env.example                         # Modèle des variables d'environnement backend
│   ├── pyproject.toml                       # Dépendances Python >= 3.13 (uv)
│   └── README.md                            # Documentation détaillée du backend
├── frontend/
│   ├── lib/
│   │   ├── models/
│   │   │   ├── chat_message.dart            # Modèle de message chat
│   │   │   └── emsi_campus.dart             # Référentiel des 18 campus EMSI
│   │   ├── screens/
│   │   │   ├── home_page.dart               # Hub principal (BottomNav + Drawer)
│   │   │   ├── login_page.dart
│   │   │   ├── register_page.dart
│   │   │   ├── rag_chat_screen.dart         # Orchestrateur SSE du chat RAG
│   │   │   ├── campus_map_screen.dart       # GPS & Google Maps
│   │   │   ├── nfc_screen.dart              # Badge étudiant NFC (réel + émulateur PC)
│   │   │   ├── bt_screen.dart               # Scanner BLE (réel + simulateur Web/PC)
│   │   │   └── qdrant_visualizer_screen.dart
│   │   ├── services/
│   │   │   ├── chat_history_service.dart    # Client HTTP /sessions & /history/{id}
│   │   │   ├── location_service.dart        # GPS & calcul de distance campus
│   │   │   ├── student_profile_service.dart # Sync Supabase (public.profiles)
│   │   │   └── voice_service.dart           # STT français & TTS streaming par phrases
│   │   ├── utils/
│   │   │   └── chat_markdown_utils.dart     # Extraction citations, images & durées
│   │   ├── widgets/
│   │   │   ├── camera_capture_dialog.dart   # Capture webcam / caméra en direct
│   │   │   └── chat/                        # Composants modulaires du chat
│   │   │       ├── chat_theme.dart
│   │   │       ├── chat_message_widgets.dart
│   │   │       ├── chat_input_dock.dart
│   │   │       ├── chat_welcome_hero.dart
│   │   │       ├── chat_history_drawer.dart
│   │   │       └── indexed_brochures_sheet.dart
│   │   ├── main.dart
│   │   └── supabase_config.dart
│   ├── .env.example                         # Modèle des variables d'environnement frontend
│   ├── pubspec.yaml                         # Dépendances Flutter
│   └── README.md                            # Documentation détaillée du frontend
├── CAHIER_DE_TESTS.md                       # Scénarios de validation (factuel, sécurité, multimodal, E2E)
├── rapport_emsi_agentic_rag.tex             # Source LaTeX du rapport technique
├── rapport_emsi_agentic_rag.pdf             # Rapport technique compilé
├── docker-compose.yml                       # Service Qdrant (ports 6333 & 6334)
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
- Un projet **Supabase** (URL + Publishable/Anon Key) avec la table `public.profiles`
- Une clé API **Google Maps** (Maps JS SDK pour Web et Maps SDK for Android)
- *(Optionnel)* Un **Token Bot Telegram** via `@BotFather`

---

## Installation et lancement

### 1. Démarrer la base vectorielle Qdrant

Depuis la racine `aitlahcen_app/` :

```bash
docker compose up -d
```

Le tableau de bord Qdrant est accessible sur `http://localhost:6333/dashboard`.

### 2. Configurer le schéma Supabase (`public.profiles`)

Dans le **SQL Editor** de votre projet Supabase, vérifiez que les colonnes de profil existent et rechargez le cache PostgREST :

```sql
alter table public.profiles
  add column if not exists cin text,
  add column if not exists nom text,
  add column if not exists prenom text,
  add column if not exists matricule text,
  add column if not exists filiere text default 'IIR',
  add column if not exists niveau text default '5A',
  add column if not exists nfc_activated boolean not null default false,
  add column if not exists nfc_tag_uid text,
  add column if not exists nfc_activated_at timestamptz,
  add column if not exists preferred_campus text,
  add column if not exists auto_tts boolean not null default false;

notify pgrst, 'reload schema';
```

### 3. Configurer et lancer le Backend (`backend_rag/`)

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

# Démarrage du serveur FastAPI (TTS streaming edge-tts + Bot Telegram si configuré)
cd src
uv run uvicorn main:app --host 0.0.0.0 --port 8000
```

### 4. Configurer et lancer le Frontend (`frontend/`)

Copiez `frontend/.env.example` vers `frontend/.env` et renseignez votre URL backend, vos clés Supabase et votre clé Google Maps :

```bash
cd frontend
cp .env.example .env
flutter pub get
flutter run -d chrome
```

---

## Endpoints API principaux

| Méthode | Endpoint | Description |
| :--- | :--- | :--- |
| `POST` | `/ask` | Exécute le pipeline LangGraph + MCP (`question`, `image_base64`, `session_id`, `channel`). Retourne un flux texte pour `flutter` ou du JSON structuré pour `telegram`. |
| `POST` | `/ask/stream` | Diffuse les étapes d'exécution en temps réel (`[[STEP]] ...`) puis la réponse finale vers l'application Flutter. |
| `GET` | `/tts` | Synthèse vocale française en streaming MP3 direct (`edge-tts`) consommée par `UrlSource` côté Flutter (`?text=...&voice=...`). |
| `POST` | `/tts` | Endpoint POST de synthèse vocale en streaming MP3 (`{"text": "...", "voice": "fr-FR-HenriNeural"}`). |
| `GET` | `/sessions` | Liste les sessions de chat enregistrées dans SQLite (`prefix` optionnel pour isoler par utilisateur Supabase). |
| `GET` | `/history/{session_id}` | Retourne les messages d'une session avec les URLs des images utilisateur (`/uploads/...`) et assistant (`/images/...`). |
| `GET` | `/visualize` | Génère le graphe HTML interactif Vis-Network de la collection Qdrant. |
| `GET` | `/images/<fichier>` | Sert les rendus de pages et photos extraites depuis `backend_rag/data/extracted_images/`. |
| `GET` | `/uploads/<fichier>` | Sert les images envoyées par les utilisateurs depuis `backend_rag/data/user_uploads/`. |

---

## Documentation complémentaire

- [Documentation Backend (`backend_rag/README.md`)](./backend_rag/README.md)
- [Documentation Frontend (`frontend/README.md`)](./frontend/README.md)
- [Cahier de Tests (`CAHIER_DE_TESTS.md`)](./CAHIER_DE_TESTS.md)
- [Rapport Technique (`rapport_emsi_agentic_rag.pdf`)](./rapport_emsi_agentic_rag.pdf)
