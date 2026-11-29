// Shared Telegram helper for Ather Edge Functions.
// Secrets (Supabase Edge Runtime):
//   supabase secrets set TELEGRAM_BOT_TOKEN=... TELEGRAM_USER_BOT_TOKEN=...
//   supabase secrets set TELEGRAM_OWNER_CHAT_ID=...
//
// Two bots:
//   * TELEGRAM_BOT_TOKEN      — admin/ops bot (payments, backups).
//   * TELEGRAM_USER_BOT_TOKEN — @athermess_bot, notifies application users.

import { pickKey } from "./keys.ts";

const adminToken = () => pickKey(Deno.env.get("TELEGRAM_BOT_TOKEN"));
const userToken = () =>
  pickKey(Deno.env.get("TELEGRAM_USER_BOT_TOKEN")) || adminToken();

const OWNER_CHAT = () =>
  Deno.env.get("TELEGRAM_OWNER_CHAT_ID") ??
    Deno.env.get("TELEGRAM_CHAT_ID") ??
    "";

export function escapeHtml(value: unknown): string {
  return String(value ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

export type TelegramResult = {
  ok: boolean;
  skipped?: boolean;
  error?: string;
};

async function callApi(
  token: string,
  method: string,
  payload: Record<string, unknown>,
): Promise<TelegramResult> {
  if (!token) {
    return { ok: false, skipped: true, error: "telegram_not_configured" };
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 7_000);

  try {
    const res = await fetch(`https://api.telegram.org/bot${token}/${method}`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
      signal: controller.signal,
    });

    if (!res.ok) {
      // Never log the token or the full Telegram URL.
      return { ok: false, error: `telegram_http_${res.status}` };
    }

    const data = await res.json().catch(() => null);
    if (!data?.ok) {
      return {
        ok: false,
        error: String(data?.description ?? "telegram_error"),
      };
    }

    return { ok: true };
  } catch (error) {
    return {
      ok: false,
      error: error instanceof DOMException && error.name === "AbortError"
        ? "telegram_timeout"
        : "telegram_network_error",
    };
  } finally {
    clearTimeout(timer);
  }
}

/** Best-effort owner notification. Never throws, never blocks a payment. */
export async function notifyOwner(text: string): Promise<TelegramResult> {
  const chatId = OWNER_CHAT();
  if (!chatId) {
    return { ok: false, skipped: true, error: "telegram_not_configured" };
  }

  return await callApi(adminToken(), "sendMessage", {
    chat_id: chatId,
    text,
    parse_mode: "HTML",
    disable_web_page_preview: true,
  });
}

/** Best-effort user notification through @athermess_bot. */
export async function notifyUser(
  chatId: string | number,
  text: string,
  options: { replyMarkup?: Record<string, unknown> } = {},
): Promise<TelegramResult> {
  if (!chatId) {
    return { ok: false, skipped: true, error: "missing_chat_id" };
  }

  const payload: Record<string, unknown> = {
    chat_id: chatId,
    text,
    parse_mode: "HTML",
    disable_web_page_preview: true,
  };
  if (options.replyMarkup) payload.reply_markup = options.replyMarkup;

  return await callApi(userToken(), "sendMessage", payload);
}
