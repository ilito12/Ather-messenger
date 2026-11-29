// ============================================================================
//  telegram-file — server-side download proxy for Telegram documents.
//
//  The home server cannot reach api.telegram.org and the Cloudflare worker
//  only proxies Bot API methods (not /file/...). This function runs in the
//  Supabase Edge runtime (which can reach Telegram), resolves file_path via
//  getFile and streams the bytes back.
//
//  Auth: service role key (bot) — verify_jwt stays enabled.
//  Body: { "file_id": "...", "bot": "admin" | "user" }
// ============================================================================
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { pickKey } from "../_shared/keys.ts";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

serve(async (req) => {
  if (req.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }

  let body: { file_id?: string; bot?: string } = {};
  try {
    body = await req.json();
  } catch {
    return json({ error: "invalid_json" }, 400);
  }

  const fileId = String(body.file_id ?? "").trim();
  if (!fileId) return json({ error: "file_id_required" }, 400);

  const adminToken = pickKey(Deno.env.get("TELEGRAM_BOT_TOKEN"));
  const userToken = pickKey(Deno.env.get("TELEGRAM_USER_BOT_TOKEN"));
  const token = body.bot === "user" ? (userToken || adminToken) : adminToken;

  if (!token) return json({ error: "telegram_not_configured" }, 500);

  try {
    const metaRes = await fetch(
      `https://api.telegram.org/bot${token}/getFile?file_id=${
        encodeURIComponent(fileId)
      }`,
    );
    const meta = await metaRes.json().catch(() => null);

    if (!metaRes.ok || !meta?.ok || !meta?.result?.file_path) {
      return json(
        {
          error: "get_file_failed",
          details: String(meta?.description ?? `HTTP ${metaRes.status}`),
        },
        502,
      );
    }

    const filePath = String(meta.result.file_path);
    const fileRes = await fetch(
      `https://api.telegram.org/file/bot${token}/${filePath}`,
    );

    if (!fileRes.ok || !fileRes.body) {
      return json({ error: "file_download_failed" }, 502);
    }

    const headers = new Headers();
    headers.set(
      "Content-Type",
      fileRes.headers.get("content-type") ?? "application/octet-stream",
    );
    const length = fileRes.headers.get("content-length");
    if (length) headers.set("Content-Length", length);
    headers.set("Cache-Control", "no-store");

    return new Response(fileRes.body, { status: 200, headers });
  } catch (e) {
    console.error("telegram-file error", e);
    return json({ error: (e as Error).message }, 500);
  }
});
