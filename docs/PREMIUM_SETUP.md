# Ather Premium / DonateX — Block 1 setup

## Files

| Path | Purpose |
|---|---|
| `supabase/migrations/20261108120000_premium_billing_final.sql` | Schema, triggers, RPC, RLS, seed plans |
| `supabase/functions/create-payment/index.ts` | Creates pending payment + DonateX URL |
| `supabase/functions/donatex-webhook/index.ts` | HMAC check, atomic finalize, Telegram |
| `supabase/functions/_shared/donatex.ts` | HMAC / timestamp / token verification |
| `supabase/functions/_shared/telegram.ts` | Telegram `sendMessage` helper |
| `lib/services/premium_service.dart` | Flutter billing client |
| `lib/screens/premium_screen.dart` | Final Premium UI |
| `scripts/premium/deploy_premium.ps1` | Windows deploy |
| `scripts/premium/deploy_premium.sh` | Linux/macOS deploy |
| `scripts/premium/test_webhook.py` | Signed webhook test |

## 1. Apply migration

Preferred: run the deploy script (it applies the migration and deploys both
functions).

PowerShell:

```powershell
$env:DONATEX_WEBHOOK_SECRET = '<same secret as in DonateX>'
$env:TELEGRAM_BOT_TOKEN     = '123456:AA...'
$env:TELEGRAM_OWNER_CHAT_ID = '123456789'
.\scripts\premium\deploy_premium.ps1
```

Bash:

```bash
export DONATEX_WEBHOOK_SECRET='<same secret as in DonateX>'
export TELEGRAM_BOT_TOKEN='123456:AA...'
export TELEGRAM_OWNER_CHAT_ID='123456789'
./scripts/premium/deploy_premium.sh
```

Manual equivalent:

```bash
supabase link --project-ref xafgeschfbsowypcchjv
supabase db push --project-ref xafgeschfbsowypcchjv
supabase secrets set DONATEX_WEBHOOK_SECRET=... TELEGRAM_BOT_TOKEN=... \
  TELEGRAM_OWNER_CHAT_ID=... --project-ref xafgeschfbsowypcchjv
supabase functions deploy create-payment --project-ref xafgeschfbsowypcchjv
supabase functions deploy donatex-webhook --no-verify-jwt --project-ref xafgeschfbsowypcchjv
```

The webhook endpoint is:

```text
https://xafgeschfbsowypcchjv.supabase.co/functions/v1/donatex-webhook
```

`verify_jwt = false` is already set in `supabase/config.toml`. The function
authenticates each request with HMAC; JWT is not available from DonateX.

## 2. DonateX dashboard

Set the webhook URL above. The preferred mode is HMAC-SHA256:

- secret: the same value as `DONATEX_WEBHOOK_SECRET`;
- signature header: `X-DonateX-Signature` / `X-Signature` /
  `X-Hub-Signature-256`;
- accepted value formats: hex, `sha256=<hex>`, base64, base64url;
- if a timestamp header is sent (`X-DonateX-Timestamp` / `X-Timestamp`), the
  function also checks `HMAC(timestamp + "." + rawBody)` and a 5-minute window.

Fallback only if DonateX cannot sign:

```text
DONATEX_ALLOW_TOKEN_AUTH=true
X-Ather-Webhook-Token: <DONATEX_WEBHOOK_SECRET>
```

The token fallback is disabled by default. Do not enable it without TLS.

## 3. Payment flow

1. `PremiumScreen` calls `create-payment` with `plan_id` and optional
   `promo_code`.
2. The function creates a `pending` row in `payments` and returns a unique
   `reference` (`ATHER:...`) plus a DonateX URL.
3. DonateX calls `donatex-webhook`.
4. The webhook verifies HMAC, then calls `finalize_payment(...)`.
5. `finalize_payment` atomically:
   - locks the payment row;
   - rejects a reduced amount (`amount_mismatch`);
   - rejects a reused `transaction_id`;
   - marks the payment `success`;
   - consumes the promo (unique per user);
   - extends `user_roles.premium_until` and inserts `user_subscriptions`;
   - the trigger updates `profiles.is_premium`.
6. The webhook sends a Telegram message to `TELEGRAM_OWNER_CHAT_ID`.

A `200` response is returned even if Telegram is down: the payment is already
finalized and must not be rolled back by a notification failure.

## 4. Plans and prices

The migration seeds/updates four plans. Existing prices are preserved on
conflict; fresh installations get:

| id | name | price | days |
|---|---|---:|---:|
| `school` | Школьный | 49 ₽ | 30 |
| `monthly` | Месяц | 149 ₽ | 30 |
| `yearly` | Год | 999 ₽ | 365 |
| `family` | Семья | 199 ₽ | 30 |

`family` currently changes price/UI only. Actual family invitations and shared
entitlements are a separate feature.

## 5. Promocodes

`promocodes.kind`:

- `discount` — `discount_percent` 1..100;
- `free_days` — free activation for `bonus_days` days;
- `bonus` — paid plan plus `bonus_days` extra days.

Create one from SQL Editor:

```sql
insert into public.promocodes
  (code, kind, discount_percent, bonus_days, max_uses, valid_until, is_active)
values
  ('ATHER10', 'discount', 10, 0, 100, now() + interval '30 days', true);
```

The database enforces one use per user via a unique index. A 100% promo is
activated through `redeem_free_promo`; it never creates a 0 ₽ DonateX invoice.

## 6. Test the webhook

Create a pending payment in the app, then read its reference:

```sql
select id, provider_payment_id, amount_rub, status, created_at
from public.payments
where user_id = auth.uid()
order by created_at desc
limit 1;
```

Send a signed test:

```powershell
$env:DONATEX_WEBHOOK_SECRET = '<secret>'
python scripts/premium/test_webhook.py --message 'ATHER:...' --amount 149
```

Expected response: `{"ok":true,"payment_id":"...","telegram":true}`.
Check Telegram and the database:

```sql
select status, paid_at, provider_transaction_id from public.payments where id = '...';
select is_premium, premium_until from public.user_roles where user_id = '...';
select is_premium from public.profiles where id = '...';
select * from public.user_subscriptions where user_id = '...' order by ends_at desc;
```

## 7. Operational switches

| Secret / flag | Effect |
|---|---|
| `beta_payments_disabled` feature flag | Blocks paid invoices (free promos still work) |
| `DONATEX_REQUIRE_AMOUNT=false` | Allows webhook without amount (not recommended) |
| `DONATEX_ALLOW_TOKEN_AUTH=true` | Enables legacy token header |
| `DONATEX_DONATION_URL` | Overrides the base DonateX page |
| `TELEGRAM_OWNER_CHAT_ID` | Owner chat for payment notifications |

## 8. Security notes

- `validate_promocode`, `redeem_free_promo`, `get_user_limits` are callable by
  authenticated users only.
- `grant_premium`, `consume_promocode`, `finalize_payment` and
  `expire_premium_subscriptions` are `service_role` only.
- `payments`, `user_subscriptions` and `promocode_uses` expose only the
  caller's rows (admins may inspect).
- `promocodes` are hidden from clients; only RPC validation is exposed.
- Never commit the real `DONATEX_WEBHOOK_SECRET` or Telegram token. Use
  `supabase secrets set`, not source files.
