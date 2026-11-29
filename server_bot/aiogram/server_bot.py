"""Ather admin bot — aiogram 3.x.

    /start /help       — команды
    /release [ver]     — сборка APK на сервере (build_and_notify.sh) + карточка
    /backup            — дамп БД (json.gz), отправка файла, аудит
    /last_backup       — последний бэкап без создания нового
    /backup_list       — список бэкапов
    /status            — контейнеры Docker + CPU/RAM/диск
    /apk               — карточка последней версии (виджет)
    /notify_update     — рассылка через пользовательского бота

Все команды требуют ADMIN_ID (см. middleware AdminOnly).
"""

from __future__ import annotations

import asyncio
import logging
import os
import sys
from datetime import datetime
from pathlib import Path

import httpx
import psutil
from aiogram import Bot, Dispatcher, F, Router
from aiogram.client.default import DefaultBotProperties
from aiogram.client.telegram import TelegramAPIServer
from aiogram.enums import ParseMode
from aiogram.exceptions import TelegramAPIError
from aiogram.filters import Command, CommandObject
from aiogram.types import (
    BotCommand,
    CallbackQuery,
    InlineKeyboardButton,
    InlineKeyboardMarkup,
    Message,
    WidgetQuery,
)

from botlib import (
    SEPARATOR,
    Settings,
    Supabase,
    disk_free,
    fetch_apk,
    fmt_ts,
    gzip_json,
    h,
    human_age,
    human_bytes,
    load_settings,
    md,
    now_utc,
    prune,
    release_keyboard,
    release_text,
    run,
    send_ephemeral,
    send_release_widget,
    validate,
)
from release_widget import (
    register_widget_handlers,
    send_release_widget as send_release_widget_v2,
)
from ui import btn, e, esc, icon_id, send_sticker

log = logging.getLogger("ather-admin-bot")

BACKUP_TABLES = [
    "profiles",
    "chats",
    "chat_participants",
    "messages",
    "user_roles",
    "content_reports",
    "feature_flags",
    "app_versions",
    "feed_posts",
    "feed_comments",
    "sticker_packs",
    "sticker_items",
]

MAX_BACKUPS = 5


# ─────────────────────────────────────────────────────────────────────────────
# Guard: only ADMIN_ID
# ─────────────────────────────────────────────────────────────────────────────
class AdminOnly:
    """Rejects every update from anyone outside ADMIN_ID.

    Исключение — публичные команды выдачи APK: их должен уметь вызвать любой,
    иначе `/apk` у не-админа выглядит как «Неизвестная команда».
    """

    PUBLIC_COMMANDS = {"apk", "apt", "app"}

    def __init__(self, settings: Settings) -> None:
        self._s = settings

    async def __call__(self, handler, event, data):  # type: ignore[no-untyped-def]
        user = data.get("event_from_user")
        if user is not None and self._s.is_admin(user.id):
            return await handler(event, data)

        if isinstance(event, Message):
            command = (event.text or "").lstrip("/").split()
            name = command[0].split("@")[0].lower() if command else ""
            if name in self.PUBLIC_COMMANDS:
                return await handler(event, data)
            log.warning("denied %s (%s)", user.id if user else "?", event.text)
        elif isinstance(event, CallbackQuery):
            await event.answer("⛔ Нет доступа", show_alert=True)
        return None


# ─────────────────────────────────────────────────────────────────────────────
# Bot
# ─────────────────────────────────────────────────────────────────────────────
def build_bot(settings: Settings) -> Bot:
    """Creates the bot; routes traffic through the Worker when configured."""
    kwargs: dict = {
        "token": settings.bot_token,
        "default": DefaultBotProperties(parse_mode=ParseMode.HTML),
    }
    if settings.api_base:
        from aiogram.client.session.aiohttp import AiohttpSession

        # Worker mirrors `https://host/bot<token>/<method>`; from_base() adds
        # the `/bot{token}/{method}` part itself, so pass only the host.
        host = settings.api_base.rsplit("/bot", 1)[0]
        kwargs["session"] = AiohttpSession(
            api=TelegramAPIServer.from_base(host)
        )
    return Bot(**kwargs)


