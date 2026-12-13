from pathlib import Path
from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict

BASE_DIR = Path(__file__).resolve().parents[1]


class Settings(BaseSettings):
    """Configuration centralisée chargée strictement depuis le fichier .env."""

    # Ollama & Modèles
    ollama_base_url: str = Field(..., alias="OLLAMA_BASE_URL")
    embedding_model: str = Field(..., alias="EMBEDDING_MODEL")
    llm_model: str = Field(..., alias="LLM_MODEL")
    clip_image_model: str = Field(..., alias="CLIP_IMAGE_MODEL")
    clip_text_model: str = Field(..., alias="CLIP_TEXT_MODEL")

    # Qdrant
    qdrant_host: str = Field(..., alias="QDRANT_HOST")
    qdrant_port: int = Field(..., alias="QDRANT_PORT")
    qdrant_collection_name: str = Field(..., alias="QDRANT_COLLECTION_NAME")
    qdrant_text_vector: str = Field(..., alias="QDRANT_TEXT_VECTOR")
    qdrant_image_vector: str = Field(..., alias="QDRANT_IMAGE_VECTOR")
    rag_k_neighbors: int = Field(..., alias="RAG_K_NEIGHBORS")

    # API & Telegram
    api_host: str = Field(..., alias="API_HOST")
    api_port: int = Field(..., alias="API_PORT")
    rag_api_url: str = Field(..., alias="RAG_API_URL")
    telegram_bot_token: str = Field(..., alias="TELEGRAM_BOT_TOKEN")

    src_dir: Path = BASE_DIR / "src"
    rag_server_path: Path = BASE_DIR / "src" / "mcp_servers" / "rag_server.py"
    mem_server_path: Path = BASE_DIR / "src" / "mcp_servers" / "memory_server.py"
    sqlite_db_path: Path = BASE_DIR / "data" / "chat_memory.db"

    @property
    def qdrant_url(self) -> str:
        """Construit l'URL Qdrant à partir de QDRANT_HOST et QDRANT_PORT."""
        return f"http://{self.qdrant_host}:{self.qdrant_port}"

    model_config = SettingsConfigDict(
        env_file=BASE_DIR / ".env",
        env_file_encoding="utf-8",
        extra="ignore",
        populate_by_name=True,
    )

    src_dir: Path = BASE_DIR / "src"
    rag_server_path: Path = BASE_DIR / "src" / "mcp_servers" / "rag_server.py"
    mem_server_path: Path = BASE_DIR / "src" / "mcp_servers" / "memory_server.py"
    sqlite_db_path: Path = BASE_DIR / "data" / "chat_memory.db"
    extracted_images_dir: Path = BASE_DIR / "data" / "extracted_images"
    user_uploads_dir: Path = BASE_DIR / "data" / "user_uploads"


settings = Settings()
