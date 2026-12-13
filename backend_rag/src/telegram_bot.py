import asyncio
import base64
import json
import re
import time
import httpx
from telegram import Update, InlineKeyboardButton, InlineKeyboardMarkup
from telegram.constants import ChatAction
from telegram.ext import (
    ApplicationBuilder,
    CommandHandler,
    MessageHandler,
    CallbackQueryHandler,
    filters,
    ContextTypes,
)
from config import settings


def _format_telegram_answer(raw_answer: str) -> str:
    """Nettoie SOURCE_REF et formate le Markdown pour un rendu lisible sur Telegram."""
    match = re.search(r"SOURCE_REF:\s*(.+?)\s*\|\s*(\d+)", raw_answer)
    cleaned = re.sub(r"\n?SOURCE_REF:.*", "", raw_answer).strip()

    lines = []
    for line in cleaned.splitlines():
        heading = re.match(r"^#{1,6}\s+(.*)$", line.strip())
        if heading:
            lines.append(f"\n*{heading.group(1).strip()}*")
            continue
        bullet = re.match(r"^\s*[\*\-]\s+(.*)$", line)
        if bullet:
            lines.append(f"• {bullet.group(1).strip()}")
            continue
        lines.append(line)

    formatted = "\n".join(lines).strip()
    if match and "Source :" not in formatted:
        doc, page = match.group(1).strip(), match.group(2).strip()
        formatted += f"\n\n📄 *Source :* {doc} *(Page {page})*"
    return formatted


async def _send_telegram_markdown(
    update: Update,
    text: str,
    reply_markup: InlineKeyboardMarkup | None = None,
) -> None:
    """Envoie un message texte avec repli automatique en texte brut si le Markdown est rejeté."""
    safe_text = text[:4096]
    try:
        await update.message.reply_text(
            text=safe_text,
            parse_mode="Markdown",
            reply_markup=reply_markup,
        )
    except Exception:
        plain_text = safe_text.replace("*", "").replace("`", "")
        await update.message.reply_text(
            text=plain_text,
            reply_markup=reply_markup,
        )


