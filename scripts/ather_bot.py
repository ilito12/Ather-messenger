import os
import html
import shlex
import logging
import subprocess
from datetime import datetime, timezone

import requests
from telegram import Update, InlineKeyboardButton, InlineKeyboardMarkup
from telegram.ext import (
    Application,
    CommandHandler,
    CallbackQueryHandler,
    ContextTypes,
)

TELEGRAM_TOKEN = os.environ.get("TELEGRAM_TOKEN", "").strip()
OWNER_ID = int(os.environ.get("OWNER_ID", "0") or "0")
SUPABASE_URL = os.environ.get("SUPABASE_URL", "").rstrip("/")
SERVICE_KEY = os.environ.get("SERVICE_KEY", "").strip()
DB_URL = os.environ.get("ATHER_DB_URL", "").strip()
DB_PASSWORD = os.environ.get("SUPABASE_DB_PASSWORD", "").strip()
DB_HOST = os.environ.get("SUPABASE_DB_HOST", "db.xafgeschfbsowypcchjv.supabase.co").strip()

logging.basicConfig(
    format="%(asctime)s %(levelname)s %(name)s %(message)s",
    level=logging.INFO,
)
log = logging.getLogger("ather_bot")

HEADERS = {
    "apikey": SERVICE_KEY,
    "Authorization": f"Bearer {SERVICE_KEY}",
    "Content-Type": "application/json",
}


def is_owner(update: Update) -> bool:
    chat = update.effective_chat
    return bool(chat and chat.id == OWNER_ID)


def esc(value) -> str:
    return html.escape(str(value if value is not None else ""))


def sb_count(table: str) -> int:
    r = requests.get(
        f"{SUPABASE_URL}/rest/v1/{table}",
        headers={**HEADERS, "Prefer": "count=exact", "Range": "0-0"},
        params={"select": "*"},
        timeout=20,
    )
    r.raise_for_status()
    content_range = r.headers.get("Content-Range", "")
    if "/" in content_range:
        tail = content_range.rsplit("/", 1)[-1]
        if tail.isdigit():
            return int(tail)
    return len(r.json() or [])


def sb_get(table: str, params: dict):
    r = requests.get(
        f"{SUPABASE_URL}/rest/v1/{table}",
        headers=HEADERS,
        params=params,
        timeout=20,
    )
    r.raise_for_status()
    return r.json()


def sb_patch(table: str, params: dict, body: dict):
    r = requests.patch(
        f"{SUPABASE_URL}/rest/v1/{table}",
        headers={**HEADERS, "Prefer": "return=minimal"},
        params=params,
        json=body,
        timeout=20,
    )
    r.raise_for_status()
    return True


def get_stats_text() -> str:
    try:
        r = requests.post(
            f"{SUPABASE_URL}/rest/v1/rpc/admin_metrics",
            headers=HEADERS,
            json={},
            timeout=20,
        )
        if r.status_code == 200:
            d = r.json()
            return (
                f"👤 Юзеров: {d.get('users_total', '?')}\n"
                f"💬 Чатов: {d.get('chats_total', '?')}\n"
                f"✉️ Сообщений: {d.get('messages_total', '?')}\n"
                f"⭐ Premium: {d.get('premium_total', '?')}\n"
                f"🚫 Забанено: {d.get('users_banned', '?')}"
            )
        log.warning("admin_metrics HTTP %s: %s", r.status_code, r.text[:200])
    except Exception as e:  # noqa: BLE001
        log.warning("admin_metrics failed: %s", e)

    try:
        return (
            f"👤 Юзеров: {sb_count('profiles')}\n"
            f"💬 Чатов: {sb_count('chats')}\n"
            f"✉️ Сообщений: {sb_count('messages')}"
        )
    except Exception as e:  # noqa: BLE001
        return f"❌ Ошибка БД: {esc(e)}"


def get_docker_text() -> str:
    try:
        out = subprocess.run(
            ["docker", "ps", "--format", "{{.Names}}\t{{.Status}}"],
            capture_output=True,
            text=True,
            timeout=25,
            check=False,
        )
        text = out.stdout.strip()
        return text if text else "Нет запущенных контейнеров."
    except Exception as e:  # noqa: BLE001
        return f"Ошибка docker: {e}"


def get_disk_text() -> str:
    try:
        out = subprocess.run(
            ["df", "-h", "/", "/home"],
            capture_output=True,
            text=True,
            timeout=15,
            check=False,
        )
        return out.stdout.strip()
    except Exception as e:  # noqa: BLE001
        return f"Ошибка df: {e}"


