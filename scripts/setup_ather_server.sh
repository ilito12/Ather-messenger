#!/usr/bin/env bash
# shellcheck shell=bash
# ==============================================================================
#  setup_ather_server.sh
#  Домашний Supabase (LAN relay) для Ather Messenger — установка "под ключ".
#
#  Что делает скрипт (по шагам):
#    1. Проверяет железо и ОС (Debian/Ubuntu или RHEL-семейство).
#    2. apt update + upgrade, ставит базовые пакеты (curl, git, jq, openssl, ufw).
#    3. Ставит Docker Engine + Compose plugin, добавляет пользователя в группу docker.
#    4. Настраивает UFW: 22 / 8000 / 5432 / 6543 только из локальной подсети.
#    5. Ставит Supabase self-hosted НЕинтерактивно (официальный setup.sh + флаг -y).
#    6. Прописывает в .env правильные URL (IP сервера вместо localhost).
#    7. Привязывает порты контейнеров к LAN-IP (Docker обходит UFW — это важно).
#    8. Поднимает стек и ждёт healthy.
#    9. Создаёт таблицы/RPC для relay и регистрирует устройство (RAW_TOKEN + hash).
#   10. Включает авто-очистку relay_messages старше 3 дней (pg_cron, иначе cron).
#   11. Создаёт systemd-юнит автозапуска supabase.service.
#   12. Печатает финальные ключи + сохраняет их в файл с правами 600.
#
#  Запуск:
#    scp scripts/setup_ather_server.sh ilito12@192.168.1.5:~/
#    ssh ilito12@192.168.1.5
#    sudo bash ~/setup_ather_server.sh
#
#  Флаги:
#    --ip  192.168.1.5      IP этого сервера в LAN (иначе определится сам)
#    --lan 192.168.1.0/24   подсеть, которой разрешён доступ (UFW)
#    --skip-upgrade         не делать apt upgrade (быстрее, но система не обновится)
#    --no-supabase          только система + Docker + UFW (без Supabase)
#    --help                 эта справка
#
#  Идемпотентность: повторный запуск не ломает установку. Если .env уже есть —
#  bootstrap Supabase пропускается, relay-токен переиспользуется.
# ==============================================================================

set -Eeuo pipefail

# ─── Параметры по умолчанию ───────────────────────────────────────────────────
SERVER_IP=""
LAN_CIDR="192.168.1.0/24"
DO_UPGRADE=1
DO_SUPABASE=1
PROJECT_NAME="supabase-project"

# ─── Разбор аргументов ────────────────────────────────────────────────────────
while [ $# -gt 0 ]; do
  case "$1" in
    --ip)           SERVER_IP="${2:-}"; shift 2 ;;
    --lan)          LAN_CIDR="${2:-}"; shift 2 ;;
    --skip-upgrade) DO_UPGRADE=0; shift ;;
    --no-supabase)  DO_SUPABASE=0; shift ;;
    -h|--help)      sed -n '2,35p' "$0"; exit 0 ;;
    *)              echo "Неизвестный флаг: $1 (см. --help)" >&2; exit 1 ;;
  esac
done

# ─── Требуем root ─────────────────────────────────────────────────────────────
if [ "$(id -u)" -ne 0 ]; then
  echo "Запусти от root:  sudo bash $0" >&2
  exit 1
fi

# Реальный пользователь (тот, кто вызвал sudo), а не root.
REAL_USER="${SUDO_USER:-root}"
if [ "$REAL_USER" = "root" ]; then
  REAL_HOME="/root"
else
  REAL_HOME="$(getent passwd "$REAL_USER" | cut -d: -f6 || true)"
  [ -n "$REAL_HOME" ] || REAL_HOME="/home/$REAL_USER"
fi

PROJECT_DIR="$REAL_HOME/$PROJECT_NAME"
ENV_FILE="$PROJECT_DIR/.env"
TOKEN_FILE="$PROJECT_DIR/.relay_token"
CREDS_FILE="$REAL_HOME/ather-credentials.txt"

# ─── Логирование ──────────────────────────────────────────────────────────────
LOG_FILE="/var/log/ather-setup.log"
mkdir -p "$(dirname "$LOG_FILE")"
# Всё, что печатаем, дублируем в лог.
exec > >(tee -a "$LOG_FILE") 2>&1

