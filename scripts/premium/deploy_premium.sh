#!/usr/bin/env bash
# =============================================================================
#  Ather Messenger — Block 1 deployment (Premium / DonateX / Telegram)
#
#  Run from anywhere:
#    chmod +x scripts/premium/deploy_premium.sh
#    export DONATEX_WEBHOOK_SECRET='...'
#    export TELEGRAM_BOT_TOKEN='123456:AA...'
#    export TELEGRAM_OWNER_CHAT_ID='123456789'
#    ./scripts/premium/deploy_premium.sh
#
#  Optional:
#    SUPABASE_PROJECT_REF (default: xafgeschfbsowypcchjv)
#    DONATEX_DONATION_URL (default: https://donatex.gg/donate/1l1t0)
#    DONATEX_ALLOW_TOKEN_AUTH (true/false, default false)
#    DONATEX_REQUIRE_AMOUNT (true/false, default true)
# =============================================================================
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

PROJECT_REF="${SUPABASE_PROJECT_REF:-xafgeschfbsowypcchjv}"
DONATEX_DONATION_URL="${DONATEX_DONATION_URL:-https://donatex.gg/donate/1l1t0}"
DONATEX_ALLOW_TOKEN_AUTH="${DONATEX_ALLOW_TOKEN_AUTH:-false}"
DONATEX_REQUIRE_AMOUNT="${DONATEX_REQUIRE_AMOUNT:-true}"

: "${DONATEX_WEBHOOK_SECRET:?Set DONATEX_WEBHOOK_SECRET (the same value configured in DonateX)}"
: "${TELEGRAM_BOT_TOKEN:?Set TELEGRAM_BOT_TOKEN}"
: "${TELEGRAM_OWNER_CHAT_ID:?Set TELEGRAM_OWNER_CHAT_ID}"

if ! command -v supabase >/dev/null 2>&1; then
  echo "ERROR: Supabase CLI is not installed." >&2
  exit 1
fi

echo "==> Linking project $PROJECT_REF"
supabase link --project-ref "$PROJECT_REF"

echo "==> Applying database migrations"
supabase db push --project-ref "$PROJECT_REF"

echo "==> Setting Edge Function secrets"
supabase secrets set \
  --project-ref "$PROJECT_REF" \
  "DONATEX_WEBHOOK_SECRET=$DONATEX_WEBHOOK_SECRET" \
  "DONATEX_DONATION_URL=$DONATEX_DONATION_URL" \
  "DONATEX_ALLOW_TOKEN_AUTH=$DONATEX_ALLOW_TOKEN_AUTH" \
  "DONATEX_REQUIRE_AMOUNT=$DONATEX_REQUIRE_AMOUNT" \
  "TELEGRAM_BOT_TOKEN=$TELEGRAM_BOT_TOKEN" \
  "TELEGRAM_OWNER_CHAT_ID=$TELEGRAM_OWNER_CHAT_ID"

# ATHER_PUBLISHABLE_KEY and ATHER_SERVICE_KEY are already used by the project.
# If they are not set yet:
#   supabase secrets set ATHER_PUBLISHABLE_KEY=... ATHER_SERVICE_KEY=...

echo "==> Deploying create-payment"
supabase functions deploy create-payment --project-ref "$PROJECT_REF"

echo "==> Deploying donatex-webhook (JWT verification disabled; HMAC inside)"
supabase functions deploy donatex-webhook --no-verify-jwt --project-ref "$PROJECT_REF"

echo
echo "Done."
echo "Webhook URL:"
echo "  https://$PROJECT_REF.supabase.co/functions/v1/donatex-webhook"
echo
echo "Next:"
echo "  1. Put this URL + DONATEX_WEBHOOK_SECRET into DonateX dashboard."
echo "  2. Create a pending payment in the app, then test:"
echo "     python scripts/premium/test_webhook.py --message 'ATHER:...' --amount 149"