# ─────────────────────────────────────────────────────────────────────────────
# Backups
# ─────────────────────────────────────────────────────────────────────────────
async def create_backup(db: Supabase, settings: Settings) -> dict:
    settings.backup_dir.mkdir(parents=True, exist_ok=True)

    version = "unreleased"
    try:
        row = await db.latest_version()
        version = str((row or {}).get("version") or version)
    except Exception:  # noqa: BLE001
        pass

    stamp = now_utc().strftime("%Y%m%d_%H%M%S")
    safe_version = "".join(c if c.isalnum() or c in "._-" else "_" for c in version)
    path = settings.backup_dir / f"ather_backup_{safe_version}_{stamp}.json.gz"

    payload: dict = {
        "exported_at": now_utc().isoformat(),
        "version": version,
        "supabase_url": settings.supabase_url,
        "tables": {},
    }
    errors: list[str] = []
    total_rows = 0

    for table in BACKUP_TABLES:
        try:
            rows = await db.select(table, select="*", limit="100000")
            payload["tables"][table] = rows
            total_rows += len(rows)
        except Exception as exc:  # noqa: BLE001
            log.warning("backup %s failed: %s", table, exc)
            payload["tables"][table] = {"error": str(exc)}
            errors.append(table)

    gzip_json(payload, path)
    prune(settings.backup_dir, "ather_backup_*.json.gz", MAX_BACKUPS)

    return {
        "path": str(path),
        "name": path.name,
        "version": version,
        "rows": total_rows,
        "tables_ok": len(BACKUP_TABLES) - len(errors),
        "tables_total": len(BACKUP_TABLES),
        "size_bytes": path.stat().st_size,
        "size_human": human_bytes(path.stat().st_size),
        "errors": errors,
        "created_at": now_utc().isoformat(),
    }


def backup_caption(summary: dict) -> str:
    lines = [
        f"{e('backup')} <b>БЭКАП БАЗЫ ДАННЫХ</b>",
        esc(SEPARATOR),
        f"{e('document')} <b>Размер:</b> {esc(summary['size_human'])}",
        f"{e('stats')} <b>Строк:</b> {esc(summary['rows'])}",
        f"{e('folder')} <b>Таблиц:</b> {esc(summary['tables_ok'])}/{esc(summary['tables_total'])}",
        f"{e('package')} <b>Версия:</b> {esc(summary['version'])}",
        f"{e('clock')} <b>Время:</b> {esc(fmt_ts(summary['created_at']))}",
    ]
    if summary["errors"]:
        lines += [
            esc(SEPARATOR),
            f"{e('warning')} <b>Ошибки:</b> {esc(', '.join(summary['errors']))}",
        ]
    lines += [esc(SEPARATOR), f"<code>{esc(summary['name'])}</code>"]
    return "\n".join(lines)


def backup_files(settings: Settings, limit: int = 10) -> list[Path]:
    if not settings.backup_dir.exists():
        return []
    return sorted(
        settings.backup_dir.glob("ather_backup_*.json.gz"),
        key=lambda p: p.stat().st_mtime,
        reverse=True,
    )[:limit]


def backup_list_text(settings: Settings) -> str:
    files = backup_files(settings)
    lines = [f"{e('backup')} <b>СПИСОК БЭКАПОВ</b>", esc(SEPARATOR)]
    if not files:
        return "\n".join(lines + [esc("бэкапов нет")])
    for index, path in enumerate(files, start=1):
        stamp = datetime.fromtimestamp(path.stat().st_mtime)
        lines.append(
            f"{esc(index)}. <code>{esc(path.name)}</code>\n"
            f"    {esc(human_bytes(path.stat().st_size))} · {esc(stamp.strftime('%d.%m %H:%M'))}"
        )
    lines += [esc(SEPARATOR), f"{e('document')} <b>Всего:</b> {esc(len(files))}"]
    return "\n".join(lines)


def backup_list_keyboard(settings: Settings) -> InlineKeyboardMarkup:
    buttons: list[list[InlineKeyboardButton]] = [
        [
            btn("Сделать новый", key="backup", callback_data="backup:new"),
            btn("Обновить", key="refresh", callback_data="backup:list"),
        ]
    ]
    for index, path in enumerate(backup_files(settings, limit=5), start=1):
        buttons.append(
            [
                btn(
                    f"#{index} {path.name[-18:]}",
                    key="download",
                    callback_data=f"backup:get:{path.name}"[:64],
                )
            ]
        )
    return InlineKeyboardMarkup(inline_keyboard=buttons)


