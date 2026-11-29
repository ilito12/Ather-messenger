"""Shared infrastructure for the Ather bots (aiogram 3.32+ / Bot API 10.x).

* Settings       — env parsing, no secrets in code.
* Supabase       — minimal PostgREST/Storage client on httpx (service role).
* Formatting     — MarkdownV2/HTML escaping, separators, sizes.
* Widgets        — sendWidget / answerWidgetQuery (Bot API 10.x).
* Ephemeral      — sendMessage with receiver_user_id (Bot API 10.x).
"""

from __future__ import annotations

import asyncio
import gzip
import html
import json
import os
import re
import shutil
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable

import httpx
from aiogram import Bot
from aiogram.exceptions import TelegramAPIError
from aiogram.types import InlineKeyboardButton, InlineKeyboardMarkup, Message
from dotenv import load_dotenv

from ui import btn, e, esc

SEPARATOR = "━" * 18
WIDGET_ACCENT = "#3EE68A"


# ─────────────────────────────────────────────────────────────────────────────
# Settings
# ─────────────────────────────────────────────────────────────────────────────
@dataclass(slots=True)
class Settings:
    bot_token: str
    user_bot_token: str
    admin_ids: set[int]
    supabase_url: str
    supabase_key: str
    api_base: str
    app_dir: Path
    backup_dir: Path
    apk_dir: Path
    release_script: Path
    webapp_url: str = ""
    app_version: str = "3.0.1"
    log_level: str = "INFO"

    @property
    def rest(self) -> str:
        return f"{self.supabase_url}/rest/v1"

    @property
    def headers(self) -> dict[str, str]:
        return {
            "apikey": self.supabase_key,
            "Authorization": f"Bearer {self.supabase_key}",
            # Supabase rejects service keys whose UA looks like a browser.
            "User-Agent": "ather-bot/2.0 (aiogram)",
            "Accept": "application/json",
        }

    def is_admin(self, telegram_id: int | None) -> bool:
        return telegram_id is not None and telegram_id in self.admin_ids


def load_settings(*, user_bot: bool = False, extra_env: Path | None = None) -> Settings:
    """Reads `.env` next to the script plus process environment.

    Ищет по порядку: явный `extra_env` → `aiogram/.env` → `../.env`
    (на сервере `.env` лежит в корне каталога бота, рядом с venv).
    """
    here = Path(__file__).resolve().parent
    candidates = [extra_env] if extra_env else []
    candidates += [here / ".env", here.parent / ".env"]
    for candidate in candidates:
        if candidate and candidate.is_file():
            load_dotenv(candidate, override=False)
            break

    def env(*names: str, default: str = "") -> str:
        for name in names:
            value = os.getenv(name)
            if value and value.strip():
                return value.strip()
        return default

    token = env("SERVER_BOT_TOKEN", "TELEGRAM_BOT_TOKEN")
    user_token = env("USER_BOT_TOKEN", "TELEGRAM_USER_BOT_TOKEN")
    if user_bot:
        token = user_token or token

    admin_raw = env("ADMIN_ID", "OWNER_IDS")
    admin_ids = {
        int(part)
        for part in re.split(r"[,\s]+", admin_raw)
        if part.strip().lstrip("-").isdigit()
    }

    api_base = env("TELEGRAM_API_BASE")
    if api_base and not api_base.endswith("/bot"):
        api_base = f"{api_base}/bot"

    return Settings(
        bot_token=token,
        user_bot_token=user_token,
        admin_ids=admin_ids,
        supabase_url=env("SUPABASE_URL").rstrip("/"),
        supabase_key=env("SUPABASE_SERVICE_KEY", "SUPABASE_SERVICE_ROLE_KEY"),
        api_base=api_base,
        app_dir=Path(env("APP_DIR", default=str(here))).expanduser(),
        backup_dir=Path(env("BACKUP_DIR", default=str(here / "backups"))).expanduser(),
        apk_dir=Path(env("APK_DIR", default=str(here / "apk"))).expanduser(),
        release_script=Path(
            env("RELEASE_SCRIPT", default=str(here / "build_and_notify.sh"))
        ).expanduser(),
        webapp_url=env("WEBAPP_URL"),
        app_version=env("APP_VERSION", default="3.0.1"),
        log_level=env("LOG_LEVEL", default="INFO").upper(),
    )


