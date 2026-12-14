/**
 * C1-292.1 — Stripe TEST read-only probe (events / payment_intents / refunds).
 * Auth: service_role Bearer OR x-ops-health-secret.
 * Never LIVE. Never creates charges.
 */
import { buildCorsHeaders } from "../_shared/cors.ts";
import { resolveStripeSecretForMode } from "../_shared/ops_env.ts";
import Stripe from "https://esm.sh/stripe@16.12.0?target=deno";

let corsHeaders: Record<string, string> = { "Access-Control-Allow-Origin": "*" };

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    },
  });
}

function timingSafeEqualStr(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const aa = enc.encode(a);
  const bb = enc.encode(b);
  if (aa.length !== bb.length) return false;
  let diff = 0;
  for (let i = 0; i < aa.length; i++) diff |= aa[i]! ^ bb[i]!;
  return diff === 0;
}

/** LM-01248: service_role only via exact key match — never unsigned JWT role decode. */
function authorized(req: Request): boolean {
  const authHeader = req.headers.get("Authorization") ?? "";
  const bearer = authHeader.replace(/^Bearer\s+/i, "").trim();
  const serviceKey = (Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "").trim();
  if (serviceKey.length > 0 && timingSafeEqualStr(bearer, serviceKey)) return true;
  const secret = (Deno.env.get("OPS_HEALTH_SECRET") ?? "").trim();
  const hdr = (req.headers.get("x-ops-health-secret") ?? "").trim();
  return secret.length > 0 && timingSafeEqualStr(hdr, secret);
}

Deno.serve(async (req) => {
  corsHeaders = buildCorsHeaders(req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "method" }, 405);
  if (!authorized(req)) return json({ error: "forbidden" }, 403);

  const resolved = resolveStripeSecretForMode("test");
  if (!resolved.ok || !resolved.key.startsWith("sk_test_")) {
    return json({
      error: resolved.error ?? "stripe_test_unavailable",
      fingerprint: resolved.fingerprint,
    }, 503);
  }

  let body: Record<string, unknown> = {};
  try {
    body = await req.json();
  } catch {
    body = {};
  }

  const action = String(body.action ?? "ping").trim();
  const stripe = new Stripe(resolved.key, {
    apiVersion: "2024-06-20",
    httpClient: Stripe.createFetchHttpClient(),
  });

  if (action === "ping") {
    return json({
      ok: true,
      fingerprint: resolved.fingerprint,
      source: resolved.source,
    });
  }

  if (action === "retrieve_event") {
    const id = String(body.event_id ?? "").trim();
    if (!id.startsWith("evt_")) return json({ error: "bad_event_id" }, 400);
    const ev = await stripe.events.retrieve(id);
    if (ev.livemode === true) {
      return json({ error: "refused_livemode" }, 403);
    }
    const obj = ev.data?.object as Record<string, unknown> | undefined;
    const piId = String(
      (obj?.id && String(obj.id).startsWith("pi_") ? obj.id : "") ||
        obj?.payment_intent ||
        "",
    );
    return json({
      ok: true,
      fingerprint: resolved.fingerprint,
      event: {
        id: ev.id,
        type: ev.type,
        livemode: ev.livemode,
        created: ev.created,
        object_id: obj?.id ?? null,
        object_status: obj?.status ?? null,
        amount: obj?.amount ?? null,
        amount_received: obj?.amount_received ?? null,
        currency: obj?.currency ?? null,
        metadata: obj?.metadata ?? null,
        payment_intent: piId || null,
      },
    });
  }

  if (action === "retrieve_pi") {
    const id = String(body.payment_intent_id ?? "").trim();
    if (!id.startsWith("pi_")) return json({ error: "bad_pi" }, 400);
    const pi = await stripe.paymentIntents.retrieve(id);
    if (pi.livemode === true) return json({ error: "refused_livemode" }, 403);
    const refunds = await stripe.refunds.list({ payment_intent: id, limit: 5 });
    return json({
      ok: true,
      fingerprint: resolved.fingerprint,
      pi: {
        id: pi.id,
        status: pi.status,
        amount: pi.amount,
        amount_received: pi.amount_received,
        currency: pi.currency,
        metadata: pi.metadata,
        livemode: pi.livemode,
      },
      refunds: refunds.data.map((r) => ({
        id: r.id,
        status: r.status,
        amount: r.amount,
      })),
    });
  }

  // TEST-only refund for stuck QA PI (explicit confirm required).
  if (action === "refund_pi_test") {
    if (body.confirm !== true) return json({ error: "confirm_required" }, 400);
    const id = String(body.payment_intent_id ?? "").trim();
    const expectOrder = String(body.expect_order_id ?? "").trim();
    if (!id.startsWith("pi_")) return json({ error: "bad_pi" }, 400);
    const pi = await stripe.paymentIntents.retrieve(id);
    if (pi.livemode === true) return json({ error: "refused_livemode" }, 403);
    const metaOrder = String(pi.metadata?.order_id ?? "").trim();
    if (expectOrder && metaOrder && metaOrder !== expectOrder) {
      return json({
        error: "order_metadata_mismatch",
        meta_order: metaOrder,
        expect_order: expectOrder,
      }, 409);
    }
    const existing = await stripe.refunds.list({ payment_intent: id, limit: 5 });
    const prior = existing.data.find((r) =>
      r.status === "succeeded" || r.status === "pending"
    );
    if (prior) {
      return json({
        ok: true,
        idempotent: true,
        fingerprint: resolved.fingerprint,
        refund_id: prior.id,
        refund_status: prior.status,
        amount: prior.amount,
      });
    }
    if (pi.status !== "succeeded" && pi.status !== "requires_capture") {
      return json({ error: `pi_status_${pi.status}` }, 409);
    }
    const refund = await stripe.refunds.create({
      payment_intent: id,
      reason: "requested_by_customer",
      metadata: {
        fleaber_mission: "292.1",
        fleaber_order_id: expectOrder || metaOrder,
      },
    }, {
      idempotencyKey: `2921-refund-${id}`,
    });
    return json({
      ok: true,
      fingerprint: resolved.fingerprint,
      refund_id: refund.id,
      refund_status: refund.status,
      amount: refund.amount,
    });
  }

  return json({ error: "unknown_action" }, 400);
});