# ─────────────────────────────────────────────────────────────────────────────
# Status
# ─────────────────────────────────────────────────────────────────────────────
async def docker_containers() -> list[dict]:
    code, out = await run(
        ["docker", "ps", "-a", "--format", "{{.Names}}|{{.State}}|{{.Status}}"],
        timeout=25,
    )
    if code != 0:
        return []
    items = []
    for line in out.splitlines():
        parts = line.strip().split("|")
        if len(parts) >= 2:
            items.append(
                {
                    "name": parts[0],
                    "state": parts[1],
                    "status": parts[2] if len(parts) > 2 else "",
                }
            )
    return items


async def status_text(settings: Settings) -> str:
    cpu = psutil.cpu_percent(interval=0.4)
    mem = psutil.virtual_memory()
    try:
        load1, load5, load15 = os.getloadavg()
    except (AttributeError, OSError):
        load1 = load5 = load15 = 0.0
    boot = datetime.now().timestamp() - psutil.boot_time()

    # SYS//: состояние юнитов ботов — как в ТЗ (/status).
    units = await service_states(["ather_bot", "ather_user_bot"])

    lines = [
        f"{e('server')} <b>СТАТУС СЕРВЕРА</b>",
        esc(SEPARATOR),
        f"{e('stats')} <b>CPU:</b> {esc(f'{cpu:.0f}')}% · load {esc(f'{load1:.2f}/{load5:.2f}/{load15:.2f}')}",
        f"{e('package')} <b>RAM:</b> {esc(human_bytes(mem.used))} / {esc(human_bytes(mem.total))} "
        f"({esc(f'{mem.percent:.0f}')}%)",
        f"{e('folder')} <b>Диск:</b> {esc(disk_free(settings.app_dir))}",
        f"{e('clock')} <b>Uptime:</b> {esc(human_age(boot))}",
        esc(SEPARATOR),
        f"{e('robot')} <b>Сервисы</b>",
    ]

    for unit, state in units.items():
        icon = e("success") if state == "active" else e("error")
        lines.append(f"{icon} <code>{esc(unit)}</code> — {esc(state)}")

    lines.append(esc(SEPARATOR))
    lines.append(f"{e('robot')} <b>Контейнеры</b>")

    containers = await docker_containers()
    if not containers:
        lines.append(esc("docker не запущен / нет прав"))
    else:
        for item in containers[:14]:
            icon = e("success") if item["state"] == "running" else e("error")
            lines.append(
                f"{icon} <code>{esc(item['name'])}</code> — {esc(item['status'] or item['state'])}"
            )

    return "\n".join(lines)


async def service_states(names: list[str]) -> dict[str, str]:
    """`systemctl is-active` для каждого юнита (Linux); на других ОС — n/a."""
    if not sys.platform.startswith("linux"):
        return {name: "n/a" for name in names}

    code, out = await run(
        ["systemctl", "is-active", *names], timeout=15
    )
    states = out.split()
    if len(states) != len(names):
        return {name: "unknown" for name in names}
    return dict(zip(names, states))


# ─────────────────────────────────────────────────────────────────────────────
# Broadcast
# ─────────────────────────────────────────────────────────────────────────────
async def notify_users(settings: Settings, version: str, notes: str, url: str) -> dict:
    if not settings.user_bot_token:
        raise RuntimeError("USER_BOT_TOKEN не задан")

    db = Supabase(settings)
    try:
        rows = await db.select(
            "profiles",
            select="telegram_id",
            telegram_id="not.is.null",
            limit="5000",
        )
    finally:
        await db.close()

    recipients = [
        int(row["telegram_id"])
        for row in rows
        if str(row.get("telegram_id", "")).lstrip("-").isdigit()
    ]

    text = "\n".join(
        [
            f"{e('sparkles')} <b>Доступно обновление Ilito v{esc(version)}</b>",
            esc(SEPARATOR),
            esc(notes or "Новые фичи и исправления"),
            esc(SEPARATOR),
            "Нажмите, чтобы скачать.",
        ]
    )
    keyboard = {
        "inline_keyboard": [
            [
                {
                    "text": "Скачать APK",
                    "url": url,
                    "icon_custom_emoji_id": icon_id("download"),
                }
            ],
        ]
    }

    import httpx

    base = settings.api_base or "https://api.telegram.org/bot"
    if not base.endswith("/bot"):
        base = f"{base}/bot"
    sent = 0
    async with httpx.AsyncClient(timeout=httpx.Timeout(30.0, connect=10.0)) as client:
        for chat_id in recipients:
            try:
                resp = await client.post(
                    f"{base}{settings.user_bot_token}/sendMessage",
                    json={
                        "chat_id": chat_id,
                        "text": text,
                        "parse_mode": "HTML",
                        "reply_markup": keyboard,
                        "disable_web_page_preview": True,
                    },
                )
                if resp.status_code == 200:
                    sent += 1
            except httpx.HTTPError:
                log.warning("notify %s failed", chat_id, exc_info=True)

    return {"sent": sent, "total": len(recipients)}


