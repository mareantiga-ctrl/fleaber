/**
 * ZIP216 / C9-F-003 — recover uniforme (anti-enumeração).
 * Sempre HTTP 200 com mensagem genérica; chama GoTrue recover em background.
 * Não revela se o e-mail existe; não propaga 500 SMTP ao cliente.
 */
import { buildCorsHeaders } from "../_shared/cors.ts";

/** C6 C218-F-082 / C245-F-007 — never forward arbitrary redirect_to to GoTrue. */
/** Best-effort per-IP throttle (resets on cold start). */
const recentByIp = new Map<string, number[]>();
const MAX_PER_IP = 5;
const WINDOW_MS = 60_000;

function clientIp(req: Request): string {
  const xff = req.headers.get("x-forwarded-for");
  if (xff) return xff.split(",")[0]?.trim() || "unknown";
  return (
    req.headers.get("cf-connecting-ip") ??
    req.headers.get("x-real-ip") ??
    "unknown"
  );
}

function rateLimited(ip: string): boolean {
  const now = Date.now();
  const arr = (recentByIp.get(ip) ?? []).filter((t) => now - t < WINDOW_MS);
  if (arr.length >= MAX_PER_IP) {
    recentByIp.set(ip, arr);
    return true;
  }
  arr.push(now);
  recentByIp.set(ip, arr);
  return false;
}

function isAllowedRecoverRedirect(raw: string): boolean {
  const r = raw.trim();
  if (!r) return false;
  const lower = r.toLowerCase();
  // ZIP251: fleaber:// only known app paths (not arbitrary schemes/paths).
  if (lower.startsWith("fleaber://")) {
    try {
      const u = new URL(r);
      const host = u.hostname.toLowerCase();
      if (host && host !== "fleaber.com" && host !== "app") return false;
      const path = (u.pathname || "/").toLowerCase().replace(/\/+$/, "") ||
        "/";
      const allowed = new Set([
        "",
        "/",
        "/auth-callback",
        "/stripe-success",
        "/reset-password",
        "/login",
      ]);
      return allowed.has(path);
    } catch {
      return false;
    }
  }
  try {
    const u = new URL(r);
    if (u.protocol !== "https:") return false;
    const host = u.hostname.toLowerCase();
    if (
      !(
        host === "fleaber.pt" ||
        host.endsWith(".fleaber.pt") ||
        host === "www.fleaber.pt"
      )
    ) {
      return false;
    }
    // Keep path under site (no open redirect to attacker via fleaber.pt@evil)
    return !u.username && !u.password;
  } catch {
    return false;
  }
}

Deno.serve(async (req) => {
  const cors = buildCorsHeaders(req);
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: cors });
  }
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ ok: false, error: "method_not_allowed" }), {
      status: 405,
      headers: { ...cors, "Content-Type": "application/json" },
    });
  }

  const ip = clientIp(req);
  const throttled = rateLimited(ip);

  const uniform = {
    ok: true,
    message:
      "Se o e-mail existir na Fleaber, enviámos instruções de recuperação.",
  };

  let email = "";
  let redirectTo: string | undefined;
  try {
    const body = await req.json();
    email = String(body?.email ?? "").trim().toLowerCase();
    const r = String(body?.redirect_to ?? body?.redirectTo ?? "").trim();
    if (r && isAllowedRecoverRedirect(r)) redirectTo = r;
    // evil / unknown redirect → omit (GoTrue default / site URL)
  } catch {
    // still uniform
  }

  if (!throttled && email && email.includes("@")) {
    const supabaseUrl = (Deno.env.get("SUPABASE_URL") ?? "").replace(/\/$/, "");
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    try {
      const payload: Record<string, string> = { email };
      if (redirectTo) payload.redirect_to = redirectTo;
      await fetch(`${supabaseUrl}/auth/v1/recover`, {
        method: "POST",
        headers: {
          apikey: anon,
          Authorization: `Bearer ${anon}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(payload),
      });
    } catch {
      // swallow — never leak
    }
  }

  return new Response(JSON.stringify(uniform), {
    status: 200,
    headers: { ...cors, "Content-Type": "application/json" },
  });
});
