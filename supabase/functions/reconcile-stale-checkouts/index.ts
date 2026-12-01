/**
 * ZIP225 / ZIP244 — reconcile com verificação de erros RPC; PI inspeccionado; ok=false se falhar.
 * ZIP244: GC terminal no-Stripe antes de Stripe; short-circuit claim; order cs_/pi_ fallback.
 * PREPARADO; NÃO deploy sem autorização. NÃO activa LIVE.
 */
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import Stripe from "https://esm.sh/stripe@16.12.0?target=deno";
import {
  classifyStripeExpire,
  detectSecretMode,
  isStrictServiceBearer,
} from "../_shared/stripe_expire_classify.ts";

type RpcResult = { data: unknown; error: { message: string } | null };

function rpcFailed(r: RpcResult): boolean {
  return r.error != null ||
    (r.data != null && typeof r.data === "object" &&
      (r.data as { ok?: boolean }).ok === false);
}

const TERMINAL_NO_STRIPE = new Set([
  "timed_out",
  "cancelled",
  "canceled",
  "payment_abandoned",
  "payment_failed_technical",
  "failed",
]);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204 });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const stripeSecret = Deno.env.get("STRIPE_SECRET_KEY") ?? "";
  if (!supabaseUrl || !serviceKey) {
    return Response.json({ ok: false, error: "missing_env" }, { status: 500 });
  }

  if (!isStrictServiceBearer(req.headers.get("Authorization"), serviceKey)) {
    return Response.json({ ok: false, error: "forbidden" }, { status: 401 });
  }

  const supabase = createClient(supabaseUrl, serviceKey);

  // ZIP244: drain terminal orphans even when Stripe secret/mode is broken.
  const gcRes = await supabase.rpc("batata_expire_queue_gc_terminal_no_stripe", {
    p_limit: 500,
  }) as RpcResult;

  if (!stripeSecret) {
    return Response.json({
      ok: !rpcFailed(gcRes),
      secret_mode: "unknown",
      claimed: 0,
      hard_failures: 0,
      gc: gcRes.data ?? null,
      gc_error: gcRes.error?.message ?? null,
      skipped_stripe: true,
      error: "missing_stripe_secret",
    }, { status: rpcFailed(gcRes) ? 500 : 200 });
  }

  const secretMode = detectSecretMode(stripeSecret);
  if (secretMode === "unknown") {
    return Response.json({
      ok: false,
      error: "stripe_secret_mode_unknown",
      gc: gcRes.data ?? null,
    }, { status: 500 });
  }

  const stripe = new Stripe(stripeSecret, {
    apiVersion: "2024-06-20",
    httpClient: Stripe.createFetchHttpClient(),
  });

  const claimRes = await supabase.rpc("batata_expire_queue_claim", {
    p_limit: 20,
    p_lock_seconds: 90,
  }) as RpcResult;
  if (claimRes.error) {
    return Response.json({
      ok: false,
      error: claimRes.error.message,
      gc: gcRes.data ?? null,
    }, { status: 500 });
  }

  const rows = (claimRes.data ?? []) as Array<{
    attempt_id: string;
    lock_token: string;
    attempt_count: number;
  }>;

  const results: unknown[] = [];
  let hardFailures = 0;

  for (const row of rows) {
    const attemptId = row.attempt_id;
    const lockToken = row.lock_token;
    try {
      const { data: att, error: attErr } = await supabase
        .from("commerce_checkout_attempts")
        .select(
          "id, status, stripe_checkout_session_id, stripe_payment_intent_id, total_cents",
        )
        .eq("id", attemptId)
        .maybeSingle();

      if (attErr || !att) {
        hardFailures++;
        await supabase.rpc("batata_expire_queue_mark_error", {
          p_attempt_id: attemptId,
          p_lock_token: lockToken,
          p_error: attErr?.message ?? "attempt_missing",
          p_backoff_seconds: 300,
        });
        results.push({ attemptId, ok: false, error: attErr?.message ?? "attempt_missing" });
        continue;
      }

      let sessionId =
        (att.stripe_checkout_session_id as string | null)?.trim() ?? "";
      let piId =
        (att.stripe_payment_intent_id as string | null)?.trim() ?? "";

      // ZIP244: CPI mirror gap — order may hold cs_/pi_ while attempt is null.
      if (!sessionId.startsWith("cs_") || !piId.startsWith("pi_")) {
        const { data: ord } = await supabase
          .from("orders")
          .select("stripe_checkout_session_id, stripe_payment_intent_id, updated_at")
          .eq("checkout_attempt_id", attemptId)
          .order("updated_at", { ascending: false })
          .limit(5);
        for (const o of ord ?? []) {
          const oCs = (o.stripe_checkout_session_id as string | null)?.trim() ?? "";
          const oPi = (o.stripe_payment_intent_id as string | null)?.trim() ?? "";
          if (!sessionId.startsWith("cs_") && oCs.startsWith("cs_")) sessionId = oCs;
          if (!piId.startsWith("pi_") && oPi.startsWith("pi_")) piId = oPi;
        }
      }

      const attemptStatus = String(att.status ?? "").toLowerCase().trim();
      const hasStripeRefs = sessionId.startsWith("cs_") || piId.startsWith("pi_");

      // Already terminal locally and no Stripe refs → mark processed (no verified_ops).
      if (TERMINAL_NO_STRIPE.has(attemptStatus) && !hasStripeRefs) {
        const markGc = await supabase.rpc("batata_expire_queue_mark_gc_terminal", {
          p_attempt_id: attemptId,
          p_lock_token: lockToken,
        }) as RpcResult;
        if (rpcFailed(markGc)) {
          hardFailures++;
          await supabase.rpc("batata_expire_queue_mark_error", {
            p_attempt_id: attemptId,
            p_lock_token: lockToken,
            p_error: markGc.error?.message ??
              JSON.stringify(markGc.data) ??
              "gc_mark_failed",
            p_backoff_seconds: 120,
          });
          results.push({
            attemptId,
            ok: false,
            error: markGc.error?.message ?? "gc_mark_failed",
            step: "gc_short_circuit",
          });
          continue;
        }
        results.push({ attemptId, ok: true, decision: { action: "gc_terminal_no_stripe" } });
        continue;
      }

      let session: Stripe.Checkout.Session | null = null;
      let paymentIntent: Stripe.PaymentIntent | null = null;
      let piInspected = false;

      if (sessionId.startsWith("cs_")) {
        session = await stripe.checkout.sessions.retrieve(sessionId, {
          expand: ["payment_intent"],
        });
        const nested = session.payment_intent;
        if (typeof nested === "string" && nested.startsWith("pi_")) {
          paymentIntent = await stripe.paymentIntents.retrieve(nested);
          piInspected = true;
        } else if (nested && typeof nested === "object" && "status" in nested) {
          paymentIntent = nested as Stripe.PaymentIntent;
          piInspected = true;
        } else {
          // Sessão sem PI — inspecção concluída (ausência confirmada).
          piInspected = true;
        }
      }

      if (!paymentIntent && piId.startsWith("pi_")) {
        paymentIntent = await stripe.paymentIntents.retrieve(piId);
        piInspected = true;
      }

      // Com refs Stripe mas sem conseguir inspeccionar PI → defer.
      if ((sessionId.startsWith("cs_") || piId.startsWith("pi_")) && !piInspected) {
        await supabase.rpc("batata_expire_queue_mark_error", {
          p_attempt_id: attemptId,
          p_lock_token: lockToken,
          p_error: "pi_inspection_incomplete",
          p_backoff_seconds: 180,
        });
        results.push({ attemptId, ok: false, error: "pi_inspection_incomplete" });
        hardFailures++;
        continue;
      }

      const decision = classifyStripeExpire({
        session: session
          ? {
            id: session.id,
            status: session.status,
            payment_status: session.payment_status,
            livemode: session.livemode,
            payment_intent: session.payment_intent as string | null,
          }
          : null,
        paymentIntent: paymentIntent
          ? {
            id: paymentIntent.id,
            status: paymentIntent.status,
            livemode: paymentIntent.livemode,
          }
          : null,
        secretMode,
        attemptHasSessionId: sessionId.startsWith("cs_"),
        attemptHasPiId: piId.startsWith("pi_") ||
          (typeof session?.payment_intent === "string" &&
            session.payment_intent.startsWith("pi_")),
      });

      if (decision.action === "env_mismatch" || decision.action === "defer") {
        const mark = await supabase.rpc("batata_expire_queue_mark_error", {
          p_attempt_id: attemptId,
          p_lock_token: lockToken,
          p_error: `${decision.action}:${decision.reason}`,
          p_backoff_seconds: decision.action === "defer" ? 180 : 600,
        }) as RpcResult;
        results.push({
          attemptId,
          ok: !rpcFailed(mark),
          decision,
          mark_error: mark.error?.message ?? null,
        });
        continue;
      }

      if (decision.action === "skip_paid") {
        const verify = await supabase.rpc("batata_stripe_record_verified_op", {
          p_op_kind: "checkout_paid_skip_expire",
          p_stripe_object_id: attemptId,
          p_attempt_id: attemptId,
          p_source: "edge_reconcile",
          p_stripe_livemode: secretMode === "live",
          p_payload: {
            stripe_status: "paid",
            reason: decision.reason,
            session_id: sessionId || null,
            pi_id: paymentIntent?.id ?? (piId || null),
            pi_status: paymentIntent?.status ?? null,
            pi_inspected: piInspected,
          },
        }) as RpcResult;
        if (rpcFailed(verify)) {
          hardFailures++;
          await supabase.rpc("batata_expire_queue_mark_error", {
            p_attempt_id: attemptId,
            p_lock_token: lockToken,
            p_error: verify.error?.message ?? "verify_paid_failed",
            p_backoff_seconds: 120,
          });
          results.push({ attemptId, ok: false, step: "verify_paid", error: verify.error?.message });
          continue;
        }
        const fin = await supabase.rpc(
          "batata_expire_commerce_attempt_after_stripe",
          { p_attempt_id: attemptId, p_stripe_status: "paid" },
        ) as RpcResult;
        if (rpcFailed(fin)) {
          hardFailures++;
          await supabase.rpc("batata_expire_queue_mark_error", {
            p_attempt_id: attemptId,
            p_lock_token: lockToken,
            p_error: fin.error?.message ??
              JSON.stringify(fin.data) ??
              "finalize_paid_failed",
            p_backoff_seconds: 120,
          });
          results.push({ attemptId, ok: false, step: "finalize_paid", result: fin.data, error: fin.error?.message });
          continue;
        }
        results.push({ attemptId, ok: true, decision, result: fin.data });
        continue;
      }

      const stripeStatus = decision.stripeStatus;
      const verify = await supabase.rpc("batata_stripe_record_verified_op", {
        p_op_kind: "checkout_expire_ok",
        p_stripe_object_id: attemptId,
        p_attempt_id: attemptId,
        p_source: "edge_reconcile",
        p_stripe_livemode: secretMode === "live",
        p_payload: {
          stripe_status: stripeStatus,
          reason: decision.reason,
          session_id: sessionId || null,
          pi_id: paymentIntent?.id ?? (piId || null),
          session_status: session?.status ?? null,
          pi_status: paymentIntent?.status ?? (piInspected ? "none" : null),
          pi_inspected: piInspected,
        },
      }) as RpcResult;
      if (rpcFailed(verify)) {
        hardFailures++;
        await supabase.rpc("batata_expire_queue_mark_error", {
          p_attempt_id: attemptId,
          p_lock_token: lockToken,
          p_error: verify.error?.message ?? "verify_expire_failed",
          p_backoff_seconds: 120,
        });
        results.push({ attemptId, ok: false, step: "verify_expire", error: verify.error?.message });
        continue;
      }

      const fin = await supabase.rpc(
        "batata_expire_commerce_attempt_after_stripe",
        { p_attempt_id: attemptId, p_stripe_status: stripeStatus },
      ) as RpcResult;
      if (rpcFailed(fin)) {
        hardFailures++;
        await supabase.rpc("batata_expire_queue_mark_error", {
          p_attempt_id: attemptId,
          p_lock_token: lockToken,
          p_error: fin.error?.message ??
            JSON.stringify(fin.data) ??
            "finalize_expire_failed",
          p_backoff_seconds: 120,
        });
        results.push({
          attemptId,
          ok: false,
          step: "finalize_expire",
          result: fin.data,
          error: fin.error?.message,
        });
        continue;
      }
      results.push({ attemptId, ok: true, decision, result: fin.data });
    } catch (e) {
      hardFailures++;
      const msg = e instanceof Error ? e.message : String(e);
      await supabase.rpc("batata_expire_queue_mark_error", {
        p_attempt_id: attemptId,
        p_lock_token: lockToken,
        p_error: msg,
        p_backoff_seconds: Math.min(60 * (row.attempt_count || 1), 1800),
      });
      results.push({ attemptId, ok: false, error: msg });
    }
  }

  const ok = hardFailures === 0;
  return Response.json({
    ok,
    secret_mode: secretMode,
    claimed: rows.length,
    hard_failures: hardFailures,
    gc: gcRes.data ?? null,
    results,
  }, { status: ok ? 200 : 500 });
});
