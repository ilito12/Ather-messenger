"""Ather user bot (@athermess_bot) — aiogram 3.x / Bot API 10.x.

    /start        — приветствие + кнопки
    /get_apk      — APK под архитектуру устройства
    /updates      — список версий
    /status       — привязка Telegram + Premium
    /link <код>   — привязка к профилю
    /unlink       — отвязка
    /help         — команды

Плюс: виджет проверки версии (sendWidget) и цитаты с сохранением
форматирования (ReplyParameters.quote + quote_entities).
"""

from __future__ import annotations

import asyncio
import logging
import re
import sys

import httpx
from aiogram import Bot, Dispatcher, F, Router
from aiogram.client.default import DefaultBotProperties
from aiogram.client.telegram import TelegramAPIServer
from aiogram.enums import ParseMode
from aiogram.filters import Command, CommandObject
from aiogram.fsm.context import FSMContext
from aiogram.fsm.state import State, StatesGroup
from aiogram.types import (
    BotCommand,
    CallbackQuery,
    InlineKeyboardButton,
    InlineKeyboardMarkup,
    Message,
    ReplyParameters,
)

from botlib import (
    SEPARATOR,
    Settings,
    Supabase,
    fetch_apk,
    fmt_ts,
    human_bytes,
    load_settings,
    md,
    send_release_widget,
    send_version_widget as botlib_send_version_widget,
    validate,
)
from version_widget import (
    register_version_widget,
    send_version_widget as send_version_widget_v2,
)
from ui import btn, e, esc, send_sticker

log = logging.getLogger("ather-user-bot")

APP_DEEPLINK = "ather://open"
ARCH_FIELDS = {
    "universal": "apk_universal_url",
    "arm64": "apk_arm64_url",
    "armeabi": "apk_armeabi_url",
    "x86_64": "apk_x86_64_url",
}
ICON_ARCH = e("folder", "🏗")


class SupportFlow(StatesGroup):
    """Обращение в поддержку: текст → вложение → отправка."""

    waiting_text = State()
    waiting_media = State()


def _link_error_text(code: object) -> str:
    """SYS//: коды ошибок RPC link_telegram_account → текст для пользователя."""
    mapping = {
        "code_not_found_or_expired": "Код не найден или истёк. Создайте новый в Ather → Профиль.",
        "invalid_code_format": "Код — ровно 6 цифр.",
        "invalid_telegram_id": "Не удалось определить ваш Telegram ID.",
        "telegram_already_linked": "Этот Telegram уже привязан к другому аккаунту Ather.",
    }
    text = mapping.get(str(code or ""), "Не удалось привязать. Попробуйте новый код.")
    return f"{e('error')} {esc(text)}"

WHATS_NEW = [
    "🚀 Оплата Premium через DonateX",
    "🎨 Новый дизайн чата и стикеров",
    "🔒 Привязка Telegram в настройках",
    "⚡ Улучшенный офлайн-режим",
    "📤 Меню «Поделиться» и отправка файлов",
]


# ─────────────────────────────────────────────────────────────────────────────
def build_bot(settings: Settings) -> Bot:
    kwargs: dict = {
        "token": settings.bot_token,
        "default": DefaultBotProperties(parse_mode=ParseMode.HTML),
    }
    if settings.api_base:
        from aiogram.client.session.aiohttp import AiohttpSession

        # Worker mirrors `https://host/bot<token>/<method>`; from_base() adds
        # the `/bot{token}/{method}` part itself, so pass only the host.
        host = settings.api_base.rsplit("/bot", 1)[0]
        kwargs["session"] = AiohttpSession(api=TelegramAPIServer.from_base(host))
    return Bot(**kwargs)


def main_keyboard(has_link: bool = False) -> InlineKeyboardMarkup:
    rows = [
        [btn("Проверить обновление", key="download", callback_data="update")],
    ]
    if not has_link:
        rows.append(
            [
                btn("Привязать Telegram", key="lock", callback_data="link_help"),
                btn("Что нового", key="sparkles", callback_data="whats_new"),
            ]
        )
    else:
        rows.append(
            [
                btn("Статус", key="profile", callback_data="status"),
                btn("Что нового", key="sparkles", callback_data="whats_new"),
            ]
        )
    rows.append(
        [
            btn("Помощь", key="info", callback_data="help"),
            btn("Проблема?", key="help", callback_data="support:new"),
        ]
    )
    return InlineKeyboardMarkup(inline_keyboard=rows)