c_reset=$'\033[0m'; c_blue=$'\033[1;34m'; c_green=$'\033[1;32m'
c_yellow=$'\033[1;33m'; c_red=$'\033[1;31m'

log()     { printf '%s==>%s %s\n' "$c_blue" "$c_reset" "$*"; }
ok()      { printf '%s  ok%s %s\n' "$c_green" "$c_reset" "$*"; }
warn()    { printf '%s WARN%s %s\n' "$c_yellow" "$c_reset" "$*" >&2; }
die()     { printf '%s FAIL%s %s\n' "$c_red" "$c_reset" "$*" >&2; exit 1; }
section() { printf '\n%s─── %s ───%s\n' "$c_blue" "$*" "$c_reset"; }

trap 'rc=$?; printf "%s FAIL%s строка %s, код %s. Лог: %s\n" "$c_red" "$c_reset" "$LINENO" "$rc" "$LOG_FILE" >&2' ERR

# ─── Хелперы ──────────────────────────────────────────────────────────────────

# Выполнить команду от имени реального пользователя (у него есть группа docker).
as_user() {
  if [ "$REAL_USER" = "root" ]; then
    "$@"
  else
    sudo -u "$REAL_USER" -H -- "$@"
  fi
}

# docker compose в каталоге проекта.
dc() {
  ( cd "$PROJECT_DIR" && as_user docker compose "$@" )
}

# psql внутри контейнера БД (сервис `db`, контейнер `supabase-db`).
psql_run() {
  dc exec -T db psql -v ON_ERROR_STOP=1 -U postgres -d postgres "$@"
}

# Прочитать значение из .env (всё после первого '=').
read_env() {
  grep -m1 "^$1=" "$ENV_FILE" 2>/dev/null | cut -d= -f2- || true
}

# Записать/заменить KEY=VALUE в .env, не ломая остальные строки.
# Value может содержать '/', '&', '|' — поэтому не sed, а awk.
set_env() {
  local key="$1" value="$2" file="$3"
  if grep -q "^${key}=" "$file" 2>/dev/null; then
    awk -v k="$key" -v v="$value" '
      BEGIN { FS = OFS = "=" }
      $1 == k { print k "=" v; next }
      { print }
    ' "$file" > "$file.tmp"
    mv "$file.tmp" "$file"
  else
    printf '%s=%s\n' "$key" "$value" >> "$file"
  fi
}

# ufw allow с fallback (старые версии ufw не знают про comment).
ufw_allow() {
  local port="$1" name="$2"
  ufw allow from "$LAN_CIDR" to any port "$port" proto tcp comment "ather-$name" >/dev/null 2>&1 \
    || ufw allow from "$LAN_CIDR" to any port "$port" proto tcp >/dev/null 2>&1 \
    || true
}

# Версия A >= версия B (semver-ish через sort -V).
version_ge() {
  [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n1)" = "$2" ]
}

# ─── 0. Преflight: ОС и железо ────────────────────────────────────────────────
section "0/11 Проверка системы"

[ -f /etc/os-release ] || die "Не Linux (нет /etc/os-release)"
# shellcheck disable=SC1091
. /etc/os-release

case "${ID:-}" in
  ubuntu|debian) PKG_FAMILY="debian" ;;
  centos|rhel|fedora|rocky|almalinux|amzn) PKG_FAMILY="rhel" ;;
  *)
    case "${ID_LIKE:-}" in
      *debian*|*ubuntu*) PKG_FAMILY="debian" ;;
      *rhel*|*fedora*|*centos*) PKG_FAMILY="rhel" ;;
      *) die "Неподдерживаемая ОС: ${ID:-unknown}" ;;
    esac
    ;;
esac

RAM_MB=$(awk '/MemTotal/ { printf "%d", $2 / 1024 }' /proc/meminfo)
CPU=$(nproc 2>/dev/null || echo "?")
DISK_GB=$(df -BG --output=avail / 2>/dev/null | tail -n1 | tr -dc '0-9')
DISK_GB=${DISK_GB:-0}

