import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import { pickKey } from "../_shared/keys.ts";

// ═══════════════════════════════════════════════════════════════════════════
//  create-payment
//  Creates a pending payment row and returns a signed DonateX payment URL.
//
//  Secrets:
//    ATHER_PUBLISHABLE_KEY / SUPABASE_ANON_KEY
//    ATHER_SERVICE_KEY / SUPABASE_SERVICE_ROLE_KEY
//    DONATEX_DONATION_URL (optional, default: https://donatex.gg/donate/1l1t0)
// ═══════════════════════════════════════════════════════════════════════════

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_ANON_KEY = pickKey(
  Deno.env.get("SUPABASE_ANON_KEY"),
  Deno.env.get("ATHER_PUBLISHABLE_KEY"),
);
const SUPABASE_SERVICE_ROLE_KEY = pickKey(
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
  Deno.env.get("ATHER_SERVICE_KEY"),
);

const ALLOWED_ORIGIN = Deno.env.get("ALLOWED_ORIGIN") ?? "*";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": ALLOWED_ORIGIN,
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });

const str = (value: unknown): string =>
  typeof value === "string" ? value.trim() : "";

const money = (value: unknown): number => {
  const parsed = Number(value);
  return Number.isFinite(parsed) ? Math.max(0, Math.round(parsed)) : 0;
};

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }

  if (req.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }

  try {
    if (!SUPABASE_ANON_KEY || !SUPABASE_SERVICE_ROLE_KEY) {
      console.error("create-payment: supabase keys are not configured");
      return json({ error: "server_not_configured" }, 500);
    }

    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader) return json({ error: "auth_header_missing" }, 401);

    const userClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const { data: { user }, error: authError } = await userClient.auth
      .getUser();
    if (authError || !user) return json({ error: "not_authenticated" }, 401);

    const body = await req.json().catch(() => null);
    if (!body || typeof body !== "object") {
      return json({ error: "invalid_json" }, 400);
    }

    const planId = str((body as Record<string, unknown>).plan_id);
    if (!planId) return json({ error: "plan_id_required" }, 400);

    const rawPromo = str((body as Record<string, unknown>).promo_code)
      .toUpperCase();
    if (rawPromo.length > 64) return json({ error: "promo_too_long" }, 400);

    const admin = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const { data: plan, error: planError } = await admin
      .from("premium_plans")
      .select("id, name, price_rub, duration_days, is_active, kind")
      .eq("id", planId)
      .maybeSingle();

    if (planError) {
      console.error("create-payment: plan query failed", planError.message);
      return json({ error: "plan_query_failed" }, 500);
    }

    if (!plan || plan.is_active !== true) {
      return json({ error: "plan_not_found" }, 404);
    }

    let price = money(plan.price_rub);
    let promoId: string | null = null;
    let promoKind: string | null = null;
    let bonusDays = 0;

    if (rawPromo) {
      const { data: promo, error: promoError } = await userClient.rpc(
        "validate_promocode",
        { p_code: rawPromo, p_plan_id: plan.id },
      );

      if (promoError) {
        console.error(
          "create-payment: promo validation failed",
          promoError.message,
        );
        return json({ error: "promo_validation_failed" }, 500);
      }

      if (!promo || promo.valid !== true) {
        return json(
          { error: promo?.error ?? "promo_invalid", promo_invalid: true },
          400,
        );
      }

      price = money(promo.final_price);
      promoId = promo.promo_id ? String(promo.promo_id) : null;
      promoKind = promo.kind ? String(promo.kind) : null;
      bonusDays = money(promo.bonus_days);
    }

    // A fully discounted promo is activated by redeem_free_promo on the
    // client. Never create a 0 ₽ DonateX link.
    if (price === 0) {
      return json({
        ok: true,
        require_free_redeem: true,
        amount: 0,
        plan_id: plan.id,
        promo_code: rawPromo || null,
        promo_kind: promoKind,
        bonus_days: bonusDays,
      });
    }

    // Global kill-switch from feature_flags. Free promos above are unaffected.
    const { data: betaFlag } = await admin
      .from("feature_flags")
      .select("enabled")
      .eq("key", "beta_payments_disabled")
      .maybeSingle();

    if (betaFlag?.enabled === true) {
      return json({ error: "payments_disabled_in_beta" }, 503);
    }

    // Light anti-spam guard: no more than 10 pending invoices per 5 minutes.
    const since = new Date(Date.now() - 5 * 60 * 1000).toISOString();
    const { count } = await admin
      .from("payments")
      .select("id", { count: "exact", head: true })
      .eq("user_id", user.id)
      .eq("status", "pending")
      .gte("created_at", since);

    if ((count ?? 0) >= 10) {
      return json({ error: "too_many_pending_payments" }, 429);
    }

    const reference = `ATHER:${user.id.slice(0, 8).toUpperCase()}:` +
      `${Date.now().toString(36).toUpperCase()}:` +
      `${crypto.randomUUID().slice(0, 8).toUpperCase()}`;

    const { data: payment, error: paymentError } = await admin
      .from("payments")
      .insert({
        user_id: user.id,
        plan_id: plan.id,
        amount_rub: price,
        currency: "RUB",
        status: "pending",
        provider: "donatex",
        provider_payment_id: reference,
        promo_code: rawPromo || null,
        promo_id: promoId,
      })
      .select("id")
      .single();

    if (paymentError || !payment) {
      console.error(
        "create-payment: payment insert failed",
        paymentError?.message,
      );
      return json({ error: "payment_create_failed" }, 500);
    }

    const donationBase = Deno.env.get("DONATEX_DONATION_URL") ??
      "https://donatex.gg/donate/1l1t0";

    let paymentUrl: URL;
    try {
      paymentUrl = new URL(donationBase);
      if (!["http:", "https:"].includes(paymentUrl.protocol)) {
        throw new Error("invalid_protocol");
      }
    } catch {
      console.error("create-payment: DONATEX_DONATION_URL is invalid");
      return json({ error: "donatex_url_not_configured" }, 500);
    }

    paymentUrl.searchParams.set("amount", String(price));
    paymentUrl.searchParams.set("message", reference);

    return json({
      ok: true,
      payment_id: payment.id,
      reference,
      amount: price,
      currency: "RUB",
      plan_id: plan.id,
      plan_name: plan.name,
      duration_days: plan.duration_days,
      promo_code: rawPromo || null,
      promo_kind: promoKind,
      bonus_days: bonusDays,
      require_free_redeem: false,
      url: paymentUrl.toString(),
    });
  } catch (error) {
    console.error(
      "create-payment error:",
      error instanceof Error ? error.message : String(error),
    );
    return json({ error: "internal_error" }, 500);
  }
});
