/**
 * C1-289.1 — Refund Stripe TEST for quarantined orphan payment intents.
 * Service-role only. Uses resolveStripeSecretForMode("test") — never LIVE.
 * Idempotent: skips if already refunded / stripe_refunded meta.
 */
import { buildCorsHeaders } from "../_shared/cors.ts";
import { resolveStripeSecretForMode } from "../_shared/ops_env.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import Stripe from "https://esm.sh/stripe@16.12.0?target=deno";

let corsHeaders: Record<string, string> = { "Access-Control-Allow-Origin": "*" };

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

function jwtRole(authHeader: string): string | null {
  try {
    const token = authHeader.replace(/^Bearer\s+/i, "").trim();
    const part = token.split(".")[1] ?? "";
    const normalized = part.replace(/-/g, "+").replace(/_/g, "/");
    const pad = normalized.length % 4 === 0 ? "" : "=".repeat(4 - (normalized.length % 4));
    const claims = JSON.parse(atob(normalized + pad)) as { role?: string };
    return String(claims.role ?? "") || null;
  } catch {
    return null;
  }
}

Deno.serve(async (req) => {
  corsHeaders = buildCorsHeaders(req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "method" }, 405);

  const authHeader = req.headers.get("Authorization") ?? "";
  if (jwtRole(authHeader) !== "service_role") {
    return json({ error: "service_role_required", step: "auth" }, 401);
  }

  const resolved = resolveStripeSecretForMode("test");
  if (!resolved.ok || !resolved.key.startsWith("sk_test_")) {
    return json({
      error: resolved.error ?? "stripe_test_unavailable",
      fingerprint: resolved.fingerprint,
      step: "stripe_secret",
    }, 503);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!supabaseUrl || !serviceKey) {
    return json({ error: "supabase_env_missing" }, 500);
  }
  const sb = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });
  const stripe = new Stripe(resolved.key, { apiVersion: "2024-06-20", httpClient: Stripe.createFetchHttpClient() });

  const { data: rows, error } = await sb
    .from("ops_finance_quarantine")
    .select("id, attempt_id, reason, meta")
    .eq("reason", "ORPHAN_PAYMENT_SUCCEEDED_NO_ORDER")
    .limit(20);
  if (error) return json({ error: error.message, step: "db" }, 500);

  const results: Array<Record<string, unknown>> = [];
  for (const row of rows ?? []) {
    const meta = (row.meta ?? {}) as Record<string, unknown>;
    if (meta.stripe_refunded === true) {
      results.push({ id: row.id, skip: "already_marked_refunded" });
      continue;
    }
    const pi = String(meta.stripe_payment_intent_id ?? "").trim();
    if (!pi || !pi.startsWith("pi_")) {
      results.push({ id: row.id, skip: "no_pi" });
      continue;
    }
    if (pi.startsWith("pi_test_2801")) {
      results.push({ id: row.id, skip: "synthetic_pi" });
      continue;
    }

    try {
      const intent = await stripe.paymentIntents.retrieve(pi);
      if (intent.livemode === true) {
        results.push({ id: row.id, pi, error: "refused_livemode" });
        continue;
      }
      const existing = await stripe.refunds.list({ payment_intent: pi, limit: 5 });
      const prior = existing.data.find((r) => r.status === "succeeded" || r.status === "pending");
      if (prior) {
        await sb.from("ops_finance_quarantine").update({
          meta: { ...meta, stripe_refunded: true, stripe_refund_id: prior.id, refund_via: "289.1_idempotent" },
        }).eq("id", row.id);
        results.push({ id: row.id, pi, ok: true, idempotent: true, refund_id: prior.id });
        continue;
      }
      if (intent.status !== "succeeded" && intent.status !== "requires_capture") {
        results.push({ id: row.id, pi, skip: `pi_status_${intent.status}` });
        continue;
      }
      const refund = await stripe.refunds.create({
        payment_intent: pi,
        reason: "requested_by_customer",
        metadata: {
          fleaber_mission: "289.1",
          fleaber_quarantine_id: String(row.id),
          fleaber_attempt_id: String(row.attempt_id ?? ""),
        },
      }, {
        idempotencyKey: `2891-orphan-${row.id}`,
      });
      await sb.from("ops_finance_quarantine").update({
        meta: {
          ...meta,
          stripe_refunded: true,
          stripe_refund_id: refund.id,
          refund_via: "289.1_ops_refund_quarantine_test",
        },
      }).eq("id", row.id);
      results.push({
        id: row.id,
        pi,
        ok: true,
        refund_id: refund.id,
        refund_status: refund.status,
        amount: refund.amount,
      });
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      results.push({ id: row.id, pi, error: msg.slice(0, 240) });
    }
  }

  return json({
    ok: true,
    stripe_source: resolved.source,
    fingerprint: resolved.fingerprint,
    results,
  });
});
