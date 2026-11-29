"""Widgets для релиза Ilito: HTML + состояние + обработка widget_query.

ВАЖНО про библиотеки: `widgetgram` 0.1.1 **несовместим** с aiogram 3.32 —
он делает `self.widget_query = ...` в Dispatcher, а в aiogram 3.30+ это
нативное property без сеттера (`AttributeError: property has no setter`).
Поэтому виджеты сделаны на нативном API aiogram:

* `bot.send_widget(...)`                — отправка;
* `bot.answer_widget_query(...)`        — ответ на нажатие;
* `bot.edit_message_widget_data(...)`   — обновление состояния (chat_data).

Состояние живёт в `chat_data` виджета (≤ 1024 байт), поэтому отдельное
хранилище не нужно: Telegram сам отдаёт его клиенту и перерисовывает.
"""

from __future__ import annotations

import html
import json
import zlib
from typing import Any

from aiogram import Bot, F, Router
from aiogram.exceptions import TelegramAPIError
from aiogram.types import FSInputFile, Message, WidgetQuery

from botlib import (
    SEPARATOR,
    Settings,
    Supabase,
    fetch_apk,
    human_bytes,
    is_private_chat,
    release_keyboard,
    release_text,
)

ACCENT = "#3EE68A"

# Лимиты Telegram: 32 КБ исходного HTML, 4 КБ после zlib.
HTML_RAW_MAX = 32768
HTML_ZLIB_MAX = 4096


def html_fits(body: str) -> tuple[bool, int, int]:
    raw = body.encode("utf-8")
    if len(raw) > HTML_RAW_MAX:
        return False, len(raw), -1
    return len(zlib.compress(raw, 6)) <= HTML_ZLIB_MAX, len(raw), len(zlib.compress(raw, 6))


RELEASE_WIDGET_HTML = """<!doctype html>
<style>
  body { margin:0; padding:2px 0; font:14px/1.45 system-ui, -apple-system, sans-serif; }
  .brand { color: %(accent)s; font-size:11px; font-weight:700; letter-spacing:.14em; }
  .ver { font-size:20px; font-weight:700; margin:2px 0 6px; }
  .notes { color: var(--tg-theme-hint-color); font-size:12px; margin-bottom:10px;
           white-space:pre-line; }
  .meta { display:flex; gap:14px; font-size:12px; flex-wrap:wrap;
          color: var(--tg-theme-hint-color); margin-bottom:12px; }
  button { width:100%%; padding:12px; border:0; border-radius:10px; cursor:pointer;
           background:%(accent)s; color:#04120b; font:700 13px system-ui;
           letter-spacing:.06em; }
  button[disabled] { opacity:.6; cursor:default; }
  #hint { font-size:11px; color:var(--tg-theme-hint-color); text-align:center;
          margin-top:8px; min-height:14px; }
</style>
<div class="brand">ILITO MESSENGER</div>
<div class="ver" id="ver">v—</div>
<div class="notes" id="notes">Загрузка…</div>
<div class="meta">
  <span id="size">📥 —</span>
  <span id="date">🕐 —</span>
  <span id="dl">⬇️ 0</span>
</div>
<button id="dl-btn" onclick="ask()">📥 СКАЧАТЬ APK</button>
<div id="hint"></div>
<script>
  var W = window.TelegramWidget;
  function render() {
    var s = {};
    try { s = JSON.parse(W.chatData || '{}'); } catch (e) {}
    document.getElementById('ver').textContent = s.version ? 'v' + s.version : 'v—';
    document.getElementById('notes').textContent = s.notes || 'Новые фичи и исправления';
    document.getElementById('size').textContent = '📥 ' + (s.size || '—');
    document.getElementById('date').textContent = '🕐 ' + (s.date || '—');
    document.getElementById('dl').textContent = '⬇️ ' + (s.downloads || 0);
  }
  function ask() {
    var hint = document.getElementById('hint');
    var btn = document.getElementById('dl-btn');
    hint.textContent = 'Отправляю файл…';
    btn.disabled = true;
    W.request('download').then(
      function () { hint.textContent = 'Файл отправлен отдельным сообщением'; },
      function (err) { hint.textContent = 'Ошибка: ' + err.code; }
    ).finally(function () { btn.disabled = false; });
  }
  if (W) {
    W.onEvent && W.onEvent('chatDataChanged', render);
    render();
    W.ready && W.ready();
  }
</script>
""" % {"accent": ACCENT}


