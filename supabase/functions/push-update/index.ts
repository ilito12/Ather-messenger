// ============================================================================
//  push-update — уведомляет пользователей о новой версии Ather.
//
//  Вызывается:
//    * вручную из build_and_notify.sh / бота после INSERT в app_versions;
//    * опционально вебхуком Supabase на INSERT в app_versions
//      (payload: { type: "INSERT", record: {...} }).
//
//  Secrets:
//    SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
//    FIREBASE_SERVICE_ACCOUNT (optional — без него шлём только Telegram)
//    TELEGRAM_USER_BOT_TOKEN
//
//  Тело запроса (всё опционально):
//    { "version_id": "uuid" }  |  { "version": "3.0.2" }  |  {}
// ============================================================================
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { GoogleAuth } from "npm:google-auth-library@9.9.0";
import { pickKey } from "../_shared/keys.ts";
import { escapeHtml, notifyUser } from "../_shared/telegram.ts";

type Json = Record<string, unknown>;

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

const str = (value: unknown): string =>
  typeof value === "string" ? value.trim() : "";

serve(async (req) => {
  try {
    const body = await req.json().catch(() => ({})) as Json;
    const record = (body.record ?? body) as Json;

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      pickKey(
        Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
        Deno.env.get("ATHER_SERVICE_KEY"),
      ),
    );

    let release: Json | null = null;

    if (str(record.version)) {
      release = record;
    } else {
      const versionId = str(body.version_id) || str(record.id);
      let query = supabase
        .from("app_versions")
        .select(
          "id, version, url, changelog, is_beta, size_bytes, file_name, created_at",
        );

      query = versionId
        ? query.eq("id", versionId)
        : query.order("created_at", { ascending: false }).limit(1);

      const { data, error } = await query.maybeSingle();
      if (error) {
        return json({ error: "release_lookup_failed", details: error.message }, 500);
      }
      release = (data as Json | null) ?? null;
    }

    if (!release || !str(release.version) || !str(release.url)) {
      return json({ error: "release_not_found" }, 404);
    }

    const version = str(release.version);
    const url = str(release.url);
    const isBeta = release.is_beta === true;
    const changelog = str(release.changelog);
    const dryRun = body.dry_run === true;
    const title = isBeta
      ? `🧪 Ather v${version} (Beta)`
      : `📦 Ather v${version}`;

    const tgText = [
      `${title} уже доступно!`,
      "",
      changelog ? `✨ ${escapeHtml(changelog)}` : "✨ Новые фичи и исправления.",
      "",
      "Нажмите «Скачать APK», чтобы обновиться.",
    ].join("\n");

    const replyMarkup = {
      inline_keyboard: [[{ text: "📥 Скачать APK", url }]],
    };

    // ── Telegram ────────────────────────────────────────────────────────────
    let telegramSent = 0;
    let telegramRecipients = 0;
    const { data: tgUsers, error: tgError } = await supabase
      .from("profiles")
      .select("telegram_id")
      .not("telegram_id", "is", null)
      .limit(5000);

    if (tgError) {
      console.error("push-update: telegram recipients error", tgError.message);
    } else {
      telegramRecipients = (tgUsers ?? []).length;
      if (!dryRun) {
        const results = await Promise.all(
          (tgUsers ?? []).map((u: { telegram_id: number | string }) =>
            notifyUser(u.telegram_id, tgText, { replyMarkup })
          ),
        );
        telegramSent = results.filter((r) => r.ok).length;
      }
    }

    // ── FCM ─────────────────────────────────────────────────────────────────
    let fcmSent = 0;
    let fcmTotal = 0;

    const saString = dryRun ? null : Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
    if (saString) {
      const { data: tokens, error: tokensError } = await supabase
        .from("fcm_tokens")
        .select("fcm_token")
        .not("fcm_token", "is", null)
        .limit(5000);

      if (tokensError) {
        console.error("push-update: tokens error", tokensError.message);
      } else {
        const validTokens = (tokens ?? [])
          .map((t: { fcm_token: string }) => t.fcm_token)
          .filter((t: string) => typeof t === "string" && t.length > 0);

        fcmTotal = validTokens.length;

        if (validTokens.length > 0) {
          try {
            const sa = JSON.parse(saString);
            sa.private_key = String(sa.private_key).replace(/\\n/g, "\n");

            const auth = new GoogleAuth({
              credentials: {
                client_email: sa.client_email,
                private_key: sa.private_key,
              },
              scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
            });

            const client = await auth.getClient();
            const accessToken = (await client.getAccessToken()).token;
            const fcmUrl =
              `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

            const results = await Promise.all(
              validTokens.map(async (token: string) => {
                const res = await fetch(fcmUrl, {
                  method: "POST",
                  headers: {
                    Authorization: `Bearer ${accessToken}`,
                    "Content-Type": "application/json",
                  },
                  body: JSON.stringify({
                    message: {
                      token,
                      notification: { title, body: "Нажмите, чтобы скачать" },
                      data: {
                        type: "app_update",
                        version,
                        url,
                        is_beta: String(isBeta),
                      },
                      android: {
                        priority: "high",
                        notification: {
                          channel_id: "ather_updates",
                          sound: "default",
                          icon: "@mipmap/ic_launcher",
                          color: "#00FF66",
                          click_action: "FLUTTER_NOTIFICATION_CLICK",
                        },
                      },
                    },
                  }),
                });
                return res.ok;
              }),
            );

            fcmSent = results.filter(Boolean).length;
          } catch (e) {
            console.error("push-update: fcm failed", e);
          }
        }
      }
    }

    return json({
      ok: true,
      version,
      is_beta: isBeta,
      dry_run: dryRun,
      telegram: telegramSent,
      telegram_recipients: telegramRecipients,
      fcm: fcmSent,
      fcm_total: fcmTotal,
    });
  } catch (e) {
    console.error("push-update error", e);
    return json({ error: (e as Error).message }, 500);
  }
});
