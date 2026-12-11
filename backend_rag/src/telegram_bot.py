import base64
import re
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
    """Met en forme proprement la balise SOURCE_REF pour Telegram."""
    match = re.search(r"SOURCE_REF:\s*(.+?)\s*\|\s*(\d+)", raw_answer)
    cleaned = re.sub(r"\n?SOURCE_REF:.*", "", raw_answer).strip()
    if match:
        doc, page = match.group(1), match.group(2)
        cleaned += f"\n\n📄 Source : {doc} (Page {page})"
    return cleaned


async def start_cmd(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Envoie le message d'accueil lors de la commande /start sur Telegram."""
    await update.message.reply_text(
        "Bonjour ! Je suis l'assistant officiel de l'EMSI.\n"
        "Pose-moi tes questions sur les filières, les campus ou envoie-moi une photo d'une brochure."
    )


async def handle_message(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Traite les messages texte et photos reçus sur Telegram, interroge /ask et renvoie la réponse avec boutons."""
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

    status_msg = await update.message.reply_text("⏳ Analyse et vérification des sources EMSI...")

    payload = {
        "question": question,
        "image_base64": image_b64,
        "session_id": f"tg_{chat_id}",
        "channel": "telegram",
    }

    try:
        async with httpx.AsyncClient(timeout=120.0) as client:
            resp = await client.post(settings.rag_api_url, json=payload)
            resp.raise_for_status()
            data = resp.json()

            image_url = data.get("image_url", "")
            img_bytes_out = None
            if image_url:
                img_resp = await client.get(image_url)
                if img_resp.status_code == 200:
                    img_bytes_out = img_resp.content
    except Exception as exc:
        await status_msg.edit_text(f"Erreur de communication avec le serveur RAG : {exc}")
        return

    formatted_answer = _format_telegram_answer(data.get("answer", "Aucune réponse générée."))

    keyboard = InlineKeyboardMarkup(
        [
            [
                InlineKeyboardButton("👍 Utile", callback_data="fb_up"),
                InlineKeyboardButton("👎 À améliorer", callback_data="fb_down"),
            ]
        ]
    )

    await status_msg.delete()

    if img_bytes_out:
        if len(formatted_answer) <= 1024:
            await update.message.reply_photo(
                photo=img_bytes_out,
                caption=formatted_answer,
                reply_markup=keyboard,
            )
        else:
            await update.message.reply_photo(photo=img_bytes_out)
            await update.message.reply_text(
                text=formatted_answer[:4096],
                reply_markup=keyboard,
            )
    else:
        await update.message.reply_text(
            text=formatted_answer[:4096],
            reply_markup=keyboard,
        )


async def handle_feedback(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Gère les clics sur les boutons inline de feedback et retire le clavier."""
    query = update.callback_query
    await query.answer("Merci pour ton retour !")
    await query.edit_message_reply_markup(reply_markup=None)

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