# ─────────────────────────────────────────────────────────────────────────────
# Handlers
# ─────────────────────────────────────────────────────────────────────────────
def register_handlers(
    dp: Dispatcher, settings: Settings, db: Supabase, widget_router: Router
) -> None:
    router = Router(name="admin")
    router.message.middleware(AdminOnly(settings))
    router.callback_query.middleware(AdminOnly(settings))

    @router.message(Command("start", "help", "menu", ignore_case=True))
    async def cmd_start(message: Message) -> None:
        docker_ok = await _has_docker()
        text = "\n".join(
            [
                f"{e('robot')} <b>ATHER ADMIN BOT</b>",
                esc(SEPARATOR),
                "<code>/release 3.2.0 \"что нового\"</code> — сборка и публикация",
                "<code>/backup</code> — дамп БД и отправка файла",
                "<code>/last_backup</code> · <code>/backup_list</code> — бэкапы",
                "<code>/status</code> — Docker, CPU, RAM, диск",
                "<code>/apk</code> — карточка последней версии",
                "<code>/notify_update 3.2.0 \"текст\"</code> — рассылка",
                esc(SEPARATOR),
                (f"{e('success')} docker: ok" if docker_ok else f"{e('error')} docker: нет"),
            ]
        )
        await send_sticker(message.bot, message.chat.id, "welcome")
        await message.answer(
            text,
            parse_mode="HTML",
            reply_markup=release_keyboard(None),
            disable_web_page_preview=True,
        )

    @router.message(Command("apk", "apt", "app", ignore_case=True))
    async def cmd_apk(message: Message) -> None:
        row = await db.latest_version()

        # SYS//: стикер — необязательный акцент, его сбой не должен убивать /apk.
        try:
            await send_sticker(message.bot, message.chat.id, "success")
        except Exception:  # noqa: BLE001
            log.warning("apk: sticker failed", exc_info=True)

        try:
            await send_release_widget_v2(
                message.bot,
                message.chat.id,
                row,
            )
        except Exception:  # noqa: BLE001
            # Виджет/сеть упали — гарантированно отдаём HTML-карточку.
            log.exception("apk: widget failed, sending card fallback")
            await message.answer(
                release_text(row),
                parse_mode="HTML",
                reply_markup=release_keyboard(row),
                disable_web_page_preview=True,
            )

    @router.message(Command("status", "stats", "disk", "uptime", ignore_case=True))
    async def cmd_status(message: Message) -> None:
        # В группе — ephemeral (receiver_user_id): видит только вызвавший.
        await send_ephemeral(
            message.bot,
            message,
            await status_text(settings),
            reply_markup=None,
        )

    @router.message(Command("backup", ignore_case=True))
    async def cmd_backup(message: Message) -> None:
        status = await message.answer(
            f"{e('backup')} <b>Готовлю бэкап…</b>", parse_mode="HTML"
        )
        try:
            summary = await create_backup(db, settings)
        except Exception as exc:  # noqa: BLE001
            await status.edit_text(
                f"{e('error')} <b>Бэкап не удался:</b> {esc(exc)}", parse_mode="HTML"
            )
            return

        await db.audit(
            "bot_backup",
            telegram_id=message.from_user.id if message.from_user else None,
            file=summary["name"],
            size_bytes=summary["size_bytes"],
            rows=summary["rows"],
            tables_errors=summary["errors"],
        )

        with open(summary["path"], "rb") as handle:
            from aiogram.types import BufferedInputFile

            await message.answer_document(
                BufferedInputFile(handle.read(), filename=summary["name"]),
                caption=backup_caption(summary),
                parse_mode="HTML",
                reply_markup=InlineKeyboardMarkup(
                    inline_keyboard=[
                        [
                            btn(
                                "Список бэкапов",
                                key="folder",
                                callback_data="backup:list",
                            ),
                            btn(
                                "Сделать новый",
                                key="backup",
                                callback_data="backup:new",
                            ),
                        ]
                    ]
                ),
            )
        await status.delete()
        await send_sticker(message.bot, message.chat.id, "success")

    @router.message(Command("last_backup", ignore_case=True))
    async def cmd_last_backup(message: Message) -> None:
        files = backup_files(settings, limit=1)
        if not files:
            await message.answer(
                f"{e('folder')} Бэкапов пока нет — <code>/backup</code>",
                parse_mode="HTML",
            )
            return
        path = files[0]
        from aiogram.types import FSInputFile

        await message.answer_document(
            FSInputFile(path),
            caption=(
                f"{e('backup')} <b>Последний бэкап</b>\n"
                f"{esc(SEPARATOR)}\n"
                f"<code>{esc(path.name)}</code>\n"
                f"{esc(human_bytes(path.stat().st_size))}"
            ),
            parse_mode="HTML",
        )

    @router.message(Command("backup_list", ignore_case=True))
    async def cmd_backup_list(message: Message) -> None:
        await message.answer(
            backup_list_text(settings),
            parse_mode="HTML",
            reply_markup=backup_list_keyboard(settings),
        )

    @router.callback_query(F.data == "backup:list")
    async def cb_backup_list(query: CallbackQuery) -> None:
        await query.answer()
        if query.message:
            await query.message.edit_text(
                backup_list_text(settings),
                parse_mode="HTML",
                reply_markup=backup_list_keyboard(settings),
            )

    @router.callback_query(F.data == "backup:new")
    async def cb_backup_new(query: CallbackQuery) -> None:
        await query.answer("Готовлю бэкап…")
        summary = await create_backup(db, settings)
        await db.audit(
            "bot_backup",
            telegram_id=query.from_user.id,
            file=summary["name"],
            size_bytes=summary["size_bytes"],
            source="callback",
        )
        from aiogram.types import FSInputFile

        await query.message.answer_document(
            FSInputFile(summary["path"]),
            caption=backup_caption(summary),
            parse_mode="HTML",
        )
        await send_sticker(query.bot, query.message.chat.id, "success")

    @router.callback_query(F.data.startswith("backup:get:"))
    async def cb_backup_get(query: CallbackQuery) -> None:
        name = (query.data or "").split(":", 2)[-1]
        path = settings.backup_dir / name
        if not path.exists():
            await query.answer("Файл не найден", show_alert=True)
            return
        await query.answer("Отправляю…")
        from aiogram.types import FSInputFile

        await query.message.answer_document(
            FSInputFile(path),
            caption=f"{e('backup')} <code>{esc(path.name)}</code>",
            parse_mode="HTML",
        )

    @router.callback_query(F.data == "release:refresh")
    async def cb_release_refresh(query: CallbackQuery) -> None:
        row = await db.latest_version()
        await query.answer("Обновляю…")
        if query.message:
            await query.message.edit_text(
                release_text(row),
                parse_mode="HTML",
                reply_markup=release_keyboard(row),
                disable_web_page_preview=True,
            )

    @router.callback_query(F.data == "release:notify")
    async def cb_release_notify(query: CallbackQuery) -> None:
        row = await db.latest_version()
        if not row:
            await query.answer("Нет опубликованной версии", show_alert=True)
            return
        await query.answer("Рассылаю…")
        url = row.get("apk_universal_url") or row.get("url") or row.get("apk_arm64_url") or ""
        try:
            result = await notify_users(
                settings,
                str(row.get("version")),
                str(row.get("release_notes") or ""),
                str(url),
            )
        except Exception as exc:  # noqa: BLE001
            await query.message.answer(
                f"{e('error')} {esc(exc)}", parse_mode="HTML"
            )
            return
        await query.message.answer(
            f"{e('success')} Отправлено <b>{esc(result['sent'])}</b> из {esc(result['total'])}",
            parse_mode="HTML",
        )

    @router.message(Command("notify_update", ignore_case=True))
    async def cmd_notify_update(message: Message, command: CommandObject) -> None:
        args = (command.args or "").strip()
        if not args:
            await message.answer(
                '<code>/notify_update 3.2.0 "что нового"</code>', parse_mode="HTML"
            )
            return

        version, _, notes = args.partition(" ")
        notes = notes.strip().strip('"«»')
        row = await db.latest_version()
        url = (row or {}).get("apk_universal_url") or (row or {}).get("url") or ""
        status = await message.answer(
            f"{e('sparkles')} <b>Рассылаю…</b>", parse_mode="HTML"
        )

        result = await notify_users(settings, version.lstrip("vV"), notes, str(url))
        await db.audit(
            "bot_notify_update",
            telegram_id=message.from_user.id if message.from_user else None,
            version=version,
            sent=result["sent"],
            total=result["total"],
        )
        await status.edit_text(
            "\n".join(
                [
                    f"{e('success')} <b>Уведомление отправлено</b>",
                    esc(SEPARATOR),
                    f"{e('package')} Версия: <b>{esc(version)}</b>",
                    f"{e('profile')} Доставлено: <b>{esc(result['sent'])}</b> из {esc(result['total'])}",
                ]
            ),
            parse_mode="HTML",
        )

    @router.message(Command("release", ignore_case=True))
    async def cmd_release(message: Message, command: CommandObject) -> None:
        raw = (command.args or "").strip()
        if not raw:
            await message.answer(
                '<code>/release 3.2.0 "что нового"</code> — сборка через build_and_notify.sh',
                parse_mode="HTML",
            )
            return

        version, _, notes = raw.partition(" ")
        version = version.lstrip("vV")
        notes = notes.strip().strip('"«»') or "Новые фичи и исправления"

        if not settings.release_script.exists():
            await message.answer(
                f"{e('error')} Скрипт не найден: <code>{esc(settings.release_script)}</code>",
                parse_mode="HTML",
            )
            return

        status = await message.answer(
            f"{e('server')} <b>Сборка Ather {esc(version)}…</b>\n"
            f"{esc(SEPARATOR)}\n"
            "<code>flutter build apk --release</code>",
            parse_mode="HTML",
        )

        code, output = await run(
            ["bash", str(settings.release_script), version, notes],
            cwd=settings.app_dir,
            timeout=3600,
        )

        await db.audit(
            "bot_release",
            telegram_id=message.from_user.id if message.from_user else None,
            version=version,
            exit_code=code,
        )

        tail = esc("\n".join(output.strip().splitlines()[-12:])[:1800])
        if code != 0:
            await status.edit_text(
                f"{e('error')} <b>Сборка не удалась</b> (code {esc(code)})\n"
                f"<pre>{tail}</pre>",
                parse_mode="HTML",
            )
            return

        row = await db.latest_version()
        await status.edit_text(
            "\n".join(
                [
                    f"{e('rocket')} <b>Ather {esc(version)} опубликован</b>",
                    esc(SEPARATOR),
                    f"<pre>{tail}</pre>",
                ]
            ),
            parse_mode="HTML",
        )
        await send_sticker(message.bot, message.chat.id, "success")
        await send_release_widget_v2(
            message.bot,
            message.chat.id,
            row,
        )

    # ── обращения пользователей (support_tickets) ────────────────────────────
    @router.message(Command("support", "tickets", ignore_case=True))
    async def cmd_support_inbox(message: Message, command: CommandObject) -> None:
        status = (command.args or "new").strip()
        try:
            rows = await db.select(
                "support_tickets",
                select="*",
                status=f"eq.{status}",
                order="created_at.desc",
                limit="10",
            )
        except httpx.HTTPError as exc:
            await message.answer(
                f"{e('error')} Не удалось загрузить обращения: {esc(exc)}",
                parse_mode="HTML",
            )
            return

        if not rows:
            await message.answer(
                f"{e('folder')} Обращений со статусом "
                f"<code>{esc(status)}</code> нет.",
                parse_mode="HTML",
            )
            return

        for ticket in rows:
            body = "\n".join(
                [
                    f"{e('help')} <b>ОБРАЩЕНИЕ</b>",
                    esc(SEPARATOR),
                    f"{e('profile')} <b>{esc(ticket.get('full_name') or '—')}</b>"
                    + (
                        f" (@{esc(ticket.get('username'))})"
                        if ticket.get("username")
                        else ""
                    ),
                    f"<code>{esc(ticket.get('telegram_id'))}</code>",
                    esc(SEPARATOR),
                    esc((ticket.get("message") or "")[:3500]),
                    esc(SEPARATOR),
                    f"{e('clock')} {esc(fmt_ts(ticket.get('created_at')))}",
                    f"v{esc(ticket.get('app_version') or '—')} · "
                    f"<code>{esc(ticket.get('status'))}</code>",
                ]
            )
            await message.answer(
                body,
                parse_mode="HTML",
                reply_markup=InlineKeyboardMarkup(
                    inline_keyboard=[
                        [
                            btn(
                                "Закрыть",
                                key="success",
                                callback_data=f"support:close:{ticket['id']}"[:64],
                            )
                        ]
                    ]
                ),
            )

            media_type = ticket.get("media_type")
            file_id = ticket.get("media_file_id")
            if media_type and file_id:
                try:
                    method = {
                        "photo": "send_photo",
                        "video": "send_video",
                        "document": "send_document",
                    }[media_type]
                    key = {
                        "photo": "photo",
                        "video": "video",
                        "document": "document",
                    }[media_type]
                    await getattr(message.bot, method)(
                        message.chat.id, **{key: file_id}
                    )
                except TelegramAPIError:
                    await message.answer("Вложение недоступно.")

    @router.callback_query(F.data.startswith("support:close:"))
    async def cb_support_close(query: CallbackQuery) -> None:
        ticket_id = (query.data or "").split(":", 2)[-1]
        try:
            await db.patch(
                "support_tickets",
                {"status": "closed"},
                params={"id": f"eq.{ticket_id}"},
            )
        except httpx.HTTPError as exc:
            await query.answer(f"Ошибка: {exc}"[:180], show_alert=True)
            return
        await query.answer("Закрыто")
        if query.message:
            await query.message.edit_reply_markup(reply_markup=None)

    # ── widget queries (Bot API 10.x, нативный aiogram) ──────────────────────
    # Виджет не имеет сети и не может скачать файл сам: кнопка шлёт
    # TelegramWidget.request('download'), бот отвечает и отправляет документ.
    register_widget_handlers(widget_router, settings, db)
    dp.include_router(widget_router)

    dp.include_router(router)

    # SYS//: диагностика — раньше «неизвестные» апдейты просто логировались
    # строкой "is not handled" и бот молчал. Теперь видно тип чата/текст,
    # а в личке приходит подсказка вместо тишины. Отдельный роутер строго
    # последним, чтобы не перехватывать известные команды.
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
                "<code>/backup</code> · <code>/status</code> · "
                "<code>/release</code> · <code>/notify_update</code> · "
                "<code>/support</code> · <code>/help</code>",
                parse_mode="HTML",
            )

    dp.include_router(fallback_router)


