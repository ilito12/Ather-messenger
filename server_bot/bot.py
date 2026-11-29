"""Ather Messenger — home-server admin bot.

Commands:
  /start      greeting + command list
  /dashboard  product metrics from Supabase (admin_metrics RPC)
  /backup     gzipped JSON snapshot of critical tables
  /link CODE  link a Telegram account to an Ather profile (user_number)
  /user Q     user lookup by uuid / user_number / username (owner only)
  /stats      CPU, RAM, load, uptime (owner only)
  /disk       disk usage (owner only)

Uses python-telegram-bot 21.x (Application.builder) and raw Supabase REST.
The service key must never be used from a browser context, so every request
carries a server User-Agent.
"""

from __future__ import annotations

import asyncio
import functools
import gzip
import html
import json
import logging
import os
import platform
import re
import shlex
import shutil
import socket
import time
from datetime import datetime, timezone
from pathlib import Path

import httpx
import psutil
import telegram
from dotenv import load_dotenv
from telegram import (
    InlineKeyboardButton,
    InlineKeyboardMarkup,
    ReplyKeyboardMarkup,
    Update,
)
from telegram.constants import ParseMode
from telegram.ext import (
    Application,
    CallbackQueryHandler,
    CommandHandler,
    ContextTypes,
    MessageHandler,
    filters,
)

load_dotenv(Path(__file__).with_name(".env"))

BOT_TOKEN = os.getenv("TELEGRAM_BOT_TOKEN", "").strip()
SUPABASE_URL = os.getenv("SUPABASE_URL", "").strip().rstrip("/")
SERVICE_KEY = os.getenv("SUPABASE_SERVICE_KEY", "").strip()
OWNER_IDS = {
    int(x)
    for x in os.getenv("OWNER_IDS", "").replace(" ", "").split(",")
    if x.strip().isdigit()
}
BACKUP_DIR = Path(
    os.getenv("BACKUP_DIR", str(Path(__file__).with_name("backups")))
).expanduser()
RELEASE_DIR = Path(
    os.getenv("RELEASE_DIR", str(Path(__file__).with_name("releases")))
).expanduser()
APK_DIR = Path(
    os.getenv("APK_DIR", str(Path(__file__).with_name("apk")))
).expanduser()
USER_BOT_TOKEN = os.getenv("TELEGRAM_USER_BOT_TOKEN", "").strip()
MAX_BACKUPS = 5
RELEASE_SCRIPT = Path(
    os.getenv("RELEASE_SCRIPT", str(Path(__file__).with_name("build_and_notify.sh")))
).expanduser()
APP_DIR = os.getenv("APP_DIR", "").strip()
# Необязательные возможности: pg_dump и локальный Supabase compose.
SUPABASE_DB_URL = os.getenv("SUPABASE_DB_URL", "").strip()
SUPABASE_COMPOSE_DIR = os.getenv("SUPABASE_COMPOSE_DIR", "").strip()
APP_DEEPLINK = os.getenv("APP_DEEPLINK", "ather://open").strip()
LOG_LEVEL = os.getenv("LOG_LEVEL", "INFO").upper()
_build_running = False
BOT_VERSION = "1.3.0"
WEBHOOK_URL = os.getenv("WEBHOOK_URL", "").strip().rstrip("/")
WEBHOOK_PORT = int(os.getenv("WEBHOOK_PORT", "8443") or 8443)
WEBHOOK_PATH = os.getenv("WEBHOOK_PATH", "ather-webhook").strip("/") or "ather-webhook"
WEBHOOK_SECRET = os.getenv("WEBHOOK_SECRET", "").strip()

# Static sticker shown on /start. A file_id can be supplied via
# TELEGRAM_STICKER_ID; otherwise the bundled .webp is uploaded once and the
# returned file_id is cached in memory for the rest of the process lifetime.
STICKER_PATH = Path(
    os.getenv("TELEGRAM_STICKER_PATH", str(Path(__file__).with_name("ather_sticker.webp")))
).expanduser()
_STICKER_FILE_ID = os.getenv("TELEGRAM_STICKER_ID", "").strip()

# Telegram Bot API endpoint. The home server has no direct route to
# api.telegram.org (SYN-SENT timeouts), so production points this at a
# Cloudflare Worker that mirrors the Bot API path layout:
#   https://<worker-host>/bot<token>/<method>
# PTB appends the token to the base URL, hence the trailing "/bot".
DEFAULT_API_BASE = "https://api.telegram.org/bot"
API_BASE = (os.getenv("TELEGRAM_API_BASE", "").strip() or DEFAULT_API_BASE).rstrip("/")
if not API_BASE.endswith("/bot") and "/bot" not in API_BASE.rsplit("//", 1)[-1]:
    API_BASE = f"{API_BASE}/bot"

logging.basicConfig(
    level=LOG_LEVEL,
    format="%(asctime)s %(levelname)s %(name)s: %(message)s",
)
log = logging.getLogger("ather-bot")

if not BOT_TOKEN:
    raise SystemExit("TELEGRAM_BOT_TOKEN is not set")
if not SUPABASE_URL or not SERVICE_KEY:
    raise SystemExit("SUPABASE_URL / SUPABASE_SERVICE_KEY are not set")

REST = f"{SUPABASE_URL}/rest/v1"
HEADERS = {
    "apikey": SERVICE_KEY,
    "Authorization": f"Bearer {SERVICE_KEY}",
    "User-Agent": "ather-bot/1.0 (server)",
    "Content-Type": "application/json",
    "Accept": "application/json",
}
TIMEOUT = httpx.Timeout(30.0, connect=15.0)

BACKUP_TABLES = [
    "profiles",
    "user_roles",
    "chats",
    "messages",
    "content_reports",
    "premium_plans",
    "promocodes",
    "promocode_uses",
    "payments",
    "user_subscriptions",
    "feature_flags",
    "link_tokens",
]


# ─────────────────────────────────────────────────────────────────────────────
# Helpers
# ─────────────────────────────────────────────────────────────────────────────
def esc(value: object) -> str:
    return html.escape("" if value is None else str(value))


def is_owner(user_id: int | None) -> bool:
    return user_id is not None and user_id in OWNER_IDS


# Доверенные админы бота хранятся в public.bot_admins (service-role only).
# Кэш на 30 секунд, чтобы не дёргать БД на каждую команду.
ADMIN_CACHE_TTL = 30.0
_admin_ids: set[int] = set()
_admin_cache_ts: float = 0.0


async def load_bot_admins(force: bool = False) -> set[int]:
    global _admin_ids, _admin_cache_ts

    now = time.monotonic()
    if not force and _admin_cache_ts and now - _admin_cache_ts < ADMIN_CACHE_TTL:
        return _admin_ids

    try:
        rows = await sb_request(
            "GET",
            "bot_admins",
            params={"select": "telegram_id", "limit": "500"},
        )
        if isinstance(rows, list):
            _admin_ids = {
                int(row["telegram_id"])
                for row in rows
                if str(row.get("telegram_id", "")).lstrip("-").isdigit()
            }
            _admin_cache_ts = now
    except Exception:  # noqa: BLE001
        log.exception("could not load bot_admins")
        _admin_cache_ts = now

    return _admin_ids


async def is_staff(user_id: int | None) -> bool:
    if is_owner(user_id):
        return True
    if user_id is None:
        return False
    return int(user_id) in await load_bot_admins()


def human_bytes(size: float) -> str:
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if size < 1024 or unit == "TB":
            return f"{size:.1f} {unit}"
        size /= 1024
    return f"{size:.1f} TB"


def human_uptime(seconds: float) -> str:
    seconds = int(seconds)
    days, rem = divmod(seconds, 86400)
    hours, rem = divmod(rem, 3600)
    minutes, _ = divmod(rem, 60)
    parts = []
    if days:
        parts.append(f"{days} д")
    if hours:
        parts.append(f"{hours} ч")
    parts.append(f"{minutes} мин")
    return " ".join(parts)


# ─────────────────────────────────────────────────────────────────────────────
# Pretty text helpers (HTML parse mode)
# ─────────────────────────────────────────────────────────────────────────────
SEPARATOR = "━━━━━━━━━━━━━━━━━━━━"


def progress_bar(percent: float, width: int = 10) -> str:
    try:
        value = max(0.0, min(100.0, float(percent)))
    except (TypeError, ValueError):
        value = 0.0
    filled = int(round(value * width / 100.0))
    filled = max(0, min(width, filled))
    return f"<code>[{'█' * filled}{'░' * (width - filled)}]</code> {value:.0f}%"


def fmt_ts(value: object) -> str:
    """ISO-время из БД (UTC) -> локальное 10.11 23:59."""
    text = str(value or "")
    if not text:
        return "—"
    try:
        parsed = datetime.fromisoformat(text.replace("Z", "+00:00"))
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=timezone.utc)
        return parsed.astimezone().strftime("%d.%m %H:%M")
    except ValueError:
        if "T" in text and len(text) >= 16:
            date, _, clock = text.partition("T")
            return f"{date[8:10]}.{date[5:7]} {clock[:5]}"
        return text[:16]


def fmt_int(value: object) -> str:
    """13300 -> '13 300' (HTML-safe)."""
    try:
        return f"{int(value):,}".replace(",", " ")
    except (TypeError, ValueError):
        return esc(value)


def dashboard_text(
    metrics: object,
    version_row: dict | None = None,
    downloads: int = 0,
) -> str:
    if not isinstance(metrics, dict) or metrics.get("code"):
        return (
            "⚠️ <b>Не удалось получить метрики</b>\n"
            f"{SEPARATOR}\n"
            f"<code>{esc(str(metrics)[:300])}</code>"
        )

    users_today = metrics.get("users_today") or 0
    lines = [
        "🖥 <b>ATHER DASHBOARD</b>",
        SEPARATOR,
        f"👤 Пользователи: <b>{fmt_int(metrics.get('users_total'))}</b> "
        f"<i>(+{fmt_int(users_today)} за 24 ч)</i>",
        f"🟢 Онлайн: <b>{fmt_int(metrics.get('sessions_active'))}</b>",
        f"💬 Чаты: <b>{fmt_int(metrics.get('chats_total'))}</b>",
        f"✉️ Сообщения: <b>{fmt_int(metrics.get('messages_total'))}</b>",
        f"⭐ Premium: <b>{fmt_int(metrics.get('premium_total'))}</b>",
        f"🚫 Баны: <b>{fmt_int(metrics.get('users_banned'))}</b>",
        f"🚩 Жалобы: <b>{fmt_int(metrics.get('reports_pending'))}</b>",
        SEPARATOR,
    ]
    if version_row:
        lines.append(
            f"📦 Версия: <b>{esc(version_row.get('version'))}</b> · "
            f"build {fmt_int(version_row.get('build_number'))}"
        )
    else:
        lines.append("📦 Версия: <i>не опубликована</i>")
    lines.append(f"📥 Скачиваний: <b>{fmt_int(downloads)}</b>")
    lines.append(f"🕐 <i>Обновлено: {esc(fmt_ts(metrics.get('generated_at')))}</i>")
    return "\n".join(lines)


async def dashboard_full_text(metrics: object) -> str:
    version_row = None
    downloads = 0
    try:
        version_row = await latest_version_row()
    except Exception:  # noqa: BLE001
        version_row = None
    try:
        rows = await sb_request(
            "GET", "app_downloads", params={"select": "id", "limit": "1"}
        )
        # PostgREST без count не даст число; считаем через заголовок отдельно.
    except Exception:  # noqa: BLE001
        pass
    try:
        async with httpx.AsyncClient(timeout=15.0) as client:
            response = await client.get(
                f"{REST}/app_downloads",
                headers={**HEADERS, "Prefer": "count=exact"},
                params={"select": "id", "limit": "0"},
            )
            content_range = response.headers.get("content-range", "")
            if "/" in content_range:
                downloads = int(content_range.split("/")[-1] or 0)
    except Exception:  # noqa: BLE001
        downloads = 0
    return dashboard_text(metrics, version_row, downloads)


def get_stats_text() -> str:
    cpu_percent = psutil.cpu_percent(interval=0.4)
    memory = psutil.virtual_memory()
    swap = psutil.swap_memory()
    load1, load5, load15 = psutil.getloadavg()
    boot = psutil.boot_time()
    processes = len(psutil.pids())

    return "\n".join([
        f"🖥 <b>Сервер</b> — <code>{esc(socket.gethostname())}</code>",
        SEPARATOR,
        f"🧠 ОС: <i>{esc(platform.platform())}</i>",
        f"⚙️ CPU: {progress_bar(cpu_percent)}",
        f"      <i>load {load1:.2f} / {load5:.2f} / {load15:.2f}</i>",
        f"🧮 RAM: {progress_bar(memory.percent)}",
        f"      <i>{human_bytes(memory.used)} из {human_bytes(memory.total)}</i>",
        f"💾 Swap: {progress_bar(swap.percent)}",
        f"      <i>{human_bytes(swap.used)} из {human_bytes(swap.total)}</i>",
        f"📦 Процессов: <b>{processes}</b>",
        f"⏱ Uptime: <b>{human_uptime(time.time() - boot)}</b>",
        SEPARATOR,
        f"🕒 {datetime.now(timezone.utc).strftime('%d.%m.%Y %H:%M UTC')}",
    ])


def disk_text() -> str:
    root = shutil.disk_usage("/")
    lines = [
        "💽 <b>Диск</b>",
        SEPARATOR,
        f"/: {progress_bar(root.used / root.total * 100)}",
        f"      <i>{human_bytes(root.used)} из {human_bytes(root.total)}</i>",
    ]

    for part in psutil.disk_partitions(all=False):
        if part.mountpoint == "/":
            continue
        try:
            usage = shutil.disk_usage(part.mountpoint)
        except OSError:
            continue
        lines.append(f"{esc(part.mountpoint)}: {progress_bar(usage.used / usage.total * 100)}")
        lines.append(
            f"      <i>{human_bytes(usage.used)} из {human_bytes(usage.total)}</i>"
        )
    return "\n".join(lines)