def version_keyboard(row: dict) -> InlineKeyboardMarkup:
    rows: list[list[InlineKeyboardButton]] = []
    for arch, field in ARCH_FIELDS.items():
        url = row.get(field)
        if url:
            rows.append([btn(f"Скачать {arch}", key="download", url=str(url))])
    rows.append([btn("Все версии", key="folder", callback_data="updates")])
    return InlineKeyboardMarkup(inline_keyboard=rows)


def version_caption(row: dict) -> str:
    notes = (row.get("release_notes") or row.get("changelog") or "").strip()
    lines = [
        f"{e('package')} <b>ATHER {esc(row.get('version'))}</b>",
        esc(SEPARATOR),
        f"{e('sparkles')} <b>Что нового:</b>",
        esc(notes or "Новые фичи и исправления"),
        esc(SEPARATOR),
        f"{e('download')} Размер: <b>{esc(human_bytes(row.get('apk_size_bytes') or row.get('size_bytes')))}</b>",
        f"{e('clock')} Опубликовано: <i>{esc(fmt_ts(row.get('published_at') or row.get('created_at')))}</i>",
    ]
    return "\n".join(lines)


async def device_arch(db: Supabase, telegram_id: int) -> str:
    rows = await db.select(
        "profiles",
        select="device_arch, is_premium, premium_until",
        telegram_id=f"eq.{telegram_id}",
        limit="1",
    )
    if rows:
        arch = str(rows[0].get("device_arch") or "").strip().lower()
        if arch in ARCH_FIELDS:
            return arch
    return "universal"


async def fetch_rows(db: Supabase) -> list[dict]:
    return await db.select(
        "app_versions",
        select="version,build_number,release_notes,changelog,"
        "apk_universal_url,apk_arm64_url,apk_armeabi_url,apk_x86_64_url,"
        "apk_size_bytes,size_bytes,published_at,is_published",
        is_published="eq.true",
        order="build_number.desc",
        limit="10",
    )


# ─────────────────────────────────────────────────────────────────────────────
# Quote with formatting preserved
# ─────────────────────────────────────────────────────────────────────────────
def quote_of(message: Message) -> ReplyParameters | None:
    """Cites the replied message, preserving its formatting.

    Bot API 10.x: `quote` is the quoted *text* (not a bool) and
    `quote_entities` carries the original entities, so bold/links/code inside
    the quote stay formatted instead of degrading to plain text.
    """
    replied = message.reply_to_message
    if replied is None:
        return None

    text = replied.text or replied.caption or ""
    entities = list(replied.entities or replied.caption_entities or [])

    # Telegram allows 1024 chars in a quote; trim on a safe boundary.
    if len(text) > 1024:
        text = text[:1024]
        entities = [e for e in entities if e.offset + e.length <= 1024]

    return ReplyParameters(
        message_id=replied.message_id,
        quote=text or None,
        quote_entities=entities or None,
        quote_parse_mode=None,  # entities already carry the formatting
        allow_sending_without_reply=True,
    )


async def reply(message: Message, text: str, keyboard: InlineKeyboardMarkup | None = None):
    return await message.answer(
        text,
        parse_mode="HTML",
        reply_markup=keyboard,
        reply_parameters=quote_of(message),
        disable_web_page_preview=True,
    )


