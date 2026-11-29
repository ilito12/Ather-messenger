#!/usr/bin/env bash
# ============================================================================
#  Ather Messenger — deploy/update BOTH home-server Telegram bots
#
#    ~/ather_bot       — admin/ops bot  (bot.py)
#    ~/ather_user_bot  — user bot       (user_bot.py, @athermess_bot)
#
#  Usage (on the Debian server, from the folder that contains the bot files):
#      chmod +x deploy_both_bots.sh
#      ./deploy_both_bots.sh
#
#  Optional environment:
#      SUDO_PASS=...            non-interactive sudo (CI / remote run)
#      TELEGRAM_USER_BOT_TOKEN= non-interactive user-bot token
#      ADMIN_DIR / USER_DIR     override target folders
# ============================================================================
set -euo pipefail

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADMIN_DIR="${ADMIN_DIR:-$HOME/ather_bot}"
USER_DIR="${USER_DIR:-$HOME/ather_user_bot}"
SUDO_PASS="${SUDO_PASS:-}"

log()  { printf '\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m[x] %s\033[0m\n' "$*" >&2; exit 1; }

as_root() {
  if [[ -n "$SUDO_PASS" ]]; then
    printf '%s\n' "$SUDO_PASS" | sudo -S -p '' "$@"
  else
    sudo "$@"
  fi
}

need_file() { [[ -f "$1" ]] || die "missing file: $1"; }

get_env() {
  local key="$1" file="$2" fallback="${3:-}"
  local value
  value="$(grep -E "^${key}=" "$file" 2>/dev/null | head -n1 | cut -d= -f2- || true)"
  printf '%s' "${value:-$fallback}"
}

need_file "$SRC_DIR/bot.py"
need_file "$SRC_DIR/user_bot.py"
need_file "$SRC_DIR/requirements.txt"
need_file "$SRC_DIR/ather_bot.service"
need_file "$SRC_DIR/ather_user_bot.service"

command -v python3 >/dev/null || die "python3 not found"
systemctl --version >/dev/null 2>&1 || die "systemd is required"

# ── 1. Каталоги и файлы ─────────────────────────────────────────────────────
log "installing files"
install -d -m 755 "$ADMIN_DIR" "$ADMIN_DIR/backups" "$ADMIN_DIR/apk" "$ADMIN_DIR/releases" "$USER_DIR" "$USER_DIR/apk"
install -m 644 "$SRC_DIR/bot.py"          "$ADMIN_DIR/bot.py"
install -m 644 "$SRC_DIR/requirements.txt" "$ADMIN_DIR/requirements.txt"
install -m 644 "$SRC_DIR/ather_bot.service" "$ADMIN_DIR/ather_bot.service"
if [[ -f "$SRC_DIR/build_and_notify.sh" ]]; then
  install -m 755 "$SRC_DIR/build_and_notify.sh" "$ADMIN_DIR/build_and_notify.sh"
fi
if [[ -f "$SRC_DIR/Dockerfile" ]]; then
  install -m 644 "$SRC_DIR/Dockerfile" "$ADMIN_DIR/Dockerfile"
fi
if [[ -f "$SRC_DIR/docker-compose.yml" ]]; then
  install -m 644 "$SRC_DIR/docker-compose.yml" "$ADMIN_DIR/docker-compose.yml"
fi

install -m 644 "$SRC_DIR/user_bot.py"      "$USER_DIR/user_bot.py"
install -m 644 "$SRC_DIR/requirements.txt" "$USER_DIR/requirements.txt"
install -m 644 "$SRC_DIR/ather_user_bot.service" "$USER_DIR/ather_user_bot.service"

# ── 2. Окружение ────────────────────────────────────────────────────────────
if [[ -f "$SRC_DIR/.env.admin" ]]; then
  install -m 600 "$SRC_DIR/.env.admin" "$ADMIN_DIR/.env"
elif [[ ! -f "$ADMIN_DIR/.env" ]]; then
  die "no $ADMIN_DIR/.env and no .env.admin next to the script"
fi

if [[ -f "$SRC_DIR/.env.user" ]]; then
  install -m 600 "$SRC_DIR/.env.user" "$USER_DIR/.env"
