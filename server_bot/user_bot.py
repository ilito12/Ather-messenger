"""Ather Messenger — user-facing Telegram bot (@athermess_bot).

Features:
  /start  greeting + "Open app" button + link instructions
  /link   attach Telegram to an Ather profile by 6-digit code or user number
  /unlink detach the current Telegram account
  /status show whether this Telegram is linked
  /help   command list

Message notifications are sent by the `send-push` Edge Function through this
bot (secret TELEGRAM_USER_BOT_TOKEN); the bot itself does not poll messages.

Telegram is unreachable from the home server directly, so every Bot API call
goes through the Cloudflare Worker configured in TELEGRAM_API_BASE.
"""

from __future__ import annotations

import html
import logging
import os
import re
from datetime import datetime, timezone
from pathlib import Path

import httpx
from dotenv import load_dotenv
from telegram import (
    InlineKeyboardButton,
    InlineKeyboardMarkup,
    Update,
)
from telegram.constants import ParseMode
from telegram.error import BadRequest
from telegram.ext import (
    Application,
    CallbackQueryHandler,
    CommandHandler,
    ContextTypes,
)

load_dotenv(Path(__file__).with_name(".env"))

BOT_TOKEN = os.getenv("TELEGRAM_USER_BOT_TOKEN", "").strip()
SUPABASE_URL = os.getenv("SUPABASE_URL", "").strip().rstrip("/")
SERVICE_KEY = os.getenv("SUPABASE_SERVICE_KEY", "").strip()
LOG_LEVEL = os.getenv("LOG_LEVEL", "INFO").upper()

DEFAULT_API_BASE = "https://api.telegram.org/bot"
API_BASE = (os.getenv("TELEGRAM_API_BASE", "").strip() or DEFAULT_API_BASE).rstrip("/")
if not API_BASE.endswith("/bot") and "/bot" not in API_BASE.rsplit("//", 1)[-1]:
    API_BASE = f"{API_BASE}/bot"

APP_DEEPLINK = os.getenv("APP_DEEPLINK", "ather://open")
APP_FALLBACK_URL = os.getenv("APP_FALLBACK_URL", "https://t.me/athermess_bot")
WEBHOOK_URL = os.getenv("WEBHOOK_URL", "").strip().rstrip("/")
WEBHOOK_PORT = int(os.getenv("WEBHOOK_PORT", "8444") or 8444)
WEBHOOK_PATH = os.getenv("WEBHOOK_PATH", "ather-user-webhook").strip("/") or "ather-user-webhook"
WEBHOOK_SECRET = os.getenv("WEBHOOK_SECRET", "").strip()

logging.basicConfig(
    level=LOG_LEVEL,
    format="%(asctime)s %(levelname)s %(name)s: %(message)s",
)
log = logging.getLogger("ather-user-bot")

if not BOT_TOKEN:
    raise SystemExit("TELEGRAM_USER_BOT_TOKEN is not set")
if not SUPABASE_URL or not SERVICE_KEY:
    raise SystemExit("SUPABASE_URL / SUPABASE_SERVICE_KEY are not set")

REST = f"{SUPABASE_URL}/rest/v1"
HEADERS = {
    "apikey": SERVICE_KEY,
    "Authorization": f"Bearer {SERVICE_KEY}",
    "User-Agent": "ather-user-bot/1.0 (server)",
    "Content-Type": "application/json",
    "Accept": "application/json",
}
TIMEOUT = httpx.Timeout(25.0, connect=12.0)
CODE_RE = re.compile(r"^\d{6}$")
APK_CACHE = Path(
    os.getenv("APK_CACHE_DIR", str(Path(__file__).with_name("apk")))
).expanduser()


def esc(value: object) -> str:
    return html.escape("" if value is None else str(value))


async def sb_request(
    method: str,
    path: str,
    *,
    params: dict[str, str] | None = None,
    json_body: object | None = None,
    prefer: str | None = None,
) -> object:
    headers = HEADERS if not prefer else {**HEADERS, "Prefer": prefer}
    async with httpx.AsyncClient(timeout=TIMEOUT, headers=headers) as client:
        response = await client.request(
            method,
            f"{REST}/{path}",
            params=params,
            json=json_body,
        )
        if response.status_code >= 400:
            raise RuntimeError(
                f"Supabase {method} {path} -> {response.status_code}: "
                f"{response.text[:300]}"
            )
        if not response.content:
            return None
        try:
            return response.json()
        except ValueError:
            return response.text