ok "ОС: ${PRETTY_NAME:-$ID} (${PKG_FAMILY})"
ok "RAM: ${RAM_MB} МБ, CPU: ${CPU}, свободно на /: ${DISK_GB} ГБ"

if [ "$RAM_MB" -lt 3800 ]; then
  warn "Меньше 4 ГБ RAM. Стек Supabase может не подняться."
  warn "Вариант: отключить realtime/storage/functions в compose, либо добавить swap:"
  warn "  fallocate -l 4G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile"
fi
if [ "$DISK_GB" -lt 40 ]; then
  warn "Меньше 40 ГБ на диске — образы Supabase занимают ~15-20 ГБ + данные."
fi

# ─── 1. IP сервера и подсеть ──────────────────────────────────────────────────
if [ -z "$SERVER_IP" ]; then
  SERVER_IP=$(ip -4 route get 1.1.1.1 2>/dev/null \
    | awk '{ for (i = 1; i <= NF; i++) if ($i == "src") { print $(i + 1); exit } }')
fi
[ -n "$SERVER_IP" ] || die "Не смог определить IP. Укажи вручную: --ip 192.168.1.5"
ok "IP сервера: $SERVER_IP, разрешённая подсеть: $LAN_CIDR"

# ─── 2. Обновление системы ────────────────────────────────────────────────────
section "1/11 Обновление системы"

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a   # чтобы needrestart не открыл интерактивное меню

if [ "$PKG_FAMILY" = "debian" ]; then
  apt-get update -y
  if [ "$DO_UPGRADE" = "1" ]; then
    apt-get -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" upgrade
  fi
else
  dnf -y makecache || true
  [ "$DO_UPGRADE" = "1" ] && dnf -y upgrade || true
fi
ok "Система обновлена"

# ─── 3. Базовые пакеты ────────────────────────────────────────────────────────
section "2/11 Базовые пакеты"

if [ "$PKG_FAMILY" = "debian" ]; then
  apt-get install -y --no-install-recommends \
    ca-certificates curl gnupg git openssl jq ufw sudo cron rsync
else
  dnf install -y ca-certificates curl gnupg2 git openssl jq firewalld sudo cronie rsync
fi
ok "Пакеты установлены"

# ─── 4. Docker ────────────────────────────────────────────────────────────────
section "3/11 Docker Engine + Compose"

if ! command -v docker >/dev/null 2>&1; then
  log "Устанавливаю Docker через официальный скрипт get.docker.com"
  # Эквивалент: curl -fsSL https://get.docker.com | sh
  curl -fsSL https://get.docker.com -o /tmp/get-docker.sh
  sh /tmp/get-docker.sh
else
  ok "Docker уже установлен: $(docker --version)"
fi

systemctl enable --now docker
systemctl enable --now containerd 2>/dev/null || true

# Пользователю нужна группа docker, иначе compose придётся гонять под sudo.
if [ "$REAL_USER" != "root" ]; then
  usermod -aG docker "$REAL_USER" || warn "Не смог добавить $REAL_USER в группу docker"
fi

docker compose version >/dev/null 2>&1 || die "docker compose plugin не установился"

COMPOSE_VER=$(docker compose version --short 2>/dev/null | sed 's/^v//')
# Файл docker-compose.lan.yml использует тег !override (нужен Compose >= 2.24.4).
if ! version_ge "$COMPOSE_VER" "2.24.4"; then
  die "Нужен docker compose >= 2.24.4 (сейчас $COMPOSE_VER). Обнови: apt-get install -y docker-compose-plugin"
fi
ok "Docker $(docker --version | awk '{print $3}' | tr -d ','), Compose $COMPOSE_VER"

# ─── 5. UFW ───────────────────────────────────────────────────────────────────
section "4/11 Firewall (UFW)"

