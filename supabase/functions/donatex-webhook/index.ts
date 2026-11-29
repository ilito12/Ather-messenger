import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import {
  timingSafeEqual,
  verifyDonatexSignature,
  verifyDonatexTimestamp,
  verifyToken,
} from "../_shared/donatex.ts";
import { escapeHtml, notifyOwner } from "../_shared/telegram.ts";

// ═══════════════════════════════════════════════════════════════════════════
//  donatex-webhook
//  Verifies HMAC, finalizes a pending payment atomically and notifies Telegram.
//
//  Required secrets:
//    DONATEX_WEBHOOK_SECRET
//    ATHER_SERVICE_KEY / SUPABASE_SERVICE_ROLE_KEY
//    TELEGRAM_BOT_TOKEN, TELEGRAM_OWNER_CHAT_ID
//
//  Optional:
//    DONATEX_ALLOW_TOKEN_AUTH=true   (legacy X-Ather-Webhook-Token fallback)
//    DONATEX_REQUIRE_AMOUNT=false    (allow webhooks without an amount)
//    DONATEX_TIMESTAMP_TOLERANCE=300
// ═══════════════════════════════════════════════════════════════════════════

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("ATHER_SERVICE_KEY") ??
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ??
  "";
const WEBHOOK_SECRET = Deno.env.get("DONATEX_WEBHOOK_SECRET") ?? "";
const ALLOW_TOKEN_AUTH =
  (Deno.env.get("DONATEX_ALLOW_TOKEN_AUTH") ?? "false").toLowerCase() ===
    "true";
const REQUIRE_AMOUNT =
  (Deno.env.get("DONATEX_REQUIRE_AMOUNT") ?? "true").toLowerCase() !== "false";
const TIMESTAMP_TOLERANCE = Number(
  Deno.env.get("DONATEX_TIMESTAMP_TOLERANCE") ?? "300",
);

const MAX_BODY_BYTES = 128 * 1024;

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

const text = (value: unknown): string =>
  typeof value === "string" ? value.trim() : "";

const first = (
  source: Record<string, unknown>,
  keys: string[],
): unknown => {
  for (const key of keys) {
    const value = source[key];
    if (value !== undefined && value !== null && value !== "") return value;
  }
  return undefined;
};

const SUCCESS_STATUSES = new Set([
  "success",
  "succeeded",
  "paid",
  "completed",
  "complete",
  "done",
]);

const FAILED_STATUSES = new Set([
  "failed",
  "failure",
  "error",
  "cancelled",
  "canceled",
  "declined",
  "rejected",
]);

function formatMoscowDate(value: unknown): string {
  if (!value) return "—";
  const date = new Date(String(value));
  if (Number.isNaN(date.getTime())) return "—";
  try {
    return date.toLocaleString("ru-RU", {
      timeZone: "Europe/Moscow",
      day: "2-digit",
      month: "2-digit",
      year: "numeric",
      hour: "2-digit",
      minute: "2-digit",
    });
  } catch {
    return date.toISOString();
  }
}

serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  if (!WEBHOOK_SECRET) {
    console.error("donatex-webhook: DONATEX_WEBHOOK_SECRET is not set");
    return json({ error: "webhook_secret_not_configured" }, 500);
  }

  if (!SUPABASE_SERVICE_ROLE_KEY) {
    console.error("donatex-webhook: service key is not configured");
    return json({ error: "server_not_configured" }, 500);
  }

  const contentLength = Number(req.headers.get("content-length") ?? "0");
  if (Number.isFinite(contentLength) && contentLength > MAX_BODY_BYTES) {
    return json({ error: "payload_too_large" }, 413);
  }

  let rawBody = "";
  try {
    rawBody = await req.text();
  } catch {
    return json({ error: "body_read_failed" }, 400);
  }

  if (rawBody.length > MAX_BODY_BYTES) {
    return json({ error: "payload_too_large" }, 413);
  }

  const timestampOk = verifyDonatexTimestamp(
    req,
    Number.isFinite(TIMESTAMP_TOLERANCE) ? TIMESTAMP_TOLERANCE : 300,
  );
  if (!timestampOk) return json({ error: "stale_webhook" }, 401);

  const signatureOk = await verifyDonatexSignature(
    req,
    rawBody,
    WEBHOOK_SECRET,
  );

  const tokenHeader = req.headers.get("x-ather-webhook-token") ??
    req.headers.get("x-webhook-token") ??
    "";
  const tokenOk = ALLOW_TOKEN_AUTH &&
    tokenHeader.length > 0 &&
    timingSafeEqual(tokenHeader, WEBHOOK_SECRET) &&
    verifyToken(req, WEBHOOK_SECRET);

  if (!signatureOk && !tokenOk) {
    console.warn("donatex-webhook: rejected request with invalid signature");
    return json({ error: "invalid_signature" }, 401);
  }

  let body: Record<string, unknown>;
  try {
    const parsed = JSON.parse(rawBody);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return json({ error: "invalid_json" }, 400);
    }
    body = parsed as Record<string, unknown>;
  } catch {
    return json({ error: "invalid_json" }, 400);
  }

  // DonateX installations differ: some send fields at root, some under data.
  const nested = body.data;
  const payload: Record<string, unknown> =
    nested && typeof nested === "object" && !Array.isArray(nested)
      ? { ...body, ...(nested as Record<string, unknown>) }
      : body;

  const message = text(
    first(payload, [
      "message",
      "comment",
      "note",
      "description",
      "payment_message",
      "da_message",
    ]),
  );

  if (!message) {
    return json({ ok: true, ignored: true, reason: "no_message" });
  }

  if (!message.startsWith("ATHER:")) {
    return json({ ok: true, ignored: true, reason: "not_ather_payment" });
  }

  const status = text(
    first(payload, ["status", "payment_status", "state"]),
  ).toLowerCase();

  if (status && FAILED_STATUSES.has(status)) {
    const admin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    await admin
      .from("payments")
      .update({ status: "failed", raw_webhook: payload })
      .eq("provider_payment_id", message)
      .eq("status", "pending");

    return json({ ok: true, ignored: true, reason: "payment_failed" });
  }

  if (status && !SUCCESS_STATUSES.has(status)) {
    return json({ ok: true, accepted: true, reason: "not_final_status" }, 202);
  }

  const amountRaw = first(payload, [
    "amount",
    "sum",
    "payment_amount",
    "amount_rub",
  ]);
  const amount = amountRaw === undefined ? null : Number(amountRaw);

  if (amount !== null && (!Number.isFinite(amount) || amount < 0)) {
    return json({ error: "invalid_amount" }, 400);
  }

  if (REQUIRE_AMOUNT && amount === null) {
    return json({ error: "amount_required" }, 400);
  }

  const currency = text(
    first(payload, ["currency", "currency_code"]),
  ).toUpperCase();
  if (currency && currency !== "RUB") {
    return json({ error: "unsupported_currency" }, 422);
  }

  const transactionId = text(
    first(payload, [
      "transaction_id",
      "transactionId",
      "payment_id",
      "donation_id",
      "id",
    ]),
  ) || `donatex:${message}`;

  const admin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: payment, error: paymentError } = await admin
    .from("payments")
    .select("id, status, amount_rub, user_id, plan_id, promo_code")
    .eq("provider_payment_id", message)
    .maybeSingle();

  if (paymentError) {
    console.error(
      "donatex-webhook: payment query failed",
      paymentError.message,
    );
    return json({ error: "payment_query_failed" }, 500);
  }

  if (!payment) {
    console.error("donatex-webhook: payment reference not found", message);
    return json({ error: "payment_not_found" }, 404);
  }

  if (payment.status === "success") {
    return json({ ok: true, already_processed: true });
  }

  const { data: finalized, error: finalizeError } = await admin.rpc(
    "finalize_payment",
    {
      p_payment_id: payment.id,
      p_transaction_id: transactionId,
      p_amount: amount,
      p_raw: payload,
    },
  );

  if (finalizeError) {
    console.error("donatex-webhook: finalize failed", finalizeError.message);
    return json({ error: "finalize_failed" }, 500);
  }

  const result = (finalized ?? {}) as Record<string, unknown>;

  if (result.ok !== true) {
    const code = String(result.error ?? "finalize_rejected");

    if (code === "amount_mismatch") {
      return json({ error: code, ...result }, 402);
    }
    if (code === "transaction_reused") {
      return json({ error: code }, 409);
    }
    if (code === "payment_not_found") {
      return json({ error: code }, 404);
    }
    if (code === "invalid_payment_status") {
      return json({ ok: true, accepted: true, ...result }, 200);
    }

    return json({ error: code, ...result }, 422);
  }

  if (result.already_processed === true) {
    return json({ ok: true, already_processed: true });
  }

  // Telegram is best-effort: a notification failure must never roll back a
  // successfully finalized payment.
  const username = text(result.username);
  const userId = text(result.user_id);
  const userLabel = username
    ? `@${escapeHtml(username)}`
    : `ID <code>${escapeHtml(userId.slice(0, 8))}</code>`;
  const amountLabel = Number(result.amount_rub ?? amount ?? 0)
    .toLocaleString("ru-RU");
  const bonusDays = Number(result.bonus_days ?? 0);
  const promoCode = text(result.promo_code);

  const telegramText = [
    "💚 <b>Новая Premium-подписка</b>",
    "",
    `👤 ${userLabel}`,
    `📦 ${escapeHtml(result.plan_name ?? result.plan_id ?? "Premium")}`,
    `💳 ${amountLabel} ₽`,
    `⏳ До: ${escapeHtml(formatMoscowDate(result.premium_until))}`,
    promoCode ? `🎟 Промокод: <code>${escapeHtml(promoCode)}</code>` : "",
    bonusDays > 0 ? `🎁 Бонус: +${bonusDays} дн.` : "",
    `🆔 <code>${escapeHtml(result.payment_id ?? payment.id)}</code>`,
  ].filter(Boolean).join("\n");

  const telegram = await notifyOwner(telegramText);
  if (!telegram.ok) {
    console.warn(
      "donatex-webhook: telegram notification failed",
      telegram.error,
    );
  }

  return json({
    ok: true,
    payment_id: result.payment_id ?? payment.id,
    telegram: telegram.ok,
  });
});