def release_state(row: dict | None) -> dict[str, Any]:
    if not row:
        return {"version": "", "notes": "", "size": "", "date": "", "downloads": 0}
    notes = (row.get("release_notes") or row.get("changelog") or "").strip()
    return {
        "version": str(row.get("version") or ""),
        "notes": notes[:400],
        "size": human_bytes(row.get("apk_size_bytes") or row.get("size_bytes")),
        "date": str(row.get("published_at") or row.get("created_at") or "")[:10],
        "downloads": int(row.get("downloads") or 0),
    }


def encode_state(state: dict[str, Any]) -> str:
    payload = json.dumps(state, separators=(",", ":"), ensure_ascii=False)
    if len(payload.encode("utf-8")) > 1024:
        raise ValueError(f"widget chat_data too large: {len(payload.encode())}B")
    return payload


async def send_release_widget(
    bot: Bot,
    chat_id: int,
    row: dict | None,
) -> Message:
    """Виджет в личке (production), иначе — обычная карточка."""
    state = release_state(row)
    caption = (
        f"📦 Ilito {state['version']} · {state['size']}"
        if row
        else "📦 Ilito · релизов пока нет"
    )

    # SYS//: в группах виджет запрещён — сразу карточка, без запроса.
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
            html=RELEASE_WIDGET_HTML,
            chat_data=encode_state(state),
            caption=caption[:1024],
            allow_queries=True,
        )
    except Exception:  # noqa: BLE001 — INPUT_MEDIA_WIDGET_NOT_ALLOWED / HTTP 400 / нет метода
        # Виджеты в production часто запрещены — гарантированный fallback.
        return await bot.send_message(
            chat_id,
            release_text(row),
            parse_mode="HTML",
            reply_markup=release_keyboard(row),
            disable_web_page_preview=True,
        )


async def _bump_downloads(bot: Bot, query: WidgetQuery, state: dict[str, Any]) -> None:
    """Инкремент счётчика в chat_data (виджет перерисуется сам)."""
    if query.chat is None or query.message_id is None:
        return
    state["downloads"] = int(state.get("downloads", 0)) + 1
    try:
        await bot.edit_message_widget_data(
            chat_id=query.chat.id,
            message_id=query.message_id,
            chat_data=encode_state(state),
        )
    except TelegramAPIError:
        pass


def register_widget_handlers(router: Router, settings: Settings, db: Supabase) -> None:
    """widget_query: скачивание APK + обновление счётчика."""

    @router.widget_query(F.data == "download")
    async def on_download(query: WidgetQuery, bot: Bot) -> None:
        row = await db.latest_version()
        try:
            await bot.answer_widget_query(
                query.id, data="отправляю" if row else "нет релиза"
            )
        except TelegramAPIError:
            pass

        if not row or query.from_user is None:
            return

        arch = "arm64" if row.get("apk_arm64_url") else "universal"
        local = await fetch_apk(settings, row, arch)
        if local is None:
            await bot.send_message(
                query.from_user.id,
                "Не удалось скачать APK. Ссылка: "
                f"{row.get('apk_arm64_url') or row.get('url') or '—'}",
            )
            return

        await bot.send_document(
            query.from_user.id,
            FSInputFile(local),
            caption=(
                f"📦 <b>Ilito {html.escape(str(row.get('version')))}</b>\n"
                f"{html.escape(SEPARATOR)}\n"
                f"🏗 {arch} · {human_bytes(local.stat().st_size)}"
            ),
            parse_mode="HTML",
        )

        if query.chat is not None:
            await _bump_downloads(bot, query, release_state(row))

        await db.audit(
            "widget_download",
            telegram_id=query.from_user.id,
            version=str(row.get("version")),
            arch=arch,
        )

    @router.widget_query()
    async def on_any(query: WidgetQuery, bot: Bot) -> None:
        try:
            await bot.answer_widget_query(query.id, data="ok")
        except TelegramAPIError:
            pass
