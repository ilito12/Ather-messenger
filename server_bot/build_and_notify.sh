#!/usr/bin/env bash
# ============================================================================
#  Ather Messenger — build, publish and announce a release.
#
#  Usage:
#    ./build_and_notify.sh 3.0.2 "Исправлен баг с кнопкой Разбанить" [--beta]
#    ./build_and_notify.sh 3.0.2 "..." --beta --apk path/to/app-release.apk
#
#  What it does:
#    1. flutter build apk --release           (skipped with --apk)
#    2. renames to ather_v<version>_<release|beta>.apk
#    3. uploads to Supabase Storage bucket `apk`
#    4. INSERTs into public.app_versions
#    5. calls Edge Function push-update (FCM + Telegram to users)
#    6. sends the APK document to every OWNER_IDS chat
#
#  Requires: bash, curl, python3, env file (~/ather_bot/.env by default).
# ============================================================================
set -euo pipefail

ENV_FILE="${ENV_FILE:-$HOME/ather_bot/.env}"
DIST_DIR="${DIST_DIR:-$HOME/ather_releases}"
APP_DIR="${APP_DIR:-$(pwd)}"
CHANNEL="release"
APK_IN=""
VERSION=""
CHANGELOG=""
NO_NOTIFY="${NO_NOTIFY:-0}"

log()  { printf '\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m[x] %s\033[0m\n' "$*" >&2; exit 1; }

# ── Аргументы ───────────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
  case "$1" in
    --beta) CHANNEL="beta"; shift ;;
    --release) CHANNEL="release"; shift ;;
    --no-notify) NO_NOTIFY=1; shift ;;
    --apk) APK_IN="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
    *)
      if [[ -z "$VERSION" ]]; then VERSION="$1";
      elif [[ -z "$CHANGELOG" ]]; then CHANGELOG="$1";
      else die "unexpected argument: $1"; fi
      shift ;;
  esac
done

[[ -f "$ENV_FILE" ]] || die "env file not found: $ENV_FILE"
# shellcheck disable=SC1090
set -a; source "$ENV_FILE"; set +a

: "${SUPABASE_URL:?SUPABASE_URL is required}"
: "${SUPABASE_SERVICE_KEY:?SUPABASE_SERVICE_KEY is required}"
: "${TELEGRAM_BOT_TOKEN:?TELEGRAM_BOT_TOKEN is required}"
: "${OWNER_IDS:?OWNER_IDS is required}"

ADMIN_ID="${OWNER_IDS%%,*}"
API_BASE="${TELEGRAM_API_BASE:-https://api.telegram.org/bot}"
API_BASE="${API_BASE%/bot}"
API_BASE="${API_BASE%/}"
BOT_API="$API_BASE/bot$TELEGRAM_BOT_TOKEN"
AUTH_HEADERS=(-H "apikey: $SUPABASE_SERVICE_KEY" -H "Authorization: Bearer $SUPABASE_SERVICE_KEY")

# Версия из pubspec, если не передана.
if [[ -z "$VERSION" ]]; then
  VERSION="$(grep -E '^version:' "$APP_DIR/pubspec.yaml" 2>/dev/null | head -1 | awk '{print $2}' | cut -d+ -f1)"
fi
[[ -n "$VERSION" ]] || die "version is required: ./build_and_notify.sh 3.0.2 'changelog'"

BUILD_NUMBER=""
if [[ "$VERSION" == *"+"* ]]; then
  BUILD_NUMBER="${VERSION##*+}"
  VERSION="${VERSION%%+*}"
fi

SUFFIX="$CHANNEL"
[[ "$CHANNEL" == "release" ]] && SUFFIX="release"
APK_NAME="ather_v${VERSION}_${SUFFIX}.apk"

mkdir -p "$DIST_DIR"

# ── 1. Сборка ───────────────────────────────────────────────────────────────
if [[ -z "$APK_IN" ]]; then
  command -v flutter >/dev/null 2>&1 || die \
    "flutter not found on this machine. Build the APK elsewhere and pass --apk /path/app-release.apk"
  log "building release APK (version $VERSION)"
  ( cd "$APP_DIR" && flutter build apk --release )
  APK_IN="$APP_DIR/build/app/outputs/flutter-apk/app-release.apk"
fi

[[ -f "$APK_IN" ]] || die "APK not found: $APK_IN"

APK_OUT="$DIST_DIR/$APK_NAME"
cp -f "$APK_IN" "$APK_OUT"
SIZE_BYTES="$(stat -c%s "$APK_OUT" 2>/dev/null || stat -f%z "$APK_OUT")"
SIZE_MB="$(awk -v b="$SIZE_BYTES" 'BEGIN{printf "%.1f", b/1048576}')"

log "APK ready: $APK_OUT (${SIZE_MB} MB)"

# ── 2. Загрузка в Storage ───────────────────────────────────────────────────
log "uploading to Supabase Storage (bucket: apk)"
UPLOAD_CODE="$(curl -sS -o /tmp/ather_upload.json -w '%{http_code}' \
  -X POST "$SUPABASE_URL/storage/v1/object/apk/$APK_NAME" \
  "${AUTH_HEADERS[@]}" \
  -H "Content-Type: application/vnd.android.package-archive" \
  -H "x-upsert: true" \
  --data-binary "@$APK_OUT")"

