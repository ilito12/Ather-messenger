import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { GoogleAuth } from "npm:google-auth-library@9.9.0";
import { pickKey } from "../_shared/keys.ts";
import { escapeHtml, notifyUser } from "../_shared/telegram.ts";

serve(async (req) => {
  try {
    const payload = await req.json();
    const record = payload?.record;

    if (!record || !record.chat_id || !record.sender_id) {
      return json({ error: "Invalid payload" }, 400);
    }

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      pickKey(
        Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
        Deno.env.get("ATHER_SERVICE_KEY"),
      ),
    );

    // ── Чат ────────────────────────────────────────────────────────────────
    // Не выбираем is_deleted: колонки может не быть, и тогда PostgREST
    // вернёт ошибку, а без чата функция молча выйдет ("chat gone").
    const { data: chat, error: chatError } = await supabase
      .from("chats")
      .select("id, type, title, name")
      .eq("id", record.chat_id)
      .maybeSingle();

    if (chatError) {
      console.error("chat query error", chatError);
    }
    if (!chat) {
      return json({ ok: true, skipped: "chat not found" });
    }

    // ── Участники ──────────────────────────────────────────────────────────
    // chat_members — это VIEW без is_banned. Работаем с chat_participants.
    let members: any[] | null = null;
    const { data: membersData, error: membersError } = await supabase
      .from("chat_participants")
      .select("user_id, is_muted, mute_until, is_banned")
      .eq("chat_id", record.chat_id)
      .neq("user_id", record.sender_id);

    if (membersError) {
      console.error("members query error", membersError);
      // Схема могла отличаться — минимальный fallback только по user_id.
      const { data: fallback, error: fallbackError } = await supabase
        .from("chat_participants")
        .select("user_id")
        .eq("chat_id", record.chat_id)
        .neq("user_id", record.sender_id);

      if (fallbackError) {
        console.error("members fallback error", fallbackError);
      } else {
        members = fallback;
      }
    } else {
      members = membersData;
    }

    if (!members || members.length === 0) {
      return json({ ok: true, skipped: "no members" });
    }

    // ── Кому можно пушить ──────────────────────────────────────────────────
    const now = Date.now();
    const recipients = members.filter((m: any) => {
      if (m.is_banned === true) return false;
      if (m.is_muted === true) {
        if (!m.mute_until) return false;
        if (new Date(m.mute_until).getTime() > now) return false;
      }
      return true;
    });

    if (recipients.length === 0) {
      return json({ ok: true, skipped: "all muted" });
    }

    const userIds = recipients
      .map((m: any) => m.user_id)
      .filter((id: unknown) => typeof id === "string");

    // ── Токены устройств ───────────────────────────────────────────────────
    const { data: tokens, error: tokensError } = await supabase
      .from("fcm_tokens")
      .select("user_id, fcm_token")
      .in("user_id", userIds)
      .not("fcm_token", "is", null);

    if (tokensError) {
      console.error("tokens query error", tokensError);
      return json({ error: tokensError.message }, 500);
    }

    const validTokens = (tokens ?? []).filter((t: any) =>
      typeof t.fcm_token === "string" && t.fcm_token.length > 0
    );

    if (validTokens.length === 0) {
      // Не выходим: у получателей может быть привязан Telegram.
    }

    // ── Отправитель ────────────────────────────────────────────────────────
    const { data: sender } = await supabase
      .from("profiles")
      .select("username, full_name")
      .eq("id", record.sender_id)
      .maybeSingle();

    const senderName = sender?.full_name ?? sender?.username ?? "Сообщение";

    let chatTitle = senderName;
    if (chat.type === "group") {
      chatTitle = `${senderName} • ${chat.title ?? chat.name ?? "Группа"}`;
    } else if (chat.type === "channel") {
      chatTitle = chat.title ?? chat.name ?? "Канал";
    }

    // ── Текст пуша ─────────────────────────────────────────────────────────
    // content зашифрован; клиент кладёт открытый текст в preview.
    let messageBody = String(record.preview ?? record.content ?? "").trim();

    if (record.type === "image") messageBody = "📷 Фотография";
    else if (record.type === "audio") messageBody = "🎤 Голосовое";
    else if (record.type === "file") messageBody = "📎 Файл";
    else if (record.type === "video") messageBody = "🎬 Видео";
    else if (record.type === "sticker") messageBody = "🎨 Стикер";

    if (!messageBody) messageBody = "Новое сообщение";
    if (messageBody.length > 180) {
      messageBody = `${messageBody.slice(0, 180)}…`;
    }

    // ── Telegram (user bot @athermess_bot) ─────────────────────────────────
    // Отправляем независимо от FCM: у части пользователей нет токена
    // устройства, но есть привязанный Telegram.
    let telegramSent = 0;
    try {
      const { data: tgUsers, error: tgError } = await supabase
        .from("profiles")
        .select("id, telegram_id")
        .in("id", userIds)
        .not("telegram_id", "is", null);

      if (tgError) {
        console.error("telegram recipients query error", tgError.message);
      } else {
        const text = `💬 <b>${escapeHtml(chatTitle)}</b>\n${
          escapeHtml(messageBody)
        }`;
        const tgResults = await Promise.all(
          (tgUsers ?? []).map((u: { telegram_id: number | string }) =>
            notifyUser(u.telegram_id, text)
          ),
        );
        telegramSent = tgResults.filter((r) => r.ok).length;
      }
    } catch (e) {
      console.error("telegram push failed", e);
    }

    if (validTokens.length === 0) {
      return json({
        ok: true,
        sent: 0,
        total: 0,
        telegram: telegramSent,
        skipped: "no tokens",
      });
    }

    // ── Firebase ───────────────────────────────────────────────────────────
    const saString = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
    if (!saString) throw new Error("FIREBASE_SERVICE_ACCOUNT missing");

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
    const accessTokenResponse = await client.getAccessToken();
    const accessToken = accessTokenResponse.token;
    if (!accessToken) throw new Error("FCM access token is empty");

    const fcmUrl =
      `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

    const results = await Promise.all(
      validTokens.map(async (t: any) => {
        const body = {
          message: {
            token: t.fcm_token,
            notification: { title: chatTitle, body: messageBody },
            data: {
              chat_id: String(record.chat_id),
              chat_type: String(chat.type ?? "direct"),
              chat_title: String(chat.title ?? chat.name ?? ""),
              sender_id: String(record.sender_id),
              sender_name: senderName,
              message_id: String(record.id ?? ""),
              title: chatTitle,
              body: messageBody,
              type: "new_message",
            },
            android: {
              priority: "high",
              notification: {
                channel_id: "ather_chat_messages",
                sound: "default",
                icon: "@mipmap/ic_launcher",
                color: "#00FF66",
                tag: String(record.chat_id),
                click_action: "FLUTTER_NOTIFICATION_CLICK",
              },
            },
            apns: {
              payload: {
                aps: {
                  sound: "default",
                  badge: 1,
                  "thread-id": String(record.chat_id),
                },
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
            body: JSON.stringify(body),
          });

          if (!res.ok) {
            const errText = await res.text();
            console.error("FCM err", res.status, errText);

            // Токен мёртв — удаляем, чтобы не тормозить следующие отправки.
            if (
              res.status === 404 ||
              errText.includes("UNREGISTERED") ||
              errText.includes("INVALID_ARGUMENT")
            ) {
              await supabase
                .from("fcm_tokens")
                .delete()
                .eq("fcm_token", t.fcm_token);
            }
          }
          return res.ok;
        } catch (e) {
          console.error("send err", e);
          return false;
        }
      }),
    );

    const sent = results.filter(Boolean).length;

    return json({
      ok: true,
      sent,
      total: validTokens.length,
      telegram: telegramSent,
    });
  } catch (e) {
    // Внешний try/catch: функция всегда отвечает, триггер не падает.
    console.error("handler err", e);
    return json({ error: (e as Error).message }, 500);
  }
});

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