# ВНИМАНИЕ: если ты подключаешься к серверу НЕ из $LAN_CIDR
# (VPN, Tailscale, другая подсеть) — сначала поменяй подсеть через --lan,
# иначе после включения UFW потеряешь SSH-доступ.
if [ "$PKG_FAMILY" = "debian" ]; then
  # ВАЖНО: правило для 22 добавляем ДО enable, иначе оборвём SSH-сессию.
  ufw default deny incoming
  ufw default allow outgoing
  ufw_allow 22   ssh
  ufw_allow 8000 supabase-api
  ufw_allow 5432 postgres
  ufw_allow 6543 pooler
  ufw --force enable
  ufw --force reload
  ok "UFW: разрешено из $LAN_CIDR → 22, 8000, 5432, 6543"

  # Docker публикует порты в обход UFW (своя цепочка DOCKER). Поэтому в шаге 7
  # порты привязываются к $SERVER_IP, а не к 0.0.0.0 — это и есть реальная защита.
  warn "Порты Docker дополнительно привязываются к $SERVER_IP (см. шаг 7)"
else
  if systemctl is-active --quiet firewalld; then
    firewall-cmd --permanent --add-rich-rule="rule family=ipv4 source address=$LAN_CIDR port port=22 protocol=tcp accept" >/dev/null || true
    firewall-cmd --permanent --add-rich-rule="rule family=ipv4 source address=$LAN_CIDR port port=8000 protocol=tcp accept" >/dev/null || true
    firewall-cmd --permanent --add-rich-rule="rule family=ipv4 source address=$LAN_CIDR port port=5432 protocol=tcp accept" >/dev/null || true
    firewall-cmd --permanent --add-rich-rule="rule family=ipv4 source address=$LAN_CIDR port port=6543 protocol=tcp accept" >/dev/null || true
    firewall-cmd --reload >/dev/null || true
    ok "firewalld настроен"
  else
    warn "firewalld не активен — пропускаю настройку firewall"
  fi
fi

if [ "$DO_SUPABASE" != "1" ]; then
  section "Готово (--no-supabase)"
  ok "Система, Docker и firewall настроены. Supabase не ставился."
  exit 0
fi

# ─── 6. Supabase self-hosted (неинтерактивно) ─────────────────────────────────
section "5/11 Supabase self-hosted"

if [ -f "$ENV_FILE" ] && [ -f "$PROJECT_DIR/docker-compose.yml" ]; then
  ok "Проект уже существует: $PROJECT_DIR — bootstrap пропускаю"
else
  log "Скачиваю официальный setup.sh и запускаю с -y (без вопросов)"
  curl -fsSL https://supabase.link/setup.sh -o /tmp/supabase-setup.sh

  # -y                → неинтерактивно, берёт значения из .env.example
  # --skip-deps       → пакеты и Docker уже поставлены выше
  # --project-dir     → каталог проекта
  # Запуск от REAL_USER, чтобы файлы не оказались root-owned.
  ( cd "$REAL_HOME" && as_user sh /tmp/supabase-setup.sh -y --skip-deps --project-dir "$PROJECT_NAME" )

  [ -f "$ENV_FILE" ] || die "setup.sh не создал $ENV_FILE"
fi

# setup.sh в неинтерактивном режиме оставляет localhost в URL — правим на IP.
log "Прописываю URL сервера в .env"
set_env SUPABASE_PUBLIC_URL  "http://$SERVER_IP:8000"          "$ENV_FILE"
set_env API_EXTERNAL_URL     "http://$SERVER_IP:8000/auth/v1"  "$ENV_FILE"
set_env SITE_URL             "http://$SERVER_IP:8000"          "$ENV_FILE"
set_env PROXY_DOMAIN         "$SERVER_IP"                      "$ENV_FILE"
set_env ADDITIONAL_REDIRECT_URLS "http://$SERVER_IP:8000,http://localhost:8000" "$ENV_FILE"

# Локальная регистрация не нужна: relay работает через anon key + RPC-токен.
# Закрываем signup, чтобы в LAN никто не завёл себе аккаунт.
set_env DISABLE_SIGNUP "true" "$ENV_FILE"

chown "$REAL_USER:$REAL_USER" "$ENV_FILE" 2>/dev/null || true
chmod 600 "$ENV_FILE"
ok "URL: http://$SERVER_IP:8000"

# ─── 7. Привязка портов к LAN-IP ──────────────────────────────────────────────
section "6/11 Порты только на LAN-IP"

