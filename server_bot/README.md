# Ather admin bot (home server)

Telegram bot that runs on the Debian home server and gives the owner an
operational console for Ather Messenger: metrics, backups, user lookup and
server health. It also executes jobs requested from the in-app dashboard.

## Commands

| Command | Access | What it does |
| --- | --- | --- |
| `/start`, `/help` | everyone | greeting + command list |
| `/link <номер>` | everyone | links a Telegram account to an Ather profile |
| `/dashboard` | owner | product metrics (`admin_metrics` RPC) + version/downloads |
| `/apk` | staff | latest `app_versions` card, per-arch send/notify buttons |
| `/upload_apk` | owner | send an `.apk` with caption `3.0.1 \| notes` |
| `/send_apk [arch]` | owner | sends the APK file (falls back to Storage download) |
| `/notify_update <ver> <notes>` | owner | broadcast через пользовательского бота |
| `/backup` | owner | `ather_backup_<version>_<date>.json.gz`, keeps 5 newest |
| `/last_backup` | owner | resends the newest snapshot |
| `/backup_list` | owner | list of snapshots with download buttons |
| `/user <id\|номер\|username>` | owner | user card |
| `/stats` | owner | CPU, RAM, swap, load, uptime |
| `/disk` | owner | disk usage |
| `/flags` | staff | `feature_flags` with per-flag toggle buttons |

## Releases (APK)

Сборки лежат в Supabase Storage, bucket `apk` (публичный, лимит 50 МБ на объект),
и в `public.app_versions`. `apk_universal_url` пустой: fat-APK 88 МБ не проходит
лимит Storage, поэтому universal-кнопка скачивает arm64-сборку.

Файлы: `ather_v<version>_<arch>.apk`. Приложение читает версию через RPC
`get_latest_app_version()`, сравнивает с `PackageInfo.version` и показывает
баннер (`UpdateService` + `UpdateBanner`, `profiles.last_seen_app_version`).

`app_downloads` пишется пользовательским ботом при каждой выдаче APK.

## Network layout

The home server has **no direct route to `api.telegram.org`** (TCP
`SYN-SENT` timeouts — the provider blocks it). All Bot API traffic is routed
through a Cloudflare Worker that mirrors the Bot API path layout:

```
https://<worker-host>/bot<token>/<method>      → https://api.telegram.org/bot<token>/<method>
```

`TELEGRAM_API_BASE` points at `https://<worker-host>/bot`; python-telegram-bot
appends the token itself, so no library patch is needed.

## Files

| File | Purpose |
| --- | --- |
| `bot.py` | bot source (Python 3.13, python-telegram-bot 21.x) |
| `requirements.txt` | pinned dependencies |
| `ather_bot.service` | systemd unit |
| `.env` | secrets — **never commit**, mode `600` |

## `.env`

```ini
TELEGRAM_BOT_TOKEN=...
TELEGRAM_API_BASE=https://<worker-host>/bot
SUPABASE_URL=https://<ref>.supabase.co
SUPABASE_SERVICE_KEY=sb_secret_...
OWNER_IDS=2140589693
BACKUP_DIR=/home/ilito12/ather_bot/backups
LOG_LEVEL=INFO
```

Every Supabase REST call sends `User-Agent: ather-bot/1.0 (server)`.
Supabase rejects **secret keys** when the client looks like a browser, so this
header is mandatory.

## Background worker

Besides the polling loop the bot runs a background task (started in
`post_init`):

* every 15 s it claims pending rows from `public.admin_jobs`
  (`claim_admin_jobs` RPC, `FOR UPDATE SKIP LOCKED`) and executes them
  (`backup` today), writing the result back and notifying owners;
* every 30 s it upserts `public.bot_heartbeat` (host, CPU, RAM, disk,
  uptime) — the in-app dashboard treats a heartbeat older than 90 s as
  offline.

## Install / update