async def start_cmd(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Envoie le message d'accueil lors de la commande /start sur Telegram."""
    if not update.message:
        return
    await update.message.reply_text(
        "Bonjour ! Je suis l'assistant officiel de l'EMSI.\n"
        "Pose-moi tes questions sur les filières, les campus ou envoie-moi une photo d'une brochure."
    )


async def handle_message(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Traite texte + photo via rag_api_url avec étapes en direct et boutons feedback."""
    if not update.message:
        return

    chat_id = update.effective_chat.id
    await context.bot.send_chat_action(chat_id=chat_id, action=ChatAction.TYPING)

    question = update.message.text or update.message.caption or "Identifie cette personne ou ce schéma."
    image_b64 = None

    if update.message.photo:
        photo_file = await update.message.photo[-1].get_file()
        img_bytes = await photo_file.download_as_bytearray()
        image_b64 = base64.b64encode(img_bytes).decode("utf-8")

    t_start = time.monotonic()
    current_step = "Connexion à l'assistant EMSI..."
    status_msg = await update.message.reply_text(f"⏳ {current_step}")
    last_rendered = status_msg.text or ""
    last_edit_time = t_start
    stop_heartbeat = asyncio.Event()

    async def _heartbeat() -> None:
        while not stop_heartbeat.is_set():
            await asyncio.sleep(4.0)
            if stop_heartbeat.is_set():
                break
            elapsed_s = int(time.monotonic() - t_start)
            hb_text = f"⏳ {current_step} ({elapsed_s}s)"
            if hb_text != last_rendered:
                try:
                    await status_msg.edit_text(hb_text)
                except Exception:
                    pass

    hb_task = asyncio.create_task(_heartbeat())

    payload = {
        "question": question,
        "image_base64": image_b64,
        "session_id": f"tg_{chat_id}",
        "channel": "telegram",
    }

    base_api_url = settings.rag_api_url.rstrip("/")
    target_url = base_api_url if base_api_url.endswith("/stream") else f"{base_api_url}/stream"
    result_data: dict = {}
    plain_chunks: list[str] = []

    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(None, connect=10.0)) as client:
            async with client.stream("POST", target_url, json=payload) as resp:
                resp.raise_for_status()
                async for line in resp.aiter_lines():
                    if line is None:
                        continue
                    if line.startswith("[[STEP]] "):
                        current_step = line.replace("[[STEP]] ", "", 1).strip()
                        elapsed_s = int(time.monotonic() - t_start)
                        new_status = f"⏳ {current_step} ({elapsed_s}s)"
                        now = time.monotonic()
                        if new_status != last_rendered and (
                            last_rendered == f"⏳ Connexion à l'assistant EMSI..."
                            or (now - last_edit_time) >= 1.0
                        ):
                            try:
                                await status_msg.edit_text(new_status)
                                last_rendered = new_status
                                last_edit_time = now
                            except Exception:
                                pass
                    elif line.startswith("[[JSON]] "):
                        raw_json = line.replace("[[JSON]] ", "", 1).strip()
                        result_data = json.loads(raw_json)
                    elif line.startswith("[[ANSWER]] "):
                        result_data["answer"] = line.replace("[[ANSWER]] ", "", 1)
                    elif line.strip():
                        plain_chunks.append(line)

            if not result_data:
                if plain_chunks:
                    result_data = {"answer": "\n".join(plain_chunks), "image_url": ""}
                else:
                    result_data = {"answer": "Aucune réponse générée.", "image_url": ""}

            image_url = result_data.get("image_url", "")
            img_bytes_out = None
            if image_url:
                img_resp = await client.get(image_url)
                if img_resp.status_code == 200:
                    img_bytes_out = img_resp.content
    except Exception as exc:
        stop_heartbeat.set()
        hb_task.cancel()
        try:
            await status_msg.edit_text(f"Erreur de communication avec le serveur RAG : {exc}")
        except Exception:
            await update.message.reply_text(f"Erreur de communication avec le serveur RAG : {exc}")
        return
    finally:
        stop_heartbeat.set()
        hb_task.cancel()

    formatted_answer = _format_telegram_answer(
        result_data.get("answer", "Aucune réponse générée.")
    )

    keyboard = InlineKeyboardMarkup(
        [
            [
                InlineKeyboardButton("👍 Utile", callback_data="fb_up"),
                InlineKeyboardButton("👎 À améliorer", callback_data="fb_down"),
            ]
        ]
    )

    try:
        await status_msg.delete()
    except Exception:
        pass

    if img_bytes_out:
        if len(formatted_answer) <= 1024:
            try:
                await update.message.reply_photo(
                    photo=img_bytes_out,
                    caption=formatted_answer,
                    parse_mode="Markdown",
                    reply_markup=keyboard,
                )
            except Exception:
                await update.message.reply_photo(
                    photo=img_bytes_out,
                    caption=formatted_answer.replace("*", "").replace("`", "")[:1024],
                    reply_markup=keyboard,
                )
        else:
            await update.message.reply_photo(photo=img_bytes_out)
            await _send_telegram_markdown(update, formatted_answer, reply_markup=keyboard)
    else:
        await _send_telegram_markdown(update, formatted_answer, reply_markup=keyboard)


async def handle_feedback(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Gère les clics sur les boutons inline de feedback et retire le clavier."""
    query = update.callback_query
    if not query:
        return
    vote = "utile 👍" if query.data == "fb_up" else "à améliorer 👎"
    print(f"[Telegram Feedback] Chat {query.message.chat_id if query.message else '?'} -> {vote}", flush=True)
    await query.answer(f"Merci pour ton retour ({vote}) !")
    try:
        await query.edit_message_reply_markup(reply_markup=None)
    except Exception:
        pass


def build_telegram_app():
    """Construit et configure l'application Telegram."""
    if not settings.telegram_bot_token:
        return None
    app = ApplicationBuilder().token(settings.telegram_bot_token).build()
    app.add_handler(CommandHandler("start", start_cmd))
    app.add_handler(MessageHandler(filters.TEXT | filters.PHOTO, handle_message))
    app.add_handler(CallbackQueryHandler(handle_feedback))
    return app


def main() -> None:
    """Configure et démarre le bot Telegram en mode polling."""
    app = build_telegram_app()
    if not app:
        raise RuntimeError("TELEGRAM_BOT_TOKEN manquant dans le fichier .env")

    print("Bot Telegram EMSI démarré...")
    app.run_polling()


if __name__ == "__main__":
    main()