# ─────────────────────────────────────────────────────────────────────────────
def register_handlers(
    dp: Dispatcher, settings: Settings, db: Supabase, widget_router: Router
) -> None:
    router = Router(name="user")

    current_version = settings.app_version

    @router.message(Command("start", ignore_case=True))
    async def cmd_start(message: Message, command: CommandObject) -> None:
        payload = (command.args or "").strip().lower()

        if payload in ("update", "download", "apk"):
            await send_latest(message)
            return
        if payload and re.fullmatch(r"\d{6}", payload):
            await link_profile(message, payload)
            return

        rows = await db.select(
            "profiles", select="id, is_premium", telegram_id=f"eq.{message.from_user.id}", limit="1"
        )

        text = "\n".join(
            [
                f"{e('sparkles')} <b>Добро пожаловать в Ather Messenger!</b>",
                esc(SEPARATOR),
                f"{e('lock')} Приватный мессенджер с Premium-функциями,",
                "стикерами и офлайн-режимом.",
                "",
                f'{e("rocket")} <a href="{APP_DEEPLINK}">Открыть приложение</a>',
                "",
                f"{e('profile')} <b>Привязка Telegram:</b>",
                "1. Ather → Профиль → «Привязать Telegram»",
                "2. Отправьте сюда: <code>/link 123456</code>",
                esc(SEPARATOR),
                f"{e('download')} /get_apk · /updates · /status · /help",
                f"{e('help')} Проблема? Напишите здесь — уйдёт напрямую разработчику.",
            ]
        )
        await send_sticker(message.bot, message.chat.id, "welcome")
        await message.answer(
            text,
            parse_mode="HTML",
            reply_markup=main_keyboard(has_link=bool(rows)),
            disable_web_page_preview=True,
        )

    async def send_latest(message: Message) -> None:
        try:
            row = await db.latest_version()
        except Exception as exc:  # noqa: BLE001
            await reply(message, f"{e('warning')} Не удалось получить релиз: {esc(exc)}")
            return

        if not row:
            await reply(message, f"{e('folder')} Релизов пока нет.")
            return

        arch = await device_arch(db, message.from_user.id)
        # universal-сборки нет (fat-APK > лимита Storage) → берём arm64.
        if not row.get(ARCH_FIELDS.get(arch)):
            arch = "arm64" if row.get("apk_arm64_url") else "universal"

        local = await fetch_apk(settings, db, arch)
        if local is not None:
            from aiogram.types import FSInputFile

            await message.answer_document(
                FSInputFile(local),
                caption=version_caption(row)
                + f"\n{ICON_ARCH} Архитектура: <code>{esc(arch)}</code>",
                parse_mode="HTML",
            )
        else:
            url = (
                row.get(ARCH_FIELDS.get(arch, ""))
                or row.get("apk_universal_url")
                or row.get("url")
                or row.get("apk_arm64_url")
            )
            if not url:
                await reply(
                    message, version_caption(row) + "\n\n<i>APK ещё не загружен.</i>"
                )
                return
            await message.answer(
                version_caption(row) + "\n\n<i>Не удалось скачать файл, откройте ссылку.</i>",
                parse_mode="HTML",
                reply_markup=InlineKeyboardMarkup(
                    inline_keyboard=[
                        [btn(f"Скачать {arch}", key="download", url=str(url))],
                    ]
                ),
                disable_web_page_preview=True,
            )

        try:
            await db.insert(
                "app_downloads",
                {"version": str(row.get("version")), "arch": arch, "source": "user_bot"},
            )
        except Exception:  # noqa: BLE001
            log.warning("download log failed", exc_info=True)

    @router.message(Command("get_apk", "download", "apk", "apt", "app", ignore_case=True))
    async def cmd_get_apk(message: Message) -> None:
        try:
            await send_latest(message)
        except Exception:  # noqa: BLE001
            log.exception("apk: failed")
            await reply(
                message,
                f"{e('warning')} Не удалось подготовить APK. Попробуйте /version.",
            )

    @router.message(Command("version", "check", ignore_case=True))
    async def cmd_version(message: Message) -> None:
        row = await db.latest_version()
        await send_version_widget_v2(
            message.bot,
            message.chat.id,
            current_version,
            row,
        )

    @router.message(Command("updates", ignore_case=True))
    async def cmd_updates(message: Message) -> None:
        rows = await fetch_rows(db)
        if not rows:
            await reply(message, "📭 Версий пока нет.")
            return
        lines = [f"{e('package')} <b>ВСЕ ВЕРСИИ ATHER</b>", esc(SEPARATOR)]
        for index, row in enumerate(rows, start=1):
            lines.append(
                f"{index}. <b>v{esc(row.get('version'))}</b> · build "
                f"{esc(row.get('build_number') or '—')}\n"
                f"   <i>{esc(str(row.get('published_at') or '')[:10])}</i>"
            )
        lines += [esc(SEPARATOR), f"<i>Актуальная версия — кнопкой ниже.</i>"]
        await reply(
            message,
            "\n".join(lines),
            InlineKeyboardMarkup(
                inline_keyboard=[
                    [btn("Скачать последнюю", key="download", callback_data="update")]
                ]
            ),
        )

    @router.message(Command("status", ignore_case=True))
    async def cmd_status(message: Message) -> None:
        rows = await db.select(
            "profiles",
            select="username, full_name, user_number, is_premium, premium_until, device_arch",
            telegram_id=f"eq.{message.from_user.id}",
            limit="1",
        )
        if not rows:
            await reply(
                message,
                "🔗 <b>Telegram пока не привязан</b>\n"
                f"{esc(SEPARATOR)}\n"
                "Ather → Профиль → «Привязать Telegram»,\n"
                "затем <code>/link КОД</code>.",
            )
            return

        profile = rows[0]
        name = (
            profile.get("username")
            or profile.get("full_name")
            or profile.get("user_number")
            or "—"
        )
        until = str(profile.get("premium_until") or "")[:10]
        premium = profile.get("is_premium") is True
        await reply(
            message,
            "\n".join(
                [
                    "👤 <b>СТАТУС ПРОФИЛЯ</b>",
                    esc(SEPARATOR),
                    "🔗 Telegram: <b>привязан</b>",
                    f"🪪 Профиль: <b>{esc(name)}</b>",
                    f"⭐ Premium: <b>{'до ' + esc(until) if premium and until else ('да' if premium else 'нет')}</b>",
                    f"📱 Архитектура: <code>{esc(profile.get('device_arch') or 'universal')}</code>",
                    esc(SEPARATOR),
                    "<i>/get_apk — скачать обновление</i>",
                ]
            ),
        )

    @router.message(Command("link", ignore_case=True))
    async def cmd_link(message: Message, command: CommandObject) -> None:
        code = (command.args or "").strip()
        if not code:
            await reply(message, "Использование: <code>/link 123456</code>")
            return
        if not re.fullmatch(r"\d{6}", code):
            await reply(message, f"{e('warning')} Код — 6 цифр. Возьмите его в Ather → Профиль.")
            return
        await link_profile(message, code)

    async def link_profile(message: Message, code: str) -> None:
        try:
            data = await db.rpc(
                "link_telegram_account",
                {
                    "p_code": code,
                    "p_telegram_id": message.from_user.id,
                    "p_telegram_username": message.from_user.username,
                },
            )
        except httpx.HTTPStatusError as exc:
            body = exc.response.text[:200] if exc.response is not None else ""
            # SYS//: PGRST202 = функции нет в схеме (миграция не применена).
            if "PGRST202" in body or "Could not find the function" in body:
                log.error("link_telegram_account missing in schema: %s", body)
                await reply(
                    message,
                    f"{e('error')} Привязка временно недоступна. "
                    "Мы уже чиним — попробуйте через пару минут.",
                )
                return
            await reply(message, f"{e('error')} Не удалось привязать: {esc(body or exc)}")
            return

        payload = data if isinstance(data, dict) else {}
        if payload.get("ok") is False:
            await reply(message, _link_error_text(payload.get("error")))
            return

        await message.answer(
            "\n".join(
                [
                    f"{e('success')} <b>Telegram привязан</b>",
                    esc(SEPARATOR),
                    "Теперь уведомления о сообщениях придут сюда.",
                ]
            ),
            parse_mode="HTML",
            reply_markup=main_keyboard(has_link=True),
        )

    @router.message(Command("unlink", ignore_case=True))
    async def cmd_unlink(message: Message) -> None:
        try:
            await db.rpc(
                "unlink_telegram_account",
                {"p_telegram_id": message.from_user.id},
            )
        except Exception as exc:  # noqa: BLE001
            await reply(message, f"{e('warning')} {esc(exc)}")
            return
        await message.answer(
            "🔓 <b>Telegram отвязан.</b>",
            parse_mode="HTML",
            reply_markup=main_keyboard(has_link=False),
        )

    @router.message(Command("help", ignore_case=True))
    async def cmd_help(message: Message) -> None:
        await reply(
            message,
            "\n".join(
                [
                    "📖 <b>Команды</b>",
                    esc(SEPARATOR),
                    "/start — приветствие и кнопки",
                    "/apk (или /apt) — скачать последний APK",
                    "/version — проверить обновление",
                    "/link <code>КОД</code> — привязать Telegram",
                    "/status — привязка и Premium",
                    "/unlink — отвязать Telegram",
                    "/updates — все версии",
                    "/support — сообщить о проблеме",
                    "/help — эта справка",
                ]
            ),
            InlineKeyboardMarkup(
                inline_keyboard=[
                    [btn("Сообщить о проблеме", key="help", callback_data="support:new")],
                ]
            ),
        )

    # ── поддержка: описание + скриншот уходят владельцу ─────────────────────
    @router.message(Command("support", "report", "bug", ignore_case=True))
    async def cmd_support(message: Message, state: FSMContext) -> None:
        await _ask_problem(message, state)

    async def _ask_problem(message: Message, state: FSMContext) -> None:
        await state.set_state(SupportFlow.waiting_text)
        await state.update_data(category="other")
        await message.answer(
            "\n".join(
                [
                    f"{e('help')} <b>Сообщить о проблеме</b>",
                    esc(SEPARATOR),
                    "Опишите, что случилось — одним сообщением.",
                    "Можно приложить скриншот: сначала текст, потом фото.",
                    "",
                    "<i>Чем подробнее, тем быстрее починим.</i>",
                ]
            ),
            parse_mode="HTML",
            reply_markup=InlineKeyboardMarkup(
                inline_keyboard=[
                    [btn("Отмена", key="error", callback_data="support:cancel")],
                ]
            ),
        )

    @router.callback_query(F.data == "support:new")
    async def cb_support_new(query: CallbackQuery, state: FSMContext) -> None:
        await query.answer()
        await _ask_problem(query.message, state)

    @router.callback_query(F.data == "support:cancel")
    async def cb_support_cancel(query: CallbackQuery, state: FSMContext) -> None:
        await state.clear()
        await query.answer("Отменено")
        if query.message:
            await query.message.edit_text(
                "Обращение отменено.", parse_mode="HTML"
            )

    @router.message(SupportFlow.waiting_text)
    async def support_text(message: Message, state: FSMContext) -> None:
        text = (message.text or "").strip()
        if len(text) < 10:
            await message.answer(
                "Слишком коротко. Опишите проблему подробнее (минимум 10 символов)."
            )
            return

        await state.update_data(message=text)
        await state.set_state(SupportFlow.waiting_media)
        await message.answer(
            "\n".join(
                [
                    f"{e('success')} <b>Описание принято</b>",
                    esc(SEPARATOR),
                    "Пришлите скриншот или файл — либо отправьте без вложения.",
                ]
            ),
            parse_mode="HTML",
            reply_markup=InlineKeyboardMarkup(
                inline_keyboard=[
                    [btn("Отправить без скриншота", key="success", callback_data="support:send")],
                ]
            ),
        )

    @router.message(SupportFlow.waiting_media, F.photo | F.document | F.video)
    async def support_media(message: Message, state: FSMContext) -> None:
        data = await state.get_data()
        media_type, file_id = _extract_media(message)
        await _finish_ticket(
            message,
            state,
            data.get("message", ""),
            media_type=media_type,
            file_id=file_id,
        )

    @router.callback_query(F.data == "support:send")
    async def cb_support_send(query: CallbackQuery, state: FSMContext) -> None:
        data = await state.get_data()
        if not data.get("message"):
            await query.answer("Сначала опишите проблему", show_alert=True)
            return
        await query.answer("Отправляю…")
        await _finish_ticket(
            query.message, state, data["message"], user=query.from_user
        )

    def _extract_media(message: Message) -> tuple[str | None, str | None]:
        if message.photo:
            return "photo", message.photo[-1].file_id
        if message.document:
            return "document", message.document.file_id
        if message.video:
            return "video", message.video.file_id
        return None, None

    async def _finish_ticket(
        message: Message,
        state: FSMContext,
        text: str,
        *,
        media_type: str | None = None,
        file_id: str | None = None,
        user=None,
    ) -> None:
        user = user or message.from_user
        data = await state.get_data()
        await state.clear()

        ticket = {
            "telegram_id": user.id if user else 0,
            "username": user.username if user else None,
            "full_name": user.full_name if user else None,
            "category": data.get("category", "other"),
            "message": text,
            "media_type": media_type,
            "media_file_id": file_id,
            "app_version": settings.app_version,
        }

        ticket_id = None
        try:
            row = await db.insert_returning("support_tickets", ticket)
            ticket_id = (row or {}).get("id")
        except Exception as exc:  # noqa: BLE001
            log.exception("support insert failed: %s", exc)

        await _notify_owner(settings, ticket, media_type, file_id, ticket_id)

        await message.answer(
            "\n".join(
                [
                    f"{e('success')} <b>Обращение отправлено</b>",
                    esc(SEPARATOR),
                    "Мы получили описание и вложение.",
                    "Ответ придёт сюда же, в этот чат.",
                ]
            ),
            parse_mode="HTML",
            reply_markup=main_keyboard(has_link=False),
        )

    async def _notify_owner(
        settings: Settings,
        ticket: dict,
        media_type: str | None,
        file_id: str | None,
        ticket_id: str | None,
    ) -> None:
        """Дублирует обращение владельцу через серверного бота (если есть токен)."""
        if not settings.admin_ids:
            return

        text = "\n".join(
            [
                f"{e('help')} <b>НОВОЕ ОБРАЩЕНИЕ</b>",
                esc(SEPARATOR),
                f"{e('profile')} От: <b>{esc(ticket.get('full_name') or '—')}</b>"
                + (
                    f" (@{esc(ticket['username'])})"
                    if ticket.get("username")
                    else ""
                ),
                f"{e('id', '🆔')} ID: <code>{esc(ticket.get('telegram_id'))}</code>",
                esc(SEPARATOR),
                esc(ticket.get("message", ""))[:3500],
                esc(SEPARATOR),
                f"{e('clock')} {esc(fmt_ts(None))} · v{esc(ticket.get('app_version') or '—')}",
                f"<code>{esc(ticket_id or 'без записи в БД')}</code>",
            ]
        )

        try:
            async with httpx.AsyncClient(timeout=30.0) as client:
                base = settings.api_base or "https://api.telegram.org/bot"
                if not base.endswith("/bot"):
                    base = f"{base}/bot"
                for admin_id in settings.admin_ids:
                    await client.post(
                        f"{base}{settings.bot_token}/sendMessage",
                        json={
                            "chat_id": admin_id,
                            "text": text,
                            "parse_mode": "HTML",
                        },
                    )
                    if media_type and file_id:
                        method = {
                            "photo": "sendPhoto",
                            "video": "sendVideo",
                            "document": "sendDocument",
                        }[media_type]
                        key = {
                            "photo": "photo",
                            "video": "video",
                            "document": "document",
                        }[media_type]
                        await client.post(
                            f"{base}{settings.bot_token}/{method}",
                            json={"chat_id": admin_id, key: file_id},
                        )
        except Exception:  # noqa: BLE001
            log.warning("support notify failed", exc_info=True)

    # ── callbacks ───────────────────────────────────────────────────────────
    @router.callback_query(F.data == "update")
    async def cb_update(query: CallbackQuery) -> None:
        await query.answer()
        if query.message:
            await send_latest(query.message)

    @router.callback_query(F.data == "updates")
    async def cb_updates(query: CallbackQuery) -> None:
        await query.answer()
        if query.message:
            await cmd_updates(query.message)

    @router.callback_query(F.data == "status")
    async def cb_status(query: CallbackQuery) -> None:
        await query.answer()
        if query.message:
            await cmd_status(query.message)

    @router.callback_query(F.data == "link_help")
    async def cb_link_help(query: CallbackQuery) -> None:
        await query.answer()
        if query.message:
            await query.message.answer(
                f"{e('lock')} <b>Привязка</b>\n\n"
                "Ather → Профиль → «Привязать Telegram».\n"
                "Приложение покажет код, отправьте:\n"
                "<code>/link 123456</code>",
                parse_mode="HTML",
            )

    @router.callback_query(F.data == "whats_new")
    async def cb_whats_new(query: CallbackQuery) -> None:
        await query.answer()
        if query.message:
            lines = [
                f"{e('sparkles')} <b>ЧТО НОВОГО В v3.0.1</b>",
                esc(SEPARATOR),
                *WHATS_NEW,
                esc(SEPARATOR),
            ]
            await query.message.answer("\n".join(lines), parse_mode="HTML")

    @router.callback_query(F.data == "help")
    async def cb_help(query: CallbackQuery) -> None:
        await query.answer()
        if query.message:
            await cmd_help(query.message)

    # ── виджет «проверить версию» (нативный aiogram) ─────────────────────────
    register_version_widget(
        widget_router,
        settings,
        db,
        device_arch=device_arch,
        version_caption=version_caption,
    )
    dp.include_router(widget_router)

    dp.include_router(router)

    # SYS//: неизвестные сообщения не должны «молчать» — логируем тип и
    # в личке отвечаем подсказкой. Отдельный роутер строго последним,
    # чтобы не перехватывать известные команды.
    fallback_router = Router(name="fallback")

    @fallback_router.message()
    async def on_unhandled(message: Message) -> None:
        log.info(
            "unhandled message: chat=%s type=%s text=%r",
            message.chat.id,
            message.chat.type,
            (message.text or "")[:80],
        )
        if message.chat.type == "private":
            await message.answer(
                f"{e('robot')} <b>Неизвестная команда</b>\n"
                f"{esc(SEPARATOR)}\n"
                "Доступные команды:\n"
                "<code>/start</code> · <code>/apk</code> · <code>/apt</code> · "
                "<code>/version</code> · <code>/updates</code> · "
                "<code>/link 123456</code> · <code>/unlink</code> · "
                "<code>/status</code> · <code>/support</code> · <code>/help</code>",
                parse_mode="HTML",
            )

    dp.include_router(fallback_router)


