#!/usr/bin/env bash
set -e

echo "=== DEPLOY BLOCK 1: Payments ==="

# 1. Генерируем секретный ключ для вебхука DonateX
SECRET=$(openssl rand -hex 32)
echo "======================================================"
echo "ВАШ DONATEX_WEBHOOK_SECRET: $SECRET"
echo "ОБЯЗАТЕЛЬНО СКОПИРУЙТЕ ЕГО И ВСТАВЬТЕ В DONATEX!"
echo "======================================================"

# 2. Устанавливаем секреты в Supabase
supabase secrets set \
  DONATEX_WEBHOOK_SECRET="$SECRET" \
  TELEGRAM_BOT_TOKEN="8951613167:AAFlnTISpwOvPflX7ZBTjOjGw3ibWpOM8CUА" \
  TELEGRAM_OWNER_CHAT_ID="2140589693"

# 3. Деплой Edge Functions
echo "Деплой create-payment..."
supabase functions deploy create-payment

echo "Деплой donatex-webhook..."
supabase functions deploy donatex-webhook

# 4. Применение миграций (если не применены)
echo "Обновление базы данных..."
supabase db push

echo "=== ГОТОВО ==="