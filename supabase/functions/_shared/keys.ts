// Shared Edge Function helpers.

/**
 * Picks the first well-formed Supabase API key.
 *
 * Supabase keys must be printable ASCII: a stray non-ASCII character (for
 * example a Cyrillic label pasted together with the key) makes `fetch` throw
 * `TypeError: Argument 2 is not a valid ByteString`. Every candidate is
 * sanitized and validated; runtime-injected keys should be passed first
 * because they are always well-formed.
 */
export const pickKey = (...candidates: (string | undefined)[]): string => {
  for (const candidate of candidates) {
    const clean = (candidate ?? "").replace(/[^\x20-\x7e]/g, "").trim();

    if (/^sb_(secret|publishable)_[A-Za-z0-9_-]{20,}$/.test(clean)) {
      return clean;
    }
    // Telegram bot tokens: 123456789:AA...
    if (/^\d{6,12}:[A-Za-z0-9_-]{30,}$/.test(clean)) {
      return clean;
    }
    if (/^eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(clean)) {
      return clean;
    }
  }
  return "";
};