def validate(settings: Settings, *, require_admin: bool = True) -> None:
    missing = [
        name
        for name, value in (
            ("BOT_TOKEN", settings.bot_token),
            ("SUPABASE_URL", settings.supabase_url),
            ("SUPABASE_SERVICE_KEY", settings.supabase_key),
        )
        if not value
    ]
    if missing:
        raise SystemExit(f"missing env: {', '.join(missing)}")
    # Пользовательскому боту ADMIN_ID не нужен: он публичный.
    if require_admin and not settings.admin_ids:
        raise SystemExit("ADMIN_ID/OWNER_IDS is empty — refusing to start unlocked")


# ─────────────────────────────────────────────────────────────────────────────
# Supabase
# ─────────────────────────────────────────────────────────────────────────────
class Supabase:
    def __init__(self, settings: Settings) -> None:
        self._s = settings
        self._client = httpx.AsyncClient(
            timeout=httpx.Timeout(30.0, connect=10.0),
            headers=settings.headers,
        )

    async def close(self) -> None:
        await self._client.aclose()

    async def select(self, table: str, **params: str) -> list[dict]:
        resp = await self._client.get(f"{self._s.rest}/{table}", params=params)
        resp.raise_for_status()
        data = resp.json()
        return data if isinstance(data, list) else []

    async def insert(self, table: str, row: dict, *, prefer: str = "return=minimal") -> None:
        resp = await self._client.post(
            f"{self._s.rest}/{table}",
            headers={"Prefer": prefer, "Content-Type": "application/json"},
            json=row,
        )
        resp.raise_for_status()

    async def patch(
        self, table: str, body: dict, *, params: dict[str, str] | None = None
    ) -> None:
        """PATCH ... (обновление статуса обращения и т.п.)."""
        resp = await self._client.patch(
            f"{self._s.rest}/{table}",
            headers={"Prefer": "return=minimal", "Content-Type": "application/json"},
            params=params or {},
            json=body,
        )
        resp.raise_for_status()

    async def insert_returning(self, table: str, row: dict) -> dict | None:
        """INSERT ... RETURNING representation (for ids / echo back)."""
        resp = await self._client.post(
            f"{self._s.rest}/{table}",
            headers={
                "Prefer": "return=representation",
                "Content-Type": "application/json",
            },
            json=row,
        )
        resp.raise_for_status()
        data = resp.json()
        return data[0] if isinstance(data, list) and data else None

    async def rpc(self, name: str, payload: dict | None = None) -> Any:
        resp = await self._client.post(
            f"{self._s.rest}/rpc/{name}",
            headers={"Content-Type": "application/json"},
            json=payload or {},
        )
        resp.raise_for_status()
        return resp.json() if resp.content else None

    async def latest_version(self) -> dict | None:
        try:
            data = await self.rpc("get_latest_app_version")
            if isinstance(data, dict) and data.get("version"):
                return data
            if isinstance(data, list) and data and isinstance(data[0], dict):
                return data[0]
        except httpx.HTTPError:
            pass
        rows = await self.select(
            "app_versions",
            select="*",
            is_published="eq.true",
            order="build_number.desc,published_at.desc",
            limit="1",
        )
        return rows[0] if rows else None

    async def audit(self, action: str, telegram_id: int | None = None, **props: Any) -> None:
        """Writes to public.bot_audit_log; never breaks the real operation."""
        try:
            await self.insert(
                "bot_audit_log",
                {"action": action, "telegram_id": telegram_id, "props": props},
            )
        except (httpx.HTTPError, ValueError):
            pass