```bash
# upload bot.py + .env (base64 over ssh works well on this host)
cd ~/ather_bot
./venv/bin/python -m py_compile bot.py
sudo cp ather_bot.service /etc/systemd/system/ && sudo systemctl daemon-reload
sudo systemctl restart ather_bot
systemctl status ather_bot --no-pager
journalctl -u ather_bot -n 50 --no-pager
```

Service is `enabled` and `Restart=always`; `NRestarts=0` is expected when
healthy.

## Backups

Snapshots land in `BACKUP_DIR` as `ather_backup_<UTC>.json.gz`; only the seven
newest are kept. Tables: `profiles`, `user_roles`, `chats`, `messages`,
`content_reports`, `premium_plans`, `promocodes`, `promocode_uses`,
`payments`, `user_subscriptions`, `feature_flags`, `link_tokens`.

## User bot (@athermess_bot)

`user_bot.py` is a separate systemd service (`ather_user_bot`) for regular
users:

| Command | What it does |
| --- | --- |
| `/start` | greeting + "Открыть приложение" button (`ather://open`) |
| `/link 123456` | links Telegram to a profile via `link_tokens` |
| `/status` | shows the linked profile |
| `/unlink` | detaches Telegram |
| `/help` | command list |

In-app notifications are delivered by the `send-push` Edge Function through
this bot using the `TELEGRAM_USER_BOT_TOKEN` secret.

### Deploy both bots

```bash
# from the folder with bot.py, user_bot.py and the service files
./deploy_both_bots.sh

# non-interactive (CI / remote):
SUDO_PASS=... TELEGRAM_USER_BOT_TOKEN=... ./deploy_both_bots.sh
```

The script installs files, keeps existing `.env`, creates missing venvs,
compiles both bots, reinstalls systemd units, restarts and prints status.
Place `.env.admin` / `.env.user` next to the script to provision secrets
automatically.

## Access model

`@servv1211_bot` is private:

* **Owner** (`OWNER_IDS`, сейчас `2140589693`) — всё: релизы, бэкапы, роли,
  админы бота, рестарт сервисов.
* **Администраторы** (`public.bot_admins`, добавляются владельцем через
  `/user` → «Дать доступ к боту» или `/addadmin <telegram_id>`) — метрики,
  статистика, диск, логи, карточки пользователей, просмотр релизов.
* Все остальные получают «⛔ Доступ закрыт» и не видят меню.

Выдать/забрать доступ:

```
/user 123456        # карточка профиля + inline-кнопка
/addadmin 123456789 заметка
/deladmin 123456789
/admins             # список
```

`bot_admins` закрыта RLS и правами: доступ только у service-role (бота).

## Releases and updates

### Publish from the developer machine

```bash
./build_and_notify.sh 3.0.2 "Исправлен баг с кнопкой Разбанить"
./build_and_notify.sh 3.0.3 "Ночная сборка" --beta
./build_and_notify.sh 3.0.2 "..." --apk build/app/outputs/flutter-apk/app-release.apk
```

The script builds (unless `--apk` is passed), renames the file to
`ather_v<version>_<release|beta>.apk`, uploads it to the `apk` Storage bucket,
inserts a row into `public.app_versions`, calls the `push-update` Edge Function
and sends the APK to every `OWNER_IDS` chat.

From Telegram the owner can also simply send the `.apk` document with the
caption `3.0.2 | Что нового` — the bot uploads it and triggers the same flow.
`/new_version 3.0.2 "..."` runs this script on the server when Flutter is
installed there (the home server currently has no Flutter, so the document
route is preferred).

### App-side check

`lib/update_checker.dart` reads the newest non-beta row from `app_versions` on
startup and shows a bottom sheet with **ОБНОВИТЬ** / **ПОЗЖЕ**.

### Docker (instead of systemd)

```bash
cd ~/ather_deploy
docker compose up -d --build
docker compose logs -f ather_bot
```

Do **not** run the systemd units and the containers at the same time: two
`getUpdates` pollers with one token make Telegram return 409.

### systemd

```bash
sudo cp ather_bot.service ather_user_bot.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now ather_bot ather_user_bot
```


