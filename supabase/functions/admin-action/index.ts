// ============================================================================
// Ather Messenger v3.0.1 — admin-action
//   * JWT берётся из Authorization: Bearer <access_token>
//   * пользователь проверяется через auth.getUser(jwt)
//   * роль читается service-role клиентом из public.user_roles
//   * root получает метрики + feature_flags (колонка enabled)
//   * payload поддерживается и вложенный (body.payload), и плоский (body)
// ============================================================================
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient, SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";
import { GoogleAuth } from "npm:google-auth-library@9.9.0";
import { pickKey } from "../_shared/keys.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const ALLOWED_ROLES = [
  "root",
  "admin_1",
  "admin_2",
  "admin_3",
  "admin_4",
  "admin_5",
  "moderator",
];

const ROLE_LEVEL: Record<string, number> = {
  root: 6,
  admin_1: 5,
  admin_2: 4,
  admin_3: 3,
  admin_4: 2,
  admin_5: 1,
  moderator: 0,
  user: -1,
};

const ROOT_PERMISSIONS = {
  role: "root",
  can_ban_users: true,
  can_ban_admins: true,
  can_delete_chats: true,
  can_join_any_chat: true,
  can_give_premium: true,
  can_create_promocodes: true,
  can_view_logs: true,
  can_moderate_posts: true,
  can_assign_roles: true,
  ban_max_days: 36500,
  level: 6,
};

