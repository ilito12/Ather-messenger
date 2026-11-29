// DonateX webhook signature verification.
//
// Supported headers:
//   X-DonateX-Signature / X-Signature / X-Hub-Signature-256
// Value may be:
//   <hex>, sha256=<hex>, <base64>, <base64url>
//
// HMAC is checked against:
//   HMAC-SHA256(rawBody, secret)
// and, when a timestamp header is present, against:
//   HMAC-SHA256(`${timestamp}.${rawBody}`, secret)
//
// This covers both common webhook signing conventions without weakening
// the fail-closed behaviour: no valid signature => reject.

export function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;

  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

function toHex(bytes: Uint8Array): string {
  return Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function toBase64(bytes: Uint8Array): string {
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary);
}

function normalizeBase64(value: string): string {
  return value.replaceAll("-", "+").replaceAll("_", "/").replace(/=+$/, "");
}

async function hmacSha256(
  secret: string,
  payload: string,
): Promise<Uint8Array> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );

  const mac = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(payload),
  );

  return new Uint8Array(mac);
}

function signatureHeaders(req: Request): string[] {
  return [
    req.headers.get("x-donatex-signature"),
    req.headers.get("x-signature"),
    req.headers.get("x-hub-signature-256"),
  ].filter((value): value is string => Boolean(value && value.trim()));
}

function cleanSignature(value: string): string {
  return value.trim().replace(/^sha256=/i, "").trim();
}

export async function verifyDonatexSignature(
  req: Request,
  rawBody: string,
  secret: string,
): Promise<boolean> {
  if (!secret) return false;

  const headers = signatureHeaders(req);
  if (headers.length === 0) return false;

  const timestamp = req.headers.get("x-donatex-timestamp") ??
    req.headers.get("x-timestamp") ??
    "";

  const payloads = [rawBody];
  if (timestamp) payloads.push(`${timestamp}.${rawBody}`);

  for (const payload of payloads) {
    const mac = await hmacSha256(secret, payload);
    const expectedHex = toHex(mac);
    const expectedB64 = normalizeBase64(toBase64(mac));

    for (const header of headers) {
      const candidate = cleanSignature(header);

      if (timingSafeEqual(candidate.toLowerCase(), expectedHex)) return true;
      if (timingSafeEqual(normalizeBase64(candidate), expectedB64)) return true;
    }
  }

  return false;
}

/**
 * Replay window check. If DonateX does not send a timestamp, the check is
 * skipped; transaction-id uniqueness in the database still protects replay.
 */
export function verifyDonatexTimestamp(
  req: Request,
  toleranceSeconds = 300,
): boolean {
  const raw = req.headers.get("x-donatex-timestamp") ??
    req.headers.get("x-timestamp");

  if (!raw) return true;

  const value = Number(raw);
  if (!Number.isFinite(value) || value <= 0) return false;

  // Accept both seconds and milliseconds.
  const seconds = value > 10_000_000_000 ? Math.floor(value / 1000) : value;
  return Math.abs(Math.floor(Date.now() / 1000) - seconds) <= toleranceSeconds;
}

export function verifyToken(req: Request, secret: string): boolean {
  if (!secret) return false;
  const token = req.headers.get("x-ather-webhook-token") ??
    req.headers.get("x-webhook-token") ??
    "";
  return token.length > 0 && timingSafeEqual(token, secret);
}