# ─────────────────────────────────────────────────────────────────────────────
# Formatting
# ─────────────────────────────────────────────────────────────────────────────
_MD_SPECIAL = re.compile(r"([_*\[\]()~`>#+\-=|{}.!\\])")


def md(text: Any) -> str:
    """Escapes text for MarkdownV2."""
    return _MD_SPECIAL.sub(r"\\\1", str(text))


def h(text: Any) -> str:
    """Escapes text for HTML parse mode."""
    return html.escape(str(text), quote=False)


def human_bytes(value: int | float | None) -> str:
    num = float(value or 0)
    for unit in ("Б", "КБ", "МБ", "ГБ"):
        if num < 1024 or unit == "ГБ":
            return f"{int(num)} Б" if unit == "Б" else f"{num:.1f} {unit}"
        num /= 1024
    return f"{num:.1f} ГБ"


def human_age(seconds: float) -> str:
    seconds = int(seconds)
    days, rem = divmod(seconds, 86400)
    hours, rem = divmod(rem, 3600)
    minutes = rem // 60
    if days:
        return f"{days} д {hours} ч"
    if hours:
        return f"{hours} ч {minutes} мин"
    return f"{minutes} мин"


def now_utc() -> datetime:
    return datetime.now(timezone.utc)


def fmt_ts(value: str | datetime | None) -> str:
    if not value:
        return "—"
    if isinstance(value, datetime):
        moment = value
    else:
        try:
            moment = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
        except ValueError:
            return str(value)[:16]
    return moment.astimezone().strftime("%d.%m.%Y %H:%M")


# ─────────────────────────────────────────────────────────────────────────────
# Release card (message fallback)
# ─────────────────────────────────────────────────────────────────────────────
def release_text(row: dict | None) -> str:
    """Release card (HTML — custom emoji need HTML parse mode)."""
    if not row:
        return (
            f"{e('package')} <b>APK ещё не опубликован</b>\n"
            f"{esc(SEPARATOR)}\n"
            "Отправьте боту файл с подписью <code>3.1.0 | что нового</code>"
        )

    version = esc(row.get("version") or "—")
    notes = (row.get("release_notes") or row.get("changelog") or "").strip()
    size = human_bytes(row.get("apk_size_bytes") or row.get("size_bytes"))
    archs = [
        arch
        for arch, field_name in (
            ("universal", "apk_universal_url"),
            ("arm64", "apk_arm64_url"),
            ("armeabi", "apk_armeabi_url"),
            ("x86_64", "apk_x86_64_url"),
        )
        if row.get(field_name)
    ]

    lines = [
        f"{e('package')} <b>ATHER {version}</b>",
        esc(SEPARATOR),
        f"{e('sparkles')} <b>Что нового</b>",
        esc(notes or "новые фичи и исправления"),
        "",
        f"{e('download')} <b>Размер:</b> {esc(size)}",
        f"{e('folder')} <b>Сборки:</b> {esc(', '.join(archs) or '—')}",
        f"{e('clock')} <b>Опубликовано:</b> {esc(fmt_ts(row.get('published_at') or row.get('created_at')))}",
    ]
    if row.get("is_mandatory") is True:
        lines.append(f"{e('warning')} Обновление обязательное")
    return "\n".join(lines)


def release_keyboard(row: dict | None) -> InlineKeyboardMarkup:
    rows: list[list[InlineKeyboardButton]] = []
    if row:
        url = row.get("apk_universal_url") or row.get("url") or row.get("apk_arm64_url")
        if url:
            rows.append([btn("Скачать APK", key="download", url=str(url))])
        rows.append(
            [
                btn("Проверить", key="refresh", callback_data="release:refresh"),
                btn("Уведомить", key="sparkles", callback_data="release:notify"),
            ]
        )
    else:
        rows.append(
            [btn("Обновить", key="refresh", callback_data="release:refresh")]
        )
    return InlineKeyboardMarkup(inline_keyboard=rows)