# Docker обходит UFW: он создаёт правила в цепочке DOCKER/NAT, а не через ufw.
# Самый надёжный способ — публиковать порт на конкретный IP, а не на 0.0.0.0.
# api-gw и supavisor уже имеют секцию ports → её нужно заменить (!override),
# у db секции ports нет → она просто добавляется.
cat > "$PROJECT_DIR/docker-compose.lan.yml" <<YAML
# Сгенерировано setup_ather_server.sh
# Порты слушают только LAN-интерфейс, снаружи (из интернета) недоступны.
services:
  api-gw:
    ports: !override
      - "${SERVER_IP}:8000:8000/tcp"
  db:
    ports:
      - "${SERVER_IP}:5432:5432"
  supavisor:
    ports: !override
      - "${SERVER_IP}:6543:6543"
YAML

set_env COMPOSE_FILE "docker-compose.yml:docker-compose.lan.yml" "$ENV_FILE"
chown "$REAL_USER:$REAL_USER" "$PROJECT_DIR/docker-compose.lan.yml" 2>/dev/null || true
ok "docker-compose.lan.yml создан, COMPOSE_FILE обновлён"

# ─── 8. Запуск стека ──────────────────────────────────────────────────────────
section "7/11 Запуск контейнеров"

log "Скачиваю образы (может занять 5-15 минут)..."
dc pull || warn "Часть образов не скачалась — продолжаю, compose дотянет при up"

log "Поднимаю стек и жду healthy..."
if ! dc up -d --wait --wait-timeout 420; then
  warn "Не все контейнеры стали healthy за 7 минут — смотри: cd $PROJECT_DIR && docker compose ps"
  dc up -d || true
fi

dc ps
ok "Стек запущен"

# ─── 9. Relay: схема + устройство ─────────────────────────────────────────────
section "8/11 Relay (таблицы + RPC + устройство)"

log "Жду готовности Postgres..."
DB_READY=0
for _ in $(seq 1 60); do
  if dc exec -T db pg_isready -U postgres -h localhost >/dev/null 2>&1; then
    DB_READY=1
    break
  fi
  sleep 2
done
[ "$DB_READY" = "1" ] || die "Postgres не поднялся за 2 минуты (docker compose logs db)"

# Схема relay + локальное зеркало профилей/чатов/сообщений.
# Источник истины — supabase/home-relay-full.sql в репозитории.
RELAY_SQL="$PROJECT_DIR/supabase/home-relay-full.sql"
if [ -f "$RELAY_SQL" ]; then
  log "Применяю полную схему домашнего Supabase: $RELAY_SQL"
  dc exec -T db psql -v ON_ERROR_STOP=1 -U postgres -d postgres < "$RELAY_SQL"
  ok "Схема home-relay-full.sql применена"
else
  die "Не найден $RELAY_SQL — обнови репозиторий или примени файл вручную"
fi

# Токен переиспользуем при повторном запуске, чтобы не регистрировать заново.
if [ -s "$TOKEN_FILE" ]; then
  RELAY_TOKEN=$(tr -d '\r\n' < "$TOKEN_FILE")
  ok "Использую существующий relay-токен"
else
  RELAY_TOKEN=$(openssl rand -hex 32)
  # umask только на этот файл: остальные файлы создаём с обычными правами.
  ( umask 077 && printf '%s' "$RELAY_TOKEN" > "$TOKEN_FILE" )
fi
chmod 600 "$TOKEN_FILE"
chown "$REAL_USER:$REAL_USER" "$TOKEN_FILE" 2>/dev/null || true

RELAY_HASH=$(printf '%s' "$RELAY_TOKEN" | sha256sum | awk '{print $1}')

psql_run -c "insert into public.relay_devices (token_hash, label)
             values ('$RELAY_HASH', 'phone-1')
             on conflict (token_hash) do update set label = excluded.label;"
ok "Устройство 'phone-1' зарегистрировано"

# ─── 10. Авто-очистка relay_messages (pg_cron) ────────────────────────────────
section "9/11 Авто-очистка relay (3 дня)"

CLEANUP_SQL="delete from public.relay_messages where relayed_at < now() - interval '3 days'"
RETENTION_OK=0

