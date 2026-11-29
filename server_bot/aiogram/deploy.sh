#!/usr/bin/env bash
# Deploy aiogram bots on the home server (run as ilito12, sudo password via $SUDO_PASS).
set -euo pipefail

SUDO_PASS="${SUDO_PASS:-4850}"
ADMIN_DIR="$HOME/ather_bot"
USER_DIR="$HOME/ather_user_bot"

echo "== 1. stop old PTB units (they steal getUpdates) =="
echo "$SUDO_PASS" | sudo -S -p '' systemctl stop ather_bot ather_user_bot 2>/dev/null || true
sleep 2
pgrep -af 'bot\.py|user_bot\.py' || echo "  no bot processes left"

echo "== 2. install deps =="
for dir in "$ADMIN_DIR" "$USER_DIR"; do
  echo "  -- $dir"
  "$dir/venv/bin/pip" install -q --upgrade pip 2>&1 | tail -1 || true
  "$dir/venv/bin/pip" install -q -r "$dir/aiogram/requirements.txt" 2>&1 | tail -3
done

echo "== 3. compile =="
"$ADMIN_DIR/venv/bin/python" -m py_compile "$ADMIN_DIR"/aiogram/*.py
"$USER_DIR/venv/bin/python" -m py_compile "$USER_DIR"/aiogram/*.py
echo "  ok"

echo "== 4. install units =="
echo "$SUDO_PASS" | sudo -S -p '' install -m 644 "$ADMIN_DIR/aiogram/ather_bot.service" /etc/systemd/system/ather_bot.service
echo "$SUDO_PASS" | sudo -S -p '' install -m 644 "$USER_DIR/aiogram/ather_user_bot.service" /etc/systemd/system/ather_user_bot.service
echo "$SUDO_PASS" | sudo -S -p '' systemctl daemon-reload

echo "== 5. start =="
echo "$SUDO_PASS" | sudo -S -p '' systemctl enable ather_bot ather_user_bot >/dev/null 2>&1 || true
echo "$SUDO_PASS" | sudo -S -p '' systemctl restart ather_bot ather_user_bot
sleep 8

echo "== 6. status =="
systemctl is-active ather_bot ather_user_bot
echo "--- user bot log ---"
echo "$SUDO_PASS" | sudo -S -p '' journalctl -u ather_user_bot -n 25 --no-pager | tail -25