# ─────────────────────────────────────────────────────────────────────────────
# Widgets (Bot API 10.x)
#
# Виджет — песочница HTML без сети: сам файл он скачать не может. Кнопка
# вызывает TelegramWidget.request('download') → приходит widget_query,
# бот отвечает и присылает APK обычным документом.
# ─────────────────────────────────────────────────────────────────────────────
def is_private_chat(chat_id: int | str) -> bool:
    """SYS//: виджеты разрешены только в приватных чатах (id > 0)."""
    try:
        return int(chat_id) > 0
    except (TypeError, ValueError):
        return False


def release_widget_html(row: dict | None) -> str:
    if not row:
        return (
            '<div style="font:600 14px system-ui;padding:4px 0">'
            '<div style="color:var(--tg-theme-hint-color);font-size:11px;'
            'letter-spacing:.12em">ATHER MESSENGER</div>'
            "<div>APK ещё не опубликован</div></div>"
        )

    version = html.escape(str(row.get("version") or "—"))
    size = human_bytes(row.get("apk_size_bytes") or row.get("size_bytes"))
    notes = html.escape(
        (row.get("release_notes") or row.get("changelog") or "").strip()[:220]
    )
    mandatory = row.get("is_mandatory") is True
    mandatory_html = (
        '<span style="color:#FFC94D">⚠️ обязательно</span>' if mandatory else ""
    )

    return f"""<div style="font:14px/1.45 system-ui,sans-serif;padding:2px 0">
  <div style="color:{WIDGET_ACCENT};font-size:11px;font-weight:700;letter-spacing:.14em">
    ATHER MESSENGER
  </div>
  <div style="font-size:20px;font-weight:700;margin:2px 0 6px">v{version}</div>
  <div style="color:var(--tg-theme-hint-color);font-size:12px;margin-bottom:10px">
    {notes or "Новые фичи и исправления"}
  </div>
  <div style="display:flex;gap:14px;font-size:12px;color:var(--tg-theme-hint-color);margin-bottom:12px">
    <span>📥 {html.escape(size)}</span><span>🏗 arm64</span>{mandatory_html}
  </div>
  <button id="dl" style="width:100%;padding:12px;border:0;border-radius:10px;cursor:pointer;
    background:{WIDGET_ACCENT};color:#04120b;font:700 13px system-ui;letter-spacing:.06em"
    onclick="ask()">⬇️ СКАЧАТЬ APK</button>
  <div id="hint" style="font-size:11px;color:var(--tg-theme-hint-color);
    text-align:center;margin-top:8px;min-height:14px"></div>
</div>
<script>
  function ask() {{
    const hint = document.getElementById('hint');
    hint.textContent = 'Отправляю файл…';
    TelegramWidget.request('download').then(
      () => {{ hint.textContent = 'Файл отправлен отдельным сообщением'; }},
      (e) => {{ hint.textContent = 'Ошибка: ' + e.code; }}
    );
  }}
</script>""".strip()


