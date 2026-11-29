import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { GoogleAuth } from "npm:google-auth-library@9.9.0";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader?.startsWith("Bearer ")) {
      return json({ error: "Unauthorized" }, 401);
    }

    const userClient = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { global: { headers: { Authorization: authHeader } } },
    );

    const { data: { user }, error: userErr } = await userClient.auth.getUser();
    if (userErr || !user) return json({ error: "Unauthorized" }, 401);

    const admin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    // ─── Получаем данные от клиента ───────────────────────
    const body = await req.json();
    const fingerprint = String(body.fingerprint ?? "");
    const deviceName = String(body.device_name ?? "Unknown");
    const deviceType = String(body.device_type ?? "unknown");
    const shouldAlert = body.alert !== false;

    if (!fingerprint || fingerprint.length < 16) {
      return json({ error: "fingerprint required" }, 400);
    }

    // IP из заголовков — не светим на клиенте
    const ipAddress =
      req.headers.get("x-forwarded-for")?.split(",")[0].trim() ??
      req.headers.get("cf-connecting-ip") ??
      req.headers.get("x-real-ip") ??
      "unknown";

    const userAgent = req.headers.get("user-agent") ?? "unknown";

    // ─── Проверяем, доверенное ли устройство ──────────────
    const { data: trusted } = await admin
      .from("trusted_devices")
      .select("id")
      .eq("user_id", user.id)
      .eq("fingerprint", fingerprint)
      .maybeSingle();

    const isTrusted = trusted != null;

    // ─── Проверяем, новое ли это устройство ──────────────
    const { data: existingSession } = await admin
      .from("user_sessions")
      .select("id, is_current")
      .eq("user_id", user.id)
      .eq("fingerprint", fingerprint)
      .maybeSingle();

    const isNewDevice = existingSession == null;

    // ─── Записываем в login_history ──────────────────────
    await admin.from("login_history").insert({
      user_id: user.id,
      ip_address: ipAddress,
      user_agent: userAgent,
      device_name: deviceName,
      device_type: deviceType,
      fingerprint,
      is_new_device: isNewDevice,
      is_suspicious: isNewDevice && !isTrusted,
    });

    // ─── Сбрасываем is_current у всех, ставим на текущую ─
    await admin
      .from("user_sessions")
      .update({ is_current: false })
      .eq("user_id", user.id);

    // ─── UPSERT текущей сессии ───────────────────────────
    await admin.from("user_sessions").upsert({
      user_id: user.id,
      fingerprint,
      device_name: deviceName,
      device_type: deviceType,
      ip_address: ipAddress,
      last_active: new Date().toISOString(),
      is_current: true,
      is_trusted: isTrusted,
    }, { onConflict: "user_id,fingerprint" });

    // ─── Отправляем push, если нужно ─────────────────────
    let pushSent = false;
    if (shouldAlert && isNewDevice && !isTrusted) {
      pushSent = await sendLoginAlert(admin, user.id, {
        deviceName,
        deviceType,
        ipAddress,
      });
    }

    return json({
      ok: true,
      isNewDevice,
      isTrusted,
      pushSent,
      ip: ipAddress,
    });
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});

function json(obj: unknown, status = 200): Response {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

async function sendLoginAlert(
  admin: any,
  userId: string,
  info: { deviceName: string; deviceType: string; ipAddress: string },
): Promise<boolean> {
  try {
    // ─── Все FCM-токены юзера (кроме новых? пока все) ────
    const { data: tokens } = await admin
      .from("fcm_tokens")
      .select("fcm_token")
      .eq("user_id", userId)
      .not("fcm_token", "is", null);

    if (!tokens || tokens.length === 0) return false;

    const saString = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
    if (!saString) return false;
    const sa = JSON.parse(saString);
    sa.private_key = sa.private_key.replace(/\\n/g, "\n");

    const auth = new GoogleAuth({
      credentials: {
        client_email: sa.client_email,
        private_key: sa.private_key,
      },
      scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
    });

    const client = await auth.getClient();
    const accessToken = (await client.getAccessToken()).token;
    const projectId = sa.project_id;
    const fcmUrl =
      `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`;

    const title = "🔐 Новый вход в аккаунт";
    const body = `${info.deviceName} · IP ${info.ipAddress}`;

    const promises = tokens.map(async (t: any) => {
      const msg = {
        message: {
          token: t.fcm_token,
          notification: { title, body },
          data: {
            type: "security_login_alert",
            device_name: info.deviceName,
            device_type: info.deviceType,
            ip_address: info.ipAddress,
          },
          android: {
            priority: "high",
            notification: {
              channel_id: "ather_chat_messages",
              sound: "default",
              icon: "@mipmap/ic_launcher",
              color: "#FF6B6B",
            },
          },
        },
      };
      try {
        const res = await fetch(fcmUrl, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${accessToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify(msg),
        });
        if (!res.ok) {
          const txt = await res.text();
          console.error("FCM err", res.status, txt);
          if (res.status === 404 || txt.includes("UNREGISTERED")) {
            await admin.from("fcm_tokens").delete()
              .eq("fcm_token", t.fcm_token);
          }
        }
        return res.ok;
      } catch (e) {
        console.error("send err", e);
        return false;
      }
    });

    const results = await Promise.all(promises);
    return results.some(Boolean);
  } catch (e) {
    console.error("sendLoginAlert error", e);
    return false;
  }
}