def get_user_text(username: str) -> str:
    name = username.lstrip("@").strip()
    if not name:
        return "Использование: /user &lt;username&gt;"

    rows = sb_get(
        "profiles",
        {
            "select": "id,username,full_name,is_premium,last_seen,created_at",
            "username": f"eq.{name}",
            "limit": "1",
        },
    )
    if not rows:
        return f"Пользователь <b>{esc(name)}</b> не найден."

    p = rows[0]
    role = {}
    try:
        role_rows = sb_get(
            "user_roles",
            {
                "select": "role,is_premium,is_banned,is_shadowbanned,premium_until,ban_until,ban_reason",
                "user_id": f"eq.{p['id']}",
                "limit": "1",
            },
        )
        if role_rows:
            role = role_rows[0]
    except Exception as e:  # noqa: BLE001
        log.warning("user_roles lookup failed: %s", e)

    lines = [
        f"<b>{esc(p.get('full_name') or p.get('username') or name)}</b>",
        f"ID: <code>{esc(p.get('id'))}</code>",
        f"Username: @{esc(p.get('username'))}",
        f"Роль: <b>{esc(role.get('role', 'user'))}</b>",
        f"Premium: {'да' if (role.get('is_premium') or p.get('is_premium')) else 'нет'}",
        f"Бан: {'да' if role.get('is_banned') else 'нет'}",
        f"Shadowban: {'да' if role.get('is_shadowbanned') else 'нет'}",
    ]
    if role.get("premium_until"):
        lines.append(f"Premium до: {esc(role['premium_until'])}")
    if role.get("ban_until"):
        lines.append(f"Бан до: {esc(role['ban_until'])}")
    if role.get("ban_reason"):
        lines.append(f"Причина: {esc(role['ban_reason'])}")
    if p.get("created_at"):
        lines.append(f"Регистрация: {esc(p['created_at'])}")
    if p.get("last_seen"):
        lines.append(f"Был онлайн: {esc(p['last_seen'])}")
    return "\n".join(lines)


def build_backup_uri() -> str:
    if DB_URL:
        return DB_URL
    if DB_PASSWORD:
        return f"postgresql://postgres:{DB_PASSWORD}@{DB_HOST}:5432/postgres"
    return ""


def do_backup() -> str:
    uri = build_backup_uri()
    if not uri:
        raise RuntimeError(
            "Не задан ATHER_DB_URL или SUPABASE_DB_PASSWORD в /home/ilito12/ather_bot/.env"
        )

    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%d_%H-%M")
    path = f"/tmp/ather_backup_{stamp}.sql.gz"
    cmd = f"pg_dump {shlex.quote(uri)} | gzip > {shlex.quote(path)}"
    subprocess.run(cmd, shell=True, check=True, timeout=900)
    return path


def dashboard_keyboard() -> InlineKeyboardMarkup:
    return InlineKeyboardMarkup(
        [
            [
                InlineKeyboardButton("🔄 Обновить", callback_data="refresh"),
                InlineKeyboardButton("📊 Статистика", callback_data="stats"),
            ],
            [
                InlineKeyboardButton("💾 Бэкап БД", callback_data="backup"),
                InlineKeyboardButton("💽 Диск", callback_data="disk"),
            ],
            [
                InlineKeyboardButton("🐳 Docker", callback_data="docker"),
            ],
        ]
    )


def dashboard_text() -> str:
    return f"🖥 <b>СТАТУС ATHER</b>\n\n{get_stats_text()}"


async def start(update: Update, ctx: ContextTypes.DEFAULT_TYPE) -> None:
    if not is_owner(update):
        return
    await update.message.reply_text(
        "Привет, Босс! Я на связи 24/7.\n"
        "Команды: /dashboard, /stats, /status, /disk, /user, /backup"
    )


async def dashboard(update: Update, ctx: ContextTypes.DEFAULT_TYPE) -> None:
    if not is_owner(update):
        return
    await update.message.reply_text(
        dashboard_text(),
        parse_mode="HTML",
        reply_markup=dashboard_keyboard(),
    )


async def cmd_stats(update: Update, ctx: ContextTypes.DEFAULT_TYPE) -> None:
    if not is_owner(update):
        return
    await update.message.reply_text(get_stats_text())


async def cmd_status(update: Update, ctx: ContextTypes.DEFAULT_TYPE) -> None:
    if not is_owner(update):
        return
    await update.message.reply_text(
        f"🐳 <b>Docker</b>\n<pre>{esc(get_docker_text())}</pre>",
        parse_mode="HTML",
    )


async def cmd_disk(update: Update, ctx: ContextTypes.DEFAULT_TYPE) -> None:
    if not is_owner(update):
        return
    await update.message.reply_text(
        f"💽 <b>Диск</b>\n<pre>{esc(get_disk_text())}</pre>",
        parse_mode="HTML",
    )


async def cmd_user(update: Update, ctx: ContextTypes.DEFAULT_TYPE) -> None:
    if not is_owner(update):
        return
    arg = " ".join(ctx.args) if ctx.args else ""
    try:
        text = get_user_text(arg)
    except Exception as e:  # noqa: BLE001
        text = f"❌ Ошибка: {esc(e)}"
    await update.message.reply_text(text, parse_mode="HTML")


async def cmd_backup(update: Update, ctx: ContextTypes.DEFAULT_TYPE) -> None:
    if not is_owner(update):
        return
    msg = await update.message.reply_text("💾 Делаю дамп базы…")
    try:
        path = do_backup()
        with open(path, "rb") as fh:
            await ctx.bot.send_document(
                chat_id=OWNER_ID,
                document=fh,
                filename=os.path.basename(path),
            )
        os.remove(path)
        await msg.edit_text("✅ Бэкап готов и отправлен.")
    except Exception as e:  # noqa: BLE001
        log.exception("backup failed")
        await msg.edit_text(f"❌ Ошибка бэкапа: {e}")