def version_widget_html(current: str, row: dict | None) -> str:
    """User-facing widget: current version + «Обновить» button."""
    latest = str((row or {}).get("version") or "—")
    size = human_bytes((row or {}).get("apk_size_bytes") or (row or {}).get("size_bytes"))
    is_new = bool(row) and latest != current
    status = "Доступно обновление" if is_new else "У вас последняя версия"
    color = WIDGET_ACCENT if is_new else "var(--tg-theme-hint-color)"

    button = (
        '<button onclick="ask()" style="width:100%;padding:12px;border:0;'
        f'border-radius:10px;cursor:pointer;background:{WIDGET_ACCENT};'
        'color:#04120b;font:700 13px system-ui;letter-spacing:.06em">'
        "⬇️ ОБНОВИТЬ</button>"
        if is_new
        else ""
    )

    return f"""<div style="font:14px/1.45 system-ui,sans-serif;padding:2px 0">
  <div style="color:{color};font-size:11px;font-weight:700;letter-spacing:.14em">
    ATHER MESSENGER
  </div>
  <div style="font-size:20px;font-weight:700;margin:2px 0 4px">v{html.escape(latest)}</div>
  <div style="color:var(--tg-theme-hint-color);font-size:12px;margin-bottom:12px">
    {status} · установлено: v{html.escape(current)}
  </div>
  {button}
  <div id="hint" style="font-size:11px;color:var(--tg-theme-hint-color);
    text-align:center;margin-top:8px;min-height:14px"></div>
</div>
<script>
  function ask() {{
    const hint = document.getElementById('hint');
    hint.textContent = 'Отправляю файл…';
    TelegramWidget.request('download').then(
      () => {{ hint.textContent = 'Готово, смотрите сообщение выше'; }},
      (e) => {{ hint.textContent = 'Ошибка: ' + e.code; }}
    );
  }}
</script>""".strip()


async def send_version_widget(
    bot: Bot, chat_id: int, current: str, row: dict | None
) -> Message:
    """Widget for the user bot; falls back to a plain card."""
    body = version_widget_html(current, row)
    caption = (
        f"📦 Ather {(row or {}).get('version')} · установлено v{current}"
        if row
        else f"📦 Ather · установлено v{current}"
    )

    # SYS//: виджеты живут только в приватных чатах. В группе — сразу карточка.
    if not is_private_chat(chat_id):
        return await bot.send_message(
            chat_id,
            release_text(row),
            parse_mode="HTML",
            reply_markup=release_keyboard(row),
            disable_web_page_preview=True,
        )

    try:
        return await bot.send_widget(
            chat_id=chat_id,
            html=body,
            caption=caption[:1024],
            allow_queries=True,
        )
    except Exception:  # noqa: BLE001 — INPUT_MEDIA_WIDGET_NOT_ALLOWED / HTTP 400 / нет метода
        return await bot.send_message(
            chat_id,
            release_text(row),
            parse_mode="HTML",
            reply_markup=release_keyboard(row),
            disable_web_page_preview=True,
        )


async def send_release_widget(bot: Bot, chat_id: int, row: dict | None) -> Message:
    """Sends the widget in private chats, a rich message elsewhere."""
    body = release_widget_html(row)
    caption = (
        f"📦 Ather {row.get('version')} · "
        f"{human_bytes(row.get('apk_size_bytes') or row.get('size_bytes'))}"
        if row
        else "📦 Ather · релизов пока нет"
    )

    # SYS//: в группах sendWidget запрещён — не тратим запрос, сразу карточка.
    if not is_private_chat(chat_id):
        return await bot.send_message(
            chat_id,
            release_text(row),
            parse_mode="HTML",
            reply_markup=release_keyboard(row),
            disable_web_page_preview=True,
        )

    try:
        return await bot.send_widget(
            chat_id=chat_id,
            html=body,
            caption=caption[:1024],
            allow_queries=True,
        )
    except Exception:  # noqa: BLE001
        # Production: widgets only in private chats → plain message fallback.
        return await bot.send_message(
            chat_id,
            release_text(row),
            parse_mode="HTML",
            reply_markup=release_keyboard(row),
            disable_web_page_preview=True,
        )