async def _has_docker() -> bool:
    code, _ = await run(["docker", "--version"], timeout=10)
    return code == 0


# ─────────────────────────────────────────────────────────────────────────────
# Entrypoint
# ─────────────────────────────────────────────────────────────────────────────
async def main() -> None:
    settings = load_settings()
    validate(settings)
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
        log.info("starting as @%s; admins=%s", me.username, sorted(settings.admin_ids))

        # SYS//: aiogram 3 НЕ снимает webhook сам. Если он когда-то был
        # установлен (другой версией кода), polling молча получает пустоту
        # или 409 Conflict — ровно симптом «бот не отвечает».
        # drop_pending_updates=False: не теряем сообщения пользователей.
        try:
            await bot.delete_webhook(drop_pending_updates=False)
            log.info("webhook cleared — polling mode")
        except Exception as exc:  # noqa: BLE001
            log.warning("delete_webhook failed: %s", exc)

        info = await bot.get_webhook_info()
        if info.url:
            log.error("webhook is still set: %s", info.url)

        await _set_commands(bot)
        await dp.start_polling(bot, allowed_updates=dp.resolve_used_update_types())
    finally:
        await db.close()
        await bot.session.close()


async def _set_commands(bot: Bot) -> None:
    """SYS//: меню команд — чтобы /apk был виден в списке у всех."""
    try:
        await bot.set_my_commands(
            [
                BotCommand(command="start", description="Меню бота"),
                BotCommand(command="apk", description="Карточка последнего APK"),
                BotCommand(command="apt", description="Карточка APK (алиас)"),
                BotCommand(command="status", description="CPU · RAM · диск · сервисы"),
                BotCommand(command="backup", description="Сделать бэкап БД"),
                BotCommand(command="last_backup", description="Последний бэкап"),
                BotCommand(command="backup_list", description="Список бэкапов"),
                BotCommand(command="release", description="Сборка и публикация"),
                BotCommand(command="notify_update", description="Рассылка обновления"),
                BotCommand(command="support", description="Обращения"),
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