if dc exec -T db psql -v ON_ERROR_STOP=1 -U postgres -d postgres \
     -c "create extension if not exists pg_cron;" >/dev/null 2>&1; then
  # Расширение ставится только если pg_cron в shared_preload_libraries образа
  # supabase/postgres — значит воркер реально работает.
  if dc exec -T db psql -v ON_ERROR_STOP=1 -U postgres -d postgres >/dev/null <<SQL
select cron.unschedule(jobid) from cron.job where jobname = 'ather_relay_cleanup';
select cron.schedule('ather_relay_cleanup', '17 3 * * *', \$cron\$$CLEANUP_SQL\$cron\$);
SQL
  then
    RETENTION_OK=1
    ok "pg_cron: job 'ather_relay_cleanup' каждый день в 03:17"
  else
    warn "pg_cron есть, но задание не создалось — ставлю cron на хосте"
  fi
else
  warn "pg_cron недоступен в образе — ставлю обычный cron на хосте"
fi

if [ "$RETENTION_OK" != "1" ]; then
  cat > /etc/cron.d/ather-relay-cleanup <<CRON
# Очистка relay_messages старше 3 дней (fallback, если нет pg_cron)
SHELL=/bin/sh
PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
17 3 * * * root cd $PROJECT_DIR && docker compose exec -T db psql -U postgres -d postgres -c "$CLEANUP_SQL" >/dev/null 2>&1
CRON
  chmod 644 /etc/cron.d/ather-relay-cleanup
  ok "cron: /etc/cron.d/ather-relay-cleanup (03:17 ежедневно)"
fi

# Разовая уборка, чтобы не ждать до ночи.
psql_run -c "$CLEANUP_SQL" >/dev/null 2>&1 || true

# ─── 11. Автозапуск (systemd) ─────────────────────────────────────────────────
section "10/11 Автозапуск supabase.service"

cat > /etc/systemd/system/supabase.service <<UNIT
[Unit]
Description=Supabase self-hosted (Ather home relay)
Requires=docker.service
After=docker.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=$PROJECT_DIR
ExecStart=/usr/bin/docker compose up -d --wait --wait-timeout 300
ExecStop=/usr/bin/docker compose down
User=$REAL_USER
TimeoutStartSec=600

[Install]
WantedBy=multi-user.target
UNIT

chmod 644 /etc/systemd/system/supabase.service

systemctl daemon-reload
if ! systemctl enable --now supabase.service; then
  warn "Юнит не стартовал сам (контейнеры уже подняты вручную). Проверь: systemctl status supabase"
fi
ok "supabase.service включён (переживёт reboot)"

# ─── 12. Проверка и финальные ключи ──────────────────────────────────────────
section "11/11 Проверка и ключи"

ANON_KEY=$(read_env ANON_KEY)
PUBLISHABLE_KEY=$(read_env SUPABASE_PUBLISHABLE_KEY)
SECRET_KEY=$(read_env SUPABASE_SECRET_KEY)
SERVICE_ROLE_KEY=$(read_env SERVICE_ROLE_KEY)
POSTGRES_PASSWORD=$(read_env POSTGRES_PASSWORD)
DASHBOARD_USERNAME=$(read_env DASHBOARD_USERNAME)
DASHBOARD_PASSWORD=$(read_env DASHBOARD_PASSWORD)

APP_KEY="$PUBLISHABLE_KEY"
[ -n "$APP_KEY" ] || APP_KEY="$ANON_KEY"

log "Проверяю Auth health..."
HEALTH_CODE=""
for _ in $(seq 1 30); do
  HEALTH_CODE=$(curl -s -o /dev/null -w '%{http_code}' \
    -H "apikey: $ANON_KEY" "http://$SERVER_IP:8000/auth/v1/health" || true)
  [ "$HEALTH_CODE" = "200" ] && break
  sleep 2
done

if [ "$HEALTH_CODE" = "200" ]; then
  ok "Auth health = 200"
else
  warn "Auth health = ${HEALTH_CODE:-нет ответа}. Проверь: docker compose -f $PROJECT_DIR/docker-compose.yml logs auth"
fi

# Слушают ли порты конкретный IP (а не 0.0.0.0)?
log "Проверяю привязку портов:"
ss -ltn 2>/dev/null | grep -E ":(8000|5432|6543)\b" || warn "ss не показал порты"