# ─────────────────────────────────────────────────────────────────────────────
# Ephemeral messages (Bot API 10.x: receiver_user_id)
# ─────────────────────────────────────────────────────────────────────────────
async def send_ephemeral(
    bot: Bot,
    message: Message,
    text: str,
    *,
    parse_mode: str = "HTML",
    reply_markup: InlineKeyboardMarkup | None = None,
    callback_query_id: str | None = None,
) -> Message | None:
    """Reply only the caller can see.

    SYS//: по умолчанию HTML — все тексты ботов уже экранированы под HTML.
    Раньше здесь стоял MarkdownV2, и `/status` падал с
    «Character '-' is reserved» на первом же дефисе.
    """
    user = message.from_user
    is_group = message.chat.type in ("group", "supergroup")

    if not is_group:
        return await message.answer(
            text, parse_mode=parse_mode, reply_markup=reply_markup
        )

    try:
        return await bot.send_message(
            chat_id=message.chat.id,
            text=text,
            parse_mode=parse_mode,
            reply_markup=reply_markup,
            message_thread_id=message.message_thread_id,
            receiver_user_id=user.id if user else None,
            callback_query_id=callback_query_id,
            disable_notification=True,
        )
    except TelegramAPIError:
        if user is None:
            return None
        try:
            return await bot.send_message(
                user.id, text, parse_mode=parse_mode, reply_markup=reply_markup
            )
        except TelegramAPIError:
            return None


# ─────────────────────────────────────────────────────────────────────────────
# APK cache
# ─────────────────────────────────────────────────────────────────────────────
async def fetch_apk(settings: Settings, row: dict | None, arch: str) -> Path | None:
    """Downloads the APK from Storage once and caches it on disk.

    Telegram cannot fetch Storage URLs by itself, so documents are sent from a
    local file (bot upload limit is 50 MB).
    """
    if not row:
        return None

    field_name = {
        "universal": "apk_universal_url",
        "arm64": "apk_arm64_url",
        "armeabi": "apk_armeabi_url",
        "x86_64": "apk_x86_64_url",
    }.get(arch, "apk_universal_url")

    url = row.get(field_name) or (row.get("url") if arch == "universal" else None)
    if not url:
        return None

    settings.apk_dir.mkdir(parents=True, exist_ok=True)
    version = str(row.get("version") or "latest").replace("/", "_")
    path = settings.apk_dir / f"ather_{version}_{arch}.apk"
    if path.exists() and path.stat().st_size > 0:
        return path

    part = path.with_suffix(".part")
    try:
        async with httpx.AsyncClient(
            timeout=httpx.Timeout(900.0, connect=30.0)
        ) as client:
            async with client.stream(
                "GET", str(url), headers={"User-Agent": "ather-bot/2.0 (aiogram)"}
            ) as response:
                if response.status_code != 200:
                    return None
                with part.open("wb") as handle:
                    async for chunk in response.aiter_bytes(256 * 1024):
                        handle.write(chunk)
        part.replace(path)
        return path
    except (httpx.HTTPError, OSError):
        if part.exists():
            part.unlink(missing_ok=True)
        return None


# ─────────────────────────────────────────────────────────────────────────────
# Shell helpers
# ─────────────────────────────────────────────────────────────────────────────
async def run(
    cmd: Iterable[str], *, cwd: Path | None = None, timeout: int = 900
) -> tuple[int, str]:
    try:
        process = await asyncio.create_subprocess_exec(
            *cmd,
            cwd=str(cwd) if cwd else None,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.STDOUT,
        )
    except (FileNotFoundError, NotADirectoryError) as exc:
        return 127, f"{cmd[0]}: {exc}"

    try:
        out, _ = await asyncio.wait_for(process.communicate(), timeout=timeout)
    except asyncio.TimeoutError:
        process.kill()
        await process.wait()
        return 124, "timeout"
    return process.returncode or 0, out.decode("utf-8", "replace")


def gzip_json(payload: dict, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(path, "wt", encoding="utf-8") as handle:
        json.dump(payload, handle, ensure_ascii=False)


def prune(directory: Path, pattern: str, keep: int) -> None:
    files = sorted(
        directory.glob(pattern),
        key=lambda p: p.stat().st_mtime,
        reverse=True,
    )
    for old in files[keep:]:
        try:
            old.unlink()
        except OSError:
            pass


def disk_free(path: Path) -> str:
    try:
        usage = shutil.disk_usage(path)
        return f"{human_bytes(usage.free)} свободно из {human_bytes(usage.total)}"
    except OSError:
        return "—"