if [[ "$UPLOAD_CODE" != "200" && "$UPLOAD_CODE" != "201" ]]; then
  cat /tmp/ather_upload.json
  die "storage upload failed (HTTP $UPLOAD_CODE)"
fi

FILE_URL="$SUPABASE_URL/storage/v1/object/public/apk/$APK_NAME"
log "public url: $FILE_URL"

# ── 3. Запись в app_versions ────────────────────────────────────────────────
IS_BETA="false"
[[ "$CHANNEL" == "beta" ]] && IS_BETA="true"

python3 - "$VERSION" "$FILE_URL" "$CHANGELOG" "$IS_BETA" "$SIZE_BYTES" "$APK_NAME" "$BUILD_NUMBER" <<'PY' > /tmp/ather_version.json
import json, sys
version, url, changelog, is_beta, size, name, build = sys.argv[1:8]
row = {
    "version": version,
    "url": url,
    "changelog": changelog,
    "is_beta": is_beta == "true",
    "size_bytes": int(size or 0),
    "file_name": name,
    "published_by": "build_and_notify.sh",
}
if build:
    row["build_number"] = int(build)
print(json.dumps(row))
PY

log "inserting into app_versions"
INSERT_CODE="$(curl -sS -o /tmp/ather_insert.json -w '%{http_code}' \
  -X POST "$SUPABASE_URL/rest/v1/app_versions?on_conflict=version,is_beta" \
  "${AUTH_HEADERS[@]}" \
  -H "Content-Type: application/json" \
  -H "Prefer: resolution=merge-duplicates,return=representation" \
  --data-binary @/tmp/ather_version.json)"

if [[ "$INSERT_CODE" != "200" && "$INSERT_CODE" != "201" ]]; then
  cat /tmp/ather_insert.json
  die "app_versions insert failed (HTTP $INSERT_CODE)"
fi

VERSION_ID="$(python3 -c 'import json;d=json.load(open("/tmp/ather_insert.json"));print(d[0]["id"] if isinstance(d,list) and d else "")')"
log "app_versions id: ${VERSION_ID:-unknown}"

# ── 4. Push-уведомления ─────────────────────────────────────────────────────
if [[ "$NO_NOTIFY" != "1" ]]; then
  log "notifying users (push-update)"
  curl -sS -X POST "$SUPABASE_URL/functions/v1/push-update" \
    "${AUTH_HEADERS[@]}" \
    -H "Content-Type: application/json" \
    --data-binary "{\"version_id\":\"$VERSION_ID\",\"version\":\"$VERSION\"}" \
    -o /tmp/ather_push.json || true
  cat /tmp/ather_push.json 2>/dev/null || true
  echo
else
  log "push-update skipped (--no-notify)"
fi

# ── 5. Отправка APK владельцам ──────────────────────────────────────────────
FORMATTED_DATE="$(date +%d.%m.%Y)"
CAPTION="📦 <b>ATHER MESSENGER UPDATE</b>
━━━━━━━━━━━━━━━━━━━━
Версия: <b>v${VERSION}</b>$([[ "$CHANNEL" == "beta" ]] && echo " (Beta)")
Дата: ${FORMATTED_DATE}
Размер: ${SIZE_MB} MB
━━━━━━━━━━━━━━━━━━━━
✨ <b>Что нового:</b>
${CHANGELOG:-• Новые фичи и исправления}
━━━━━━━━━━━━━━━━━━━━
📥 <a href=\"${FILE_URL}\">Скачать APK</a>"

IFS=',' read -ra OWNERS <<< "$OWNER_IDS"
if [[ "$NO_NOTIFY" == "1" ]]; then
  log "APK send skipped (--no-notify)"
  OWNERS=()
fi
for owner in "${OWNERS[@]}"; do
  owner="$(echo "$owner" | tr -d '[:space:]')"
  [[ -z "$owner" ]] && continue
  log "sending APK to $owner"
  SEND_CODE="$(curl -sS -o /tmp/ather_send.json -w '%{http_code}' \
    -F "chat_id=$owner" \
    -F "document=@$APK_OUT;type=application/vnd.android.package-archive" \
    --form-string "caption=$CAPTION" \
    -F "parse_mode=HTML" \
    "$BOT_API/sendDocument" || true)"

  if [[ "$SEND_CODE" != "200" ]]; then
    warn "sendDocument failed (HTTP $SEND_CODE), sending link instead"
    curl -sS -X POST "$BOT_API/sendMessage" \
      -H "Content-Type: application/json" \
      --data-binary "{\"chat_id\":\"$owner\",\"text\":\"$CAPTION\",\"parse_mode\":\"HTML\",\"disable_web_page_preview\":false}" \
      -o /dev/null || true
  fi
done

log "done: v$VERSION ($CHANNEL) — ${SIZE_MB} MB"
log "file: $APK_OUT"