# ─────────────────────────────────────────────────────────────────────────────
# UI helpers
# ─────────────────────────────────────────────────────────────────────────────
def welcome_keyboard() -> InlineKeyboardMarkup:
    return InlineKeyboardMarkup(
        [
            [InlineKeyboardButton("📥 Проверить обновление", callback_data="update")],
            [
                InlineKeyboardButton("🔗 Привязать Telegram", callback_data="link_help"),
                InlineKeyboardButton("✨ Что нового", callback_data="whats_new"),
            ],
            [InlineKeyboardButton("❓ Помощь", callback_data="help")],
        ]
    )


async def safe_send(app_or_update, text: str) -> None:
    """Sends a message with the URL button; falls back if Telegram rejects it."""
    message = getattr(app_or_update, "effective_message", None) or app_or_update
    try:
        await message.reply_text(
            text,
            parse_mode=ParseMode.HTML,
            reply_markup=welcome_keyboard(),
            disable_web_page_preview=True,
        )
    except BadRequest:
        # Custom schemes (ather://) are rejected by Telegram in some clients.
        await message.reply_text(
            f"{text}\n\nОткрыть: <code>{esc(APP_DEEPLINK)}</code>",
            parse_mode=ParseMode.HTML,
            reply_markup=InlineKeyboardMarkup(
                [[InlineKeyboardButton("🔗 Привязать Telegram", callback_data="link_help")]]
            ),
            disable_web_page_preview=True,
        )


# ─────────────────────────────────────────────────────────────────────────────
# Linking
# ─────────────────────────────────────────────────────────────────────────────
async def _find_by_code(code: str) -> dict | None:
    rows = await sb_request(
        "GET",
        "link_tokens",
        params={
            "select": "*",
            "code": f"eq.{code}",
            "used_at": "is.null",
            "expires_at": "gt.now()",
            "limit": "1",
        },
    )
    if isinstance(rows, list) and rows:
        return rows[0]
    return None


async def _find_by_user_number(value: str) -> dict | None:
    if not value.isdigit():
        return None
    rows = await sb_request(
        "GET",
        "profiles",
        params={
            "select": "id, username, user_number, telegram_id, full_name",
            "user_number": f"eq.{int(value)}",
            "limit": "2",
        },
    )
    if isinstance(rows, list) and rows:
        return rows[0]
    return None


async def _link_profile(
    profile: dict,
    telegram_id: int,
    username: str | None,
    token_id: str | None,
) -> str:
    current = profile.get("telegram_id")
    if current is not None and int(current) != telegram_id:
        return (
            "К этому профилю уже привязан другой Telegram.\n"
            "Обратитесь в поддержку, если это ошибка."
        )

    await sb_request(
        "PATCH",
        "profiles",
        params={"id": f"eq.{profile['id']}"},
        json_body={
            "telegram_id": telegram_id,
            "telegram_username": username,
        },
    )

    if token_id:
        await sb_request(
            "PATCH",
            "link_tokens",
            params={"id": f"eq.{token_id}"},
            json_body={"used_at": datetime.now(timezone.utc).isoformat()},
        )

    name = profile.get("username") or profile.get("full_name") or profile.get("user_number")
    return (
        "✅ <b>Готово!</b>\n\n"
        f"Telegram привязан к профилю <b>{esc(name)}</b>.\n"
        "Теперь уведомления о новых сообщениях будут приходить сюда."
    )