# ─────────────────────────────────────────────────────────────────────────────
async def main() -> None:
    settings = load_settings(user_bot=True)
    validate(settings, require_admin=False)
    logging.basicConfig(
        level=getattr(logging, settings.log_level, logging.INFO),
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
    )

    bot = build_bot(settings)
    db = Supabase(settings)
    dp = Dispatcher()
    widget_router = Router(name='widgets')
    register_handlers(dp, settings, db, widget_router)

    try:
        me = await bot.get_me()
        log.info("starting as @%s", me.username)

        # SYS//: aiogram 3 не снимает webhook автоматически. Если он остался
        # с прошлой версии — polling молча не получает обновления.
        # drop_pending_updates=False: не теряем уже отправленные команды.
        try:
            await bot.delete_webhook(drop_pending_updates=False)
            log.info("webhook cleared — polling mode")
        except Exception as exc:  # noqa: BLE001
            log.warning("delete_webhook failed: %s", exc)

        info = await bot.get_webhook_info()
        if info.url:
            log.error("webhook still set: %s", info.url)
        else:
            log.info(
                "webhook url empty, pending=%s", info.pending_update_count
            )

        await _set_commands(bot)
        await dp.start_polling(bot, allowed_updates=dp.resolve_used_update_types())
    finally:
        await db.close()
        await bot.session.close()


async def _set_commands(bot: Bot) -> None:
    """SYS//: меню команд в Telegram (кнопка «/» и автодополнение)."""
    try:
        await bot.set_my_commands(
            [
                BotCommand(command="start", description="Начать / открыть приложение"),
                BotCommand(command="apk", description="Скачать последний APK"),
                BotCommand(command="apt", description="Скачать APK (алиас)"),
                BotCommand(command="version", description="Проверить версию"),
                BotCommand(command="updates", description="Все версии"),
                BotCommand(command="link", description="Привязать Telegram: /link 123456"),
                BotCommand(command="unlink", description="Отвязать Telegram"),
                BotCommand(command="status", description="Статус аккаунта"),
                BotCommand(command="support", description="Поддержка"),
                BotCommand(command="help", description="Все команды"),
            ]
        )
        log.info("bot commands menu updated")
    except Exception as exc:  # noqa: BLE001
        log.warning("set_my_commands failed: %s", exc)


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        sys.exit(0)
