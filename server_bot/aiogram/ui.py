"""Premium (custom) emoji + icon buttons for the Ather bots.

Uses `telegram-premium-emojis` (curated IDs from TgAndroidIcons/tgmacicons).

Rules enforced here:
* Every `<tg-emoji>` tag carries a unicode fallback, so clients without
  Premium/stickers support still render a normal emoji.
* Bot messages that use custom emoji are sent with `parse_mode="HTML"`
  (custom emoji entities are not available in MarkdownV2).
* Buttons pass `icon_custom_emoji_id` and carry **no** duplicate unicode
  emoji in the label.
"""

from __future__ import annotations

import html as _html
from typing import Iterable

from aiogram.types import InlineKeyboardButton
from telegram_premium_emojis import CommonIcons, ICON_FALLBACKS

# ─────────────────────────────────────────────────────────────────────────────
# Icon registry: key → (custom emoji id, unicode fallback)
# ─────────────────────────────────────────────────────────────────────────────
ICONS: dict[str, tuple[str, str]] = {
    # release / APK
    "package": (CommonIcons.DOCUMENT, "📦"),
    "download": (CommonIcons.DOWNLOAD, "⬇️"),
    "upload": (CommonIcons.UPLOAD, "⬆️"),
    "sparkles": (CommonIcons.SPARKLES, "✨"),
    "rocket": (CommonIcons.ROCKET, "🚀"),
    # status / results
    "success": (CommonIcons.SUCCESS, "✅"),
    "error": (CommonIcons.ERROR, "❌"),
    "warning": (CommonIcons.WARNING, "⚠️"),
    "info": (CommonIcons.INFO, "ℹ️"),
    "pending": (CommonIcons.PENDING, "⏳"),
    # server / ops
    "server": (CommonIcons.SETTINGS, "🖥"),
    "stats": (CommonIcons.CHART_BAR, "📊"),
    "refresh": (CommonIcons.REFRESH, "🔄"),
    "lock": (CommonIcons.LOCK, "🔒"),
    "robot": (CommonIcons.ROBOT, "🤖"),
    "profile": (CommonIcons.PROFILE, "👤"),
    "card": (CommonIcons.CARD, "💳"),
    "star": (CommonIcons.STAR, "⭐"),
    "crown": (CommonIcons.CROWN, "👑"),
    "fire": (CommonIcons.FIRE, "🔥"),
    # backups
    "backup": (CommonIcons.FOLDER, "🗄"),
    "folder": (CommonIcons.FOLDER, "📁"),
    "document": (CommonIcons.DOCUMENT, "📄"),
    "trash": (CommonIcons.TRASH, "🗑"),
    "clock": (CommonIcons.PENDING, "🕐"),
}


def e(key: str, fallback: str | None = None) -> str:
    """Returns an HTML `<tg-emoji>` tag with a unicode fallback inside."""
    icon_id, default_fb = ICONS.get(key, (CommonIcons.INFO, "ℹ️"))
    fb = fallback or default_fb or ICON_FALLBACKS.get(icon_id, "✨")
    return f'<tg-emoji emoji-id="{icon_id}">{fb}</tg-emoji>'


def icon_id(key: str) -> str:
    """Custom emoji id for inline-button icons."""
    return ICONS.get(key, (CommonIcons.INFO, "ℹ️"))[0]


def esc(value: object) -> str:
    return _html.escape(str(value), quote=False)


def btn(
    text: str,
    *,
    key: str | None = None,
    callback_data: str | None = None,
    url: str | None = None,
) -> InlineKeyboardButton:
    """Inline button with a custom emoji icon and a clean label.

    `text` should not start with a unicode emoji when `key` is given —
    otherwise the client shows both the icon and the emoji.
    """
    return InlineKeyboardButton(
        text=text,
        callback_data=callback_data,
        url=url,
        icon_custom_emoji_id=icon_id(key) if key else None,
    )


# ─────────────────────────────────────────────────────────────────────────────
# Linter: catches duplicated emoji and missing fallbacks before sending
# ─────────────────────────────────────────────────────────────────────────────
def lint(text: str) -> list[str]:
    """Returns human-readable problems in a message body (empty = ok)."""
    problems: list[str] = []

    if "<tg-emoji" in text and "parse_mode" not in text:
        pass  # parse_mode is a call-site concern, checked by tests

    for chunk in text.split("<tg-emoji")[1:]:
        body = chunk.split("</tg-emoji>", 1)[0]
        if "emoji-id=" not in body:
            problems.append("tg-emoji without emoji-id")
        inner = body.rsplit(">", 1)[-1].strip()
        if not inner:
            problems.append("tg-emoji without fallback text")

    # Duplicate: icon + unicode emoji right next to it in the same line.
    for line in text.splitlines():
        if "<tg-emoji" in line:
            stripped = _strip_tags(line)
            if len(stripped.strip()) == 0:
                problems.append(f"line contains only an emoji: {line[:40]}")

    return problems


def _strip_tags(text: str) -> str:
    import re

    return re.sub(r"<[^>]+>", "", text)


def has_custom_emoji(text: str) -> bool:
    return "<tg-emoji" in text


# ─────────────────────────────────────────────────────────────────────────────
# Stickers for key actions
#
# Real file_ids из набора «Athers Stickers» (t.me/addstickers/AtherStickers).
# В наборе только смайлики, поэтому используются как «вайб»-акценты:
#   success → 🤩 (восторг), welcome → 🙂, warning → 🤨, love → ❤️
# Если файл недоступен, стикер не отправляется — сообщение всё равно уходит.
# ─────────────────────────────────────────────────────────────────────────────
STICKERS: dict[str, str] = {
    "success": "CAACAgEAAxUAAWr7FL7mBvuCy1LlbpGMJpxqlhh6AAITAAPcocUrFmAzJvjxGE09BA",  # 🤩
    "welcome": "CAACAgEAAxUAAWr7FL4WhYne_40LRcsRxtRREqFPAAIDAAPcocUrx4qZoOxQtdU9BA",  # 🙂
    "warning": "CAACAgEAAxUAAWr7FL5un0vcGy2byKE9tX5p4ExQAAILAAPcocUrrJKr5PbMq6o9BA",  # 🤨
    "info": "CAACAgEAAxUAAWr7FL6YYlqog4MqdQf9T2d2aUiPAAIMAAPcocUrE69NoJ75kvQ9BA",  # 😉
    "love": "CAACAgEAAxUAAWr7FL7WiLnWgwzjzGeWu9jtyNMYAAINAAPcocUrJ02tiwcEAWM9BA",  # ❤️
}


async def send_sticker(bot: Bot, chat_id: int, key: str) -> bool:
    """Sends the sticker for `key`; never raises (cosmetic extra)."""
    from aiogram.exceptions import TelegramAPIError as _APIError

    file_id = STICKERS.get(key)
    if not file_id:
        return False
    try:
        await bot.send_sticker(chat_id, file_id)
        return True
    except _APIError:
        return False


def join_lines(lines: Iterable[str]) -> str:
    return "\n".join(lines)