elif [[ ! -f "$USER_DIR/.env" ]]; then
  token="${TELEGRAM_USER_BOT_TOKEN:-}"
  if [[ -z "$token" ]]; then
    warn "TELEGRAM_USER_BOT_TOKEN is not set"
    die "put .env.user next to the script or export TELEGRAM_USER_BOT_TOKEN"
  fi

  api_base="${TELEGRAM_API_BASE:-$(get_env TELEGRAM_API_BASE "$ADMIN_DIR/.env" "")}"
  supa_url="${SUPABASE_URL:-$(get_env SUPABASE_URL "$ADMIN_DIR/.env" "")}"
  supa_key="${SUPABASE_SERVICE_KEY:-$(get_env SUPABASE_SERVICE_KEY "$ADMIN_DIR/.env" "")}"

  [[ -n "$api_base" ]] || die "TELEGRAM_API_BASE is not configured"
  [[ -n "$supa_url" ]] || die "SUPABASE_URL is not configured"
  [[ -n "$supa_key" ]] || die "SUPABASE_SERVICE_KEY is not configured"

  umask 077
  cat > "$USER_DIR/.env" <<EOF
TELEGRAM_USER_BOT_TOKEN=$token
TELEGRAM_API_BASE=$api_base
SUPABASE_URL=$supa_url
SUPABASE_SERVICE_KEY=$supa_key
APP_DEEPLINK=${APP_DEEPLINK:-ather://open}
LOG_LEVEL=${LOG_LEVEL:-INFO}
EOF
fi
chmod 600 "$ADMIN_DIR/.env" "$USER_DIR/.env" || true

# Admin bot sends release notifications through the user bot, so it needs the
# same token. Keep it in sync without touching the rest of the admin env.
if ! grep -q '^TELEGRAM_USER_BOT_TOKEN=' "$ADMIN_DIR/.env" 2>/dev/null; then
  user_token="$(get_env TELEGRAM_USER_BOT_TOKEN "$USER_DIR/.env" "")"
  if [[ -n "$user_token" ]]; then
    log "adding TELEGRAM_USER_BOT_TOKEN to admin env"
    printf '\nTELEGRAM_USER_BOT_TOKEN=%s\n' "$user_token" >> "$ADMIN_DIR/.env"
  else
    warn "TELEGRAM_USER_BOT_TOKEN missing in both env files; /notify_update will fail"
  fi
fi

# ── 3. Виртуальные окружения ────────────────────────────────────────────────
ensure_venv() {
  local dir="$1"
  if [[ ! -x "$dir/venv/bin/python" ]]; then
    log "creating venv in $dir"
    python3 -m venv "$dir/venv"
  fi
  "$dir/venv/bin/python" -m pip install --quiet --upgrade pip
  "$dir/venv/bin/pip" install --quiet -r "$dir/requirements.txt"
  "$dir/venv/bin/python" -m py_compile "$dir"/*.py
}

log "checking admin bot environment"
ensure_venv "$ADMIN_DIR"
log "checking user bot environment"
ensure_venv "$USER_DIR"

# ── 4. systemd ──────────────────────────────────────────────────────────────
log "installing systemd units"
as_root install -m 644 "$ADMIN_DIR/ather_bot.service" /etc/systemd/system/ather_bot.service
as_root install -m 644 "$USER_DIR/ather_user_bot.service" /etc/systemd/system/ather_user_bot.service
as_root systemctl daemon-reload
as_root systemctl enable ather_bot ather_user_bot >/dev/null 2>&1 || true
as_root systemctl restart ather_bot
as_root systemctl restart ather_user_bot

sleep 6

# ── 5. Проверка ─────────────────────────────────────────────────────────────
log "status"
for unit in ather_bot ather_user_bot; do
  state="$(systemctl is-active "$unit" || true)"
  restarts="$(systemctl show -p NRestarts --value "$unit" || true)"
  printf '  %-16s %-8s restarts=%s\n' "$unit" "$state" "${restarts:-0}"
done

echo
log "last log lines"
as_root journalctl -u ather_bot -n 6 --no-pager || true
echo "---"
as_root journalctl -u ather_user_bot -n 6 --no-pager || true

echo
log "done. Telegram menu commands:"
echo "  supabase/Telegram: /dashboard /backup /stats /disk /logs /user /link"