# umask ДО создания файла с секретами
(
  umask 077
  {
    echo "# Ather Messenger — доступы к домашнему серверу"
    echo "# Создано: $(date -Is)"
    echo "# ВАЖНО: после переноса в Flutter/менеджер паролей удали этот файл:"
    echo "#   shred -u $CREDS_FILE"
    echo
    echo "STUDIO_URL=http://$SERVER_IP:8000"
    echo "SUPABASE_URL=http://$SERVER_IP:8000"
    echo "HOME_RELAY_URL=http://$SERVER_IP:8000"
    echo
    echo "# Ключ для Flutter (publishable; legacy ANON тоже подойдёт)"
    echo "HOME_RELAY_ANON_KEY=$APP_KEY"
    echo "LEGACY_ANON_KEY=$ANON_KEY"
    echo
    echo "# Только для сервера, в приложение НЕ вставлять:"
    echo "SERVICE_ROLE_KEY=$SERVICE_ROLE_KEY"
    echo "SUPABASE_SECRET_KEY=$SECRET_KEY"
    echo
    echo "# Relay-токен устройства (--dart-define=HOME_RELAY_TOKEN)"
    echo "HOME_RELAY_TOKEN=$RELAY_TOKEN"
    echo "RELAY_TOKEN_SHA256=$RELAY_HASH"
    echo
    echo "# Postgres (прямое подключение с ПК, порт 5432)"
    echo "PGHOST=$SERVER_IP"
    echo "PGPORT=5432"
    echo "PGUSER=postgres"
    echo "PGDATABASE=postgres"
    echo "PGPASSWORD=$POSTGRES_PASSWORD"
    echo
    echo "# Studio (http://$SERVER_IP:8000)"
    echo "DASHBOARD_USERNAME=$DASHBOARD_USERNAME"
    echo "DASHBOARD_PASSWORD=$DASHBOARD_PASSWORD"
  } > "$CREDS_FILE"
)
chmod 600 "$CREDS_FILE"
chown "$REAL_USER:$REAL_USER" "$CREDS_FILE" 2>/dev/null || true

printf '\n%s══════════════════════════════════════════════════════════════%s\n' "$c_green" "$c_reset"
printf '%s  ГОТОВО. Домашний Supabase (relay) поднят на %s%s\n' "$c_green" "$SERVER_IP" "$c_reset"
printf '%s══════════════════════════════════════════════════════════════%s\n\n' "$c_green" "$c_reset"

echo "Studio:            http://$SERVER_IP:8000"
echo "Логин Studio:      $DASHBOARD_USERNAME / $DASHBOARD_PASSWORD"
echo
echo "SUPABASE_URL       = http://$SERVER_IP:8000"
echo "PUBLISHABLE KEY    = $APP_KEY"
echo "RELAY TOKEN        = $RELAY_TOKEN"
echo "RELAY TOKEN (sha)  = $RELAY_HASH"
echo "Postgres           = postgres / $POSTGRES_PASSWORD  (порт 5432)"
echo
echo "Всё это сохранено в $CREDS_FILE (chmod 600)."
echo

# Готовая команда для Flutter — печатаем, чтобы можно было скопировать целиком.
cat <<FLUTTER

Запуск приложения с relay (на ПК с Flutter):

  cd D:\\Project\\ather_messenger
  flutter run -d <device_id> \`
    --dart-define=SUPABASE_URL=https://xafgeschfbsowypcchjv.supabase.co \`
    --dart-define=SUPABASE_ANON_KEY=<облачный publishable key> \`
    --dart-define=HOME_RELAY_URL=http://$SERVER_IP:8000 \`
    --dart-define=HOME_RELAY_ANON_KEY=$APP_KEY \`
    --dart-define=HOME_RELAY_TOKEN=$RELAY_TOKEN

Проверка с телефона в Wi-Fi:  http://$SERVER_IP:8000  → должен открыться Studio.
Проверка с LTE:               не должно открываться (это правильно).

Если что-то не поднялось:
  cd $PROJECT_DIR && docker compose ps
  docker compose logs --tail=100 <service>
  tail -f $LOG_FILE

FLUTTER

ok "Скрипт завершён"
