// ============================================================================
// Ather Messenger v3.0.1 — import-telegram-stickers
//
// Импорт статичных стикеров Telegram на сервере:
//   1. JWT пользователя проверяется через auth.getUser().
//   2. Название пака берётся из ссылки t.me/addstickers/<name>.
//   3. Основной путь — Telegram Bot API (getStickerSet + getFile).
//      Нужен секрет TELEGRAM_BOT_TOKEN.
//   4. Fallback — HTML-парсинг t.me (сработает, только если Telegram
//      начнёт отдавать прямые ссылки .webp; сейчас страница отдаёт
//      только og:title/og:image).
//   5. .webp скачиваются, кладутся в Storage bucket `stickers`
//      по пути <chatId>/telegram/<packId>/<index>.webp.
//   6. Создаются/обновляются sticker_packs и sticker_items.
//
// Деплой:
//   supabase secrets set TELEGRAM_BOT_TOKEN=123456:AA...
//   supabase functions deploy import-telegram-stickers --project-ref xafgeschfbsowypcchjv
//
// Переменные окружения, которые Supabase подставляет сам:
//   SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY
// ============================================================================
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { pickKey } from "../_shared/keys.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const BUCKET = "stickers";
const MAX_STICKERS = 120;
const DOWNLOAD_CONCURRENCY = 6;

// api.telegram.org is blocked from some regions. The same Cloudflare Worker
// that serves the home bot mirrors the Bot API path layout, so it can be used
// as a fallback from the Edge runtime too.
const TELEGRAM_BASE = (Deno.env.get("TELEGRAM_API_BASE") ?? "https://api.telegram.org")
  .trim()
  .replace(/\/+$/, "");
const TELEGRAM_PROXY = (Deno.env.get("TELEGRAM_PROXY") ??
  "https://shiny-credit-d8c7ather-proxy.nikitagoryushev.workers.dev")
  .trim()
  .replace(/\/+$/, "");

/** Builds `<base>/bot<token>/<method>` for both the direct API and the proxy. */
function botUrl(base: string, token: string, method: string): string {
  const root = base.endsWith("/bot") ? base.slice(0, -4) : base;
  return `${root}/bot${token}${method.startsWith("/") ? "" : "/"}${method}`;
}

/** Tries the primary Bot API host, then the proxy host. */
async function fetchTelegram(
  token: string,
  method: string,
  init?: RequestInit,
): Promise<Response> {
  const bases = [TELEGRAM_BASE];
  if (TELEGRAM_PROXY && TELEGRAM_PROXY !== TELEGRAM_BASE) {
    bases.push(TELEGRAM_PROXY);
  }

  let lastError: unknown = null;
  for (const base of bases) {
    try {
      const res = await fetch(botUrl(base, token, method), init);
      if (res.ok || res.status < 500) return res;
      lastError = new Error(`HTTP ${res.status} from ${base}`);
    } catch (e) {
      lastError = e;
    }
  }
  throw lastError instanceof Error ? lastError : new Error(String(lastError));
}

