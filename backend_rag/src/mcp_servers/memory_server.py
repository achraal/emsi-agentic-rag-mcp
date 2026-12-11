import sqlite3
from mcp.server.fastmcp import FastMCP
from config import settings

DB_PATH = settings.sqlite_db_path
DB_PATH.parent.mkdir(parents=True, exist_ok=True)


def _init_db() -> None:
    """Initialise la base SQLite et crée la table messages si elle n'existe pas."""
    with sqlite3.connect(DB_PATH) as conn:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS messages (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                session_id TEXT NOT NULL,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
            """
        )


_init_db()
mcp = FastMCP("emsi-session-memory")


@mcp.tool()
def get_chat_history(session_id: str, limit: int = 6) -> list[dict]:
    """Récupère les derniers messages d'une session (Flutter ou Telegram)."""
    with sqlite3.connect(DB_PATH) as conn:
        rows = conn.execute(
            "SELECT role, content FROM messages WHERE session_id = ? ORDER BY id DESC LIMIT ?",
            (session_id, limit),
        ).fetchall()
    return [{"role": r[0], "content": r[1]} for r in reversed(rows)]


@mcp.tool()
def save_interaction(session_id: str, user_msg: str, assistant_msg: str) -> str:
    """Sauvegarde l'échange (question utilisateur + réponse validée par le Judge)."""
    with sqlite3.connect(DB_PATH) as conn:
        conn.executemany(
            "INSERT INTO messages (session_id, role, content) VALUES (?, ?, ?)",
            [
                (session_id, "user", user_msg),
                (session_id, "assistant", assistant_msg),
            ],
        )
    return "saved"


if __name__ == "__main__":
    mcp.run(transport="stdio")