async def cmd_link(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    user = update.effective_user
    if not message or not user:
        return

    if not context.args:
        await message.reply_text(
            "🔗 <b>Привязка Telegram</b>\n\n"
            "1. Откройте Ather → Профиль → «Привязать Telegram».\n"
            "2. Приложение покажет 6-значный код.\n"
            "3. Отправьте его командой:\n"
            "<code>/link 123456</code>",
            parse_mode=ParseMode.HTML,
        )
        return

    value = context.args[0].strip()

    try:
        if CODE_RE.match(value):
            token = await _find_by_code(value)
            if not token:
                await message.reply_text(
                    "❌ Код не найден или истёк. Сгенерируйте новый в приложении."
                )
                return

            profile = await sb_request(
                "GET",
                "profiles",
                params={
                    "select": "id, username, user_number, telegram_id, full_name",
                    "id": f"eq.{token['user_id']}",
                    "limit": "1",
                },
            )
            if not isinstance(profile, list) or not profile:
                await message.reply_text("❌ Профиль не найден.")
                return

            result = await _link_profile(
                profile[0], user.id, user.username, str(token.get("id"))
            )
            await message.reply_text(result, parse_mode=ParseMode.HTML)
            return

        # Запасной путь: привязка по номеру пользователя.
        profile = await _find_by_user_number(value)
        if not profile:
            await message.reply_text(
                "❌ Неверный формат. Отправьте <code>/link 123456</code> "
                "или номер профиля из приложения.",
                parse_mode=ParseMode.HTML,
            )
            return

        result = await _link_profile(profile, user.id, user.username, None)
        await message.reply_text(result, parse_mode=ParseMode.HTML)
    except Exception as exc:  # noqa: BLE001
        log.exception("link failed")
        await message.reply_text(f"⚠️ Ошибка привязки: {esc(exc)}")


async def cmd_unlink(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    user = update.effective_user
    if not message or not user:
        return

    try:
        await sb_request(
            "PATCH",
            "profiles",
            params={"telegram_id": f"eq.{user.id}"},
            json_body={"telegram_id": None, "telegram_username": None},
        )
        await message.reply_text(
            "🔓 Telegram отвязан. Уведомления больше не будут приходить."
        )
    except Exception as exc:  # noqa: BLE001
        log.exception("unlink failed")
        await message.reply_text(f"⚠️ Ошибка: {esc(exc)}")


async def cmd_status(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    user = update.effective_user
    if not message or not user:
        return

    try:
        rows = await sb_request(
            "GET",
            "profiles",
            params={
                "select": "username, user_number, full_name, telegram_id, "
                          "is_premium, premium_until, device_arch",
                "telegram_id": f"eq.{user.id}",
                "limit": "1",
            },
        )
        if isinstance(rows, list) and rows:
            profile = rows[0]
            name = profile.get("username") or profile.get("full_name") or profile.get("user_number")
            premium = profile.get("is_premium") is True
            until = str(profile.get("premium_until") or "")[:10]
            arch = profile.get("device_arch") or "universal"
            await message.reply_text(
                "👤 <b>СТАТУС ПРОФИЛЯ</b>\n"
                f"{SEPARATOR}\n"
                f"🔗 Telegram: <b>привязан</b>\n"
                f"🪪 Профиль: <b>{esc(name)}</b>\n"
                f"⭐ Premium: <b>{'активен до ' + esc(until) if premium else 'нет'}</b>\n"
                f"📱 Архитектура: <code>{esc(arch)}</code>\n"
                f"{SEPARATOR}\n"
                "<i>/get_apk — скачать обновление</i>",
                parse_mode=ParseMode.HTML,
            )
        else:
            await message.reply_text(
                "🔗 <b>Telegram пока не привязан</b>\n"
                f"{SEPARATOR}\n"
                "Откройте Ather → Профиль → «Привязать Telegram».\n"
                "Затем отправьте сюда <code>/link КОД</code>.",
                parse_mode=ParseMode.HTML,
            )
    except Exception as exc:  # noqa: BLE001
        log.exception("status failed")
        await message.reply_text(f"⚠️ Ошибка: {esc(exc)}")


SEPARATOR = "━━━━━━━━━━━━━━━"


WHATS_NEW_V301 = [
    "🚀 Оплата Premium через DonateX",
    "🎨 Новый дизайн чата и стикеров",
    "🔒 Привязка Telegram в настройках",
    "⚡ Улучшенный офлайн-режим",
]

ARCH_FIELDS = {
    "universal": "apk_universal_url",
    "arm64": "apk_arm64_url",
    "armeabi": "apk_armeabi_url",
    "x86_64": "apk_x86_64_url",
}


async def fetch_latest_version() -> dict | None:
    try:
        data = await sb_request("POST", "rpc/get_latest_app_version", json_body={})
        if isinstance(data, dict) and data.get("version"):
            return data
        if isinstance(data, list) and data and isinstance(data[0], dict):
            return data[0]
    except Exception:  # noqa: BLE001
        log.warning("get_latest_app_version failed", exc_info=True)

    rows = await sb_request(
        "GET",
        "app_versions",
        params={
            "select": "*",
            "is_published": "eq.true",
            "order": "build_number.desc,published_at.desc",
            "limit": "1",
        },
    )
    return rows[0] if isinstance(rows, list) and rows else None


async def user_device_arch(telegram_id: int) -> str:
    try:
        rows = await sb_request(
            "GET",
            "profiles",
            params={"select": "device_arch", "telegram_id": f"eq.{telegram_id}", "limit": "1"},
        )
        if isinstance(rows, list) and rows:
            arch = str(rows[0].get("device_arch") or "").strip().lower()
            if arch in ARCH_FIELDS:
                return arch
    except Exception:  # noqa: BLE001
        pass
    return "universal"


def version_caption(row: dict) -> str:
    notes = (row.get("release_notes") or row.get("changelog") or "").strip()
    lines = [
        f"📦 <b>ATHER {esc(row.get('version'))}</b>",
        SEPARATOR,
        "✨ <b>Что нового:</b>",
        esc(notes or "Новые фичи и исправления"),
        SEPARATOR,
    ]
    for arch, field in ARCH_FIELDS.items():
        lines.append(
            f"{'✅' if row.get(field) else '—'} <code>{arch}</code>"
        )
    return "\n".join(lines)


def version_keyboard(row: dict) -> InlineKeyboardMarkup:
    buttons = []
    for arch, field in ARCH_FIELDS.items():
        url = row.get(field)
        if url:
            buttons.append([
                InlineKeyboardButton(f"📥 Скачать {arch}", url=str(url))
            ])
    buttons.append([
        InlineKeyboardButton("📦 Полный список версий", callback_data="updates")
    ])
    return InlineKeyboardMarkup(buttons)


async def download_apk(url: str, version: str, arch: str) -> Path | None:
    """Кэширует APK на диске, чтобы не качать его на каждую команду."""
    APK_CACHE.mkdir(parents=True, exist_ok=True)
    safe_version = re.sub(r"[^\w\.\-]", "_", version) or "latest"
    path = APK_CACHE / f"ather_{safe_version}_{arch}.apk"
    if path.exists() and path.stat().st_size > 0:
        return path

    tmp = path.with_suffix(".part")
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(900.0, connect=30.0)) as client:
            async with client.stream(
                "GET", url, headers={"User-Agent": "ather-bot/1.0 (server)"}
            ) as response:
                if response.status_code != 200:
                    log.warning("apk download failed: %s", response.status_code)
                    return None
                with tmp.open("wb") as handle:
                    async for chunk in response.aiter_bytes(1024 * 256):
                        handle.write(chunk)
        tmp.replace(path)
        return path
    except Exception:  # noqa: BLE001
        log.exception("apk download failed")
        if tmp.exists():
            tmp.unlink(missing_ok=True)
        return None


async def send_latest_release(message, telegram_id: int | None = None) -> None:
    """Показывает пользователю последнюю версию и кнопки скачивания."""
    try:
        row = await fetch_latest_version()
    except Exception as exc:  # noqa: BLE001
        log.exception("release lookup failed")
        await message.reply_text(f"⚠️ Не удалось получить релиз: {esc(exc)}")
        return

    if not row:
        await message.reply_text("📭 Релизов пока нет.")
        return

    arch = await user_device_arch(telegram_id) if telegram_id else "universal"
    url = row.get(ARCH_FIELDS.get(arch, "")) or row.get("apk_universal_url") or row.get("url")
    # Если сборки под конкретную архитектуру нет — берём arm64 и подписываем честно.
    actual_arch = arch
    if not row.get(ARCH_FIELDS.get(arch, "")) and row.get("apk_arm64_url"):
        actual_arch = "arm64"

    if not url:
        await message.reply_text(
            version_caption(row) + "\n\n<i>Файл APK ещё не загружен.</i>",
            parse_mode=ParseMode.HTML,
        )
        return

    # Telegram не умеет забирать файлы из Supabase Storage по ссылке,
    # поэтому качаем APK сами и отправляем документом.
    local_path = await download_apk(str(url), str(row.get("version") or "latest"), actual_arch)
    sent = False
    if local_path and local_path.stat().st_size <= 49 * 1024 * 1024:
        try:
            with local_path.open("rb") as handle:
                await message.reply_document(
                    document=handle,
                    filename=local_path.name,
                    caption=version_caption(row),
                    parse_mode=ParseMode.HTML,
                )
            sent = True
        except Exception:  # noqa: BLE001
            log.warning("send apk document failed", exc_info=True)

    if sent:
        await sb_request(
            "POST",
            "app_downloads",
            json_body={
                "version": str(row.get("version")),
                "arch": actual_arch,
                "source": "user_bot",
            },
            prefer="return=minimal",
        )
    else:
        await message.reply_text(
            version_caption(row),
            parse_mode=ParseMode.HTML,
            reply_markup=version_keyboard(row),
            disable_web_page_preview=True,
        )


async def cmd_get_apk(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    user = update.effective_user
    if not message or not user:
        return
    await send_latest_release(message, user.id)


async def cmd_updates(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    try:
        rows = await sb_request(
            "GET",
            "app_versions",
            params={
                "select": "version,build_number,release_notes,changelog,"
                          "apk_universal_url,apk_arm64_url,apk_armeabi_url,"
                          "apk_x86_64_url,published_at,is_published",
                "is_published": "eq.true",
                "order": "build_number.desc",
                "limit": "10",
            },
        )
    except Exception as exc:  # noqa: BLE001
        await message.reply_text(f"⚠️ Ошибка: {esc(exc)}")
        return

    items = rows if isinstance(rows, list) else []
    if not items:
        await message.reply_text("📭 Версий пока нет.")
        return

    lines = ["📦 <b>ВСЕ ВЕРСИИ ATHER</b>", SEPARATOR]
    for index, row in enumerate(items, start=1):
        published = row.get("published_at") or ""
        lines.append(
            f"{index}. <b>v{esc(row.get('version'))}</b> · build "
            f"{esc(row.get('build_number') or '—')}\n"
            f"   <i>{esc(str(published)[:10])}</i>"
        )
    lines.append(SEPARATOR)
    lines.append("<i>Актуальную версию можно скачать кнопкой ниже.</i>")

    await message.reply_text(
        "\n".join(lines),
        parse_mode=ParseMode.HTML,
        reply_markup=InlineKeyboardMarkup([
            [InlineKeyboardButton("📥 Скачать последнюю", callback_data="update")],
        ]),
    )


async def cmd_whats_new(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return
    lines = ["✨ <b>ЧТО НОВОГО В v3.0.1</b>", SEPARATOR]
    lines += WHATS_NEW_V301
    lines.append(SEPARATOR)
    lines.append("<i>Обновитесь: /get_apk</i>")
    await message.reply_text(
        "\n".join(lines),
        parse_mode=ParseMode.HTML,
        reply_markup=InlineKeyboardMarkup([
            [InlineKeyboardButton("📥 Скачать APK", callback_data="update")],
        ]),
    )


async def cmd_start(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    user = update.effective_user
    if not message or not user:
        return

    # Deep link: t.me/athermess_bot?start=123456 (link) или ?start=update
    if context.args:
        payload = context.args[0].strip()
        if payload.lower() in ("update", "download", "apk"):
            await send_latest_release(message, user.id)
            return
        context.args = [payload]
        await cmd_link(update, context)
        return

    text = (
        "👋 <b>Добро пожаловать в Ather Messenger!</b>\n"
        "━━━━━━━━━━━━━━━\n"
        "🔐 Приватный мессенджер с Premium-функциями,\n"
        "стикерами и офлайн-режимом.\n\n"
        f'📱 <a href="{APP_DEEPLINK}">Открыть приложение</a>\n'
        "🔗 <b>Привязка Telegram:</b>\n"
        "1. Откройте Ather → Профиль.\n"
        "2. Нажмите «Привязать Telegram».\n"
        "3. Отправьте сюда код:\n"
        "   <code>/link 123456</code>\n\n"
        "📥 <b>Обновления:</b> /get_apk · /updates\n"
        "ℹ️ /status · /unlink · /help"
    )
    await safe_send(message, text)


async def cmd_download(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    user = update.effective_user
    if message:
        await send_latest_release(message, user.id if user else None)


async def cmd_help(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    text = (
        "📖 <b>Команды</b>\n"
        "━━━━━━━━━━━━━━━\n"
        "/start — приветствие и кнопки\n"
        "/link <code>КОД</code> — привязать Telegram (6 цифр)\n"
        "/status — проверить привязку и Premium\n"
        "/unlink — отвязать Telegram\n"
        "/download — скачать последнюю версию\n"
        "/get_apk — скачать APK под вашу архитектуру\n"
        "/updates — все версии\n"
        "/whats_new — что нового в 3.0.1\n"
        "/help — эта справка\n"
        "━━━━━━━━━━━━━━━\n"
        "Поддержка: @athersupport"
    )
    await message.reply_text(text, parse_mode=ParseMode.HTML)


async def on_callback(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    query = update.callback_query
    if not query:
        return
    await query.answer()

    if query.data == "link_help":
        await query.message.reply_text(
            "🔗 <b>Привязка</b>\n\n"
            "Откройте Ather → Профиль → «Привязать Telegram».\n"
            "Приложение покажет код. Отправьте:\n"
            "<code>/link 123456</code>",
            parse_mode=ParseMode.HTML,
        )
    elif query.data == "help":
        await cmd_help(update, context)
    elif query.data == "update":
        await send_latest_release(query.message, update.effective_user.id if update.effective_user else None)
    elif query.data == "whats_new":
        await cmd_whats_new(update, context)
    elif query.data == "updates":
        await cmd_updates(update, context)


async def on_error(update: object, context: ContextTypes.DEFAULT_TYPE) -> None:
    log.error("handler failed", exc_info=context.error)
    if isinstance(update, Update) and update.effective_message:
        try:
            await update.effective_message.reply_text(
                "⚠️ Временная ошибка. Попробуйте ещё раз."
            )
        except Exception:  # noqa: BLE001
            log.exception("could not send error message")


async def _delete_webhook_async(app: "Application") -> None:
    """SYS//: перед polling обязательно снимаем webhook.

    python-telegram-bot делает это сам при run_polling, но только начиная
    с 20.x и лишь когда `drop_pending_updates` передан явно. Плюс если на
    боте остался webhook от прошлой версии, getUpdates молча отдаёт 409 —
    именно симптом «сообщения доставлены, ответа нет».
    """
    try:
        await app.bot.delete_webhook(drop_pending_updates=False)
        info = await app.bot.get_webhook_info()
        log.info(
            "webhook cleared: url=%r pending=%s",
            info.url,
            info.pending_update_count,
        )
    except Exception:  # noqa: BLE001
        log.exception("delete_webhook failed")


def _ensure_polling(app: "Application") -> None:
    app.post_init = _delete_webhook_async


def main() -> None:
    app = (
        Application.builder()
        .token(BOT_TOKEN)
        .base_url(API_BASE)
        .connect_timeout(20.0)
        .read_timeout(30.0)
        .write_timeout(30.0)
        .pool_timeout(10.0)
        .build()
    )

    app.add_handler(CommandHandler("start", cmd_start))
    app.add_handler(CommandHandler("link", cmd_link))
    app.add_handler(CommandHandler("status", cmd_status))
    app.add_handler(CommandHandler("unlink", cmd_unlink))
    app.add_handler(CommandHandler("help", cmd_help))
    app.add_handler(CommandHandler("download", cmd_download))
    app.add_handler(CommandHandler("get_apk", cmd_get_apk))
    app.add_handler(CommandHandler("updates", cmd_updates))
    app.add_handler(CommandHandler("whats_new", cmd_whats_new))
    app.add_handler(CallbackQueryHandler(on_callback))
    app.add_error_handler(on_error)

    log.info("Ather user bot starting (@athermess_bot)")
    log.info("Telegram Bot API base: %s", API_BASE)

    # SYS//: ВАЖНО. Раньше здесь было drop_pending_updates=True — при каждом
    # рестарте все сообщения, отправленные во время перезапуска, МОЛЧА
    # выбрасывались (галочки доставки есть, ответа нет). Никогда не дропаем.
    if WEBHOOK_URL:
        log.info("Mode: webhook %s/%s", WEBHOOK_URL, WEBHOOK_PATH)
        try:
            app.run_webhook(
                listen="0.0.0.0",
                port=WEBHOOK_PORT,
                url_path=WEBHOOK_PATH,
                webhook_url=f"{WEBHOOK_URL}/{WEBHOOK_PATH}",
                secret_token=WEBHOOK_SECRET or None,
                allowed_updates=Update.ALL_TYPES,
                drop_pending_updates=False,
            )
        except Exception:  # noqa: BLE001
            log.exception("webhook mode failed — falling back to polling")
            _ensure_polling(app)
            app.run_polling(
                allowed_updates=Update.ALL_TYPES,
                drop_pending_updates=False,
            )
    else:
        log.info("Mode: polling")
        _ensure_polling(app)
        app.run_polling(
            allowed_updates=Update.ALL_TYPES,
            drop_pending_updates=False,
        )


if __name__ == "__main__":
    main()