def logs_text(rows: object) -> str:
    if not isinstance(rows, list) or not rows:
        return (
            "📭 <b>Журнал модерации пуст</b>\n"
            f"{SEPARATOR}\n"
            "<i>Записей в moderation_log пока нет.</i>"
        )

    lines = ["📊 <b>Последние действия модерации</b>", SEPARATOR]
    for index, row in enumerate(rows, start=1):
        action = esc(row.get("action") or "—")
        target = row.get("target_user") or row.get("target_id") or "—"
        actor = row.get("moderator_id") or row.get("actor_id") or "—"
        lines.append(f"{index}. <b>{action}</b>")
        lines.append(f"   🎯 <code>{esc(target)}</code>")
        lines.append(f"   👮 <code>{esc(actor)}</code>")
        lines.append(f"   🕒 <i>{esc(fmt_ts(row.get('created_at')))}</i>")
    return "\n".join(lines)


def backup_text(summary: dict) -> str:
    lines = [
        "💾 <b>Бэкап готов</b>",
        SEPARATOR,
        f"📁 Файл: <code>{esc(Path(summary['path']).name)}</code>",
        f"🗃 Таблиц: <b>{summary['tables_ok']}/{summary['tables_total']}</b>",
        f"📄 Строк: <b>{summary['rows']}</b>",
        f"📦 Размер: <b>{esc(summary['size_human'])}</b>",
    ]
    if summary.get("errors"):
        lines.append(f"⚠️ Ошибки: {esc(', '.join(summary['errors']))}")
    return "\n".join(lines)


def dashboard_keyboard() -> InlineKeyboardMarkup:
    return InlineKeyboardMarkup([
        [
            InlineKeyboardButton("🔄 Обновить", callback_data="dash:refresh"),
            InlineKeyboardButton("💾 Бэкап", callback_data="dash:backup"),
        ],
        [
            InlineKeyboardButton("📊 Сервер", callback_data="dash:server"),
            InlineKeyboardButton("🐳 Docker", callback_data="dash:docker"),
            InlineKeyboardButton("📦 APK", callback_data="apk:refresh"),
        ],
        [
            InlineKeyboardButton("📜 Логи", callback_data="dash:logs"),
            InlineKeyboardButton("💽 Диск", callback_data="dash:disk"),
        ],
    ])


async def docker_text() -> str:
    try:
        process = await asyncio.create_subprocess_exec(
            "docker", "ps", "--format", "{{.Names}}\t{{.Status}}\t{{.Image}}",
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        stdout, stderr = await asyncio.wait_for(process.communicate(), timeout=12)
        raw = (stdout or b"").decode("utf-8", "replace").strip()
        err = (stderr or b"").decode("utf-8", "replace").strip()
    except FileNotFoundError:
        return f"🐳 <b>DOCKER</b>\n{SEPARATOR}\n<i>docker не установлен</i>"
    except Exception as exc:  # noqa: BLE001
        return f"🐳 <b>DOCKER</b>\n{SEPARATOR}\n<code>{esc(exc)}</code>"

    lines = [f"🐳 <b>DOCKER</b> · контейнеры", SEPARATOR]
    if not raw:
        lines.append("<i>нет запущенных контейнеров</i>")
        if err:
            lines.append(f"<code>{esc(err[:200])}</code>")
        return "\n".join(lines)

    for index, row in enumerate(raw.splitlines(), start=1):
        parts = row.split("\t")
        name = parts[0] if parts else "—"
        status = parts[1] if len(parts) > 1 else "—"
        image = parts[2] if len(parts) > 2 else "—"
        up = "🟢" if status.lower().startswith("up") else "🔴"
        lines.append(f"{up} <b>{esc(name)}</b>")
        lines.append(f"   <code>{esc(image)}</code>")
        lines.append(f"   <i>{esc(status)}</i>")

    lines.append(SEPARATOR)
    lines.append(f"Всего: <b>{len(raw.splitlines())}</b>")
    return "\n".join(lines)


def flags_keyboard(rows: list[dict]) -> InlineKeyboardMarkup:
    buttons = []
    for row in rows:
        key = str(row.get("key") or "")
        if not key:
            continue
        enabled = row.get("enabled") is True
        mark = "🟢" if enabled else "🔴"
        action = "Выкл" if enabled else "Вкл"
        buttons.append([
            InlineKeyboardButton(
                f"{mark} {action}: {key}",
                callback_data=f"flag:toggle:{key}"[:64],
            )
        ])
    buttons.append([InlineKeyboardButton("🔄 Обновить", callback_data="flag:refresh")])
    return InlineKeyboardMarkup(buttons)


def flags_text(rows: list[dict]) -> str:
    on = sum(1 for row in rows if row.get("enabled") is True)
    lines = [
        "🚩 <b>FEATURE FLAGS</b>",
        SEPARATOR,
        f"Включено: <b>{on}</b> / {len(rows)}",
        SEPARATOR,
    ]
    for row in rows:
        mark = "🟢" if row.get("enabled") is True else "🔴"
        desc = (row.get("description") or "").strip()
        lines.append(f"{mark} <code>{esc(row.get('key'))}</code>")
        if desc:
            lines.append(f"   <i>{esc(desc[:70])}</i>")
    lines.append(SEPARATOR)
    lines.append("<i>Нажмите кнопку ниже, чтобы переключить флаг.</i>")
    return "\n".join(lines)


def back_keyboard() -> InlineKeyboardMarkup:
    return InlineKeyboardMarkup([
        [InlineKeyboardButton("⬅️ Назад к дашборду", callback_data="dash:back")],
    ])


# Inline-панель (/menu и кнопка «Панель» в /start).
MENU_BUTTONS = InlineKeyboardMarkup([
    [InlineKeyboardButton("📦 Последний релиз", callback_data="last_release")],
    [InlineKeyboardButton("🧪 Последняя бета", callback_data="last_beta")],
    [InlineKeyboardButton("🗄 Бэкап БД", callback_data="backup")],
    [InlineKeyboardButton("📊 Статистика", callback_data="stats")],
    [InlineKeyboardButton("⚙️ Статус сервера", callback_data="status")],
    [InlineKeyboardButton("📜 Логи", callback_data="logs")],
    [InlineKeyboardButton("💽 Диск", callback_data="disk")],
    [InlineKeyboardButton("👥 Пользователи", callback_data="users")],
    [InlineKeyboardButton("🚩 Жалобы", callback_data="reports")],
    [InlineKeyboardButton("🩺 Health", callback_data="health")],
    [InlineKeyboardButton("ℹ️ Версия", callback_data="version")],
])


def owner_only(func):
    @functools.wraps(func)
    async def wrapper(update: Update, context: ContextTypes.DEFAULT_TYPE):
        user = update.effective_user
        if not is_owner(user.id if user else None):
            if update.effective_message:
                await update.effective_message.reply_text(
                    "⛔ Команда доступна только владельцу."
                )
            return
        return await func(update, context)

    return wrapper


def staff_only(func):
    """Owner + доверенные админы из public.bot_admins."""

    @functools.wraps(func)
    async def wrapper(update: Update, context: ContextTypes.DEFAULT_TYPE):
        user = update.effective_user
        if not await is_staff(user.id if user else None):
            if update.effective_message:
                await update.effective_message.reply_text(
                    "⛔ Бот доступен только администраторам Ather.",
                    parse_mode=ParseMode.HTML,
                )
            return
        return await func(update, context)

    return wrapper


async def sb_request(
    method: str,
    path: str,
    *,
    params: dict[str, str] | None = None,
    json_body: object | None = None,
    prefer: str | None = None,
) -> object:
    headers = HEADERS
    if prefer:
        headers = {**HEADERS, "Prefer": prefer}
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
                f"{response.text[:400]}"
            )
        if not response.content:
            return None
        try:
            return response.json()
        except ValueError:
            return response.text


async def sb_rpc(name: str, payload: dict | None = None) -> object:
    return await sb_request("POST", f"rpc/{name}", json_body=payload or {})


async def fetch_all(table: str, page_size: int = 1000, max_rows: int = 50000) -> list:
    rows: list = []
    offset = 0
    while len(rows) < max_rows:
        chunk = await sb_request(
            "GET",
            table,
            params={
                "select": "*",
                "limit": str(page_size),
                "offset": str(offset),
            },
        )
        if not isinstance(chunk, list) or not chunk:
            break
        rows.extend(chunk)
        if len(chunk) < page_size:
            break
        offset += page_size
    return rows[:max_rows]


async def find_profile(query: str) -> dict | None:
    query = query.strip().lstrip("@")
    if not query:
        return None

    if query.isdigit():
        rows = await sb_request(
            "GET",
            "profiles",
            params={
                "select": "*",
                "user_number": f"eq.{int(query)}",
                "limit": "2",
            },
        )
    elif len(query) == 36 and query.count("-") == 4:
        rows = await sb_request(
            "GET",
            "profiles",
            params={"select": "*", "id": f"eq.{query}", "limit": "2"},
        )
    else:
        rows = await sb_request(
            "GET",
            "profiles",
            params={
                "select": "*",
                "username": f"ilike.{query}",
                "limit": "5",
            },
        )

    if isinstance(rows, list) and rows:
        return rows[0]
    return None


def format_profile(profile: dict) -> str:
    premium = "да" if profile.get("is_premium") else "нет"
    if profile.get("premium_until"):
        premium += f" (до {esc(profile['premium_until'])[:10]})"

    lines = [
        f"<b>Профиль</b> {esc(profile.get('username') or '—')}",
        f"ID: <code>{esc(profile.get('id'))}</code>",
        f"Номер: <code>{esc(profile.get('user_number') or '—')}</code>",
        f"Имя: {esc(profile.get('full_name') or '—')}",
        f"Premium: {premium}",
        f"Telegram: {esc(profile.get('telegram_id') or '—')}",
        f"Бан: {'да' if profile.get('is_banned') else 'нет'}",
        f"Последняя активность: {esc(profile.get('last_seen') or '—')}",
    ]
    return "\n".join(lines)


# ─────────────────────────────────────────────────────────────────────────────
# Commands
# ─────────────────────────────────────────────────────────────────────────────
async def send_start_sticker(
    context: ContextTypes.DEFAULT_TYPE, chat_id: int
) -> None:
    """Best-effort sticker greeting; never blocks the /start reply."""
    global _STICKER_FILE_ID

    candidates = [
        value
        for value in (_STICKER_FILE_ID, os.getenv("TELEGRAM_STICKER_ID", "").strip())
        if value
    ]
    for sticker in candidates:
        try:
            await context.bot.send_sticker(chat_id=chat_id, sticker=sticker)
            _STICKER_FILE_ID = sticker
            return
        except Exception:  # noqa: BLE001
            log.warning("cached sticker rejected, trying upload", exc_info=True)

    if not STICKER_PATH.is_file():
        log.info("sticker file not found at %s; skipping", STICKER_PATH)
        return

    try:
        with STICKER_PATH.open("rb") as handle:
            sent = await context.bot.send_sticker(chat_id=chat_id, sticker=handle)
        if sent.sticker and sent.sticker.file_id:
            _STICKER_FILE_ID = sent.sticker.file_id
            log.info("start sticker uploaded and cached")
    except Exception:  # noqa: BLE001
        log.warning("could not send start sticker", exc_info=True)


ASCII_LOGO = (
    "<pre>"
    "  ▄▀█ ▀█▀ █ █ █▀▀ █▀█\n"
    "  █▀█ ░█░ █▀█ ██▄ █▀▄\n"
    "</pre>"
    "<b>ATHER MESSENGER</b>"
)


def main_menu_keyboard(owner: bool = True) -> ReplyKeyboardMarkup:
    rows = [
        ["📦 Последний релиз", "🧪 Последняя бета"],
        ["📊 Статистика", "👥 Пользователи"],
        ["⚙️ Статус сервера", "📜 Логи"],
        ["💽 Диск", "🖥 Панель"],
        ["🚩 Жалобы", "🩺 Health"],
    ]
    if owner:
        rows.insert(1, ["🗄 Бэкап БД"])
    return ReplyKeyboardMarkup(
        rows,
        resize_keyboard=True,
        input_field_placeholder="Команда или кнопка…",
    )