async def cmd_link(update: Update, ctx: ContextTypes.DEFAULT_TYPE) -> None:
    chat = update.effective_chat
    if not chat:
        return
    if not ctx.args:
        await update.message.reply_text("Использование: /link &lt;код&gt;", parse_mode="HTML")
        return

    code = ctx.args[0].strip().upper()
    tg_id = chat.id
    tg_username = chat.username or ""

    try:
        rows = sb_get(
            "link_tokens",
            {
                "select": "id,user_id,expires_at,used_at",
                "code": f"eq.{code}",
                "limit": "1",
            },
        )
    except Exception as e:  # noqa: BLE001
        await update.message.reply_text(
            f"❌ Таблица link_tokens недоступна: {e}\nСначала выполните SQL из Задачи 3."
        )
        return

    if not rows:
        await update.message.reply_text("❌ Код не найден.")
        return

    token = rows[0]
    if token.get("used_at"):
        await update.message.reply_text("❌ Код уже использован.")
        return

    expires_at = token.get("expires_at")
    if expires_at:
        try:
            exp = datetime.fromisoformat(expires_at.replace("Z", "+00:00"))
            if exp < datetime.now(timezone.utc):
                await update.message.reply_text("❌ Код истёк. Сгенерируйте новый в приложении.")
                return
        except ValueError:
            pass

    try:
        sb_patch("profiles", {"id": f"eq.{token['user_id']}"}, {
            "telegram_id": tg_id,
            "telegram_username": tg_username,
        })
        sb_patch("link_tokens", {"id": f"eq.{token['id']}"}, {
            "used_at": datetime.now(timezone.utc).isoformat(),
        })
    except Exception as e:  # noqa: BLE001
        await update.message.reply_text(
            f"❌ Не удалось привязать: {e}\n"
            "Проверьте колонки profiles.telegram_id/telegram_username (Задача 3)."
        )
        return

    await update.message.reply_text(
        "✅ Telegram привязан к профилю. Уведомления будут приходить сюда."
    )


async def button_handler(update: Update, ctx: ContextTypes.DEFAULT_TYPE) -> None:
    query = update.callback_query
    if query is None:
        return
    await query.answer()
    if not is_owner(update):
        return

    data = query.data or ""
    try:
        if data == "refresh":
            await query.edit_message_text(
                dashboard_text(),
                parse_mode="HTML",
                reply_markup=dashboard_keyboard(),
            )
        elif data == "stats":
            await query.edit_message_text(
                get_stats_text(),
                reply_markup=dashboard_keyboard(),
            )
        elif data == "disk":
            await query.edit_message_text(
                f"💽 <b>Диск</b>\n<pre>{esc(get_disk_text())}</pre>",
                parse_mode="HTML",
                reply_markup=dashboard_keyboard(),
            )
        elif data == "docker":
            await query.edit_message_text(
                f"🐳 <b>Docker</b>\n<pre>{esc(get_docker_text())}</pre>",
                parse_mode="HTML",
                reply_markup=dashboard_keyboard(),
            )
        elif data == "backup":
            await query.edit_message_text("💾 Делаю дамп базы…")
            path = do_backup()
            with open(path, "rb") as fh:
                await ctx.bot.send_document(
                    chat_id=OWNER_ID,
                    document=fh,
                    filename=os.path.basename(path),
                )
            os.remove(path)
            await query.edit_message_text(
                "✅ Бэкап готов и отправлен.",
                reply_markup=dashboard_keyboard(),
            )
    except Exception as e:  # noqa: BLE001
        log.exception("callback failed: %s", data)
        await query.edit_message_text(
            f"❌ Ошибка: {e}",
            reply_markup=dashboard_keyboard(),
        )


def main() -> None:
    if not TELEGRAM_TOKEN:
        raise SystemExit("TELEGRAM_TOKEN is not set")
    if not OWNER_ID:
        raise SystemExit("OWNER_ID is not set")
    if not SUPABASE_URL or not SERVICE_KEY:
        raise SystemExit("SUPABASE_URL/SERVICE_KEY are not set")

    app = Application.builder().token(TELEGRAM_TOKEN).build()
    app.add_handler(CommandHandler("start", start))
    app.add_handler(CommandHandler("dashboard", dashboard))
    app.add_handler(CommandHandler("stats", cmd_stats))
    app.add_handler(CommandHandler("status", cmd_status))
    app.add_handler(CommandHandler("disk", cmd_disk))
    app.add_handler(CommandHandler("user", cmd_user))
    app.add_handler(CommandHandler("backup", cmd_backup))
    app.add_handler(CommandHandler("link", cmd_link))
    app.add_handler(CallbackQueryHandler(button_handler))

    log.info("Ather bot started (polling)")
    app.run_polling(drop_pending_updates=True)


if __name__ == "__main__":
    main()
