/** CORS allowlist (SEC-019 / LM-01462).
 * Browser Origin must match allowlist (echo request Origin).
 * Native apps without Origin → `*` (Flutter/http clients).
 * Disallowed Origin → never `*`; fixed apex so browser CORS fails closed.
 */
const ALLOWED_EXACT = new Set([
  "https://fleaber.pt",
  "https://www.fleaber.pt",
  "http://localhost",
  "http://127.0.0.1",
]);

function isAllowedOrigin(origin: string): boolean {
  const o = origin.trim();
  if (!o) return false;
  if (ALLOWED_EXACT.has(o)) return true;
  // Dev local com porta
  if (/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/i.test(o)) {
    return true;
  }
  // Hub / staging no domínio Fleaber
  if (/^https:\/\/([a-z0-9-]+\.)?fleaber\.pt$/i.test(o)) {
    return true;
  }
  // Extensão Chrome PS (pairing / ingest) — exact scheme only
  if (o.startsWith("chrome-extension://")) return true;
  return false;
}

/** Headers CORS por pedido. */
export function buildCorsHeaders(req: Request): Record<string, string> {
  const origin = req.headers.get("Origin")?.trim() ?? "";
  let allow: string;
  if (!origin) {
    // Native / non-browser clients
    allow = "*";
  } else if (isAllowedOrigin(origin)) {
    allow = origin;
  } else {
    // LM-01462: never star-reflect for foreign browser origins
    allow = "https://fleaber.pt";
  }
  return {
    "Access-Control-Allow-Origin": allow,
    // LM-01390: do not advertise ops secret header names to browsers.
    // Native/server callers still send secrets; CORS preflight is browser-only.
    "Access-Control-Allow-Headers":
      "authorization, x-client-info, apikey, content-type, x-device-token",
    "Access-Control-Allow-Methods": "GET, POST, PUT, OPTIONS",
    Vary: "Origin",
  };
}
