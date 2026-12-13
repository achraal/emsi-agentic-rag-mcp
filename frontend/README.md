# Frontend Flutter — EMSI Assistant & Supabase Auth

Ce dossier contient l'application client **Flutter** (Android, iOS, Web, Desktop) de l'assistant **EMSI Multimodal RAG**, connectée à **Supabase** pour l'authentification et au backend **FastAPI + LangGraph + Qdrant** pour le chat multimodal et la supervision vectorielle.

---

## Fonctionnalités

- **Authentification Supabase (`lib/main.dart`, `lib/supabase_config.dart`)** :
  - Inscription (`register_page.dart`), connexion (`login_page.dart`), gestion persistante de session (`AuthGate`) et déconnexion (`home_page.dart`).
- **Chat RAG Multimodal en Streaming (`lib/screens/rag_chat_screen.dart`)** :
  - Envoi de questions texte et d'images jointes (`image_picker`) vers `POST /ask/stream`.
  - Affichage en direct des étapes de raisonnement `[[STEP]]` (guardrails, planner, grader, génération, LLM-as-a-Judge).
  - Rendu Markdown (`flutter_markdown`), affichage des images extraites depuis les brochures, chronomètre de réponse et copie dans le presse-papiers.
- **Historique persistant multi-sessions (`lib/services/chat_history_service.dart`)** :
  - Chargement de la liste des discussions (`GET /sessions`) et restauration des échanges avec leurs visuels (`/history/{session_id}`).
- **Superviseur vectoriel Qdrant (`lib/screens/qdrant_visualizer_screen.dart`)** :
  - WebView intégrée pointant vers `GET /visualize` pour explorer le graphe Vis-Network de la collection Qdrant (avec ouverture navigateur externe sur le Web).

---

## Structure du code (`lib/`)

```text
lib/
├── screens/
│   ├── home_page.dart                  # Tableau de bord post-connexion & accès modules
│   ├── login_page.dart                 # Écran de connexion Supabase
│   ├── register_page.dart              # Écran de création de compte Supabase
│   ├── rag_chat_screen.dart            # Chat multimodal streamé & drawer d'historique
│   └── qdrant_visualizer_screen.dart   # WebView du graphe Qdrant (/visualize)
├── services/
│   └── chat_history_service.dart       # Appels HTTP vers /sessions et /history/{id}
├── main.dart                           # Initialisation dotenv & Supabase + AuthGate
└── supabase_config.dart                # Lecture de SUPABASE_URL et SUPABASE_PUBLISHABLE_KEY
```

---

## Configuration (`.env`)

Créez `frontend/.env` à partir de [`.env.example`](./.env.example) :

```bash
cp .env.example .env
```

Variables requises (chargées comme asset Flutter via `flutter_dotenv`) :

```env
# - http://localhost:8000 sur Flutter Web / Desktop / Android avec adb reverse
# - http://10.0.2.2:8000 sur émulateur Android
# - http://<IP_LOCALE_PC>:8000 sur appareil physique
RAG_API_URL=http://10.0.2.2:8000

SUPABASE_URL=https://votre-projet.supabase.co
SUPABASE_PUBLISHABLE_KEY=votre_cle_publique_supabase
```

---

## Lancement

```bash
cd frontend
flutter pub get
flutter run
```

Pour démarrer Qdrant et le backend FastAPI associés, consultez le [README principal à la racine du projet](../README.md).
