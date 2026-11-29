"""Виджет пользовательского бота: текущая версия + кнопка «Обновить».

Нативный aiogram API (widgetgram несовместим с aiogram 3.32):
send_widget / answer_widget_query / edit_message_widget_data.
"""

from __future__ import annotations

import json
from typing import Any

from aiogram import Bot, F, Router
from aiogram.exceptions import TelegramAPIError
from aiogram.types import FSInputFile, Message, WidgetQuery

from botlib import (
    Settings,
    Supabase,
    fetch_apk,
    is_private_chat,
    release_keyboard,
    release_text,
)

ACCENT = "#3EE68A"

VERSION_WIDGET_HTML = """<!doctype html>
<style>
  body { margin:0; padding:2px 0; font:14px/1.45 system-ui, -apple-system, sans-serif; }
  .brand { color: %(accent)s; font-size:11px; font-weight:700; letter-spacing:.14em; }
  .ver { font-size:20px; font-weight:700; margin:2px 0 4px; }
  .sub { color: var(--tg-theme-hint-color); font-size:12px; margin-bottom:12px; }
  button { width:100%%; padding:12px; border:0; border-radius:10px; cursor:pointer;
           background:%(accent)s; color:#04120b; font:700 13px system-ui;
           letter-spacing:.06em; }
  button[disabled] { opacity:.6; cursor:default; }
  #hint { font-size:11px; color:var(--tg-theme-hint-color); text-align:center;
          margin-top:8px; min-height:14px; }
</style>
<div class="brand">ILITO MESSENGER</div>
<div class="ver" id="ver">v—</div>
<div class="sub" id="sub">Проверяем версию…</div>
<button id="btn" onclick="ask()">⬇️ ОБНОВИТЬ</button>
<div id="hint"></div>
<script>
  var W = window.TelegramWidget;
  function render() {
    var s = {};
    try { s = JSON.parse(W.chatData || '{}'); } catch (e) {}
    var latest = s.latest || '—';
    var current = s.current || '—';
    var newer = s.newer === true;
    document.getElementById('ver').textContent = 'v' + latest;
    document.getElementById('sub').textContent = newer
      ? 'Доступно обновление · установлено v' + current
      : 'У вас последняя версия · v' + current;
    document.getElementById('btn').style.display = newer ? 'block' : 'none';
  }
  function ask() {
    var hint = document.getElementById('hint');
    var btn = document.getElementById('btn');
    hint.textContent = 'Отправляю файл…';
    btn.disabled = true;
    W.request('download').then(
      function () { hint.textContent = 'Готово, смотрите сообщение выше'; },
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


def version_state(current: str, row: dict | None) -> dict[str, Any]:
    latest = str((row or {}).get("version") or "")
    return {
        "latest": latest or "—",
        "current": current,
        "newer": bool(latest) and latest != current,
    }


def encode_state(state: dict[str, Any]) -> str:
    payload = json.dumps(state, separators=(",", ":"), ensure_ascii=False)
    if len(payload.encode("utf-8")) > 1024:
        raise ValueError(f"widget chat_data too large: {len(payload.encode())}B")
    return payload


async def send_version_widget(
    bot: Bot,
    chat_id: int,
    current: str,
    row: dict | None,
) -> Message:
    state = version_state(current, row)
    caption = (
        f"📦 Ilito {state['latest']} · установлено v{current}"
        if row
        else f"📦 Ilito · установлено v{current}"
    )

    # SYS//: в группах виджет запрещён — сразу HTML-карточка.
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
            html=VERSION_WIDGET_HTML,
            chat_data=encode_state(state),
            caption=caption[:1024],
            allow_queries=True,
        )
    except Exception:  # noqa: BLE001
        return await bot.send_message(
            chat_id,
            release_text(row),
            parse_mode="HTML",
            reply_markup=release_keyboard(row),
            disable_web_page_preview=True,
        )


def register_version_widget(
    router: Router,
    settings: Settings,
    db: Supabase,
    *,
    device_arch,
    version_caption,
) -> None:
    """Кнопка «Обновить» внутри виджета → APK документом."""

    @router.widget_query(F.data == "download")
    async def on_download(query: WidgetQuery, bot: Bot) -> None:
        row = await db.latest_version()
        try:
            await bot.answer_widget_query(
                query.id, data="ok" if row else "нет релиза"
            )
        except TelegramAPIError:
            pass

        if not row or query.from_user is None:
            return

        arch = await device_arch(db, query.from_user.id)
        if not row.get(f"apk_{arch}_url"):
            arch = "arm64" if row.get("apk_arm64_url") else "universal"

        local = await fetch_apk(settings, row, arch)
        if local is None:
            await bot.send_message(
                query.from_user.id,
                "Не удалось скачать файл. Проверьте сеть и попробуйте ещё раз.",
            )
            return

        await bot.send_document(
            query.from_user.id,
            FSInputFile(local),
            caption=version_caption(row) + f"\n🏗 Архитектура: <code>{arch}</code>",
            parse_mode="HTML",
        )

        try:
            await db.insert(
                "app_downloads",
                {
                    "version": str(row.get("version")),
                    "arch": arch,
                    "source": "user_bot_widget",
                },
            )
        except Exception:  # noqa: BLE001
            pass

    @router.widget_query()
    async def on_any(query: WidgetQuery, bot: Bot) -> None:
        try:
            await bot.answer_widget_query(query.id, data="ok")
        except TelegramAPIError:
            pass