/** Downloads a Bot API file (direct → proxy). */
async function fetchTelegramFile(
  token: string,
  filePath: string,
): Promise<Response> {
  const candidates = [
    `https://api.telegram.org/file/bot${token}/${filePath}`,
    `${TELEGRAM_PROXY}/file/bot${token}/${filePath}`,
  ];

  let lastError: unknown = null;
  for (const url of candidates) {
    try {
      const res = await fetch(url);
      if (res.ok) return res;
      lastError = new Error(`HTTP ${res.status}`);
    } catch (e) {
      lastError = e;
    }
  }
  throw lastError instanceof Error ? lastError : new Error(String(lastError));
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

const str = (v: unknown): string => (typeof v === "string" ? v.trim() : "");

/** Достаём имя пака из полной ссылки или из голого имени. */
function parsePackName(input: string): string | null {
  const raw = input.trim();
  if (!raw) return null;
  const match = raw.match(
    /(?:t\.me\/(?:addstickers|addemoji)\/|addstickers\/|^)([A-Za-z0-9_]+)\/?(?:[?#].*)?$/i,
  );
  return match?.[1] ?? null;
}

/** Защита от path traversal в Storage. */
function safeSegment(value: string): string {
  const cleaned = value.replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 80);
  return cleaned || "global";
}

function decodeHtml(value: string): string {
  return value
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&#(\d+);/g, (_, code) => String.fromCharCode(Number(code)));
}

function extractTitle(html: string): string {
  const og = html.match(
    /<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)["']/i,
  )?.[1];
  if (og) {
    return decodeHtml(og)
      .replace(/^Add sticker set\s+/i, "")
      .replace(/\s+on Telegram$/i, "")
      .trim();
  }
  const title = html.match(/<title[^>]*>([^<]+)<\/title>/i)?.[1];
  if (title) return decodeHtml(title).trim();
  return "Telegram Stickers";
}

/** Fallback: прямые ссылки .webp/.tgs со страницы t.me. */
function extractStickerUrls(html: string): string[] {
  const normalized = html.replace(/\\\//g, "/").replace(/&amp;/g, "&");
  const urls = new Set<string>();

  const patterns = [
    /https:\/\/cdn\.tlgrm\.app\/stickers\/[^"'\\\s]+?\.webp/gi,
    /https:\/\/cdn\d*\.tlgrm\.app\/file\/[^"'\\\s]+?\.webp/gi,
    /https:\/\/t\.me\/[^"'\\\s]+?\.webp/gi,
  ];
  for (const re of patterns) {
    for (const match of normalized.matchAll(re)) {
      urls.add(match[0]);
    }
  }
  return [...urls];
}

/** Ограниченная параллельность, чтобы не упереться в таймаут функции. */
async function mapLimit<T, R>(
  items: T[],
  limit: number,
  fn: (item: T, index: number) => Promise<R>,
): Promise<R[]> {
  const out = new Array<R>(items.length);
  let cursor = 0;

  async function worker() {
    while (true) {
      const index = cursor++;
      if (index >= items.length) return;
      out[index] = await fn(items[index], index);
    }
  }

  const workers = Math.min(limit, items.length);
  await Promise.all(Array.from({ length: workers }, () => worker()));
  return out;
}

interface StaticSticker {
  fileId?: string;
  filePath?: string;
  url?: string;
  emoji?: string;
}

/** Основной источник: Bot API. Возвращает статичные стикеры пака. */
async function loadFromBotApi(
  setName: string,
  botToken: string,
): Promise<{ title: string; stickers: StaticSticker[] }> {
  const setRes = await fetchTelegram(
    botToken,
    `getStickerSet?name=${encodeURIComponent(setName)}`,
  );
  const setJson = await setRes.json().catch(() => null);

  if (!setRes.ok || !setJson?.ok) {
    const description = setJson?.description ?? `HTTP ${setRes.status}`;
    throw new Error(`Telegram getStickerSet: ${description}`);
  }

  const result = setJson.result ?? {};
  const stickers: StaticSticker[] = [];
  const all = Array.isArray(result.stickers) ? result.stickers : [];

  for (const s of all) {
    if (s?.is_animated === true || s?.is_video === true) continue;
    if (!s?.file_id) continue;

    // У static-стикера file_id указывает на .webp.
    stickers.push({
      fileId: String(s.file_id),
      emoji: s.emoji ? String(s.emoji) : undefined,
    });
    if (stickers.length >= MAX_STICKERS) break;
  }

  return {
    title: result.title ? String(result.title) : setName,
    stickers,
  };
}

async function resolveFilePath(
  sticker: StaticSticker,
  botToken: string,
): Promise<string | null> {
  if (sticker.filePath) return sticker.filePath;
  if (!sticker.fileId) return null;

  const res = await fetchTelegram(
    botToken,
    `getFile?file_id=${encodeURIComponent(sticker.fileId)}`,
  );
  const data = await res.json().catch(() => null);
  if (!res.ok || !data?.ok || !data?.result?.file_path) return null;

  const path = String(data.result.file_path);
  if (!/\.webp$/i.test(path)) return null;
  return path;
}

async function downloadSticker(
  sticker: StaticSticker,
  botToken: string,
): Promise<Uint8Array | null> {
  let res: Response;

  try {
    if (sticker.url) {
      res = await fetch(sticker.url);
    } else {
      const filePath = await resolveFilePath(sticker, botToken);
      if (!filePath) return null;
      res = await fetchTelegramFile(botToken, filePath);
    }
  } catch {
    return null;
  }

  if (!res.ok) return null;

  const type = res.headers.get("content-type") ?? "";
  if (type && !type.includes("image/webp") && !type.includes("octet-stream")) {
    return null;
  }

  const bytes = new Uint8Array(await res.arrayBuffer());
  if (bytes.length === 0) return null;
  return bytes;
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = pickKey(
    Deno.env.get("SUPABASE_ANON_KEY"),
    Deno.env.get("ATHER_PUBLISHABLE_KEY"),
  );
  const serviceKey = pickKey(
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
    Deno.env.get("ATHER_SERVICE_KEY"),
  );
  const botToken = (Deno.env.get("TELEGRAM_BOT_TOKEN") ?? "").trim();

  if (!supabaseUrl || !anonKey || !serviceKey) {
    return json({ error: "server is not configured" }, 500);
  }

  // ── 1. Проверка JWT ─────────────────────────────────────────────────────
  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.toLowerCase().startsWith("bearer ")
    ? authHeader.slice(7).trim()
    : "";

  if (!jwt) {
    return json({ error: "unauthorized: missing bearer token" }, 401);
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: `Bearer ${jwt}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: userData, error: userError } = await userClient.auth.getUser();
  const user = userData?.user ?? null;
  if (userError || !user) {
    return json({ error: "unauthorized: invalid token" }, 401);
  }

  // ── 2. Входные данные ───────────────────────────────────────────────────
  let body: Record<string, unknown> = {};
  try {
    body = await req.json();
  } catch {
    return json({ error: "invalid json body" }, 400);
  }

  const tgUrl = str(body.tg_url) || str(body.tgUrl) || str(body.url);
  const chatId = safeSegment(
    str(body.chat_id) || str(body.chatId) || user.id,
  );

  const packName = parsePackName(tgUrl);
  if (!packName) {
    return json(
      { error: "bad tg_url: expected https://t.me/addstickers/<name>" },
      400,
    );
  }

  // ── 3. Получаем список стикеров ─────────────────────────────────────────
  let title = packName;
  let stickers: StaticSticker[] = [];
  let source: "telegram_api" | "html" = "telegram_api";
  let apiError: string | null = null;

  if (botToken) {
    try {
      const loaded = await loadFromBotApi(packName, botToken);
      title = loaded.title;
      stickers = loaded.stickers;
    } catch (e) {
      // Telegram may be unreachable from this runtime; the HTML fallback
      // below still has a chance to resolve the pack.
      apiError = String((e as Error)?.message ?? e);
      console.warn("import-telegram-stickers: bot api failed:", apiError);
    }
  }

  // Fallback на HTML, если Bot API недоступен/токена нет.
  if (stickers.length === 0) {
    source = "html";
    try {
      const page = await fetch(`https://t.me/addstickers/${packName}`, {
        headers: {
          "User-Agent":
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
            "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
          "Accept-Language": "en-US,en;q=0.9,ru;q=0.8",
        },
      });
      const html = await page.text();
      title = extractTitle(html);
      stickers = extractStickerUrls(html).map((url) => ({ url }));
    } catch {
      // Ниже вернём понятную ошибку.
    }
  }

  if (stickers.length === 0) {
    if (!botToken) {
      return json(
        {
          error:
            "TELEGRAM_BOT_TOKEN не задан в Supabase Secrets. " +
            "Выполните: supabase secrets set TELEGRAM_BOT_TOKEN=<token> " +
            "и перезапустите функцию.",
          code: "telegram_token_missing",
          pack: packName,
        },
        422,
      );
    }

    return json(
      {
        error:
          "Не удалось получить стикеры через Bot API. Проверьте токен и " +
          "имя пака; прокси (" + TELEGRAM_PROXY + ") тоже недоступен. " +
          "Анимированные .tgs/.webm пока не поддерживаются.",
        code: "no_static_stickers",
        pack: packName,
        telegram_error: apiError,
      },
      422,
    );
  }

  // ── 4. Готовим пак в БД ─────────────────────────────────────────────────
  const admin = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  let packId: string = crypto.randomUUID();

  const { data: existingPack } = await admin
    .from("sticker_packs")
    .select("id")
    .eq("owner_id", user.id)
    .eq("name", packName)
    .maybeSingle();

  if (existingPack?.id) {
    packId = String(existingPack.id);
  }

  // ── 5. Скачиваем и заливаем в Storage ───────────────────────────────────
  let uploaded = 0;
  const failed: string[] = [];
  const items: Array<{
    id: string;
    file_url: string;
    emoji: string | null;
    position: number;
  }> = [];

  const downloaded = await mapLimit(
    stickers,
    DOWNLOAD_CONCURRENCY,
    async (sticker, index) => {
      try {
        const bytes = await downloadSticker(sticker, botToken);
        return { sticker, index, bytes };
      } catch {
        return { sticker, index, bytes: null };
      }
    },
  );

  for (const entry of downloaded) {
    if (!entry.bytes) {
      failed.push(String(entry.index));
      continue;
    }

    const position = items.length;
    const path = `${chatId}/telegram/${packId}/${position}.webp`;

    const upload = await admin.storage
      .from(BUCKET)
      .upload(path, entry.bytes, {
        contentType: "image/webp",
        cacheControl: "31536000",
        upsert: true,
      });

    if (upload.error) {
      failed.push(`${entry.index}:${upload.error.message}`);
      continue;
    }

    const publicUrl = admin.storage.from(BUCKET).getPublicUrl(path).data
      .publicUrl;

    items.push({
      id: crypto.randomUUID(),
      file_url: publicUrl,
      emoji: entry.sticker.emoji ?? null,
      position,
    });
    uploaded++;
  }

  if (items.length === 0) {
    return json(
      {
        error: "Не удалось скачать ни одного стикера",
        code: "download_failed",
        failed: failed.slice(0, 10),
      },
      502,
    );
  }

  const thumbnailUrl = items[0].file_url;

  // ── 6. Пишем пак и итемы ────────────────────────────────────────────────
  const packRow = {
    id: packId,
    owner_id: user.id,
    name: packName,
    title: title || packName,
    thumbnail_url: thumbnailUrl,
    is_public: false,
  };

  const { error: packError } = await admin
    .from("sticker_packs")
    .upsert(packRow, { onConflict: "id" });

  if (packError) {
    return json(
      { error: "sticker_packs: " + packError.message },
      500,
    );
  }

  // Пересобираем состав пака: повторный импорт не плодит дубли.
  const { error: deleteError } = await admin
    .from("sticker_items")
    .delete()
    .eq("pack_id", packId);

  if (deleteError) {
    return json(
      { error: "sticker_items cleanup: " + deleteError.message },
      500,
    );
  }

  const { data: inserted, error: itemsError } = await admin
    .from("sticker_items")
    .insert(
      items.map((item) => ({
        pack_id: packId,
        file_url: item.file_url,
        emoji: item.emoji,
        position: item.position,
      })),
    )
    .select("id, file_url, emoji, position");

  if (itemsError) {
    return json(
      { error: "sticker_items: " + itemsError.message },
      500,
    );
  }

  return json({
    ok: true,
    pack_id: packId,
    name: packName,
    title: title || packName,
    count: inserted?.length ?? items.length,
    source,
    skipped: failed.length,
    items: inserted ?? items,
  });
});