async def cmd_start(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    user = update.effective_user
    message = update.effective_message
    if not message:
        return

    if not await is_staff(user.id if user else None):
        await message.reply_text(
            "⛔ <b>Доступ закрыт</b>\n"
            f"{SEPARATOR}\n"
            "Этот бот обслуживает только администраторов Ather.\n"
            "Если вам нужен доступ — попросите владельца добавить ваш Telegram ID.",
            parse_mode=ParseMode.HTML,
        )
        return

    role = "👑 Владелец" if is_owner(user.id if user else None) else "🛡 Администратор"
    lines = [
        ASCII_LOGO,
        SEPARATOR,
        f"Вы вошли как <b>{role}</b>.",
        "",
        "📦 <b>Релизы</b>",
        "• «Последний релиз» / «Последняя бета» — карточка и APK",
        "• /new_version 3.0.2 \"Что нового\" — собрать релиз (владелец)",
        "• Или просто отправьте .apk с подписью <code>3.0.2 | changelog</code>",
        "",
        "🛠 <b>Сервер</b>",
        "• «Бэкап БД», «Статистика», «Статус сервера», «Логи», «Диск»",
        "• 🖥 <b>Панель</b> — inline-меню со всеми разделами (/menu)",
        "• /health — быстрый health-check · /version — версии",
        "",
        "🔎 <b>Пользователи и модерация</b>",
        "• /find &lt;имя|@username&gt; — поиск с карточками",
        "• /reports [pending|resolved|rejected] — жалобы",
        "• /flags — фича-флаги · /flag ключ on|off (владелец)",
        "",
        "👤 <b>Доступ</b>",
        "• /user — карточка и выдача доступа к боту (владелец)",
        "• /admins — список админов бота · /whoami — ваш ID и роль",
        SEPARATOR,
        "<i>Бэкапы, сборка релизов и управление админами — только владелец.</i>",
    ]

    await send_start_sticker(context, message.chat_id)
    await message.reply_text(
        "\n".join(lines),
        parse_mode=ParseMode.HTML,
        reply_markup=main_menu_keyboard(is_owner(user.id if user else None)),
        disable_web_page_preview=True,
    )



@staff_only
async def cmd_dashboard(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    try:
        metrics = await sb_rpc("admin_metrics")
    except Exception as exc:  # noqa: BLE001
        log.exception("dashboard failed")
        await message.reply_text(f"⚠️ Ошибка метрик: {esc(exc)}", parse_mode=ParseMode.HTML)
        return

    await message.reply_text(
        await dashboard_full_text(metrics),
        parse_mode=ParseMode.HTML,
        reply_markup=dashboard_keyboard(),
    )


# ─────────────────────────────────────────────────────────────────────────────
# Releases (app_versions + Storage bucket `apk`)
# ─────────────────────────────────────────────────────────────────────────────
def fmt_size(size_bytes: object) -> str:
    try:
        size = float(size_bytes or 0)
    except (TypeError, ValueError):
        return "—"
    if size <= 0:
        return "—"
    return human_bytes(size)


def release_caption(row: dict) -> str:
    version = row.get("version") or "—"
    beta = " (Beta)" if row.get("is_beta") is True else ""
    created = fmt_ts(row.get("created_at"))
    size = fmt_size(row.get("size_bytes"))
    changelog = (row.get("changelog") or "").strip() or "• Новые фичи и исправления"

    return "\n".join([
        "📦 <b>ATHER MESSENGER UPDATE</b>",
        SEPARATOR,
        f"Версия: <b>v{esc(version)}</b>{beta}",
        f"Дата: {esc(created)}",
        f"Размер: {esc(size)}",
        SEPARATOR,
        "✨ <b>Что нового:</b>",
        esc(changelog),
        SEPARATOR,
        "🤖 Нажмите кнопку ниже, чтобы скачать.",
    ])


def release_keyboard(row: dict) -> InlineKeyboardMarkup:
    url = str(row.get("url") or "")
    rows = []
    if url:
        rows.append([InlineKeyboardButton("📥 Скачать APK", url=url)])
    rows.append([
        InlineKeyboardButton("📱 Открыть приложение", callback_data="app:open"),
        InlineKeyboardButton("🔄 Обновить", callback_data=f"rel:show:{row.get('id')}"),
    ])
    return InlineKeyboardMarkup(rows)


async def latest_release(is_beta: bool | None = None) -> dict | None:
    params = {
        "select": "id,version,url,changelog,is_beta,size_bytes,file_name,created_at",
        "order": "created_at.desc",
        "limit": "1",
    }
    if is_beta is not None:
        params["is_beta"] = "eq.true" if is_beta else "eq.false"

    rows = await sb_request("GET", "app_versions", params=params)
    if isinstance(rows, list) and rows:
        return rows[0]
    return None


async def send_release_card(message, row: dict) -> None:
    caption = release_caption(row)
    keyboard = release_keyboard(row)

    file_name = str(row.get("file_name") or "")
    local_path = RELEASE_DIR / file_name if file_name else None
    if local_path and local_path.exists() and local_path.stat().st_size <= 49 * 1024 * 1024:
        try:
            with local_path.open("rb") as handle:
                await message.reply_document(
                    document=handle,
                    filename=file_name,
                    caption=caption,
                    parse_mode=ParseMode.HTML,
                    reply_markup=keyboard,
                )
            return
        except Exception:  # noqa: BLE001
            log.warning("could not send local APK, falling back to link", exc_info=True)

    await message.reply_text(
        caption,
        parse_mode=ParseMode.HTML,
        reply_markup=keyboard,
        disable_web_page_preview=True,
    )


@staff_only
async def cmd_release(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    try:
        row = await latest_release(is_beta=False)
    except Exception as exc:  # noqa: BLE001
        await message.reply_text(f"⚠️ Не удалось загрузить релиз: {esc(exc)}")
        return

    if not row:
        await message.reply_text("📭 Релизов пока нет. Опубликуйте первый: /new_version 3.0.2 \"Что нового\".")
        return

    await send_release_card(message, row)


@staff_only
async def cmd_beta(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    try:
        row = await latest_release(is_beta=True)
    except Exception as exc:  # noqa: BLE001
        await message.reply_text(f"⚠️ Не удалось загрузить бету: {esc(exc)}")
        return

    if not row:
        await message.reply_text("🧪 Бета-версий пока нет.")
        return

    await send_release_card(message, row)


async def publish_release(
    apk_path: Path,
    version: str,
    changelog: str,
    is_beta: bool,
    published_by: str,
    *,
    notify: bool = True,
) -> dict:
    """Uploads an APK, inserts app_versions and triggers push-update."""
    size_bytes = apk_path.stat().st_size
    file_name = f"ather_v{version}_{'beta' if is_beta else 'release'}.apk"

    async with httpx.AsyncClient(
        timeout=httpx.Timeout(600.0, connect=30.0)
    ) as client:
        upload = await client.post(
            f"{SUPABASE_URL}/storage/v1/object/apk/{file_name}",
            headers={
                "apikey": SERVICE_KEY,
                "Authorization": f"Bearer {SERVICE_KEY}",
                "User-Agent": "ather-bot/1.0 (server)",
                "Content-Type": "application/vnd.android.package-archive",
                "x-upsert": "true",
            },
            content=apk_path.read_bytes(),
        )
        if upload.status_code not in (200, 201):
            raise RuntimeError(
                f"Storage upload failed {upload.status_code}: {upload.text[:300]}"
            )

    file_url = f"{SUPABASE_URL}/storage/v1/object/public/apk/{file_name}"

    inserted = await sb_request(
        "POST",
        "app_versions",
        params={"on_conflict": "version,is_beta"},
        json_body={
            "version": version,
            "url": file_url,
            "changelog": changelog,
            "is_beta": is_beta,
            "size_bytes": size_bytes,
            "file_name": file_name,
            "published_by": published_by,
            "created_at": datetime.now(timezone.utc).isoformat(),
        },
        prefer="resolution=merge-duplicates,return=representation",
    )

    row = inserted[0] if isinstance(inserted, list) and inserted else None

    # Best-effort push (function may not be deployed yet).
    if notify:
        try:
            async with httpx.AsyncClient(timeout=60.0) as client:
                await client.post(
                    f"{SUPABASE_URL}/functions/v1/push-update",
                    headers={
                        "apikey": SERVICE_KEY,
                        "Authorization": f"Bearer {SERVICE_KEY}",
                        "User-Agent": "ather-bot/1.0 (server)",
                        "Content-Type": "application/json",
                    },
                    json={
                        "version_id": (row or {}).get("id"),
                        "version": version,
                    },
                )
        except Exception:  # noqa: BLE001
            log.warning("push-update call failed", exc_info=True)

    return {
        "row": row,
        "url": file_url,
        "file_name": file_name,
        "size_bytes": size_bytes,
    }


@owner_only
async def cmd_new_version(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Запускает build_and_notify.sh на сервере (владелец)."""
    global _build_running

    message = update.effective_message
    if not message:
        return

    if not context.args:
        await message.reply_text(
            "Использование:\n"
            "<code>/new_version 3.0.2 \"Что нового\"</code>\n\n"
            "Либо отправьте .apk с подписью <code>3.0.2 | Что нового</code>.",
            parse_mode=ParseMode.HTML,
        )
        return

    version = context.args[0].strip().lstrip("vV")
    changelog = " ".join(context.args[1:]).strip().strip('"').strip("«»")

    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        await message.reply_text("❌ Версия должна быть в формате 3.0.2.")
        return

    if _build_running:
        await message.reply_text("⏳ Сборка уже идёт. Дождитесь завершения.")
        return

    if not RELEASE_SCRIPT.exists():
        await message.reply_text(
            "❌ Скрипт сборки не найден на сервере.\n"
            "Соберите APK на машине разработчика и отправьте его боту "
            "с подписью <code>version | changelog</code>.",
            parse_mode=ParseMode.HTML,
        )
        return

    if shutil.which("flutter") is None:
        await message.reply_text(
            "⚠️ Flutter на сервере не установлен, поэтому удалённая сборка "
            "недоступна.\n\n"
            "<b>Как выпустить релиз:</b>\n"
            "1. На машине разработчика: <code>flutter build apk --release</code>\n"
            "2. Отправьте сюда .apk с подписью "
            "<code>3.0.2 | Что нового</code>.\n"
            "Бот сам загрузит файл, запишет версию и разошлёт push.",
            parse_mode=ParseMode.HTML,
        )
        return

    _build_running = True
    status = await message.reply_text(
        f"🛠 <b>Собираю v{esc(version)}…</b>\n{SEPARATOR}\n"
        "<i>flutter build apk --release</i>",
        parse_mode=ParseMode.HTML,
    )

    try:
        process = await asyncio.create_subprocess_exec(
            "bash",
            str(RELEASE_SCRIPT),
            version,
            changelog,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.STDOUT,
            cwd=str(RELEASE_SCRIPT.parent),
        )
        try:
            output, _ = await asyncio.wait_for(process.communicate(), timeout=1800)
        except asyncio.TimeoutError:
            process.kill()
            await status.edit_text("❌ Сборка превысила 30 минут и была остановлена.")
            return

        tail = (output or b"").decode("utf-8", "replace")[-1500:]
        if process.returncode == 0:
            await status.edit_text(
                "✅ <b>Релиз опубликован</b>\n"
                f"{SEPARATOR}\n"
                f"Версия: <b>v{esc(version)}</b>\n"
                "<i>APK и уведомление отправлены выше.</i>",
                parse_mode=ParseMode.HTML,
            )
        else:
            await status.edit_text(
                "❌ <b>Сборка не удалась</b>\n"
                f"{SEPARATOR}\n<pre>{esc(tail)}</pre>",
                parse_mode=ParseMode.HTML,
            )
    except Exception as exc:  # noqa: BLE001
        log.exception("new_version failed")
        await status.edit_text(f"❌ Ошибка запуска сборки: {esc(exc)}")
    finally:
        _build_running = False


# ─────────────────────────────────────────────────────────────────────────────
# Bot admins (public.bot_admins)
# ─────────────────────────────────────────────────────────────────────────────
async def fetch_bot_admins() -> list[dict]:
    rows = await sb_request(
        "GET",
        "bot_admins",
        params={"select": "telegram_id,username,note,added_by,created_at", "order": "created_at.asc"},
    )
    return rows if isinstance(rows, list) else []


def admins_text(rows: list[dict]) -> str:
    lines = [
        "🛡 <b>Доступ к боту</b>",
        SEPARATOR,
        "👑 <b>Владелец</b>",
    ]
    for owner in sorted(OWNER_IDS):
        lines.append(f"• <code>{owner}</code>")

    lines.append("")
    lines.append("🛡 <b>Администраторы</b>")
    if not rows:
        lines.append("<i>пока никого</i>")
    for row in rows:
        name = f" @{esc(row['username'])}" if row.get("username") else ""
        note = f" — {esc(row['note'])}" if row.get("note") else ""
        lines.append(f"• <code>{row['telegram_id']}</code>{name}{note}")

    lines.append(SEPARATOR)
    lines.append("Добавить: <code>/addadmin 123456789</code>")
    lines.append("Убрать: <code>/deladmin 123456789</code>")
    return "\n".join(lines)


def admins_keyboard(rows: list[dict]) -> InlineKeyboardMarkup | None:
    buttons = [
        InlineKeyboardButton(
            f"🚫 {row['telegram_id']}",
            callback_data=f"adm:revoke:{row['telegram_id']}",
        )
        for row in rows
    ]
    if not buttons:
        return None
    return InlineKeyboardMarkup([buttons[i:i + 2] for i in range(0, len(buttons), 2)])


@owner_only
async def cmd_admins(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    try:
        rows = await fetch_bot_admins()
    except Exception as exc:  # noqa: BLE001
        await message.reply_text(f"⚠️ Не удалось получить список: {esc(exc)}")
        return

    await message.reply_text(
        admins_text(rows),
        parse_mode=ParseMode.HTML,
        reply_markup=admins_keyboard(rows),
    )


@owner_only
async def cmd_add_admin(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    if not context.args:
        await message.reply_text(
            "Использование: <code>/addadmin 123456789 [заметка]</code>",
            parse_mode=ParseMode.HTML,
        )
        return

    raw = context.args[0].strip()
    if not raw.lstrip("-").isdigit():
        await message.reply_text("❌ Telegram ID должен быть числом.")
        return

    telegram_id = int(raw)
    note = " ".join(context.args[1:]).strip() or None
    owner = update.effective_user

    if telegram_id in OWNER_IDS:
        await message.reply_text("ℹ️ Этот ID уже владелец.")
        return

    try:
        await sb_request(
            "POST",
            "bot_admins",
            json_body={
                "telegram_id": telegram_id,
                "note": note,
                "added_by": owner.id if owner else None,
            },
            prefer="resolution=merge-duplicates,return=minimal",
        )
        await load_bot_admins(force=True)
        await message.reply_text(
            f"✅ <code>{telegram_id}</code> получил доступ к боту.\n"
            "<i>Бэкапы, релизы и управление админами остаются только у владельца.</i>",
            parse_mode=ParseMode.HTML,
        )
    except Exception as exc:  # noqa: BLE001
        await message.reply_text(f"⚠️ Ошибка: {esc(exc)}")


@owner_only
async def cmd_del_admin(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    if not context.args:
        await message.reply_text(
            "Использование: <code>/deladmin 123456789</code>",
            parse_mode=ParseMode.HTML,
        )
        return

    raw = context.args[0].strip()
    if not raw.lstrip("-").isdigit():
        await message.reply_text("❌ Telegram ID должен быть числом.")
        return

    telegram_id = int(raw)
    if telegram_id in OWNER_IDS:
        await message.reply_text("⛔ Нельзя убрать владельца.")
        return

    try:
        await sb_request(
            "DELETE",
            "bot_admins",
            params={"telegram_id": f"eq.{telegram_id}"},
            prefer="return=minimal",
        )
        await load_bot_admins(force=True)
        await message.reply_text(
            f"✅ Доступ <code>{telegram_id}</code> отозван.",
            parse_mode=ParseMode.HTML,
        )
    except Exception as exc:  # noqa: BLE001
        await message.reply_text(f"⚠️ Ошибка: {esc(exc)}")


def user_access_keyboard(profile: dict) -> InlineKeyboardMarkup | None:
    telegram_id = profile.get("telegram_id")
    if telegram_id is None:
        return None

    try:
        tg_id = int(telegram_id)
    except (TypeError, ValueError):
        return None

    if tg_id in OWNER_IDS:
        return None

    is_bot_admin = tg_id in _admin_ids
    if is_bot_admin:
        button = InlineKeyboardButton(
            "🚫 Забрать доступ к боту", callback_data=f"adm:revoke:{tg_id}"
        )
    else:
        button = InlineKeyboardButton(
            "✅ Дать доступ к боту", callback_data=f"adm:grant:{tg_id}"
        )

    return InlineKeyboardMarkup([[button]])


async def on_admin_button(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    query = update.callback_query
    user = update.effective_user
    if not query:
        return

    if not is_owner(user.id if user else None):
        await query.answer("⛔ Только владелец", show_alert=True)
        return

    parts = (query.data or "").split(":")
    action = parts[1] if len(parts) > 1 else ""
    raw_id = parts[2] if len(parts) > 2 else ""

    if not raw_id.lstrip("-").isdigit():
        await query.answer("Некорректный ID", show_alert=True)
        return

    telegram_id = int(raw_id)

    if telegram_id in OWNER_IDS:
        await query.answer("Владельца изменить нельзя", show_alert=True)
        return

    try:
        if action == "grant":
            await sb_request(
                "POST",
                "bot_admins",
                json_body={"telegram_id": telegram_id, "added_by": user.id},
                prefer="resolution=merge-duplicates,return=minimal",
            )
            await load_bot_admins(force=True)
            text = f"✅ Доступ выдан <code>{telegram_id}</code>"
        elif action == "revoke":
            await sb_request(
                "DELETE",
                "bot_admins",
                params={"telegram_id": f"eq.{telegram_id}"},
                prefer="return=minimal",
            )
            await load_bot_admins(force=True)
            text = f"🚫 Доступ отозван у <code>{telegram_id}</code>"
        else:
            await query.answer("Неизвестное действие", show_alert=True)
            return

        await query.answer("Готово")
        try:
            await query.message.reply_text(text, parse_mode=ParseMode.HTML)
        except Exception:  # noqa: BLE001
            pass
    except Exception as exc:  # noqa: BLE001
        log.exception("admin grant/revoke failed")
        await query.answer(f"Ошибка: {exc}", show_alert=True)


# ─────────────────────────────────────────────────────────────────────────────
# DB backup (pg_dump) and server maintenance
# ─────────────────────────────────────────────────────────────────────────────
async def create_sql_backup() -> Path:
    if not SUPABASE_DB_URL:
        raise RuntimeError(
            "SUPABASE_DB_URL не задан в ~/ather_bot/.env — pg_dump недоступен"
        )
    if shutil.which("pg_dump") is None:
        raise RuntimeError("pg_dump не установлен на сервере")

    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")
    path = BACKUP_DIR / f"ather_db_{stamp}.sql.gz"

    command = (
        f"pg_dump {shlex.quote(SUPABASE_DB_URL)} --no-owner --no-privileges "
        f"| gzip -9 > {shlex.quote(str(path))}"
    )
    process = await asyncio.create_subprocess_shell(
        command,
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.PIPE,
    )
    _, stderr = await process.communicate()

    if process.returncode != 0 or not path.exists() or path.stat().st_size == 0:
        detail = (stderr or b"").decode("utf-8", "replace")[:300]
        raise RuntimeError(f"pg_dump failed: {detail}")

    snapshots = sorted(BACKUP_DIR.glob("ather_db_*.sql.gz"))
    for old in snapshots[:-5]:
        try:
            old.unlink()
        except OSError:
            pass

    return path


@owner_only
async def cmd_db_backup(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    status = await message.reply_text("🗄 Делаю pg_dump базы…")
    try:
        path = await create_sql_backup()
        with path.open("rb") as handle:
            await message.reply_document(
                document=handle,
                filename=path.name,
                caption=(
                    "🗄 <b>Бэкап базы</b>\n"
                    f"{SEPARATOR}\n"
                    f"📦 {esc(human_bytes(path.stat().st_size))}\n"
                    f"🕒 {datetime.now().strftime('%d.%m.%Y %H:%M')}"
                ),
                parse_mode=ParseMode.HTML,
            )
        await status.delete()
    except Exception as exc:  # noqa: BLE001
        log.warning("pg_dump failed, falling back to JSON backup: %s", exc)
        try:
            summary = await create_backup()
            with Path(summary["path"]).open("rb") as handle:
                await message.reply_document(
                    document=handle,
                    filename=Path(summary["path"]).name,
                    caption=(
                        "💾 <b>JSON-бэкап (pg_dump недоступен)</b>\n"
                        f"{SEPARATOR}\n"
                        f"<i>{esc(exc)}</i>\n"
                        f"📄 {summary['rows']} строк · {summary['size_human']}"
                    ),
                    parse_mode=ParseMode.HTML,
                )
            await status.delete()
        except Exception as inner:  # noqa: BLE001
            log.exception("json backup failed")
            await status.edit_text(f"❌ Бэкап не удался: {esc(inner)}")


async def server_status_text() -> str:
    lines = [get_stats_text()]
    lines.append(SEPARATOR)
    lines.append("🧩 <b>Сервисы</b>")

    try:
        process = await asyncio.create_subprocess_exec(
            "docker", "ps", "--format", "{{.Names}}: {{.Status}}",
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        stdout, _ = await asyncio.wait_for(process.communicate(), timeout=10)
        names = (stdout or b"").decode("utf-8", "replace").strip()
        lines.append(f"<code>{esc(names or 'контейнеров нет')}</code>")
    except Exception:  # noqa: BLE001
        lines.append("<i>docker недоступен</i>")

    lines.append(
        "🛠 Сборка релизов: "
        + ("<b>доступна</b>" if shutil.which("flutter") else "<b>только через APK</b>")
    )
    lines.append(
        "🗄 pg_dump: " + ("<b>настроен</b>" if SUPABASE_DB_URL else "<b>нет DB URL</b>")
    )

    return "\n".join(lines)


def server_keyboard() -> InlineKeyboardMarkup:
    rows = [
        [InlineKeyboardButton("🔄 Рестарт Supabase", callback_data="srv:restart")],
        [InlineKeyboardButton("🔄 Обновить", callback_data="srv:refresh")],
    ]
    return InlineKeyboardMarkup(rows)


@staff_only
async def cmd_server(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return
    await message.reply_text(
        await server_status_text(),
        parse_mode=ParseMode.HTML,
        reply_markup=server_keyboard(),
    )


async def on_server_button(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    query = update.callback_query
    if not query:
        return

    if not is_owner(update.effective_user.id if update.effective_user else None):
        await query.answer("⛔ Только владелец", show_alert=True)
        return

    if query.data == "srv:refresh":
        await query.answer("Обновляю…")
        await _safe_edit(query, await server_status_text(), server_keyboard())
        return

    if query.data == "srv:restart":
        if not SUPABASE_COMPOSE_DIR:
            await query.answer(
                "Supabase — облачный проект. Локального docker compose нет, "
                "поэтому перезапуск недоступен.",
                show_alert=True,
            )
            return

        await query.answer("Перезапускаю…")
        try:
            process = await asyncio.create_subprocess_exec(
                "docker", "compose", "restart",
                cwd=SUPABASE_COMPOSE_DIR,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.STDOUT,
            )
            output, _ = await asyncio.wait_for(process.communicate(), timeout=180)
            tail = (output or b"").decode("utf-8", "replace")[-600:]
            await _safe_edit(
                query,
                f"🔄 <b>Рестарт Supabase</b>\n{SEPARATOR}\n<pre>{esc(tail)}</pre>",
                server_keyboard(),
            )
        except Exception as exc:  # noqa: BLE001
            await query.answer(f"Ошибка: {exc}", show_alert=True)
        return


# ─────────────────────────────────────────────────────────────────────────────
# Release upload via Telegram document + menu buttons
# ─────────────────────────────────────────────────────────────────────────────
# ─────────────────────────────────────────────────────────────────────────────
# Extra operational commands: health, version, find, flags, reports, menu
# ─────────────────────────────────────────────────────────────────────────────
async def measure_supabase() -> tuple[bool, int]:
    started = time.perf_counter()
    try:
        await sb_request("GET", "profiles", params={"select": "id", "limit": "1"})
        return True, int((time.perf_counter() - started) * 1000)
    except Exception:  # noqa: BLE001
        return False, int((time.perf_counter() - started) * 1000)


async def health_text() -> str:
    db_ok, db_ms = await measure_supabase()
    cpu = psutil.cpu_percent(interval=0.2)
    memory = psutil.virtual_memory()
    root = shutil.disk_usage("/")

    heartbeat: dict | None = None
    try:
        rows = await sb_request(
            "GET",
            "bot_heartbeat",
            params={"select": "version,last_seen", "id": "eq.1"},
        )
        if isinstance(rows, list) and rows:
            heartbeat = rows[0]
    except Exception:  # noqa: BLE001
        pass

    age = "—"
    if heartbeat and heartbeat.get("last_seen"):
        try:
            seen = datetime.fromisoformat(
                str(heartbeat["last_seen"]).replace("Z", "+00:00")
            )
            age = f"{int((datetime.now(timezone.utc) - seen).total_seconds())} с"
        except ValueError:
            pass

    lines = [
        "🩺 <b>HEALTH CHECK</b>",
        SEPARATOR,
        f"{'✅' if db_ok else '❌'} Supabase: <b>{db_ms} ms</b>",
        f"🖥 CPU: <b>{cpu:.1f}%</b>",
        f"🧠 RAM: <b>{memory.percent:.1f}%</b>",
        f"💽 Диск: <b>{root.used / root.total * 100:.1f}%</b>",
        SEPARATOR,
        f"🤖 Бот: <b>v{BOT_VERSION}</b> · heartbeat: "
        f"{esc(heartbeat.get('version') if heartbeat else '—')} ({esc(age)} назад)",
        f"🕒 {datetime.now().strftime('%d.%m.%Y %H:%M')}",
    ]
    return "\n".join(lines)


async def version_text() -> str:
    heartbeat_version = "—"
    try:
        rows = await sb_request(
            "GET", "bot_heartbeat", params={"select": "version", "id": "eq.1"}
        )
        if isinstance(rows, list) and rows:
            heartbeat_version = str(rows[0].get("version") or "—")
    except Exception:  # noqa: BLE001
        pass

    release = None
    try:
        release = await latest_release(False)
    except Exception:  # noqa: BLE001
        pass

    release_line = "нет релизов"
    if release:
        release_line = (
            f"v{esc(release.get('version'))} · "
            f"{esc(fmt_ts(release.get('created_at')))}"
        )

    return "\n".join([
        "ℹ️ <b>ВЕРСИИ</b>",
        SEPARATOR,
        f"🤖 Серверный бот: <b>v{BOT_VERSION}</b>",
        f"🖥 Heartbeat: <b>{esc(heartbeat_version)}</b>",
        f"📦 Последний релиз: <b>{release_line}</b>",
        f"🐍 Python: <code>{platform.python_version()}</code>",
        f"📚 PTB: <code>{telegram.__version__}</code>",
        SEPARATOR,
        f"🕒 {datetime.now().strftime('%d.%m.%Y %H:%M')}",
    ])


@staff_only
async def cmd_health(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if message:
        await message.reply_text(
            await health_text(),
            parse_mode=ParseMode.HTML,
            reply_markup=MENU_BUTTONS,
        )


@staff_only
async def cmd_version(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if message:
        await message.reply_text(await version_text(), parse_mode=ParseMode.HTML)


@staff_only
async def cmd_whoami(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    user = update.effective_user
    if not message or not user:
        return

    if is_owner(user.id):
        role = "👑 Владелец"
    elif await is_staff(user.id):
        role = "🛡 Администратор бота"
    else:
        role = "👤 Без доступа"

    await message.reply_text(
        "\n".join([
            "🪪 <b>КТО Я</b>",
            SEPARATOR,
            f"Telegram ID: <code>{user.id}</code>",
            f"Username: @{esc(user.username or '—')}",
            f"Имя: {esc(user.full_name)}",
            f"Роль: <b>{role}</b>",
            f"Chat: <code>{message.chat_id}</code>",
        ]),
        parse_mode=ParseMode.HTML,
    )


@staff_only
async def cmd_menu(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return
    await message.reply_text(
        "🖥 <b>ПАНЕЛЬ УПРАВЛЕНИЯ</b>\n"
        f"{SEPARATOR}\n"
        "Выберите раздел:",
        parse_mode=ParseMode.HTML,
        reply_markup=MENU_BUTTONS,
    )


async def find_profiles(query: str) -> list[dict]:
    clean = query.strip().lstrip("@")
    if not clean:
        return []

    rows = await sb_request(
        "GET",
        "profiles",
        params={
            "select": "id,username,user_number,full_name,avatar_url,telegram_id,is_premium",
            "or": f"(username.ilike.*{clean}*,full_name.ilike.*{clean}*)",
            "limit": "10",
        },
    )
    return rows if isinstance(rows, list) else []


@staff_only
async def cmd_find(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return
    if not context.args:
        await message.reply_text(
            "Использование: <code>/find имя или username</code>",
            parse_mode=ParseMode.HTML,
        )
        return

    query = " ".join(context.args).strip()
    try:
        rows = await find_profiles(query)
    except Exception as exc:  # noqa: BLE001
        await message.reply_text(f"⚠️ Ошибка поиска: {esc(exc)}")
        return

    if not rows:
        await message.reply_text("🔍 Ничего не найдено.")
        return

    lines = [f"🔍 <b>Поиск:</b> {esc(query)}", SEPARATOR]
    buttons = []
    for row in rows:
        name = row.get("username") or row.get("full_name") or row.get("user_number")
        number = row.get("user_number")
        premium = "⭐ " if row.get("is_premium") else ""
        lines.append(
            f"• {premium}<b>{esc(name)}</b> · №{esc(number)} · "
            f"<code>{esc(str(row['id'])[:8])}</code>"
        )
        buttons.append([
            InlineKeyboardButton(
                f"{premium}{name} #{number}",
                callback_data=f"usr:{row['id']}",
            )
        ])

    await message.reply_text(
        "\n".join(lines),
        parse_mode=ParseMode.HTML,
        reply_markup=InlineKeyboardMarkup(buttons) if buttons else None,
    )


@staff_only
async def cmd_flags(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    try:
        rows = await sb_request(
            "GET",
            "feature_flags",
            params={"select": "key,enabled,description", "order": "key.asc"},
        )
    except Exception as exc:  # noqa: BLE001
        await message.reply_text(f"⚠️ Ошибка: {esc(exc)}")
        return

    flags = rows if isinstance(rows, list) else []
    await message.reply_text(
        flags_text(flags),
        parse_mode=ParseMode.HTML,
        reply_markup=flags_keyboard(flags),
        disable_web_page_preview=True,
    )


async def on_flag_button(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    query = update.callback_query
    user = update.effective_user
    if not query:
        return

    if not await is_staff(user.id if user else None):
        await query.answer("⛔ Нет доступа", show_alert=True)
        return

    data = query.data or ""
    if data.startswith("flag:toggle:") and not is_owner(user.id if user else None):
        await query.answer("⛔ Переключать флаги может только владелец", show_alert=True)
        return

    if data.startswith("flag:toggle:"):
        key = data.split(":", 2)[2]
        try:
            rows = await sb_request(
                "GET",
                "feature_flags",
                params={"select": "enabled", "key": f"eq.{key}", "limit": "1"},
            )
            current = bool(rows[0].get("enabled")) if isinstance(rows, list) and rows else False
            await sb_request(
                "PATCH",
                "feature_flags",
                params={"key": f"eq.{key}"},
                json_body={"enabled": not current},
                prefer="return=minimal",
            )
            await query.answer(f"{key}: {'OFF' if current else 'ON'}")
        except Exception as exc:  # noqa: BLE001
            log.exception("flag toggle failed")
            await query.answer(f"Ошибка: {exc}"[:190], show_alert=True)
            return
    else:
        await query.answer("Обновляю…")

    try:
        rows = await sb_request(
            "GET",
            "feature_flags",
            params={
                "select": "key,enabled,description",
                "order": "key.asc",
            },
        )
        flags = rows if isinstance(rows, list) else []
        await _safe_edit(query, flags_text(flags), flags_keyboard(flags))
    except Exception as exc:  # noqa: BLE001
        log.exception("flags render failed")
        await _safe_edit(query, f"⚠️ Ошибка флагов: {esc(exc)}")


@owner_only
async def cmd_flag(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return
    if len(context.args) < 2:
        await message.reply_text(
            "Использование: <code>/flag maintenance_mode on</code>",
            parse_mode=ParseMode.HTML,
        )
        return

    key = context.args[0].strip()
    raw = context.args[1].strip().lower()
    if raw not in ("on", "off", "true", "false", "1", "0"):
        await message.reply_text("Значение: on или off.")
        return
    enabled = raw in ("on", "true", "1")

    try:
        updated = await sb_request(
            "PATCH",
            "feature_flags",
            params={"key": f"eq.{key}"},
            json_body={"enabled": enabled},
            prefer="return=representation",
        )
        if not updated:
            await message.reply_text("❌ Флаг не найден.")
            return
        await message.reply_text(
            f"{'✅' if enabled else '⛔'} <code>{esc(key)}</code> → "
            f"<b>{'ON' if enabled else 'OFF'}</b>",
            parse_mode=ParseMode.HTML,
        )
    except Exception as exc:  # noqa: BLE001
        await message.reply_text(f"⚠️ Ошибка: {esc(exc)}")


async def fetch_reports(status: str = "pending", limit: int = 10) -> list[dict]:
    data = await sb_rpc(
        "admin_list_reports",
        {"p_status": status, "p_limit": limit, "p_offset": 0},
    )
    return data if isinstance(data, list) else []


def reports_text(rows: list[dict], status: str) -> str:
    title = {
        "pending": "Ожидают",
        "resolved": "Решены",
        "rejected": "Отклонены",
        "all": "Все",
    }.get(status, status)

    lines = [f"🚩 <b>Жалобы</b> · {esc(title)}", SEPARATOR]
    if not rows:
        lines.append("<i>пусто</i>")
        return "\n".join(lines)

    for row in rows:
        reporter = row.get("reporter_username") or "—"
        target = row.get("reported_username") or row.get("reported_full_name") or "—"
        reason = (row.get("reason") or "").strip() or "—"
        resolution = row.get("resolution")
        suffix = f" · <b>{esc(resolution)}</b>" if resolution else ""
        lines.append(
            f"• <b>{esc(reason[:80])}</b>\n"
            f"  @{esc(reporter)} → @{esc(target)}{suffix}\n"
            f"  <i>{esc(fmt_ts(row.get('created_at')))}</i>"
        )
    lines.append(SEPARATOR)
    lines.append(f"Всего: <b>{len(rows)}</b>")
    return "\n".join(lines)


@staff_only
async def cmd_reports(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    status = (context.args[0].strip().lower() if context.args else "pending")
    if status not in ("pending", "resolved", "rejected", "all"):
        status = "pending"

    try:
        rows = await fetch_reports(status)
    except Exception as exc:  # noqa: BLE001
        await message.reply_text(f"⚠️ Ошибка: {esc(exc)}")
        return

    await message.reply_text(
        reports_text(rows, status),
        parse_mode=ParseMode.HTML,
        reply_markup=InlineKeyboardMarkup([[
            InlineKeyboardButton("🔄 Обновить", callback_data=f"reports:{status}"),
            InlineKeyboardButton("📥 Pending", callback_data="reports:pending"),
        ]]),
    )


async def on_user_button(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    query = update.callback_query
    user = update.effective_user
    if not query:
        return
    if not await is_staff(user.id if user else None):
        await query.answer("⛔ Нет доступа", show_alert=True)
        return

    user_id = (query.data or "").split(":", 1)[1] if ":" in (query.data or "") else ""
    if not user_id:
        await query.answer("Некорректный ID", show_alert=True)
        return

    await query.answer()
    try:
        rows = await sb_request(
            "GET",
            "profiles",
            params={"select": "*", "id": f"eq.{user_id}", "limit": "1"},
        )
        if not isinstance(rows, list) or not rows:
            await query.message.reply_text("Пользователь не найден.")
            return
        await query.message.reply_text(
            format_profile(rows[0]),
            parse_mode=ParseMode.HTML,
            reply_markup=user_access_keyboard(rows[0]),
        )
    except Exception as exc:  # noqa: BLE001
        await query.message.reply_text(f"⚠️ Ошибка: {esc(exc)}")


async def on_inline_menu(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    query = update.callback_query
    user = update.effective_user
    if not query:
        return

    if not await is_staff(user.id if user else None):
        await query.answer("⛔ Бот доступен только администраторам", show_alert=True)
        return

    data = query.data or ""

    if data == "backup" and not is_owner(user.id if user else None):
        await query.answer("⛔ Бэкап доступен только владельцу", show_alert=True)
        return

    await query.answer()
    message = query.message

    try:
        if data == "backup":
            summary = await create_backup()
            await message.reply_text(
                backup_text(summary),
                parse_mode=ParseMode.HTML,
                reply_markup=MENU_BUTTONS,
            )
        elif data == "stats":
            await message.reply_text(
                get_stats_text(), parse_mode=ParseMode.HTML, reply_markup=MENU_BUTTONS
            )
        elif data == "status":
            await message.reply_text(
                await server_status_text(),
                parse_mode=ParseMode.HTML,
                reply_markup=server_keyboard(),
            )
        elif data == "logs":
            rows = await fetch_moderation_logs(10)
            await message.reply_text(
                logs_text(rows), parse_mode=ParseMode.HTML, reply_markup=MENU_BUTTONS
            )
        elif data == "disk":
            await message.reply_text(
                disk_text(), parse_mode=ParseMode.HTML, reply_markup=MENU_BUTTONS
            )
        elif data in ("last_release", "last_beta"):
            row = await latest_release(is_beta=(data == "last_beta"))
            if row:
                await send_release_card(message, row)
            else:
                await message.reply_text(
                    "📭 Пока нет " + ("бета-версий." if data == "last_beta" else "релизов.")
                )
        elif data == "users":
            metrics = await sb_rpc("admin_metrics")
            await message.reply_text(
                "👥 <b>Пользователи</b>\n"
                f"{SEPARATOR}\n"
                f"Всего: <b>{fmt_int(metrics.get('users_total'))}</b>\n"
                f"Онлайн: <b>{fmt_int(metrics.get('sessions_active'))}</b>",
                parse_mode=ParseMode.HTML,
                reply_markup=MENU_BUTTONS,
            )
        elif data == "reports":
            rows = await fetch_reports("pending")
            await message.reply_text(
                reports_text(rows, "pending"),
                parse_mode=ParseMode.HTML,
                reply_markup=MENU_BUTTONS,
            )
        elif data == "health":
            await message.reply_text(
                await health_text(), parse_mode=ParseMode.HTML, reply_markup=MENU_BUTTONS
            )
        elif data == "version":
            await message.reply_text(
                await version_text(), parse_mode=ParseMode.HTML, reply_markup=MENU_BUTTONS
            )
        elif data.startswith("reports:"):
            status = data.split(":", 1)[1] or "pending"
            rows = await fetch_reports(status)
            await message.reply_text(
                reports_text(rows, status),
                parse_mode=ParseMode.HTML,
                reply_markup=InlineKeyboardMarkup([[
                    InlineKeyboardButton("🔄 Обновить", callback_data=f"reports:{status}"),
                    InlineKeyboardButton("📥 Pending", callback_data="reports:pending"),
                ]]),
            )
    except Exception as exc:  # noqa: BLE001
        log.exception("inline menu action failed: %s", data)
        try:
            await message.reply_text(f"⚠️ Ошибка: {esc(exc)}")
        except Exception:  # noqa: BLE001
            pass


# ─────────────────────────────────────────────────────────────────────────────
# APK release management (/apk, /upload_apk, /send_apk, /notify_update)
# ─────────────────────────────────────────────────────────────────────────────
ARCH_PATTERNS = (
    ("arm64", ("arm64", "arm64-v8a", "aarch64")),
    ("armeabi", ("armeabi", "armeabi-v7a", "v7a")),
    ("x86_64", ("x86_64", "x64")),
    ("universal", ("universal", "app-release", "release")),
)


def detect_arch(file_name: str) -> str:
    name = (file_name or "").lower()
    for arch, needles in ARCH_PATTERNS:
        if any(needle in name for needle in needles):
            return arch
    return "universal"


def apk_local_path(arch: str) -> Path:
    return APK_DIR / f"latest_{arch}.apk"


URL_FIELD = {
    "universal": "apk_universal_url",
    "arm64": "apk_arm64_url",
    "armeabi": "apk_armeabi_url",
    "x86_64": "apk_x86_64_url",
}
URL_KEYS = {
    "universal": "apk_universal_url",
    "arm64": "apk_arm64_url",
    "armeabi": "apk_armeabi_url",
    "x86_64": "apk_x86_64_url",
}


async def upsert_app_version(
    version: str,
    notes: str,
    arch: str,
    url: str,
    size_bytes: int,
    is_beta: bool = False,
) -> dict | None:
    build_number = 1
    parts = re.findall(r"\d+", version)
    if parts:
        build_number = int("".join(parts[:4])[:9]) or 1

    body = {
        "version": version,
        "build_number": build_number,
        "release_notes": notes,
        "changelog": notes,
        "is_beta": is_beta,
        "is_published": True,
        "published_at": datetime.now(timezone.utc).isoformat(),
        "apk_size_bytes": size_bytes,
        "size_bytes": size_bytes,
        "url": url,
        "file_name": f"ather_v{version}_{arch}.apk",
        URL_FIELD[arch]: url,
    }
    inserted = await sb_request(
        "POST",
        "app_versions",
        params={"on_conflict": "version,is_beta"},
        json_body=body,
        prefer="resolution=merge-duplicates,return=representation",
    )
    return inserted[0] if isinstance(inserted, list) and inserted else None


async def upload_apk_to_storage(version: str, arch: str, path: Path) -> str:
    APK_DIR.mkdir(parents=True, exist_ok=True)
    file_name = f"ather_v{version}_{arch}.apk"
    async with httpx.AsyncClient(
        timeout=httpx.Timeout(900.0, connect=30.0)
    ) as client:
        response = await client.post(
            f"{SUPABASE_URL}/storage/v1/object/apk/{file_name}",
            headers={
                "apikey": SERVICE_KEY,
                "Authorization": f"Bearer {SERVICE_KEY}",
                "User-Agent": "ather-bot/1.0 (server)",
                "Content-Type": "application/vnd.android.package-archive",
                "x-upsert": "true",
            },
            content=path.read_bytes(),
        )
    if response.status_code not in (200, 201):
        raise RuntimeError(
            f"Storage {response.status_code}: {response.text[:200]}"
        )
    return f"{SUPABASE_URL}/storage/v1/object/public/apk/{file_name}"


async def latest_version_row() -> dict | None:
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
    if isinstance(rows, list) and rows:
        return rows[0]
    return None


def apk_version_text(row: dict | None) -> str:
    if not row:
        return (
            "📦 <b>APK ЕЩЁ НЕ ОПУБЛИКОВАН</b>\n"
            f"{SEPARATOR}\n"
            "Отправьте боту .apk с подписью <code>3.0.1 | что нового</code>\n"
            "или используйте /upload_apk."
        )

    version = row.get("version") or "—"
    notes = (row.get("release_notes") or row.get("changelog") or "").strip()
    size = human_bytes(row.get("apk_size_bytes") or row.get("size_bytes") or 0)
    mandatory = "да" if row.get("is_mandatory") is True else "нет"

    lines = [
        f"📦 <b>ATHER {esc(version)}</b>",
        SEPARATOR,
        "📝 <b>Что нового:</b>",
        esc(notes or "без описания"),
        "",
        "📥 <b>Сборки:</b>",
    ]
    for arch in ("universal", "arm64", "armeabi", "x86_64"):
        url = row.get(URL_FIELD[arch])
        arch_size = row.get(f"apk_{arch}_size_bytes")
        if url:
            detail = esc(human_bytes(arch_size)) if arch_size else "✅ есть"
        else:
            detail = "—"
        lines.append(f"• <code>{arch}</code> — {detail}")
    lines += [
        SEPARATOR,
        f"📥 Размер: <b>{esc(size)}</b>",
        f"🔒 Обязательное: <b>{mandatory}</b>",
        f"🕐 Опубликовано: <i>{esc(fmt_ts(row.get('published_at') or row.get('created_at')))}</i>",
    ]
    return "\n".join(lines)


def apk_keyboard(row: dict | None) -> InlineKeyboardMarkup:
    buttons: list[list[InlineKeyboardButton]] = []
    if row:
        buttons.append([
            InlineKeyboardButton(
                "📥 Отправить universal", callback_data="apk:send:universal"
            )
        ])
        for arch in ("arm64", "armeabi", "x86_64"):
            if row.get(URL_FIELD[arch]):
                buttons.append([
                    InlineKeyboardButton(
                        f"📥 {arch}", callback_data=f"apk:send:{arch}"[:64]
                    )
                ])
        buttons.append([
            InlineKeyboardButton("🔔 Уведомить всех", callback_data="apk:notify"),
            InlineKeyboardButton("🔄 Обновить", callback_data="apk:refresh"),
        ])
        buttons.append([
            InlineKeyboardButton(
                "🚀 Опубликовать", callback_data="apk:publish"
            ),
        ])
    else:
        buttons.append([
            InlineKeyboardButton("🔄 Обновить", callback_data="apk:refresh")
        ])
    return InlineKeyboardMarkup(buttons)


@staff_only
async def cmd_apk(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return
    try:
        row = await latest_version_row()
    except Exception as exc:  # noqa: BLE001
        await message.reply_text(f"⚠️ Ошибка БД: {esc(exc)}")
        return
    await message.reply_text(
        apk_version_text(row),
        parse_mode=ParseMode.HTML,
        reply_markup=apk_keyboard(row),
        disable_web_page_preview=True,
    )


async def apk_text(arch: str) -> str:
    path = apk_local_path(arch)
    if not path.exists():
        return (
            f"📦 <b>APK · {esc(arch)}</b>\n{SEPARATOR}\n"
            "<i>файл не загружен</i>"
        )
    size = human_bytes(path.stat().st_size)
    return (
        f"📦 <b>APK · {esc(arch)}</b>\n{SEPARATOR}\n"
        f"📥 Размер: <b>{esc(size)}</b>\n"
        f"🕐 Файл: <code>{esc(path.name)}</code>"
    )


async def fetch_apk_file(arch: str) -> Path | None:
    """Returns a local APK path, downloading it from Storage if missing."""
    path = apk_local_path(arch)
    if path.exists() and path.stat().st_size > 0:
        return path

    row = None
    try:
        row = await latest_version_row()
    except Exception:  # noqa: BLE001
        row = None
    if not row:
        return None

    url = row.get(URL_FIELD.get(arch, "")) or row.get("url") or row.get("apk_arm64_url")
    if not url:
        return None

    APK_DIR.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".part")
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(900.0, connect=30.0)) as client:
            async with client.stream(
                "GET", str(url), headers={"User-Agent": "ather-bot/1.0 (server)"}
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


async def send_local_apk(message, arch: str) -> bool:
    path = await fetch_apk_file(arch)
    if not path:
        await message.reply_text(
            f"❌ APK <code>{esc(arch)}</code> не найден ни локально, ни в Storage.",
            parse_mode=ParseMode.HTML,
        )
        return False
    if path.stat().st_size > 49 * 1024 * 1024:
        row = None
        try:
            row = await latest_version_row()
        except Exception:  # noqa: BLE001
            row = None
        url = (row or {}).get(URL_FIELD.get(arch, "")) or (row or {}).get("url") or ""
        await message.reply_text(
            f"📦 <b>APK · {esc(arch)}</b>\n{SEPARATOR}\n"
            f"📥 {esc(human_bytes(path.stat().st_size))} — больше лимита Telegram (50 МБ).\n"
            f"🔗 <a href=\"{esc(url)}\">Скачать по ссылке</a>",
            parse_mode=ParseMode.HTML,
            disable_web_page_preview=True,
        )
        return True
    with path.open("rb") as handle:
        version = ""
        try:
            row = await latest_version_row()
            version = str((row or {}).get("version") or "")
        except Exception:  # noqa: BLE001
            version = ""
        await message.reply_document(
            document=handle,
            filename=f"ather_{version or 'latest'}_{arch}.apk",
            caption=await apk_text(arch),
            parse_mode=ParseMode.HTML,
        )
    return True


@owner_only
async def cmd_upload_apk(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return
    await message.reply_text(
        "📤 <b>Загрузка APK</b>\n"
        f"{SEPARATOR}\n"
        "Отправьте файл .apk с подписью:\n"
        "<code>3.0.1 | что нового</code>\n\n"
        "Архитектура определяется по имени файла:\n"
        "• app-arm64-v8a-release.apk → arm64\n"
        "• app-armeabi-v7a-release.apk → armeabi\n"
        "• app-x86_64-release.apk → x86_64\n"
        "• app-release.apk → universal",
        parse_mode=ParseMode.HTML,
    )


@owner_only
async def cmd_send_apk(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return
    arch = (context.args[0].strip().lower() if context.args else "").lstrip("v")
    if arch in ("latest", ""):
        available = [a for a in ("universal", "arm64", "armeabi", "x86_64") if apk_local_path(a).exists()]
        arch = available[0] if available else "universal"
    if arch not in URL_FIELD:
        arch = "universal"
    await send_local_apk(message, arch)


async def notify_users_about_update(
    version: str, notes: str, row: dict | None = None
) -> dict:
    if not USER_BOT_TOKEN:
        raise RuntimeError("TELEGRAM_USER_BOT_TOKEN не задан в .env")

    url = ""
    if row:
        url = str(
            row.get("apk_universal_url")
            or row.get("url")
            or ""
        )
    if not url:
        url = f"{SUPABASE_URL}/storage/v1/object/public/apk/ather_v{version}_universal.apk"

    rows = await sb_request(
        "GET",
        "profiles",
        params={"select": "telegram_id", "telegram_id": "not.is.null", "limit": "5000"},
    )
    recipients = [
        int(r["telegram_id"])
        for r in (rows if isinstance(rows, list) else [])
        if str(r.get("telegram_id", "")).lstrip("-").isdigit()
    ]

    text = "\n".join([
        f"✨ <b>Доступно обновление Ather {esc(version)}</b>",
        SEPARATOR,
        f"📝 {esc(notes or 'Новые фичи и исправления')}",
        SEPARATOR,
        f'📱 <a href="{esc(APP_DEEPLINK)}">Открыть приложение</a>',
        "Откройте бота и отправьте /get_apk, чтобы скачать.",
    ])
    keyboard = {
        "inline_keyboard": [
            [{"text": "📥 Скачать APK", "url": url}],
        ]
    }

    sent = 0
    async with httpx.AsyncClient(timeout=httpx.Timeout(30.0, connect=15.0)) as client:
        for telegram_id in recipients:
            try:
                response = await client.post(
                    f"{API_BASE}{USER_BOT_TOKEN}/sendMessage",
                    json={
                        "chat_id": telegram_id,
                        "text": text,
                        "parse_mode": "HTML",
                        "reply_markup": keyboard,
                        "disable_web_page_preview": False,
                    },
                )
                if response.status_code == 200:
                    sent += 1
            except Exception:  # noqa: BLE001
                log.warning("notify %s failed", telegram_id, exc_info=True)

    return {"sent": sent, "total": len(recipients), "url": url}


@owner_only
async def cmd_notify_update(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return
    if not context.args:
        await message.reply_text(
            "Использование: <code>/notify_update 3.0.1 \"Что нового\"</code>",
            parse_mode=ParseMode.HTML,
        )
        return

    version = context.args[0].strip().lstrip("vV")
    notes = " ".join(context.args[1:]).strip().strip('"').strip("«»")
    status = await message.reply_text("📣 Рассылаю уведомление…")

    row = None
    try:
        row = await latest_version_row()
    except Exception:  # noqa: BLE001
        row = None

    try:
        result = await notify_users_about_update(version, notes, row)
    except Exception as exc:  # noqa: BLE001
        log.exception("notify_update failed")
        await status.edit_text(f"❌ Рассылка не удалась: {esc(exc)}")
        return

    await status.edit_text(
        "✅ <b>Уведомление отправлено</b>\n"
        f"{SEPARATOR}\n"
        f"📦 Версия: <b>{esc(version)}</b>\n"
        f"👥 Доставлено: <b>{result['sent']}</b> из {result['total']}\n"
        f"🔗 {esc(result['url'])}",
        parse_mode=ParseMode.HTML,
        disable_web_page_preview=True,
    )


# ─────────────────────────────────────────────────────────────────────────────
# APK callbacks
# ─────────────────────────────────────────────────────────────────────────────
async def on_apk_button(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    query = update.callback_query
    user = update.effective_user
    if not query:
        return

    if not await is_staff(user.id if user else None):
        await query.answer("⛔ Нет доступа", show_alert=True)
        return

    data = query.data or ""
    is_admin_owner = is_owner(user.id if user else None)

    if data.startswith("apk:send:"):
        arch = data.split(":")[2]
        await query.answer(f"Отправляю {arch}…")
        try:
            await send_local_apk(query.message, arch)
        except Exception as exc:  # noqa: BLE001
            await query.message.reply_text(f"❌ {esc(exc)}")
        return

    if data == "apk:notify":
        if not is_admin_owner:
            await query.answer("⛔ Только владелец", show_alert=True)
            return
        await query.answer("Рассылаю…")
        row = await latest_version_row()
        if not row:
            await query.message.reply_text("📦 Нет опубликованной версии.")
            return
        version = str(row.get("version") or "")
        notes = str(row.get("release_notes") or row.get("changelog") or "")
        result = await notify_users_about_update(version, notes, row)
        await query.message.reply_text(
            f"✅ Отправлено <b>{result['sent']}</b> из {result['total']}",
            parse_mode=ParseMode.HTML,
        )
        return

    if data == "apk:publish" and not is_admin_owner:
        await query.answer("⛔ Только владелец", show_alert=True)
        return

    await query.answer("Обновляю…")
    row = await latest_version_row()
    await _safe_edit(query, apk_version_text(row), apk_keyboard(row))


# ─────────────────────────────────────────────────────────────────────────────
# Backups: last / list
# ─────────────────────────────────────────────────────────────────────────────
def backup_files(limit: int = 10) -> list[Path]:
    if not BACKUP_DIR.exists():
        return []
    return sorted(
        BACKUP_DIR.glob("ather_backup_*.json.gz"),
        key=lambda p: p.stat().st_mtime,
        reverse=True,
    )[:limit]


def backup_keyboard() -> InlineKeyboardMarkup:
    return InlineKeyboardMarkup([
        [
            InlineKeyboardButton("📂 Список бэкапов", callback_data="bkp:list"),
            InlineKeyboardButton("💾 Сделать новый", callback_data="bkp:new"),
        ],
    ])


def backup_list_text() -> str:
    files = backup_files(10)
    lines = ["📂 <b>БЭКАПЫ</b>", SEPARATOR]
    if not files:
        lines.append("<i>бэкапов нет</i>")
        return "\n".join(lines)
    for index, path in enumerate(files, start=1):
        stamp = datetime.fromtimestamp(path.stat().st_mtime)
        lines.append(
            f"{index}. <code>{esc(path.name)}</code>\n"
            f"   <i>{human_bytes(path.stat().st_size)} · "
            f"{stamp.strftime('%d.%m %H:%M')}</i>"
        )
    lines.append(SEPARATOR)
    lines.append(f"Всего: <b>{len(files)}</b>")
    return "\n".join(lines)


def backup_list_keyboard() -> InlineKeyboardMarkup:
    buttons = []
    for index, path in enumerate(backup_files(5), start=1):
        buttons.append([
            InlineKeyboardButton(
                f"📥 #{index} {path.name[-20:]}",
                callback_data=f"bkp:get:{path.name}"[:64],
            )
        ])
    buttons.append([
        InlineKeyboardButton("💾 Сделать новый", callback_data="bkp:new")
    ])
    return InlineKeyboardMarkup(buttons)


@owner_only
async def cmd_last_backup(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return
    files = backup_files(1)
    if not files:
        await message.reply_text("📂 Бэкапов пока нет. Сделайте /backup.")
        return
    path = files[0]
    with path.open("rb") as handle:
        await message.reply_document(
            document=handle,
            filename=path.name,
            caption=(
                "💾 <b>Последний бэкап</b>\n"
                f"{SEPARATOR}\n"
                f"📁 <code>{esc(path.name)}</code>\n"
                f"📦 {esc(human_bytes(path.stat().st_size))}"
            ),
            parse_mode=ParseMode.HTML,
        )


@owner_only
async def cmd_backup_list(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return
    await message.reply_text(
        backup_list_text(),
        parse_mode=ParseMode.HTML,
        reply_markup=backup_list_keyboard(),
    )


async def on_backup_button(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    query = update.callback_query
    user = update.effective_user
    if not query:
        return
    if not is_owner(user.id if user else None):
        await query.answer("⛔ Только владелец", show_alert=True)
        return

    data = query.data or ""

    if data == "bkp:new":
        await query.answer("Готовлю бэкап…")
        try:
            summary = await create_backup()
            with Path(summary["path"]).open("rb") as handle:
                await query.message.reply_document(
                    document=handle,
                    filename=Path(summary["path"]).name,
                    caption=backup_text(summary),
                    parse_mode=ParseMode.HTML,
                )
        except Exception as exc:  # noqa: BLE001
            log.exception("backup button failed")
            await query.message.reply_text(f"❌ Бэкап не удался: {esc(exc)}")
        return

    if data.startswith("bkp:get:"):
        name = data.split(":", 2)[2]
        path = BACKUP_DIR / name
        if not path.exists():
            await query.answer("Файл не найден", show_alert=True)
            return
        await query.answer("Отправляю…")
        with path.open("rb") as handle:
            await query.message.reply_document(
                document=handle,
                filename=path.name,
                caption=f"💾 <code>{esc(path.name)}</code>",
                parse_mode=ParseMode.HTML,
            )
        return

    await query.answer("Обновляю…")
    await _safe_edit(
        query, backup_list_text(), backup_list_keyboard()
    )


async def download_telegram_file(file_id: str, dest: Path) -> None:
    """Скачивает файл из Telegram через Edge-прокси (сервер не видит api.telegram.org)."""
    headers = {
        "apikey": SERVICE_KEY,
        "Authorization": f"Bearer {SERVICE_KEY}",
        "User-Agent": "ather-bot/1.0 (server)",
        "Content-Type": "application/json",
    }
    async with httpx.AsyncClient(
        timeout=httpx.Timeout(900.0, connect=30.0)
    ) as client:
        async with client.stream(
            "POST",
            f"{SUPABASE_URL}/functions/v1/telegram-file",
            headers=headers,
            json={"file_id": file_id, "bot": "admin"},
        ) as response:
            if response.status_code != 200:
                detail = (await response.aread())[:300].decode("utf-8", "replace")
                raise RuntimeError(
                    f"telegram-file {response.status_code}: {detail}"
                )

            with dest.open("wb") as handle:
                async for chunk in response.aiter_bytes(256 * 1024):
                    handle.write(chunk)

    if not dest.exists() or dest.stat().st_size == 0:
        raise RuntimeError("скачанный файл пуст")


async def on_document(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    user = update.effective_user
    document = message.document if message else None
    if not message or not document or not user:
        return

    if not is_owner(user.id):
        await message.reply_text("⛔ Публиковать релизы может только владелец.")
        return

    file_name = (document.file_name or "").lower()
    if not file_name.endswith(".apk"):
        return

    caption = (message.caption or "").strip()
    if document.file_size and document.file_size > 20 * 1024 * 1024:
        await message.reply_text(
            "❌ Telegram отдаёт ботам файлы только до 20 МБ, а этот APK больше.\n\n"
            "Варианты:\n"
            "1. Соберите <code>flutter build apk --release --split-per-abi</code> "
            "и пришлите меньший APK.\n"
            "2. Запустите <code>build_and_notify.sh 3.0.2 \"...\"</code> на машине "
            "разработчика — он загрузит файл напрямую в Supabase.",
            parse_mode=ParseMode.HTML,
        )
        return

    match = re.match(
        r"^\s*v?(\d+\.\d+\.\d+)\s*(?:[|,\-–—]\s*)?(.*)$",
        caption,
        re.DOTALL,
    )
    if not match:
        await message.reply_text(
            "📎 Похоже, это APK. Подпишите его так:\n"
            "<code>3.0.2 | Что нового в релизе</code>\n"
            "Добавьте слово <code>beta</code>, если это бета.",
            parse_mode=ParseMode.HTML,
        )
        return

    version = match.group(1)
    changelog = match.group(2).strip()
    is_beta = bool(re.search(r"\bbeta\b", changelog, re.IGNORECASE))
    changelog = re.sub(r"\bbeta\b", "", changelog, flags=re.IGNORECASE).strip(" -|") or "Новые фичи и исправления"

    arch = detect_arch(document.file_name or "")
    APK_DIR.mkdir(parents=True, exist_ok=True)
    target = apk_local_path(arch)

    status = await message.reply_text(
        f"📥 Скачиваю APK ({esc(arch)})…", parse_mode=ParseMode.HTML
    )
    try:
        await download_telegram_file(document.file_id, target)
    except Exception as exc:  # noqa: BLE001
        log.exception("download apk failed")
        await status.edit_text(f"❌ Не удалось скачать файл: {esc(exc)}")
        return

    size_bytes = target.stat().st_size
    await status.edit_text("☁️ Загружаю в Supabase Storage…", parse_mode=ParseMode.HTML)
    try:
        url = await upload_apk_to_storage(version, arch, target)
        row = await upsert_app_version(
            version, changelog, arch, url, size_bytes, is_beta
        )
    except Exception as exc:  # noqa: BLE001
        log.exception("publish release failed")
        await status.edit_text(f"❌ Публикация не удалась: {esc(exc)}")
        return

    await status.edit_text(
        "✅ <b>APK ЗАГРУЖЕН</b>\n"
        f"{SEPARATOR}\n"
        f"📦 Версия: <b>v{esc(version)}</b>{' (Beta)' if is_beta else ''}\n"
        f"🏗 Архитектура: <code>{esc(arch)}</code>\n"
        f"📥 Размер: <b>{esc(human_bytes(size_bytes))}</b>\n"
        f"📁 <code>{esc(target.name)}</code>\n"
        f"🔗 <a href=\"{esc(url)}\">Ссылка</a>\n"
        f"🆔 <code>{esc((row or {}).get('id'))}</code>",
        parse_mode=ParseMode.HTML,
        reply_markup=InlineKeyboardMarkup([
            [
                InlineKeyboardButton("📦 Карточка версии", callback_data="apk:refresh"),
                InlineKeyboardButton("🔔 Уведомить всех", callback_data="apk:notify"),
            ],
        ]),
    )

    # Автоматически дублируем файл владельцу.
    await send_local_apk(message, arch)


async def on_menu_button(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    user = update.effective_user
    if not message or not user:
        return

    text = (message.text or "").strip()

    # Собираем карту в рантайме: все обработчики уже определены к этому моменту.
    menu = {
        "📦 Последний релиз": cmd_release,
        "🧪 Последняя бета": cmd_beta,
        "🗄 Бэкап БД": cmd_db_backup,
        "📊 Статистика": cmd_dashboard,
        "⚙️ Статус сервера": cmd_server,
        "📜 Логи": cmd_logs,
        "💽 Диск": cmd_disk,
        "🚩 Жалобы": cmd_reports,
        "🩺 Health": cmd_health,
        "🖥 Панель": cmd_menu,
    }

    if text == "👥 Пользователи":
        if not await is_staff(user.id):
            await message.reply_text("⛔ Бот доступен только администраторам Ather.")
            return
        try:
            metrics = await sb_rpc("admin_metrics")
            total = metrics.get("users_total") if isinstance(metrics, dict) else "—"
            online = metrics.get("sessions_active") if isinstance(metrics, dict) else "—"
            await message.reply_text(
                "👥 <b>Пользователи</b>\n"
                f"{SEPARATOR}\n"
                f"Всего: <b>{fmt_int(total)}</b>\n"
                f"Онлайн (10 мин): <b>{fmt_int(online)}</b>",
                parse_mode=ParseMode.HTML,
            )
        except Exception as exc:  # noqa: BLE001
            await message.reply_text(f"⚠️ Ошибка: {esc(exc)}")
        return

    handler = menu.get(text)
    if not handler:
        return

    if not await is_staff(user.id):
        await message.reply_text(
            "⛔ Бот доступен только администраторам Ather.",
            parse_mode=ParseMode.HTML,
        )
        return

    await handler(update, context)


async def create_backup(version: str = "") -> dict:
    """JSON.gz snapshot of critical tables named ather_backup_<version>_<date>."""
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")

    if not version:
        try:
            row = await latest_version_row()
            version = str((row or {}).get("version") or "unreleased")
        except Exception:  # noqa: BLE001
            version = "unreleased"

    safe_version = re.sub(r"[^\w\.\-]", "_", version) or "unreleased"
    path = BACKUP_DIR / f"ather_backup_{safe_version}_{stamp}.json.gz"

    payload: dict = {
        "exported_at": datetime.now(timezone.utc).isoformat(),
        "supabase_url": SUPABASE_URL,
        "tables": {},
    }
    errors: list[str] = []
    total_rows = 0

    for table in BACKUP_TABLES:
        try:
            rows = await fetch_all(table)
            payload["tables"][table] = rows
            total_rows += len(rows)
        except Exception as exc:  # noqa: BLE001
            log.exception("backup table failed: %s", table)
            payload["tables"][table] = {"error": str(exc)}
            errors.append(table)

    with gzip.open(path, "wt", encoding="utf-8") as handle:
        json.dump(payload, handle, ensure_ascii=False, separators=(",", ":"))

    # Keep only the newest snapshots.
    snapshots = sorted(
        BACKUP_DIR.glob("ather_backup_*.json.gz"),
        key=lambda p: p.stat().st_mtime,
        reverse=True,
    )
    for old in snapshots[MAX_BACKUPS:]:
        try:
            old.unlink()
        except OSError:
            log.warning("could not remove old backup %s", old)

    size_bytes = path.stat().st_size
    return {
        "path": str(path),
        "size_bytes": size_bytes,
        "size_human": human_bytes(size_bytes),
        "rows": total_rows,
        "tables_total": len(BACKUP_TABLES),
        "tables_ok": len(BACKUP_TABLES) - len(errors),
        "errors": errors,
    }


@owner_only
async def cmd_backup(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    status = await message.reply_text("💾 Готовлю бэкап…", parse_mode=ParseMode.HTML)
    try:
        summary = await create_backup()
    except Exception as exc:  # noqa: BLE001
        log.exception("backup failed")
        await status.edit_text(f"❌ Не удалось записать бэкап: {esc(exc)}")
        return

    path = Path(summary["path"])
    try:
        with path.open("rb") as handle:
            await message.reply_document(
                document=handle,
                filename=path.name,
                caption=backup_text(summary)
                + f"\n{SEPARATOR}\n📁 <code>{esc(path.name)}</code>",
                parse_mode=ParseMode.HTML,
                reply_markup=backup_keyboard(),
            )
        await status.delete()
    except Exception:  # noqa: BLE001
        log.warning("send backup failed", exc_info=True)
        await status.edit_text(
            backup_text(summary),
            parse_mode=ParseMode.HTML,
            reply_markup=backup_keyboard(),
        )



@staff_only
async def cmd_link(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    user = update.effective_user
    if not message or not user:
        return

    if not context.args:
        await message.reply_text(
            "Использование: <code>/link ВАШ_НОМЕР</code>\n"
            "Номер профиля есть в приложении.",
            parse_mode=ParseMode.HTML,
        )
        return

    code = context.args[0].strip()
    try:
        profile = await find_profile(code)
    except Exception as exc:  # noqa: BLE001
        log.exception("link lookup failed")
        await message.reply_text(f"Ошибка поиска профиля: {exc}")
        return

    if not profile:
        await message.reply_text("Профиль с таким номером не найден.")
        return

    current = profile.get("telegram_id")
    if current is not None and int(current) != user.id:
        await message.reply_text(
            "К этому профилю уже привязан другой Telegram. "
            "Обратитесь к администратору."
        )
        return

    try:
        await sb_request(
            "PATCH",
            "profiles",
            params={"id": f"eq.{profile['id']}"},
            json_body={
                "telegram_id": user.id,
                "telegram_username": user.username,
            },
        )
    except Exception as exc:  # noqa: BLE001
        log.exception("link update failed")
        await message.reply_text(f"Не удалось привязать: {exc}")
        return

    await message.reply_text(
        f"✅ Telegram привязан к профилю "
        f"<b>{esc(profile.get('username') or profile.get('user_number'))}</b>.",
        parse_mode=ParseMode.HTML,
    )


@staff_only
async def cmd_user(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    if not context.args:
        await message.reply_text(
            "Использование: <code>/user id|номер|username</code>",
            parse_mode=ParseMode.HTML,
        )
        return

    query = " ".join(context.args).strip()
    try:
        profile = await find_profile(query)
    except Exception as exc:  # noqa: BLE001
        log.exception("user lookup failed")
        await message.reply_text(f"Ошибка поиска: {exc}")
        return

    if not profile:
        await message.reply_text("Пользователь не найден.")
        return

    await message.reply_text(
        format_profile(profile),
        parse_mode=ParseMode.HTML,
        reply_markup=user_access_keyboard(profile),
    )


async def fetch_moderation_logs(limit: int = 10) -> list:
    rows = await sb_request(
        "GET",
        "moderation_log",
        params={
            "select": "id,action,target_user,target_id,moderator_id,actor_id,created_at",
            "order": "created_at.desc",
            "limit": str(max(1, min(limit, 50))),
        },
    )
    return rows if isinstance(rows, list) else []


@staff_only
async def cmd_logs(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    try:
        rows = await fetch_moderation_logs(10)
    except Exception as exc:  # noqa: BLE001
        log.exception("logs failed")
        await message.reply_text(
            f"⚠️ Не удалось загрузить лог: {esc(exc)}",
            parse_mode=ParseMode.HTML,
        )
        return

    await message.reply_text(
        logs_text(rows),
        parse_mode=ParseMode.HTML,
        reply_markup=back_keyboard(),
    )


async def _safe_edit(query, text: str, markup=None) -> None:
    try:
        await query.edit_message_text(
            text, parse_mode=ParseMode.HTML, reply_markup=markup
        )
    except Exception:  # noqa: BLE001
        # "message is not modified" is expected on repeated refreshes.
        log.warning("edit_message_text failed", exc_info=True)


async def on_dashboard_button(
    update: Update, context: ContextTypes.DEFAULT_TYPE
) -> None:
    query = update.callback_query
    if not query:
        return

    user = update.effective_user
    if not await is_staff(user.id if user else None):
        await query.answer("⛔ Доступ только для администраторов", show_alert=True)
        return

    if (query.data or "") == "dash:backup" and not is_owner(
        user.id if user else None
    ):
        await query.answer("⛔ Бэкап доступен только владельцу", show_alert=True)
        return

    await query.answer()
    data = query.data or ""

    if data == "dash:backup":
        await _safe_edit(query, f"💾 <b>Готовлю бэкап…</b>\n{SEPARATOR}")
        try:
            summary = await create_backup()
            await _safe_edit(query, backup_text(summary), dashboard_keyboard())
        except Exception as exc:  # noqa: BLE001
            log.exception("dashboard backup failed")
            await _safe_edit(
                query,
                f"⚠️ <b>Бэкап не удался</b>\n{SEPARATOR}\n<code>{esc(exc)}</code>",
                dashboard_keyboard(),
            )
        return

    if data == "dash:server":
        await _safe_edit(query, await server_status_text(), server_keyboard())
        return

    if data == "dash:docker":
        await _safe_edit(query, await docker_text(), dashboard_keyboard())
        return

    if data == "dash:logs":
        try:
            rows = await fetch_moderation_logs(10)
            await _safe_edit(query, logs_text(rows), back_keyboard())
        except Exception as exc:  # noqa: BLE001
            log.exception("dashboard logs failed")
            await _safe_edit(query, f"⚠️ Лог недоступен: {esc(exc)}", back_keyboard())
        return

    if data == "dash:disk":
        await _safe_edit(query, disk_text(), back_keyboard())
        return

    # dash:refresh, dash:back and any unknown value re-render the dashboard.
    try:
        metrics = await sb_rpc("admin_metrics")
        await _safe_edit(query, await dashboard_full_text(metrics), dashboard_keyboard())
    except Exception as exc:  # noqa: BLE001
        log.exception("dashboard refresh failed")
        await _safe_edit(
            query,
            f"⚠️ Метрики недоступны: {esc(exc)}",
            dashboard_keyboard(),
        )


@staff_only
async def cmd_stats(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    await message.reply_text(get_stats_text(), parse_mode=ParseMode.HTML)


@staff_only
async def cmd_disk(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    message = update.effective_message
    if not message:
        return

    await message.reply_text(disk_text(), parse_mode=ParseMode.HTML)


async def send_heartbeat() -> None:
    """Publish bot liveness + server resources for the in-app dashboard."""
    root = shutil.disk_usage("/")
    memory = psutil.virtual_memory()
    now_iso = datetime.now(timezone.utc).isoformat()

    payload = {
        "id": 1,
        "host": socket.gethostname(),
        "version": BOT_VERSION,
        "cpu_percent": round(psutil.cpu_percent(interval=None), 2),
        "ram_percent": round(memory.percent, 2),
        "ram_used_mb": int(memory.used // (1024 * 1024)),
        "ram_total_mb": int(memory.total // (1024 * 1024)),
        "disk_percent": round(root.used / root.total * 100, 2),
        "disk_used_gb": round(root.used / (1024 ** 3), 2),
        "disk_total_gb": round(root.total / (1024 ** 3), 2),
        "uptime_seconds": int(time.time() - psutil.boot_time()),
        "last_seen": now_iso,
    }

    await sb_request(
        "POST",
        "bot_heartbeat",
        json_body=payload,
        prefer="resolution=merge-duplicates,return=minimal",
    )


async def notify_owners(app: Application, text: str) -> None:
    for owner in sorted(OWNER_IDS):
        try:
            await app.bot.send_message(
                chat_id=owner,
                text=text,
                parse_mode=ParseMode.HTML,
            )
        except Exception:  # noqa: BLE001
            log.exception("could not notify owner %s", owner)


async def process_jobs(app: Application) -> None:
    """Run admin jobs requested from the in-app dashboard."""
    claimed = await sb_rpc("claim_admin_jobs", {"p_limit": 3})
    if not isinstance(claimed, list):
        return

    for job in claimed:
        job_id = job.get("id")
        if not job_id:
            continue

        kind = str(job.get("kind") or "")
        log.info("job %s (%s) claimed", job_id, kind)

        try:
            if kind == "backup":
                summary = await create_backup()
                await sb_request(
                    "PATCH",
                    "admin_jobs",
                    params={"id": f"eq.{job_id}"},
                    json_body={
                        "status": "done",
                        "result": summary,
                        "finished_at": datetime.now(timezone.utc).isoformat(),
                    },
                )
                await notify_owners(
                    app,
                    "<b>Бэкап готов (из приложения)</b>\n"
                    f"Файл: <code>{esc(summary['path'])}</code>\n"
                    f"Строк: {summary['rows']} · {summary['size_human']}",
                )
            else:
                raise RuntimeError(f"unsupported job kind: {kind}")
        except Exception as exc:  # noqa: BLE001
            log.exception("job %s failed", job_id)
            try:
                await sb_request(
                    "PATCH",
                    "admin_jobs",
                    params={"id": f"eq.{job_id}"},
                    json_body={
                        "status": "error",
                        "error": str(exc)[:500],
                        "finished_at": datetime.now(timezone.utc).isoformat(),
                    },
                )
            except Exception:  # noqa: BLE001
                log.exception("could not mark job %s failed", job_id)
            await notify_owners(
                app,
                f"⚠️ Задание «{esc(kind)}» не выполнено: {esc(exc)}",
            )


async def background_loop(app: Application) -> None:
    last_heartbeat = 0.0
    while True:
        try:
            await process_jobs(app)

            now = time.monotonic()
            if now - last_heartbeat >= 30:
                await send_heartbeat()
                last_heartbeat = now
        except asyncio.CancelledError:
            raise
        except Exception:  # noqa: BLE001
            log.exception("background loop iteration failed")

        await asyncio.sleep(15)


async def on_post_init(app: Application) -> None:
    # SYS//: перед polling снимаем webhook — иначе getUpdates молча даёт 409
    # и бот «молчит», хотя сообщения доставлены.
    if not WEBHOOK_URL:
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

    app.bot_data["background_task"] = asyncio.create_task(background_loop(app))
    log.info("background worker started (jobs + heartbeat)")


async def on_post_shutdown(app: Application) -> None:
    task = app.bot_data.get("background_task")
    if isinstance(task, asyncio.Task):
        task.cancel()
        try:
            await task
        except asyncio.CancelledError:
            pass


async def on_error(
    update: object, context: ContextTypes.DEFAULT_TYPE
) -> None:
    log.error("handler failed", exc_info=context.error)
    if isinstance(update, Update) and update.effective_message:
        try:
            await update.effective_message.reply_text(
                f"Ошибка: {context.error}"
            )
        except Exception:  # noqa: BLE001
            log.exception("could not send error message")


async def on_misc_button(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    query = update.callback_query
    if not query:
        return

    user = update.effective_user
    if not await is_staff(user.id if user else None):
        await query.answer("⛔ Доступ только для администраторов", show_alert=True)
        return

    data = query.data or ""

    if data == "app:open":
        await query.answer(
            f"Откройте приложение: {APP_DEEPLINK}\n"
            "Если ссылка не сработала — запустите Ather вручную.",
            show_alert=True,
        )
        return

    if data.startswith("rel:show:"):
        version_id = data.split(":", 2)[2]
        await query.answer()
        try:
            rows = await sb_request(
                "GET",
                "app_versions",
                params={
                    "select": "id,version,url,changelog,is_beta,size_bytes,file_name,created_at",
                    "id": f"eq.{version_id}",
                    "limit": "1",
                },
            )
            if isinstance(rows, list) and rows:
                await _safe_edit(
                    query, release_caption(rows[0]), release_keyboard(rows[0])
                )
        except Exception as exc:  # noqa: BLE001
            log.exception("release refresh failed")
            await query.answer(f"Ошибка: {exc}", show_alert=True)


def main() -> None:
    if not OWNER_IDS:
        log.warning("OWNER_IDS is empty — admin commands are locked")

    builder = (
        Application.builder()
        .token(BOT_TOKEN)
        .base_url(API_BASE)
        .connect_timeout(20.0)
        .read_timeout(30.0)
        .write_timeout(30.0)
        .pool_timeout(10.0)
        .post_init(on_post_init)
        .post_shutdown(on_post_shutdown)
    )
    app = builder.build()
    app.add_handler(CommandHandler("start", cmd_start))
    app.add_handler(CommandHandler("help", cmd_start))
    app.add_handler(CommandHandler("dashboard", cmd_dashboard))
    app.add_handler(CommandHandler("backup", cmd_backup))
    app.add_handler(CommandHandler("link", cmd_link))
    app.add_handler(CommandHandler("user", cmd_user))
    app.add_handler(CommandHandler("stats", cmd_stats))
    app.add_handler(CommandHandler("disk", cmd_disk))
    app.add_handler(CommandHandler("logs", cmd_logs))
    app.add_handler(CommandHandler("release", cmd_release))
    app.add_handler(CommandHandler("beta", cmd_beta))
    app.add_handler(CommandHandler("new_version", cmd_new_version))
    app.add_handler(CommandHandler("admins", cmd_admins))
    app.add_handler(CommandHandler("addadmin", cmd_add_admin))
    app.add_handler(CommandHandler("deladmin", cmd_del_admin))
    app.add_handler(CommandHandler("server", cmd_server))
    app.add_handler(CommandHandler("db_backup", cmd_db_backup))
    app.add_handler(CommandHandler("menu", cmd_menu))
    app.add_handler(CommandHandler("health", cmd_health))
    app.add_handler(CommandHandler("version", cmd_version))
    app.add_handler(CommandHandler("whoami", cmd_whoami))
    app.add_handler(CommandHandler("find", cmd_find))
    app.add_handler(CommandHandler("flags", cmd_flags))
    app.add_handler(CommandHandler("flag", cmd_flag))
    app.add_handler(CommandHandler("reports", cmd_reports))
    app.add_handler(CommandHandler("apk", cmd_apk))
    app.add_handler(CommandHandler("upload_apk", cmd_upload_apk))
    app.add_handler(CommandHandler("send_apk", cmd_send_apk))
    app.add_handler(CommandHandler("notify_update", cmd_notify_update))
    app.add_handler(CommandHandler("last_backup", cmd_last_backup))
    app.add_handler(CommandHandler("backup_list", cmd_backup_list))
    app.add_handler(CallbackQueryHandler(on_dashboard_button, pattern=r"^dash:"))
    app.add_handler(CallbackQueryHandler(on_flag_button, pattern=r"^flag:"))
    app.add_handler(CallbackQueryHandler(on_apk_button, pattern=r"^apk:"))
    app.add_handler(CallbackQueryHandler(on_backup_button, pattern=r"^bkp:"))
    app.add_handler(
        CallbackQueryHandler(
            on_inline_menu,
            pattern=r"^(backup|stats|status|logs|disk|last_release|last_beta|users|reports(:.*)?|health|version)$",
        )
    )
    app.add_handler(CallbackQueryHandler(on_user_button, pattern=r"^usr:"))
    app.add_handler(CallbackQueryHandler(on_admin_button, pattern=r"^adm:"))
    app.add_handler(CallbackQueryHandler(on_server_button, pattern=r"^srv:"))
    app.add_handler(CallbackQueryHandler(on_misc_button, pattern=r"^(rel:|app:)"))
    app.add_handler(MessageHandler(filters.Document.ALL, on_document))
    app.add_handler(
        MessageHandler(filters.TEXT & ~filters.COMMAND, on_menu_button)
    )
    app.add_error_handler(on_error)

    log.info("Ather bot starting; owners=%s", sorted(OWNER_IDS))
    log.info("Telegram Bot API base: %s", API_BASE)
    if WEBHOOK_URL:
        log.info("Mode: webhook %s/%s", WEBHOOK_URL, WEBHOOK_PATH)
        app.run_webhook(
            listen="0.0.0.0",
            port=WEBHOOK_PORT,
            url_path=WEBHOOK_PATH,
            webhook_url=f"{WEBHOOK_URL}/{WEBHOOK_PATH}",
            secret_token=WEBHOOK_SECRET or None,
            allowed_updates=Update.ALL_TYPES,
            drop_pending_updates=False,
        )
    else:
        log.info("Mode: polling")
        app.run_polling(
            allowed_updates=Update.ALL_TYPES,
            drop_pending_updates=False,
        )


if __name__ == "__main__":
    main()
