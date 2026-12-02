/**
 * ZIP228 — recovery pending_reconcile com pesquisa completa + evidência Stripe live.
 * PREPARADO; NÃO deploy sem autorização (STOP SEM GO).
 *
 * - Pesquisa por idempotency key: Search API ou list paginado (não top-100).
 * - Transfer encontrada → finish (sem recredit).
 * - Mensagem/reason guardada em BD NÃO autoriza recredit.
 * - Recredit só após create Stripe live com type/code definitivo + search completo vazio.
 */
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import Stripe from "https://esm.sh/stripe@16.12.0?target=deno";
import {
  bindStripeCreateRejection,
  decidePayoutAfterTransferError,
  findTransferByPayoutKey,
  type StripeCreateRejectionEvidence,
} from "../_shared/payout_transfer_reconcile.ts";
import { isStrictServiceBearer } from "../_shared/stripe_expire_classify.ts";
import { resolveStripeSecretForMode } from "../_shared/ops_env.ts";

type RpcResult = { data: unknown; error: { message: string } | null };

function rpcFailed(r: RpcResult): boolean {
  return r.error != null ||
    (r.data != null && typeof r.data === "object" &&
      (r.data as { ok?: boolean }).ok === false);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204 });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const stripeResolved = resolveStripeSecretForMode("test");
  if (!supabaseUrl || !serviceKey) {
    return Response.json({ ok: false, error: "missing_env" }, { status: 500 });
  }
  if (!stripeResolved.ok || !stripeResolved.key) {
    return Response.json({
      ok: false,
      error: stripeResolved.error ?? "stripe_test_key_missing",
    }, { status: 500 });
  }

  if (!isStrictServiceBearer(req.headers.get("Authorization"), serviceKey)) {
    return Response.json({ ok: false, error: "forbidden" }, { status: 401 });
  }

  const supabase = createClient(supabaseUrl, serviceKey);
  const stripe = new Stripe(stripeResolved.key, {
    apiVersion: "2024-06-20",
    httpClient: Stripe.createFetchHttpClient(),
  });
  // F-273B-P2-003 / Mission 274 — TEST-only; no LIVE Stripe in this edge.
  const livemode = false;

  const listRes = await supabase.rpc("batata_wallet_payout_list_pending_reconcile", {
    p_limit: 20,
  }) as RpcResult;
  if (listRes.error) {
    return Response.json({ ok: false, error: listRes.error.message }, {
      status: 500,
    });
  }

  const rows = (listRes.data ?? []) as Array<{
    idempotency_key: string;
    amount_cents: number;
    amount_eur: number;
    user_id: string;
    reconcile_reason?: string | null;
  }>;

  const results: unknown[] = [];
  let finished = 0;
  let failedRecredit = 0;
  let stillPending = 0;
  let hardFailures = 0;

  for (const row of rows) {
    const key = row.idempotency_key;
    const amountCents = Number(row.amount_cents);
    try {
      // 1) Pesquisa completa — NÃO usar reconcile_reason como prova.
      const found = await findTransferByPayoutKey(stripe, key);
      if (found.transfer?.id) {
        const recOp = await supabase.rpc("batata_stripe_record_verified_op", {
          p_op_kind: "payout_finish",
          p_stripe_object_id: found.transfer.id,
          p_payout_idempotency_key: key,
          p_amount_cents: amountCents,
          p_source: "edge_reconcile",
          p_stripe_livemode: livemode,
          p_payload: {
            transfer_id: found.transfer.id,
            via: "reconcile-pending-payouts",
            search_method: found.method,
            pages_scanned: found.pagesScanned,
          },
        }) as RpcResult;
        if (rpcFailed(recOp)) {
          hardFailures += 1;
          stillPending += 1;
          results.push({
            key,
            action: "pending",
            error: recOp.error?.message ?? "record_verified_op_failed",
          });
          continue;
        }
        const fin = await supabase.rpc("batata_wallet_payout_finish", {
          p_idempotency_key: key,
          p_stripe_transfer_id: found.transfer.id,
          p_failed: false,
          p_amount_cents: amountCents,
        }) as RpcResult;
        if (rpcFailed(fin)) {
          hardFailures += 1;
          stillPending += 1;
          results.push({
            key,
            action: "pending",
            error: fin.error?.message ??
              ((fin.data as { error?: string })?.error ?? "finish_failed"),
          });
          continue;
        }
        finished += 1;
        results.push({
          key,
          action: "finished",
          transferId: found.transfer.id,
          recredit: false,
          search_method: found.method,
          pages_scanned: found.pagesScanned,
        });
        continue;
      }

      if (!found.complete) {
        stillPending += 1;
        results.push({
          key,
          action: "pending_reconcile",
          recredit: false,
          reason: "stripe_search_incomplete",
          search_error: found.error ?? null,
        });
        continue;
      }

      // 2) Search completo vazio → tentar create idempotente para obter evidência LIVE.
      const { data: wallet } = await supabase
        .from("wallets")
        .select("stripe_account_id")
        .eq("id", row.user_id)
        .maybeSingle();
      const destination = (wallet?.stripe_account_id as string | null) || null;
      if (!destination) {
        stillPending += 1;
        results.push({
          key,
          action: "pending_reconcile",
          recredit: false,
          reason: "missing_stripe_account_for_live_probe",
        });
        continue;
      }

      const attempt = {
        fleaberPayoutKey: key,
        stripeIdempotencyKey: `fleaber_wd_${key}`,
        destinationAccountId: destination,
        amountCents,
        currency: "eur",
      };
      let createRejection: StripeCreateRejectionEvidence = {
        boundToAttempt: false,
        unboundReason: "no_create_error_yet",
        fleaberPayoutKey: key,
        stripeIdempotencyKey: attempt.stripeIdempotencyKey,
        destinationAccountId: destination,
        amountCents,
        currency: "eur",
      };
      let liveTransfer: Stripe.Transfer | null = null;
      try {
        liveTransfer = await stripe.transfers.create(
          {
            amount: amountCents,
            currency: "eur",
            destination,
            metadata: {
              fleaber_user_id: row.user_id,
              type: "wallet_withdrawal",
              fleaber_payout_key: key,
            },
          },
          { idempotencyKey: attempt.stripeIdempotencyKey },
        );
      } catch (createErr) {
        createRejection = bindStripeCreateRejection(createErr, attempt);
        liveTransfer = null;
      }

      if (liveTransfer?.id) {
        const recOp = await supabase.rpc("batata_stripe_record_verified_op", {
          p_op_kind: "payout_finish",
          p_stripe_object_id: liveTransfer.id,
          p_payout_idempotency_key: key,
          p_amount_cents: amountCents,
          p_source: "edge_reconcile",
          p_stripe_livemode: livemode,
          p_payload: {
            transfer_id: liveTransfer.id,
            via: "reconcile-pending-payouts-live-create",
          },
        }) as RpcResult;
        if (rpcFailed(recOp)) {
          hardFailures += 1;
          stillPending += 1;
          results.push({ key, action: "pending", error: "record_after_live_create" });
          continue;
        }
        const fin = await supabase.rpc("batata_wallet_payout_finish", {
          p_idempotency_key: key,
          p_stripe_transfer_id: liveTransfer.id,
          p_failed: false,
          p_amount_cents: amountCents,
        }) as RpcResult;
        if (rpcFailed(fin)) {
          hardFailures += 1;
          stillPending += 1;
          results.push({ key, action: "pending", error: "finish_after_live_create" });
          continue;
        }
        finished += 1;
        results.push({
          key,
          action: "finished",
          transferId: liveTransfer.id,
          recredit: false,
          via: "live_idempotent_create",
        });
        continue;
      }

      // Re-search após create (Transfer pode existir apesar do erro).
      const found2 = await findTransferByPayoutKey(stripe, key);
      const decision = decidePayoutAfterTransferError({
        recoveredTransfer: found2.transfer,
        searchComplete: found2.complete,
        createRejection,
        emptyList: found2.complete && !found2.transfer,
      });

      if (decision.action === "finish_with_transfer" && found2.transfer) {
        // handled like above
        const recOp = await supabase.rpc("batata_stripe_record_verified_op", {
          p_op_kind: "payout_finish",
          p_stripe_object_id: found2.transfer.id,
          p_payout_idempotency_key: key,
          p_amount_cents: amountCents,
          p_source: "edge_reconcile",
          p_stripe_livemode: livemode,
          p_payload: { transfer_id: found2.transfer.id, via: "post_create_search" },
        }) as RpcResult;
        if (!rpcFailed(recOp)) {
          const fin = await supabase.rpc("batata_wallet_payout_finish", {
            p_idempotency_key: key,
            p_stripe_transfer_id: found2.transfer.id,
            p_failed: false,
            p_amount_cents: amountCents,
          }) as RpcResult;
          if (!rpcFailed(fin)) {
            finished += 1;
            results.push({
              key,
              action: "finished",
              transferId: found2.transfer.id,
              recredit: false,
            });
            continue;
          }
        }
        hardFailures += 1;
        stillPending += 1;
        results.push({ key, action: "pending", error: "finish_post_search" });
        continue;
      }

      if (decision.action === "fail_and_recredit") {
        const failOp = await supabase.rpc("batata_stripe_record_verified_op", {
          p_op_kind: "payout_fail",
          p_stripe_object_id: `fail:${key}`,
          p_payout_idempotency_key: key,
          p_source: "edge_reconcile",
          p_stripe_livemode: livemode,
          p_payload: {
            reason: decision.reason,
            via: "reconcile-pending-payouts",
            transfer_found: false,
            stripe_evidence_verified: true,
            search_complete: true,
            stripe_error_type: decision.evidence.stripe_type,
            stripe_error_code: decision.evidence.stripe_code,
            stripe_request_id: decision.evidence.stripe_request_id,
            stripe_idempotency_header:
              decision.evidence.stripe_idempotency_header,
            stripe_idempotency_header_matched: true,
            fleaber_payout_key: decision.evidence.fleaber_payout_key,
            stripe_idempotency_key: decision.evidence.stripe_idempotency_key,
            destination_account_id: decision.evidence.destination_account_id,
            amount_cents: decision.evidence.amount_cents,
            stored_reason_ignored: row.reconcile_reason ?? null,
          },
        }) as RpcResult;
        if (rpcFailed(failOp)) {
          hardFailures += 1;
          stillPending += 1;
          results.push({ key, action: "pending", error: "record_fail_op_failed" });
          continue;
        }
        const fin = await supabase.rpc("batata_wallet_payout_finish", {
          p_idempotency_key: key,
          p_stripe_transfer_id: null,
          p_failed: true,
          p_amount_cents: amountCents,
        }) as RpcResult;
        if (rpcFailed(fin)) {
          hardFailures += 1;
          stillPending += 1;
          results.push({ key, action: "pending", error: "fail_finish_failed" });
          continue;
        }
        failedRecredit += 1;
        results.push({
          key,
          action: "failed_recredited",
          recredit: true,
          reason: decision.reason,
          evidence: decision.evidence,
        });
        continue;
      }

      stillPending += 1;
      results.push({
        key,
        action: "pending_reconcile",
        recredit: false,
        reason: decision.reason,
        note: "stored_reconcile_reason_never_sufficient",
      });
    } catch (e) {
      hardFailures += 1;
      stillPending += 1;
      results.push({
        key,
        action: "error",
        error: e instanceof Error ? e.message : String(e),
      });
    }
  }

  return Response.json({
    ok: hardFailures === 0,
    scanned: rows.length,
    finished,
    failed_recredited: failedRecredit,
    still_pending: stillPending,
    hard_failures: hardFailures,
    results,
  });
});