type Json = Record<string, unknown>;

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  try {
    // ── 1. JWT ──────────────────────────────────────────────────────────────
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.toLowerCase().startsWith("bearer ")) {
      return json({ error: "Unauthorized: missing Bearer token" }, 401);
    }
    const jwt = authHeader.slice(7).trim();
    if (!jwt) return json({ error: "Unauthorized: empty token" }, 401);

    const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";

    const userApiKey = pickKey(
      Deno.env.get("SUPABASE_ANON_KEY"),
      Deno.env.get("ATHER_PUBLISHABLE_KEY"),
    );
    const serviceApiKey = pickKey(
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
      Deno.env.get("ATHER_SERVICE_KEY"),
    );

    if (!SUPABASE_URL || !userApiKey) {
      return json({ error: "Server misconfigured: SUPABASE_URL/ANON_KEY" }, 500);
    }

    // ── 2. Проверка пользователя ───────────────────────────────────────────
    const userClient = createClient(SUPABASE_URL, userApiKey, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
      auth: {
        persistSession: false,
        autoRefreshToken: false,
        detectSessionInUrl: false,
      },
    });

    const { data: authData, error: authError } = await userClient.auth.getUser(jwt);
    const user = authData?.user;
    if (authError || !user) {
      return json(
        { error: "Unauthorized: invalid JWT", details: authError?.message },
        401,
      );
    }

    // ── 3. Service-role клиент ─────────────────────────────────────────────
    const serviceClient = serviceApiKey
      ? createClient(SUPABASE_URL, serviceApiKey, {
        auth: {
          persistSession: false,
          autoRefreshToken: false,
          detectSessionInUrl: false,
        },
      })
      : null;

    // Без service-role читаем роль клиентом пользователя (если RLS разрешает).
    const db: SupabaseClient = serviceClient ?? userClient;

    const { data: roleRow, error: roleError } = await db
      .from("user_roles")
      .select("role")
      .eq("user_id", user.id)
      .maybeSingle();

    if (roleError) {
      console.error("user_roles lookup failed:", roleError);
      return json(
        {
          error: "role_lookup_failed",
          details: roleError.message,
          hint:
            "Проверьте SUPABASE_SERVICE_ROLE_KEY и наличие строки в public.user_roles",
        },
        500,
      );
    }

    const myRole = String(roleRow?.role ?? "user").trim().toLowerCase();

    if (!ALLOWED_ROLES.includes(myRole)) {
      return json(
        {
          error: "Forbidden",
          reason: "role_not_allowed",
          role: myRole,
          user_id: user.id,
        },
        403,
      );
    }

    const myLevel = ROLE_LEVEL[myRole] ?? -1;

    // ── 4. Права ───────────────────────────────────────────────────────────
    let perms: Json = ROOT_PERMISSIONS;
    if (myRole !== "root") {
      const { data: permRow, error: permError } = await db
        .from("admin_permissions")
        .select("*")
        .eq("role", myRole)
        .maybeSingle();

      if (permError) {
        console.error("admin_permissions lookup failed:", permError);
      }
      perms = (permRow as Json | null) ?? {
        role: myRole,
        can_ban_users: false,
        can_ban_admins: false,
        can_delete_chats: false,
        can_join_any_chat: false,
        can_give_premium: false,
        can_create_promocodes: false,
        can_view_logs: false,
        can_moderate_posts: false,
        can_assign_roles: false,
        ban_max_days: 0,
        level: myLevel,
      };
    }

    // ── 5. Body (плоский и вложенный payload) ──────────────────────────────
    let body: Json = {};
    try {
      body = (await req.json()) as Json;
    } catch (_) {
      return json({ error: "Invalid JSON body" }, 400);
    }

    const action = String(body.action ?? "");
    if (!action) return json({ error: "action required" }, 400);

    const payload: Json =
      body.payload && typeof body.payload === "object"
        ? (body.payload as Json)
        : body;

    const audit = async (
      act: string,
      targetType: string | null,
      targetId: string | null,
      details: unknown,
    ) => {
      try {
        await db.from("moderation_log").insert({
          action: act,
          target_user: targetType === "user" ? targetId : null,
          moderator_id: user.id,
          chat_id: targetType === "chat" ? targetId : null,
          message_id: targetType === "message" ? targetId : null,
          details: details ?? {},
        });
      } catch (e) {
        console.error("audit failed:", e);
      }
    };

    // Activity series + bot heartbeat are best-effort: a missing table must
    // never break the core metrics response.
    const loadDashboardExtras = async () => {
      try {
        const [activity, heartbeat] = await Promise.all([
          db.rpc("admin_activity_series", { p_days: 7 }),
          db.from("bot_heartbeat").select("*").eq("id", 1).maybeSingle(),
        ]);

        const points = Array.isArray(activity.data) ? activity.data : [];
        const hb = (heartbeat.data ?? null) as Json | null;
        const lastSeen = hb?.last_seen ? Date.parse(String(hb.last_seen)) : 0;

        return {
          activity: points,
          server: {
            online: lastSeen > 0 && Date.now() - lastSeen < 90_000,
            heartbeat: hb,
          },
        };
      } catch (e) {
        console.warn("dashboard extras failed:", e);
        return { activity: [], server: { online: false, heartbeat: null } };
      }
    };

    switch (action) {
      // ═══════════════ ДИАГНОСТИКА ═══════════════
      case "whoami":
      case "get_me": {
        return json({
          ok: true,
          user_id: user.id,
          email: user.email,
          role: myRole,
          level: myLevel,
          permissions: perms,
        });
      }

      // ═══════════════ BAN / UNBAN ═══════════════
      case "ban_user": {
        if (!perms.can_ban_users && myRole !== "root") {
          return json({ error: "Нет прав на бан" }, 403);
        }

        const user_id = str(payload.user_id);
        const reason = str(payload.reason);
        if (!user_id || !reason) {
          return json({ error: "user_id, reason required" }, 400);
        }

        const { data: tRoleRow } = await db
          .from("user_roles")
          .select("role")
          .eq("user_id", user_id)
          .maybeSingle();
        const tRole = String(tRoleRow?.role ?? "user");
        const tLevel = ROLE_LEVEL[tRole] ?? -1;

        if (myRole !== "root" && tLevel >= myLevel) {
          return json({ error: "Нельзя забанить равного или выше" }, 403);
        }

        const banType = str(payload.ban_type) || "global";
        const chatId = str(payload.chat_id) || null;
        const untilRaw = payload.until ?? payload.ends_at;
        let endsAt: string | null = untilRaw ? String(untilRaw) : null;

        let days = num(payload.days ?? payload.duration_days);
        if (!endsAt && days > 0) {
          endsAt = new Date(Date.now() + days * 86400000).toISOString();
        }
        if (!days && endsAt) {
          const diff = Date.parse(endsAt) - Date.now();
          days = diff > 0 ? Math.ceil(diff / 86400000) : 0;
        }

        const banMax = num(perms.ban_max_days);
        if (myRole !== "root" && days > banMax) {
          return json({ error: `Максимум ${banMax} дн.` }, 403);
        }

        const { error: banError } = await db.from("bans").insert({
          user_id,
          banned_by: user.id,
          reason,
          ban_type: banType,
          chat_id: chatId,
          ends_at: endsAt,
          is_active: true,
        });
        if (banError) {
          return json({ error: "ban_insert_failed", details: banError.message }, 500);
        }

        const { error: roleError } = await db.from("user_roles").upsert({
          user_id,
          is_banned: true,
          ban_until: endsAt,
          ban_reason: reason,
          banned_by: user.id,
        }, { onConflict: "user_id" });
        if (roleError) {
          return json({ error: "user_roles_update_failed", details: roleError.message }, 500);
        }

        await audit("ban", "user", user_id, {
          reason,
          days,
          until: endsAt,
          ban_type: banType,
          chat_id: chatId,
        });
        return json({ ok: true, until: endsAt });
      }

      case "unban_user": {
        if (!perms.can_ban_users && myRole !== "root") {
          return json({ error: "Нет прав на разбан" }, 403);
        }
        const user_id = str(payload.user_id);
        if (!user_id) return json({ error: "user_id required" }, 400);

        await db
          .from("bans")
          .update({ is_active: false })
          .eq("user_id", user_id)
          .eq("is_active", true);

        await db.from("user_roles").update({
          is_banned: false,
          ban_until: null,
          ban_reason: null,
          banned_by: null,
        }).eq("user_id", user_id);

        await audit("unban", "user", user_id, {});
        return json({ ok: true });
      }

      // ═══════════════ РОЛИ ═══════════════
      case "assign_role": {
        if (myRole !== "root") return json({ error: "Только root" }, 403);

        const user_id = str(payload.user_id);
        const newRole = (str(payload.new_role) || str(payload.role)).toLowerCase();
        if (!user_id || !newRole) {
          return json({ error: "user_id, new_role required" }, 400);
        }
        if (!ALLOWED_ROLES.includes(newRole)) {
          return json({ error: `Неизвестная роль: ${newRole}` }, 400);
        }
        if (newRole === "root") {
          return json({ error: "Нельзя второго root" }, 400);
        }

        const { error } = await db.from("user_roles").upsert({
          user_id,
          role: newRole,
        }, { onConflict: "user_id" });
        if (error) {
          return json({ error: "role_update_failed", details: error.message }, 500);
        }

        await audit("assign_role", "user", user_id, { new_role: newRole });
        return json({ ok: true, role: newRole });
      }

      // ═══════════════ PREMIUM ═══════════════
      case "give_premium": {
        if (!perms.can_give_premium && myRole !== "root") {
          return json({ error: "Нет прав на Premium" }, 403);
        }
        const user_id = str(payload.user_id);
        const days = num(payload.days);
        if (!user_id || days <= 0) {
          return json({ error: "user_id, days required" }, 400);
        }

        const until = new Date(Date.now() + days * 86400000).toISOString();
        const { error } = await db.from("user_roles").upsert({
          user_id,
          is_premium: true,
          premium_until: until,
        }, { onConflict: "user_id" });
        if (error) {
          return json({ error: "premium_update_failed", details: error.message }, 500);
        }

        await audit("give_premium", "user", user_id, { days, until });
        return json({ ok: true, until });
      }

      // ═══════════════ JOIN CHAT (impersonate) ═══════════════
      case "join_chat": {
        if (!perms.can_join_any_chat && myRole !== "root") {
          return json({ error: "Нельзя войти в чужой чат" }, 403);
        }
        const chat_id = str(payload.chat_id);
        if (!chat_id) return json({ error: "chat_id required" }, 400);

        const { error } = await db.from("chat_participants").upsert({
          chat_id,
          user_id: user.id,
          role: str(payload.role) || "owner",
        }, { onConflict: "chat_id,user_id" });
        if (error) {
          return json({ error: "join_chat_failed", details: error.message }, 500);
        }

        await audit("admin_join_chat", "chat", chat_id, {});
        return json({ ok: true });
      }

      // ═══════════════ DELETE CHAT ═══════════════
      case "delete_chat": {
        if (!perms.can_delete_chats && myRole !== "root") {
          return json({ error: "Нет прав на удаление чата" }, 403);
        }
        const chat_id = str(payload.chat_id);
        if (!chat_id) return json({ error: "chat_id required" }, 400);

        const { error } = await db.from("chats").delete().eq("id", chat_id);
        if (error) {
          return json({ error: "delete_chat_failed", details: error.message }, 500);
        }
        await audit("admin_delete_chat", "chat", chat_id, {});
        return json({ ok: true });
      }

      // ═══════════════ PROMOCODES ═══════════════
      case "create_promo": {
        if (!perms.can_create_promocodes && myRole !== "root") {
          return json({ error: "Нет прав" }, 403);
        }

        const code = str(payload.code).trim().toUpperCase();
        if (code.length < 3) return json({ error: "Код слишком короткий" }, 400);

        let kind = str(payload.kind);
        let discount = payload.discount_percent == null
          ? null
          : num(payload.discount_percent);
        let bonus = payload.bonus_days == null ? null : num(payload.bonus_days);

        const legacyType = str(payload.type);
        const legacyValue = payload.value == null ? null : num(payload.value);
        if (!kind) {
          if (legacyType === "premium_days") {
            kind = "free_days";
            bonus = legacyValue;
          } else if (legacyType === "discount_percent") {
            kind = "discount";
            discount = legacyValue;
          } else if (legacyType === "promo_rub") {
            kind = "discount";
            discount = 100;
          } else {
            return json({ error: "kind/type required" }, 400);
          }
        }

        const validUntil = payload.valid_until ? String(payload.valid_until) : null;
        const maxUses = payload.max_uses == null ? null : num(payload.max_uses);

        // Новая схема (Блок 4).
        const newRow = {
          code,
          kind,
          discount_percent: discount,
          bonus_days: bonus,
          max_uses: maxUses,
          used_count: 0,
          valid_until: validUntil,
          is_active: true,
          created_by: user.id,
        };

        let { error } = await db.from("promocodes").insert(newRow);

        // Совместимость со старой схемой (type/value).
        if (error) {
          const type = legacyType ||
            (kind === "free_days"
              ? "premium_days"
              : discount === 100
              ? "promo_rub"
              : "discount_percent");
          const value = bonus ?? discount ?? legacyValue ?? 0;

          const retry = await db.from("promocodes").insert({
            code,
            type,
            value,
            max_uses: maxUses,
            valid_until: validUntil,
            created_by: user.id,
            is_active: true,
          });

          if (retry.error) {
            return json(
              { error: "promo_insert_failed", details: retry.error.message },
              500,
            );
          }
          error = null;
        }

        await audit("create_promo", "promocode", code, {
          kind,
          discount_percent: discount,
          bonus_days: bonus,
        });
        return json({ ok: true, code });
      }

      case "revoke_promo": {
        if (!perms.can_create_promocodes && myRole !== "root") {
          return json({ error: "Нет прав" }, 403);
        }

        const promoId = str(payload.promo_id);
        const code = str(payload.code).trim().toUpperCase();
        if (!promoId && !code) {
          return json({ error: "promo_id or code required" }, 400);
        }

        let query = db.from("promocodes").update({ is_active: false });
        query = isUuid(promoId)
          ? query.eq("id", promoId)
          : query.eq("code", code || promoId.toUpperCase());

        const { error } = await query;
        if (error) {
          return json({ error: "promo_revoke_failed", details: error.message }, 500);
        }

        await audit("revoke_promo", "promocode", promoId || code, {});
        return json({ ok: true });
      }

      // ═══════════════ MODERATION ═══════════════
      // ═══════════════ MODERATION: REPORTS ═══════════════
      case "resolve_report":
      case "resolve_report_legacy": {
        // Роль уже проверена выше (ALLOWED_ROLES): любой админ/модер может
        // обрабатывать жалобы.
        const report_id = str(payload.report_id);
        if (!report_id) return json({ error: "report_id required" }, 400);

        const rawAction = str(payload.resolution) || str(payload.action);
        const normalized = ["ban", "warn", "skip", "ignore"].includes(rawAction)
          ? rawAction
          : "skip";
        const action = normalized === "ignore" ? "skip" : normalized;
        const reason = str(payload.reason);

        // Единая RPC: статус, resolution, бан/варн и moderation_log.
        const { data, error } = await userClient.rpc("admin_resolve_report", {
          p_report_id: report_id,
          p_action: action,
          p_reason: reason || null,
        });

        if (error) {
          console.error("resolve_report rpc failed:", error.message);
          return json(
            {
              error: error.message || "resolve_report_failed",
              code: error.code,
              details: error.details,
              hint: error.hint,
            },
            400,
          );
        }

        const result = (data ?? {}) as Json;
        if (result.ok === false) {
          return json(
            { error: String(result.error ?? "resolve_report_failed") },
            400,
          );
        }

        // moderation_log пишет сама RPC admin_resolve_report — второй
        // audit-insert здесь создал бы дубль.
        return json({ ok: true, ...result });
      }

      case "list_reports": {
        // Доступ уже ограничен ALLOWED_ROLES на входе.
        const status = str(payload.status) || "pending";
        const limit = Math.min(500, Math.max(1, Number(payload.limit ?? 100) || 100));
        const offset = Math.max(0, Number(payload.offset ?? 0) || 0);

        const { data, error } = await db.rpc("admin_list_reports", {
          p_status: status,
          p_limit: limit,
          p_offset: offset,
        });

        if (error) {
          return json({ error: "reports_lookup_failed", details: error.message }, 500);
        }

        const rows = Array.isArray(data) ? data : [];
        return json({ ok: true, data: rows, reports: rows, count: rows.length });
      }

      case "get_roles": {
        const { data, error } = await db
          .from("user_roles")
          .select("*")
          .order("role", { ascending: true })
          .limit(1000);
        if (error) {
          return json({ error: "roles_lookup_failed", details: error.message }, 500);
        }
        return json({ ok: true, data: data ?? [] });
      }

      case "set_user_role": {
        if (myRole !== "root" && !perms.can_assign_roles) {
          return json({ error: "Нет прав" }, 403);
        }

        const targetId = str(payload.target_id) || str(payload.user_id);
        const newRole = str(payload.new_role) || str(payload.role);
        const allowed = [
          "user", "moderator", "admin_1", "admin_2", "admin_3", "admin_4", "admin_5",
        ];
        if (!isUuid(targetId)) return json({ error: "target_id required" }, 400);
        if (!allowed.includes(newRole)) {
          return json({ error: `unsupported role: ${newRole}` }, 400);
        }
        if (targetId === user.id) {
          return json({ error: "Нельзя менять собственную роль" }, 403);
        }

        const { error } = await db
          .from("user_roles")
          .update({ role: newRole })
          .eq("user_id", targetId);

        if (error) {
          return json({ error: "role_update_failed", details: error.message }, 500);
        }

        await audit("set_user_role", "user", targetId, { new_role: newRole });
        return json({ ok: true, user_id: targetId, role: newRole });
      }

      case "get_user_card": {
        const targetId = str(payload.user_id) || str(payload.target_id);
        if (!isUuid(targetId)) return json({ error: "user_id required" }, 400);

        const [{ data: profile }, { data: roleRow }, { data: bans }] =
          await Promise.all([
            db.from("profiles").select("*").eq("id", targetId).maybeSingle(),
            db.from("user_roles").select("*").eq("user_id", targetId).maybeSingle(),
            db.from("bans").select("*").eq("user_id", targetId)
              .order("starts_at", { ascending: false }).limit(20),
          ]);

        return json({
          ok: true,
          data: {
            profile: profile ?? null,
            role: roleRow ?? null,
            bans: bans ?? [],
          },
        });
      }

      case "impersonate":
      case "impersonate_user": {
        // SYS//: вход под пользователем. Root — всегда, остальные — только
        // если роль явно имеет can_impersonate в admin_permissions.
        const permsCanImpersonate =
          (perms as Json).can_impersonate === true;
        if (myRole !== "root" && !permsCanImpersonate) {
          return json({ error: "Нет прав на impersonation" }, 403);
        }
        if (!serviceClient) {
          return json(
            {
              error: "service_role_required",
              details: "SUPABASE_SERVICE_ROLE_KEY не задан на сервере",
            },
            500,
          );
        }

        const targetId = str(payload.target_id) || str(payload.user_id);
        if (!isUuid(targetId)) {
          return json({ error: "target_id/user_id required" }, 400);
        }
        if (targetId === user.id) {
          return json({ error: "Нельзя войти под самим собой" }, 400);
        }

        const { data: targetData, error: targetError } = await serviceClient.auth
          .admin.getUserById(targetId);

        if (targetError || !targetData?.user) {
          return json(
            {
              error: "target_not_found",
              details: targetError?.message ?? "user not found",
            },
            404,
          );
        }

        const email = targetData.user.email ?? "";
        if (!email) {
          return json(
            {
              error: "target_has_no_email",
              details: "У пользователя нет email — OTP невозможен",
            },
            400,
          );
        }

        const { data: linkData, error: linkError } = await serviceClient.auth
          .admin.generateLink({ type: "magiclink", email });

        const otp = linkData?.properties?.email_otp;
        if (linkError || !otp) {
          return json(
            {
              error: "otp_generate_failed",
              details: linkError?.message ?? "email_otp missing",
            },
            500,
          );
        }

        // Аудит: специализированная RPC (если есть) + moderation_log.
        try {
          await db.rpc("admin_log_impersonation", { p_target_user: targetId });
        } catch (e) {
          console.warn("admin_log_impersonation rpc failed:", e);
        }
        await audit("impersonate_user", "user", targetId, {
          email,
          moderator_role: myRole,
        });

        return json({
          ok: true,
          target_id: targetId,
          email,
          email_otp: otp,
          hashed_token: linkData?.properties?.hashed_token ?? null,
          action_link: linkData?.properties?.action_link ?? null,
        });
      }

      // ═══════════════ SYSTEM: METRICS + FLAGS ═══════════════
      case "get_metrics": {
        // Основной путь — единый RPC admin_metrics(): один снимок,
        // одинаковые цифры с SQL Editor и меньше запросов.
        // Fallback — прямые count-запросы, если миграция ещё не применена.
        try {
          const { data: rpcData, error: rpcError } = await db.rpc("admin_metrics");
          if (!rpcError && rpcData) {
            const metrics = rpcData as Json;
            return json({
              ok: true,
              role: myRole,
              ...metrics,
              ...(await loadDashboardExtras()),
            });
          }
          if (rpcError) {
            console.warn(
              "SYS// ADMIN: admin_metrics RPC failed, fallback:",
              rpcError.message,
            );
          }
        } catch (e) {
          console.warn("SYS// ADMIN: admin_metrics RPC exception, fallback:", e);
        }

        const dayAgo = new Date(Date.now() - 86400000).toISOString();
        const tenMinAgo = new Date(Date.now() - 600000).toISOString();

        const [
          usersTotal,
          usersToday,
          chatsTotal,
          messagesTotal,
          premiumTotal,
          usersBanned,
          sessionsActive,
          reportsPending,
          flags,
        ] = await Promise.all([
          db.from("profiles").select("id", { count: "exact", head: true }),
          db.from("profiles").select("id", { count: "exact", head: true })
            .gte("created_at", dayAgo),
          db.from("chats").select("id", { count: "exact", head: true }),
          db.from("messages").select("id", { count: "exact", head: true }),
          db.from("user_roles").select("user_id", { count: "exact", head: true })
            .eq("is_premium", true),
          db.from("user_roles").select("user_id", { count: "exact", head: true })
            .eq("is_banned", true),
          db.from("profiles").select("id", { count: "exact", head: true })
            .gte("last_seen", tenMinAgo),
          db.from("content_reports").select("id", { count: "exact", head: true })
            .eq("status", "pending"),
          db.from("feature_flags")
            .select("key, enabled, description, rollout")
            .order("key", { ascending: true }),
        ]);

        const featureFlags = (flags.data ?? []).map((f: Json) => ({
          key: f.key,
          enabled: f.enabled === true,
          description: f.description ?? "",
          rollout: f.rollout ?? 100,
        }));

        return json({
          ok: true,
          role: myRole,
          users_total: usersTotal.count ?? 0,
          users_today: usersToday.count ?? 0,
          chats_total: chatsTotal.count ?? 0,
          messages_total: messagesTotal.count ?? 0,
          premium_total: premiumTotal.count ?? 0,
          users_banned: usersBanned.count ?? 0,
          sessions_active: sessionsActive.count ?? 0,
          reports_pending: reportsPending.count ?? 0,
          feature_flags: featureFlags,
          flags: featureFlags,
          ...(await loadDashboardExtras()),
        });
      }

      case "get_feature_flags": {
        const { data, error } = await db
          .from("feature_flags")
          .select("key, enabled, description, rollout")
          .order("key", { ascending: true });

        if (error) {
          return json({ error: "flags_lookup_failed", details: error.message }, 500);
        }
        return json({ ok: true, feature_flags: data ?? [] });
      }

      // ═══════════════ SYSTEM: FEATURE FLAGS ═══════════════
      case "set_feature_flag": {
        if (myRole !== "root" && !perms.can_assign_roles) {
          return json({ error: "Нет прав" }, 403);
        }

        const key = str(payload.key);
        if (!key) return json({ error: "key required" }, 400);

        const raw = payload.enabled ?? payload.value;
        const enabled = raw === true || raw === "true" || raw === 1;

        const { error } = await db.from("feature_flags").upsert(
          { key, enabled },
          { onConflict: "key" },
        );
        if (error) {
          return json({ error: "flag_update_failed", details: error.message }, 500);
        }

        await audit("set_feature_flag", "feature_flag", key, { enabled });
        return json({ ok: true, key, enabled });
      }

      // ═══════════════ SYSTEM: SENTINEL ═══════════════
      case "run_sentinel": {
        if (myRole !== "root" && myRole !== "admin_1") {
          return json({ error: "Только root/admin_1" }, 403);
        }
        const { data, error } = await db.rpc("run_sentinel");
        if (error) {
          return json({ error: "sentinel_failed", details: error.message }, 500);
        }
        await audit("run_sentinel", null, null, data ?? {});
        return json({ ok: true, result: data ?? {} });
      }

      // ═══════════════ SERVER: HEARTBEAT + JOBS ═══════════════
      case "get_server_status": {
        const { data, error } = await db
          .from("bot_heartbeat")
          .select("*")
          .eq("id", 1)
          .maybeSingle();

        if (error) {
          console.warn("get_server_status failed:", error.message);
          return json({ ok: false, online: false, heartbeat: null });
        }

        const lastSeen = data?.last_seen ? Date.parse(String(data.last_seen)) : 0;
        const online = lastSeen > 0 && Date.now() - lastSeen < 90_000;

        return json({ ok: true, online, heartbeat: data ?? null });
      }

      case "get_activity": {
        const days = Math.min(30, Math.max(1, Number(payload.days ?? 7) || 7));
        const { data, error } = await db.rpc("admin_activity_series", {
          p_days: days,
        });

        if (error) {
          console.warn("get_activity failed:", error.message);
          return json({ ok: false, days, points: [] });
        }

        return json({ ok: true, days, points: data ?? [] });
      }

      case "request_backup": {
        if (myRole !== "root" && myRole !== "admin_1") {
          return json({ error: "Только root/admin_1" }, 403);
        }

        const { data, error } = await db
          .from("admin_jobs")
          .insert({ kind: "backup", requested_by: user.id })
          .select("id, kind, status, created_at")
          .single();

        if (error) {
          return json(
            { error: "job_create_failed", details: error.message },
            500,
          );
        }

        await audit("request_backup", null, null, { job_id: data.id });
        return json({ ok: true, job: data });
      }

      case "get_job": {
        const jobId = str(payload.job_id);
        if (!jobId) return json({ error: "job_id required" }, 400);

        const { data, error } = await db
          .from("admin_jobs")
          .select("id, kind, status, result, error, created_at, finished_at")
          .eq("id", jobId)
          .maybeSingle();

        if (error) {
          return json(
            { error: "job_lookup_failed", details: error.message },
            500,
          );
        }
        if (!data) return json({ error: "job_not_found" }, 404);

        return json({ ok: true, job: data });
      }

      case "get_last_backup": {
        const { data, error } = await db
          .from("admin_jobs")
          .select("id, status, result, error, created_at, finished_at")
          .eq("kind", "backup")
          .order("created_at", { ascending: false })
          .limit(1)
          .maybeSingle();

        if (error) {
          return json({ ok: false, job: null });
        }
        return json({ ok: true, job: data ?? null });
      }

      // ═══════════════ BROADCAST ═══════════════
      case "broadcast": {
        if (myRole !== "root") return json({ error: "Только root" }, 403);

        const title = str(payload.title) || "Ather";
        const message = str(payload.message) ||
          str(payload.body) ||
          str(payload.text) ||
          "";
        if (!message) return json({ error: "message required" }, 400);

        const { data: tokenRows, error: tokenError } = await db
          .from("fcm_tokens")
          .select("fcm_token")
          .not("fcm_token", "is", null)
          .limit(5000);

        if (tokenError) {
          return json(
            { error: "tokens_lookup_failed", details: tokenError.message },
            500,
          );
        }

        const tokens = [
          ...new Set(
            (tokenRows ?? [])
              .map((r: Json) => String(r.fcm_token ?? ""))
              .filter((t) => t.length > 0),
          ),
        ];

        if (tokens.length === 0) {
          await audit("broadcast", null, null, { title, message, sent: 0 });
          return json({ ok: true, sent: 0, skipped: "no tokens" });
        }

        const saString = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
        if (!saString) {
          return json({ error: "FIREBASE_SERVICE_ACCOUNT не задан" }, 500);
        }

        let sa: Record<string, unknown>;
        try {
          sa = JSON.parse(saString) as Record<string, unknown>;
        } catch {
          return json(
            { error: "FIREBASE_SERVICE_ACCOUNT: invalid JSON" },
            500,
          );
        }

        const projectId = String(sa.project_id ?? "");
        const clientEmail = String(sa.client_email ?? "");
        const privateKey = String(sa.private_key ?? "").replace(/\\n/g, "\n");
        if (!projectId || !clientEmail || !privateKey) {
          return json(
            { error: "FIREBASE_SERVICE_ACCOUNT: incomplete" },
            500,
          );
        }

        const auth = new GoogleAuth({
          credentials: {
            client_email: clientEmail,
            private_key: privateKey,
          },
          scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
        });
        const authClient = await auth.getClient();
        const accessTokenResponse = await authClient.getAccessToken();
        const accessToken = accessTokenResponse.token;
        if (!accessToken) {
          return json({ error: "FCM access token is empty" }, 500);
        }

        const fcmUrl =
          `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`;

        let sent = 0;
        let failed = 0;
        const chunkSize = 400;

        for (let i = 0; i < tokens.length; i += chunkSize) {
          const slice = tokens.slice(i, i + chunkSize);
          const results = await Promise.all(
            slice.map(async (token) => {
              try {
                const res = await fetch(fcmUrl, {
                  method: "POST",
                  headers: {
                    Authorization: `Bearer ${accessToken}`,
                    "Content-Type": "application/json",
                  },
                  body: JSON.stringify({
                    message: {
                      token,
                      notification: { title, body: message },
                      data: { type: "broadcast" },
                    },
                  }),
                });
                return res.ok;
              } catch {
                return false;
              }
            }),
          );
          sent += results.filter(Boolean).length;
          failed += results.filter((ok) => !ok).length;
        }

        await audit("broadcast", null, null, {
          title,
          message,
          sent,
          failed,
          total: tokens.length,
        });
        return json({ ok: true, sent, failed, total: tokens.length });
      }

      default:
        return json({ error: `Unknown action: ${action}` }, 400);
    }
  } catch (e) {
    console.error("admin-action fatal:", e);
    return json(
      { error: "internal_error", details: e instanceof Error ? e.message : String(e) },
      500,
    );
  }
});

// ── helpers ────────────────────────────────────────────────────────────────
function json(obj: unknown, status = 200): Response {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function str(v: unknown): string {
  return v == null ? "" : String(v).trim();
}

function num(v: unknown): number {
  const n = Number(v);
  return Number.isFinite(n) ? n : 0;
}

function isUuid(v: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
    .test(v);
}
