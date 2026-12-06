/**
 * SEC-005 / ZIP 128 — Stripe webhook (BATATA).
 *
 * - checkout.session.* → settle (igual ao GET return URL; não duplica lógica)
 * - charge.dispute.* → freeze parcial / resolução (RPC batata_*)
 * - account.updated → sync KYC/transfers na carteira (ZIP 166)
 * - transfer.reversed / transfer.canceled → repor saldo ledger (ZIP 166)
 *   (transfer.failed deprecated na API Stripe — não aparece no Dashboard)
 *
 * Não remove settle via GET. Não cobra cartões guardados. Não activa Live.
 *
 * Secrets ZIP 172:
 *   TEST: STRIPE_SECRET_KEY_TEST|STRIPE_SECRET_KEY + STRIPE_WEBHOOK_SECRET_TEST|STRIPE_WEBHOOK_SECRET
 *   LIVE: STRIPE_SECRET_KEY_LIVE + STRIPE_WEBHOOK_SECRET_LIVE + OPS_STRIPE_LIVE_GO=1
 *   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
 * Sem fallback LIVE → STRIPE_SECRET_KEY global.
 *
 * Events Dashboard: checkout.session.completed,
 *   checkout.session.async_payment_succeeded,
 *   charge.dispute.created, charge.dispute.updated, charge.dispute.closed,
 *   charge.refunded, refund.updated (296 — reconcilia order via finalize refund RPC),
 *   account.updated, transfer.reversed, transfer.canceled
 */
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import Stripe from "https://esm.sh/stripe@16.12.0?target=deno";
import {
  listStripeWebhookSecretsForVerify,
  normalizeStripeMode,
  resolveStripeSecretForMode,
  webhookLivemodeAllowed,
} from "../_shared/ops_env.ts";

function json(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
    },
  });
}

type AdminClient = ReturnType<typeof createClient>;

/** DB CHECK (268.1): received | processed | ignored | error */
type WebhookLedgerTerminal = "processed" | "ignored" | "error";

function isLedgerTerminalSuccess(
  status: string | null | undefined,
): boolean {
  const s = String(status ?? "").toLowerCase();
  return s === "processed" || s === "ignored" || s === "ok";
}

async function updateWebhookLedger(
  admin: AdminClient,
  stripeEventId: string,
  patch: {
    process_status: WebhookLedgerTerminal;
    order_id?: string | null;
    tip_id?: string | null;
    error_message?: string | null;
  },
): Promise<void> {
  const row: Record<string, unknown> = {
    process_status: patch.process_status,
    processed_at: new Date().toISOString(),
  };
  if (patch.order_id !== undefined) row.order_id = patch.order_id;
  if (patch.tip_id !== undefined) row.tip_id = patch.tip_id;
  if (patch.error_message != null && patch.error_message !== "") {
    row.error_message = patch.error_message;
  }
  const { error } = await admin
    .from("stripe_webhook_events")
    .update(row)
    .eq("stripe_event_id", stripeEventId);
  if (error) {
    console.error("stripe-webhook ledger update failed", error);
  }
}

function orderIdFromJsonBody(body: Record<string, unknown>): string | null {
  const oid = String(body.order_id ?? "").trim();
  return oid || null;
}

async function classifyHandlerResponse(
  res: Response,
  orderIdHint?: string | null,
): Promise<{
  terminal: WebhookLedgerTerminal;
  orderId: string | null;
  errorMessage: string | null;
}> {
  let body: Record<string, unknown> = {};
  try {
    body = (await res.clone().json()) as Record<string, unknown>;
  } catch {
    /* non-json */
  }
  const orderId = orderIdFromJsonBody(body) ?? orderIdHint ?? null;
  if (body.ignored !== undefined && body.ok === true) {
    return { terminal: "ignored", orderId, errorMessage: null };
  }
  if (body.skipped !== undefined && body.ok === true) {
    return { terminal: "ignored", orderId, errorMessage: String(body.skipped) };
  }
  if (body.ok === true) {
    return { terminal: "processed", orderId, errorMessage: null };
  }
  const err = body.error != null
    ? String(body.error)
  : body.skipped != null
    ? String(body.skipped)
  : `http_${res.status}`;
  return { terminal: "error", orderId, errorMessage: err };
}

async function respondWithLedger(
  admin: AdminClient,
  stripeEventId: string,
  res: Response,
  orderIdHint?: string | null,
): Promise<Response> {
  const { terminal, orderId, errorMessage } = await classifyHandlerResponse(
    res,
    orderIdHint,
  );
  await updateWebhookLedger(admin, stripeEventId, {
    process_status: terminal,
    order_id: orderId,
    error_message: terminal === "error" ? errorMessage : null,
  });
  return res;
}

function hintOrderIdFromEvent(event: Stripe.Event): string | null {
  const obj = event.data.object as {
    metadata?: { order_id?: string; tip_id?: string };
  };
  const oid = String(obj?.metadata?.order_id ?? "").trim();
  return oid || null;
}

/** A2-310.2: include cancelado* so settle http_500 after cancel does not
 *  stick forever as ledger error (historical ×6). Money-safe terminals only. */
const LIQUIDATED_ORDER = new Set([
  "pago",
  "enviado",
  "entregue",
  "concluido",
  "concluído",
  "cancelado",
  "cancelado_reembolsado",
  "cancelled",
]);

async function handlePaymentIntentSucceeded(
  supabaseUrl: string,
  serviceRoleKey: string,
  admin: AdminClient,
  event: Stripe.Event,
  stripe: Stripe,
): Promise<Response> {
  const pi = event.data.object as Stripe.PaymentIntent;
  const piId = (pi.id ?? "").trim();
  let orderId = String(pi.metadata?.order_id ?? "").trim();

  if (!orderId && piId) {
    const { data } = await admin
      .from("orders")
      .select("id, status, stripe_checkout_session_id")
      .eq("stripe_payment_intent_id", piId)
      .order("created_at", { ascending: false })
      .limit(1)
      .maybeSingle();
    if (data?.id) {
      orderId = data.id as string;
    }
  }

  if (orderId) {
    const { data: ord } = await admin
      .from("orders")
      .select("status, stripe_checkout_session_id")
      .eq("id", orderId)
      .maybeSingle();
    const st = String(ord?.status ?? "").toLowerCase();
    if (LIQUIDATED_ORDER.has(st)) {
      return json({
        ok: true,
        ignored: "payment_intent_order_already_liquidated",
        order_id: orderId,
      });
    }
    const csId = String(ord?.stripe_checkout_session_id ?? "").trim();
    if (csId) {
      let session: Stripe.Checkout.Session;
      try {
        session = await stripe.checkout.sessions.retrieve(csId);
      } catch (retrieveErr) {
        console.warn(
          "payment_intent.succeeded cs retrieve failed",
          csId,
          retrieveErr,
        );
        return json({
          ok: true,
          ignored: "payment_intent_cs_retrieve_failed",
          order_id: orderId,
          checkout_session_id: csId,
        });
      }
      if (session.payment_status !== "paid") {
        return json({
          ok: true,
          ignored: "payment_intent_ahead_of_checkout_session",
          order_id: orderId,
          checkout_session_id: csId,
          payment_status: session.payment_status,
        });
      }
      const synthetic = {
        ...event,
        type: "checkout.session.completed",
        data: { ...event.data, object: session },
      } as Stripe.Event;
      return await handleCheckoutSettle(supabaseUrl, serviceRoleKey, synthetic);
    }
  }

  return json({
    ok: true,
    ignored: event.type,
    order_id: orderId || null,
    payment_intent_id: piId || null,
  });
}

type DisputeOrderLink = {
  orderId: string;
  sellerId: string | null;
  amountPaidCents: number | null;
};

/** F-275B-001 — all bag lines sharing PI/charge (not limit 1).
 * DE-312-20: optional piOverride (e.g. charge→PI retrieve) + checkout_events fallback.
 */
async function resolveOrdersForDispute(
  admin: AdminClient,
  dispute: Stripe.Dispute,
  piOverride: string | null = null,
): Promise<DisputeOrderLink[]> {
  const pi = piOverride ??
    (typeof dispute.payment_intent === "string"
      ? dispute.payment_intent
      : dispute.payment_intent?.id ?? null);
  const charge = typeof dispute.charge === "string"
    ? dispute.charge
    : dispute.charge?.id ?? null;

  const seen = new Set<string>();
  const links: DisputeOrderLink[] = [];
  const ingest = (
    row: {
      id: string;
      seller_id?: string | null;
      amount_paid_cents?: number | null;
    },
  ) => {
    const id = String(row.id ?? "").trim();
    if (!id || seen.has(id)) return;
    seen.add(id);
    const paid = row.amount_paid_cents;
    links.push({
      orderId: id,
      sellerId: row.seller_id ? String(row.seller_id) : null,
      amountPaidCents: paid != null && Number.isFinite(Number(paid))
        ? Math.round(Number(paid))
        : null,
    });
  };

  if (pi) {
    const { data } = await admin
      .from("orders")
      .select("id,seller_id,amount_paid_cents")
      .eq("stripe_payment_intent_id", pi)
      .order("created_at", { ascending: true });
    for (const row of data ?? []) {
      ingest(row as { id: string; seller_id?: string | null; amount_paid_cents?: number | null });
    }
  }
  // C1-298.1: orders NÃO tem stripe_charge_id — não consultar coluna inexistente.
  // Fallback: eventos de checkout cujo detail/session referencia o PI ou charge.
  if (links.length === 0 && (pi || charge)) {
    const needles = [pi, charge].filter((x): x is string => !!x && x.length > 3);
    const { data: evRows } = await admin
      .from("stripe_checkout_events")
      .select("order_id,detail,session_id")
      .not("order_id", "is", null)
      .order("created_at", { ascending: false })
      .limit(80);
    const orderIds = new Set<string>();
    for (const row of evRows ?? []) {
      const oid = String((row as { order_id?: string }).order_id ?? "").trim();
      if (!oid) continue;
      const detailRaw = (row as { detail?: unknown }).detail;
      const blob = typeof detailRaw === "string"
        ? detailRaw
        : JSON.stringify(detailRaw ?? {});
      const session = String((row as { session_id?: string }).session_id ?? "");
      if (needles.some((n) => blob.includes(n) || session.includes(n))) {
        orderIds.add(oid);
      }
    }
    for (const oid of orderIds) {
      const { data: ord } = await admin
        .from("orders")
        .select("id,seller_id,amount_paid_cents")
        .eq("id", oid)
        .maybeSingle();
      if (ord) {
        ingest(ord as {
          id: string;
          seller_id?: string | null;
          amount_paid_cents?: number | null;
        });
      }
    }
  }
  return links;
}

/** DE-312-20: when dispute.payment_intent is absent, recover PI from charge (Stripe TEST/LIVE by event mode). */
async function resolvePaymentIntentForDispute(
  stripe: Stripe,
  dispute: Stripe.Dispute,
): Promise<string | null> {
  const direct = typeof dispute.payment_intent === "string"
    ? dispute.payment_intent
    : dispute.payment_intent?.id ?? null;
  if (direct) return direct;
  const chargeId = typeof dispute.charge === "string"
    ? dispute.charge
    : dispute.charge?.id ?? null;
  if (!chargeId) return null;
  try {
    const ch = await stripe.charges.retrieve(chargeId);
    const pi = typeof ch.payment_intent === "string"
      ? ch.payment_intent
      : ch.payment_intent?.id ?? null;
    return pi;
  } catch (err) {
    console.warn("stripe-webhook dispute charge→PI retrieve failed", chargeId, err);
    return null;
  }
}

function apportionCentsAcrossLines(
  totalCents: number,
  links: DisputeOrderLink[],
): Map<string, number> {
  const out = new Map<string, number>();
  if (totalCents <= 0 || links.length === 0) return out;
  if (links.length === 1) {
    out.set(links[0].orderId, totalCents);
    return out;
  }
  const weighted = links.every(
    (l) => l.amountPaidCents != null && (l.amountPaidCents ?? 0) > 0,
  );
  let weightSum = 0;
  if (weighted) {
    for (const l of links) weightSum += l.amountPaidCents as number;
  } else {
    weightSum = links.length;
  }
  let allocated = 0;
  for (let i = 0; i < links.length; i++) {
    const id = links[i].orderId;
    if (i === links.length - 1) {
      out.set(id, Math.max(0, totalCents - allocated));
      continue;
    }
    const w = weighted
      ? (links[i].amountPaidCents as number)
      : 1;
    const share = Math.floor((totalCents * w) / weightSum);
    out.set(id, share);
    allocated += share;
  }
  return out;
}

/** Multi-seller: seller paid share of dispute, then split within seller lines. */
function apportionDisputeAcrossOrders(
  totalCents: number,
  links: DisputeOrderLink[],
): Map<string, number> {
  if (links.length <= 1) {
    return apportionCentsAcrossLines(totalCents, links);
  }
  const bySeller = new Map<string, DisputeOrderLink[]>();
  for (const l of links) {
    const sid = l.sellerId ?? `__none__:${l.orderId}`;
    const arr = bySeller.get(sid) ?? [];
    arr.push(l);
    bySeller.set(sid, arr);
  }
  if (bySeller.size <= 1) {
    return apportionCentsAcrossLines(totalCents, links);
  }
  const sellerBuckets: {
    key: string;
    orders: DisputeOrderLink[];
    weight: number;
  }[] = [];
  for (const [key, orders] of bySeller) {
    const paidSum = orders.reduce(
      (s, o) => s + (o.amountPaidCents != null && o.amountPaidCents > 0
        ? o.amountPaidCents
        : 0),
      0,
    );
    const weight = paidSum > 0 ? paidSum : orders.length;
    sellerBuckets.push({ key, orders, weight });
  }
  let sellerWeightSum = 0;
  for (const b of sellerBuckets) sellerWeightSum += b.weight;
  const result = new Map<string, number>();
  let sellerAllocated = 0;
  for (let si = 0; si < sellerBuckets.length; si++) {
    const { orders, weight } = sellerBuckets[si];
    const sellerSlice = si === sellerBuckets.length - 1
      ? Math.max(0, totalCents - sellerAllocated)
      : Math.floor((totalCents * weight) / sellerWeightSum);
    sellerAllocated += sellerSlice;
    const inner = apportionCentsAcrossLines(sellerSlice, orders);
    for (const [oid, cents] of inner) result.set(oid, cents);
  }
  return result;
}

async function recordFleaberCommissionOnLiquidateWithAlert(
  admin: AdminClient,
  orderId: string,
  context: string,
): Promise<boolean> {
  const id = (orderId ?? "").trim();
  if (!id) return false;
  const attempt = async (): Promise<boolean> => {
    const { data, error } = await admin.rpc(
      "batata_record_fleaber_commission_on_liquidate",
      { p_order_id: id },
    );
    if (error) {
      console.error(`commission_rpc_error ${context}`, error);
      return false;
    }
    if (data === true) return true;
    const { data: existing } = await admin
      .from("fleaber_commissions")
      .select("id")
      .eq("order_id", id)
      .eq("source", "protection_fee")
      .maybeSingle();
    return Boolean(existing?.id);
  };
  let ok = await attempt();
  if (!ok) ok = await attempt();
  if (!ok) {
    const payload = {
      order_id: id,
      context,
      mission: "276B",
      ts: new Date().toISOString(),
    };
    try {
      await admin.from("app_logs").insert({
        category: "commission_liquidate_fail",
        error_message: `commission RPC false after retry: ${context}`,
        device_info: payload,
      });
    } catch (logErr) {
      console.error("commission app_logs insert failed", logErr);
    }
    try {
      await admin.from("stripe_checkout_events").insert({
        session_id: `commission_fail:${id}`,
        order_id: id,
        event: "ops.commission_liquidate_fail",
        detail: JSON.stringify(payload),
      });
    } catch (_) { /* soft */ }
  }
  return ok;
}

async function handleAccountUpdated(
  admin: AdminClient,
  event: Stripe.Event,
): Promise<Response> {
  const account = event.data.object as Stripe.Account;
  const accountId = (account.id ?? "").trim();
  const fleaberUserId = String(account.metadata?.fleaber_user_id ?? "").trim();
  if (!accountId || !fleaberUserId) {
    return json({ ok: true, skipped: "account_missing_fleaber_user" });
  }
  const transfers = account.capabilities?.transfers;
  const transfersStatus = typeof transfers === "string"
    ? transfers
    : (transfers as { status?: string } | undefined)?.status ?? null;
  const { data, error } = await admin.rpc("batata_sync_stripe_connect_account", {
    p_user_id: fleaberUserId,
    p_stripe_account_id: accountId,
    p_details_submitted: account.details_submitted === true,
    p_transfers_status: transfersStatus,
    p_charges_enabled: account.charges_enabled === true,
    p_payouts_enabled: account.payouts_enabled === true,
    p_stripe_event_id: event.id,
  });
  if (error) {
    console.error("stripe-webhook account.updated sync failed", error);
    return json({ ok: false, error: "connect_sync_failed" }, 500);
  }
  return json({ ok: true, account_updated: true, sync: data });
}

async function handleTransferFailed(
  admin: AdminClient,
  event: Stripe.Event,
): Promise<Response> {
  const transfer = event.data.object as Stripe.Transfer;
  const transferId = (transfer.id ?? "").trim();
  if (!transferId) {
    return json({ ok: true, skipped: "no_transfer_id" });
  }
  const { data, error } = await admin.rpc(
    "batata_wallet_payout_fail_by_transfer_id",
    {
      p_stripe_transfer_id: transferId,
      p_stripe_event_id: event.id,
    },
  );
  if (error) {
    console.error("stripe-webhook transfer fail reconcile", error);
    return json({ ok: false, error: "transfer_fail_reconcile" }, 500);
  }
  return json({
    ok: true,
    transfer_event: event.type,
    reconcile: data,
  });
}

async function applyDisputeFreezeAllOrders(
  admin: AdminClient,
  event: Stripe.Event,
  dispute: Stripe.Dispute,
  links: DisputeOrderLink[],
  amountCents: number,
  status: string,
  reason: string | null,
  chargeId: string | null,
  piId: string | null,
  evidenceDue: string | null,
): Promise<{ ok: boolean; results: unknown[]; orderIds: string[]; error?: string }> {
  const disputeId = (dispute.id ?? "").trim();
  const shares = apportionDisputeAcrossOrders(amountCents, links);
  const results: unknown[] = [];
  const freezeBySeller = new Map<string, number>();

  for (const link of links) {
    const lineCents = shares.get(link.orderId) ?? 0;
    const sid = link.sellerId ?? "";
    let rpcAmount = lineCents;
    if (sid) {
      const sellerTotal = [...shares.entries()].filter(([oid]) => {
        const l = links.find((x) => x.orderId === oid);
        return l?.sellerId === sid;
      }).reduce((s, [, c]) => s + c, 0);
      if (!freezeBySeller.has(sid)) {
        freezeBySeller.set(sid, sellerTotal);
        rpcAmount = sellerTotal;
      }
    }
    const { data, error } = await admin.rpc("batata_apply_stripe_dispute_freeze", {
      p_stripe_dispute_id: disputeId,
      p_order_id: link.orderId,
      p_seller_id: link.sellerId,
      p_amount_cents: rpcAmount,
      p_status: status,
      p_reason: reason,
      p_charge_id: chargeId,
      p_payment_intent_id: piId,
      p_stripe_event_id: `${event.id}:ord:${link.orderId}`,
      p_evidence_due_by: evidenceDue,
      p_raw: {
        status,
        reason,
        event_type: event.type,
        line_amount_cents: lineCents,
        bag_orders: links.length,
        network_reason_code: (dispute as { network_reason_code?: string })
          .network_reason_code ?? null,
      },
    });
    if (error) {
      console.error(
        `stripe-webhook dispute freeze failed order=${link.orderId}`,
        error,
      );
      return {
        ok: false,
        results,
        orderIds: links.map((l) => l.orderId),
        error: "dispute_freeze_failed",
      };
    }
    results.push(data);
  }
  return { ok: true, results, orderIds: links.map((l) => l.orderId) };
}

async function handleDisputeEvent(
  admin: AdminClient,
  stripe: Stripe,
  event: Stripe.Event,
): Promise<Response> {
  const dispute = event.data.object as Stripe.Dispute;
  const disputeId = (dispute.id ?? "").trim();
  if (!disputeId) {
    return json({ ok: true, skipped: "no_dispute_id" });
  }

  // DE-312-20: enrich PI from charge when dispute payload omits payment_intent.
  const piId = await resolvePaymentIntentForDispute(stripe, dispute);
  const links = await resolveOrdersForDispute(admin, dispute, piId);
  const primary = links[0] ?? { orderId: null, sellerId: null, amountPaidCents: null };
  const orderId = primary.orderId;
  const sellerId = primary.sellerId;
  const amountCents = typeof dispute.amount === "number" ? dispute.amount : 0;
  const status = String(dispute.status ?? "needs_response");
  const reason = dispute.reason ? String(dispute.reason) : null;
  const chargeId = typeof dispute.charge === "string"
    ? dispute.charge
    : dispute.charge?.id ?? null;
  const evidenceDue = dispute.evidence_details?.due_by
    ? new Date(dispute.evidence_details.due_by * 1000).toISOString()
    : null;

  const isTerminal = event.type === "charge.dispute.closed" ||
    ["won", "lost", "warning_closed", "charge_refunded"].includes(status);

  if (isTerminal && (status === "won" || status === "warning_closed" ||
    status === "lost" || status === "charge_refunded")) {
    const { data: releaseData, error: releaseErr } = await admin.rpc(
      "batata_release_stripe_dispute_freeze",
      {
        p_stripe_dispute_id: disputeId,
        p_final_status: status,
        p_stripe_event_id: event.id,
      },
    );
    if (releaseErr) {
      console.error("stripe-webhook dispute release failed", releaseErr);
      return json({ ok: false, error: "dispute_release_failed" }, 500);
    }
    // Se closed sem row prévia (missed created), ainda assim regista freeze=0 via apply
    if (!releaseData || (releaseData as { error?: string }).error === "not_found") {
      if (links.length > 0) {
        const applied = await applyDisputeFreezeAllOrders(
          admin,
          event,
          dispute,
          links,
          amountCents,
          status,
          reason,
          chargeId,
          piId,
          evidenceDue,
        );
        if (!applied.ok) {
          console.error("stripe-webhook dispute late-register failed", applied.error);
          return json({ ok: false, error: "dispute_register_failed" }, 500);
        }
      } else {
        const { error: freezeErr } = await admin.rpc(
          "batata_apply_stripe_dispute_freeze",
          {
            p_stripe_dispute_id: disputeId,
            p_order_id: orderId,
            p_seller_id: sellerId,
            p_amount_cents: amountCents,
            p_status: status,
            p_reason: reason,
            p_charge_id: chargeId,
            p_payment_intent_id: piId,
            p_stripe_event_id: event.id,
            p_evidence_due_by: evidenceDue,
            p_raw: {
              status,
              reason,
              event_type: event.type,
            },
          },
        );
        if (freezeErr) {
          console.error("stripe-webhook dispute late-register failed", freezeErr);
          return json({ ok: false, error: "dispute_register_failed" }, 500);
        }
      }
      await admin.rpc("batata_release_stripe_dispute_freeze", {
        p_stripe_dispute_id: disputeId,
        p_final_status: status,
        p_stripe_event_id: `${event.id}:close`,
      });
    } else if (links.length > 1) {
      await applyDisputeFreezeAllOrders(
        admin,
        event,
        dispute,
        links,
        amountCents,
        status,
        reason,
        chargeId,
        piId,
        evidenceDue,
      );
    }
    try {
      await admin.from("stripe_checkout_events").insert({
        session_id: disputeId,
        order_id: orderId,
        event: `webhook.${event.type}`,
        detail: JSON.stringify({
          stripe_event_id: event.id,
          status,
          amount_cents: amountCents,
          seller_id: sellerId,
          order_ids: links.map((l) => l.orderId),
        }),
      });
    } catch (_) { /* soft */ }
    return json({
      ok: true,
      dispute_id: disputeId,
      handled: "closed",
      status,
      order_id: orderId,
      order_ids: links.map((l) => l.orderId),
    });
  }

  if (links.length === 0) {
    const { data, error } = await admin.rpc("batata_apply_stripe_dispute_freeze", {
      p_stripe_dispute_id: disputeId,
      p_order_id: null,
      p_seller_id: null,
      p_amount_cents: amountCents,
      p_status: status,
      p_reason: reason,
      p_charge_id: chargeId,
      p_payment_intent_id: piId,
      p_stripe_event_id: event.id,
      p_evidence_due_by: evidenceDue,
      p_raw: {
        status,
        reason,
        event_type: event.type,
        network_reason_code: (dispute as { network_reason_code?: string })
          .network_reason_code ?? null,
      },
    });
    if (error) {
      console.error("stripe-webhook dispute freeze failed", error);
      return json({ ok: false, error: "dispute_freeze_failed" }, 500);
    }
    return json({
      ok: true,
      dispute_id: disputeId,
      handled: "freeze",
      status,
      order_id: null,
      result: data,
    });
  }

  const applied = await applyDisputeFreezeAllOrders(
    admin,
    event,
    dispute,
    links,
    amountCents,
    status,
    reason,
    chargeId,
    piId,
    evidenceDue,
  );
  if (!applied.ok) {
    return json({ ok: false, error: applied.error ?? "dispute_freeze_failed" }, 500);
  }

  try {
    await admin.from("stripe_checkout_events").insert({
      session_id: disputeId,
      order_id: orderId,
      event: `webhook.${event.type}`,
      detail: JSON.stringify({
        stripe_event_id: event.id,
        status,
        amount_cents: amountCents,
        seller_id: sellerId,
        order_ids: applied.orderIds,
        freeze: applied.results,
      }),
    });
  } catch (_) { /* soft */ }

  const notifySeller = links.map((l) => l.sellerId).find(Boolean) ?? sellerId;
  const notifyOrder = orderId;

  // Notificação seller (best-effort; não duplica E1–E3)
  if (notifySeller && event.type === "charge.dispute.created") {
    try {
      const { data: nid } = await admin.rpc("batata_emit_user_notification", {
        p_recipient_id: notifySeller,
        p_kind: "stripe_dispute_opened",
        p_title: "Contestação bancária na tua venda",
        p_body:
          "Foi aberta uma disputa Stripe sobre uma venda. O valor contestado ficou retido na carteira. Responde com provas na área da encomenda.",
        p_chat_id: null,
        p_product_id: null,
        p_offer_id: null,
        p_actor_id: null,
        p_dedupe_key: `stripe_dispute:${disputeId}:created`,
        p_order_id: notifyOrder,
      });
      if (nid) {
        const supabaseUrl = (Deno.env.get("SUPABASE_URL") ?? "").replace(/\/$/, "");
        const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
        fetch(`${supabaseUrl}/functions/v1/notify-dispatch`, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${serviceRoleKey}`,
            apikey: serviceRoleKey,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({ notification_id: nid }),
        }).catch(() => {});
      }
    } catch (notifyErr) {
      console.warn("stripe-webhook dispute notify soft-fail", notifyErr);
    }
  }

  return json({
    ok: true,
    dispute_id: disputeId,
    handled: "freeze",
    status,
    order_id: notifyOrder,
    order_ids: applied.orderIds,
    result: applied.results,
  });
}

async function handleCheckoutSettle(
  supabaseUrl: string,
  serviceRoleKey: string,
  event: Stripe.Event,
): Promise<Response> {
  const session = event.data.object as Stripe.Checkout.Session;
  const sessionId = (session.id ?? "").trim();
  if (!sessionId) {
    return json({ ok: true, skipped: "no_session_id" });
  }

  if (session.payment_status !== "paid") {
    return json({
      ok: true,
      skipped: "not_paid",
      payment_status: session.payment_status,
    });
  }

  const isTip = (session.metadata?.purpose ?? "").trim() === "live_tip";
  const edgeName = isTip ? "create-live-tip-checkout" : "create-payment-intent";
  const settleUrl =
    `${supabaseUrl}/functions/v1/${edgeName}` +
    `?checkout_return=success&session_id=${encodeURIComponent(sessionId)}`;

  let settleStatus = 0;
  let settleOk = false;
  try {
    const settleRes = await fetch(settleUrl, {
      method: "GET",
      headers: {
        Authorization: `Bearer ${serviceRoleKey}`,
        apikey: serviceRoleKey,
      },
      redirect: "manual",
    });
    settleStatus = settleRes.status;
    settleOk = settleStatus === 200 || settleStatus === 303;
    if (!settleOk && settleStatus === 429) {
      const orderId = session.metadata?.order_id ?? "";
      if (orderId) {
        try {
          const adminCheck = createClient(supabaseUrl, serviceRoleKey, {
            auth: { persistSession: false },
          });
          const { data: ord } = await adminCheck
            .from("orders")
            .select("status")
            .eq("id", orderId)
            .maybeSingle();
          const st = String(ord?.status ?? "").toLowerCase();
          if (
            st === "pago" ||
            st === "enviado" ||
            st === "entregue" ||
            st === "concluido" ||
            st === "concluído" ||
            st === "cancelado" ||
            st === "cancelado_reembolsado" ||
            st === "cancelled"
          ) {
            settleOk = true;
          }
        } catch (_) { /* retry */ }
      }
    }
  } catch (e) {
    console.error("stripe-webhook settle fetch failed", e);
    settleOk = false;
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false },
  });

  // Stamp canal C2C/B2C após settle (idempotente)
  const orderIdStamp = (session.metadata?.order_id ?? "").trim();
  if (settleOk && orderIdStamp && !isTip) {
    try {
      await admin.rpc("batata_stamp_order_commerce_channel", {
        p_order_id: orderIdStamp,
      });
    } catch (stampErr) {
      console.warn("stripe-webhook stamp commerce soft-fail", stampErr);
    }
    const commOk = await recordFleaberCommissionOnLiquidateWithAlert(
      admin,
      orderIdStamp,
      "stripe-webhook.post_settle",
    );
    if (!commOk) {
      console.error(
        "stripe-webhook commission required but failed",
        orderIdStamp,
      );
    }
  }

  try {
    await admin.from("stripe_checkout_events").insert({
      session_id: sessionId,
      order_id: session.metadata?.order_id ?? null,
      event: "webhook.checkout.session.settled",
      detail: JSON.stringify({
        stripe_event_id: event.id,
        stripe_event_type: event.type,
        settle_http_status: settleStatus,
        settle_ok: settleOk,
        purpose: isTip ? "live_tip" : "checkout",
        tip_id: session.metadata?.tip_id ?? null,
        bag: session.metadata?.bag_checkout === "true",
      }),
    });
  } catch (logErr) {
    console.warn("stripe-webhook event log failed", logErr);
  }

  // ZIP 149.1: settle 5xx no replay mas encomendas já liquidadas → OK idempotente
  if (!settleOk && !isTip) {
    try {
      const bagCsv = String(session.metadata?.bag_order_ids ?? "").trim();
      const ids: string[] = [];
      if (bagCsv.length > 0) {
        for (const raw of bagCsv.split(",")) {
          const s = raw.trim();
          if (!s) continue;
          // Compact UUID (sem hífens) → hífenado
          if (/^[0-9a-fA-F]{32}$/.test(s)) {
            ids.push(
              `${s.slice(0, 8)}-${s.slice(8, 12)}-${s.slice(12, 16)}-${s.slice(16, 20)}-${s.slice(20)}`,
            );
          } else {
            ids.push(s);
          }
        }
      } else if (orderIdStamp) {
        ids.push(orderIdStamp);
      }
      if (ids.length > 0) {
        const { data: rows } = await admin
          .from("orders")
          .select("id, status")
          .in("id", ids);
        // A2-310.2: cancelado* = settle already N/A (refund path owns money).
        const liquidated = new Set([
          "pago",
          "enviado",
          "entregue",
          "concluido",
          "concluído",
          "cancelado",
          "cancelado_reembolsado",
          "cancelled",
        ]);
        if (
          (rows ?? []).length === ids.length &&
          (rows ?? []).every((r) =>
            liquidated.has(String(r.status ?? "").toLowerCase())
          )
        ) {
          settleOk = true;
          try {
            await admin.from("stripe_checkout_events").insert({
              session_id: sessionId,
              order_id: session.metadata?.order_id ?? null,
              event: "webhook.checkout.session.settled_idempotent",
              detail: JSON.stringify({
                stripe_event_id: event.id,
                prior_settle_http_status: settleStatus,
                order_ids: ids,
              }),
            });
          } catch (_) { /* soft */ }
        }
      }
    } catch (idemErr) {
      console.warn("stripe-webhook idempotent check failed", idemErr);
    }
  }

  if (!settleOk) {
    return json({ ok: false, settle_http_status: settleStatus }, 500);
  }

  if (!isTip) {
    try {
      const orderId = (session.metadata?.order_id ?? "").trim();
      if (orderId) {
        const { data: ord } = await admin
          .from("orders")
          .select("id,buyer_id,seller_id")
          .eq("id", orderId)
          .maybeSingle();
        const buyer = ord?.buyer_id as string | undefined;
        const seller = ord?.seller_id as string | undefined;
        const emit = async (
          recipient: string,
          kind: string,
          title: string,
          body: string,
          dedupe: string,
        ) => {
          const { data: nid } = await admin.rpc(
            "batata_emit_user_notification",
            {
              p_recipient_id: recipient,
              p_kind: kind,
              p_title: title,
              p_body: body,
              p_chat_id: null,
              p_product_id: null,
              p_offer_id: null,
              p_actor_id: null,
              p_dedupe_key: dedupe,
              p_order_id: orderId,
            },
          );
          if (nid) {
            fetch(`${supabaseUrl}/functions/v1/notify-dispatch`, {
              method: "POST",
              headers: {
                Authorization: `Bearer ${serviceRoleKey}`,
                apikey: serviceRoleKey,
                "Content-Type": "application/json",
              },
              body: JSON.stringify({ notification_id: nid }),
            }).catch(() => {});
          }
        };
        if (buyer) {
          await emit(
            buyer,
            "order_paid_buyer",
            "Já está! A tua compra na Fleaber foi confirmada",
            "O pagamento da tua compra foi confirmado.",
            `order_paid:${orderId}:buyer`,
          );
        }
        if (seller) {
          await emit(
            seller,
            "order_paid_seller",
            "🎉 Parabéns! Fizeste uma venda na Fleaber!",
            "Parabéns — o pagamento desta venda já está confirmado.",
            `order_paid:${orderId}:seller`,
          );
        }
      }
    } catch (notifyErr) {
      console.warn("stripe-webhook notify soft-fail", notifyErr);
    }
  }

  return json({
    ok: true,
    session_id: sessionId,
    settle_http_status: settleStatus,
    purpose: isTip ? "live_tip" : "checkout",
  });
}

/**
 * F-A2-2953-002 (296) — charge.refunded / refund.updated.
 * Refund feito fora da Fleaber (Dashboard) ou crash pós-Stripe: reconcilia order
 * via o MESMO finalize RPC do refund-order (prova verified_op + finalize).
 * Idempotente (RPC idempotente; stripe_refund_id igual → no-op).
 * Não substitui o refund seller-only na UI — é só reconciliação secundária.
 */
type RefundOutcome = {
  refund_id: string;
  order_id: string | null;
  result: "finalized" | "idempotent" | "skipped" | "error";
  detail?: string;
};

async function reconcileStripeRefund(
  admin: AdminClient,
  event: Stripe.Event,
  refund: Stripe.Refund,
): Promise<RefundOutcome> {
  const refundId = String(refund.id ?? "").trim();
  const base = { refund_id: refundId, order_id: null as string | null };
  if (!refundId.startsWith("re_")) {
    return { ...base, result: "skipped", detail: "invalid_refund_id" };
  }
  if (String(refund.status ?? "").toLowerCase() !== "succeeded") {
    return { ...base, result: "skipped", detail: `refund_status_${refund.status}` };
  }
  const amountCents = Number(refund.amount ?? 0);
  if (!(amountCents > 0)) {
    return { ...base, result: "skipped", detail: "amount_zero" };
  }
  const piId = typeof refund.payment_intent === "string"
    ? refund.payment_intent
    : refund.payment_intent?.id ?? "";

  type OrderRow = {
    id: string;
    status: string | null;
    stripe_refund_id: string | null;
    stripe_payment_intent_id: string | null;
    stripe_checkout_session_id: string | null;
    amount_paid_cents: number | null;
    ops_stripe_mode: string | null;
  };
  const cols =
    "id, status, stripe_refund_id, stripe_payment_intent_id, stripe_checkout_session_id, amount_paid_cents, ops_stripe_mode";

  let order: OrderRow | null = null;
  const metaOrderId = String(refund.metadata?.fleaber_order_id ?? "").trim();
  if (metaOrderId) {
    const { data } = await admin.from("orders").select(cols)
      .eq("id", metaOrderId).maybeSingle();
    order = (data as OrderRow | null) ?? null;
  }
  if (!order) {
    // Refund já selado numa order (refund-order gravou stripe_refund_id cedo).
    const { data: byRefund } = await admin.from("orders").select(cols)
      .eq("stripe_refund_id", refundId).limit(1).maybeSingle();
    order = (byRefund as OrderRow | null) ?? null;
  }
  if (!order && piId) {
    // Sem metadata (ex.: Dashboard): só se o PI tem UMA order e o refund é total.
    const { data: rows } = await admin.from("orders").select(cols)
      .eq("stripe_payment_intent_id", piId).limit(5);
    const list = (rows ?? []) as OrderRow[];
    if (list.length === 1) {
      const paid = Number(list[0]!.amount_paid_cents ?? 0);
      if (paid > 0 && amountCents < paid) {
        return { ...base, order_id: list[0]!.id, result: "skipped", detail: "partial_refund_no_metadata" };
      }
      order = list[0]!;
    } else if (list.length > 1) {
      return { ...base, result: "skipped", detail: "bag_pi_ambiguous_no_metadata" };
    }
  }
  if (!order) {
    return { ...base, result: "skipped", detail: "order_not_found" };
  }
  base.order_id = order.id;

  const gate = webhookLivemodeAllowed(
    event.livemode === true,
    normalizeStripeMode(order.ops_stripe_mode),
  );
  if (!gate.ok) {
    return { ...base, result: "skipped", detail: `livemode_gate:${gate.error}` };
  }

  const orderPi = String(order.stripe_payment_intent_id ?? "").trim();
  if (piId && orderPi && piId !== orderPi) {
    return { ...base, result: "skipped", detail: "payment_intent_mismatch" };
  }
  const sealed = String(order.stripe_refund_id ?? "").trim();
  if (sealed && sealed !== refundId) {
    return { ...base, result: "skipped", detail: "order_has_other_refund_id" };
  }

  const { error: verifyErr } = await admin.rpc("batata_stripe_record_verified_op", {
    p_op_kind: "refund",
    p_stripe_object_id: refundId,
    p_order_id: order.id,
    p_amount_cents: amountCents,
    p_source: "edge_stripe_api",
    p_stripe_livemode: event.livemode === true,
    p_payload: {
      payment_intent_id: piId || null,
      stripe_event_id: event.id,
      via: "stripe-webhook",
    },
  });
  if (verifyErr) {
    console.error("stripe-webhook refund verified_op", verifyErr);
    return { ...base, result: "error", detail: verifyErr.message };
  }

  const { data: fin, error: finErr } = await admin.rpc(
    "batata_finalize_stripe_order_refund",
    {
      p_order_id: order.id,
      p_refund_id: refundId,
      p_payment_intent_id: piId || null,
      p_session_id: order.stripe_checkout_session_id || null,
      p_amount_cents: amountCents,
    },
  );
  if (finErr) {
    console.error("stripe-webhook refund finalize", finErr);
    return { ...base, result: "error", detail: finErr.message };
  }
  const row = (fin ?? {}) as Record<string, unknown>;
  if (row.ok !== true) {
    return { ...base, result: "error", detail: String(row.error ?? "finalize_failed") };
  }
  try {
    await admin.rpc("batata_mark_consumer_withdrawal_refunded", {
      p_order_id: order.id,
    });
  } catch (_) { /* soft */ }
  return {
    ...base,
    result: row.idempotent === true ? "idempotent" : "finalized",
  };
}

async function handleRefundEvent(
  admin: AdminClient,
  stripe: Stripe,
  event: Stripe.Event,
): Promise<Response> {
  let refunds: Stripe.Refund[] = [];
  if (event.type === "charge.refunded") {
    const charge = event.data.object as Stripe.Charge;
    const chargeId = String(charge.id ?? "").trim();
    if (!chargeId) {
      return json({ ok: true, ignored: "charge_refunded_no_charge_id" });
    }
    try {
      const listed = await stripe.refunds.list({ charge: chargeId, limit: 100 });
      refunds = listed.data;
    } catch (e) {
      console.error("stripe-webhook refunds.list failed", chargeId, e);
      return json({ ok: false, error: "refunds_list_failed" }, 500);
    }
  } else {
    refunds = [event.data.object as Stripe.Refund];
  }
  if (refunds.length === 0) {
    return json({ ok: true, ignored: `${event.type}_no_refunds` });
  }

  const outcomes: RefundOutcome[] = [];
  for (const r of refunds) {
    outcomes.push(await reconcileStripeRefund(admin, event, r));
  }
  const failed = outcomes.filter((o) => o.result === "error");
  if (failed.length > 0) {
    // 5xx → Stripe reenvia; ledger fica "error" e replay re-executa (idempotente).
    return json({
      ok: false,
      error: "refund_reconcile_failed",
      outcomes,
    }, 500);
  }
  const done = outcomes.filter((o) =>
    o.result === "finalized" || o.result === "idempotent"
  );
  if (done.length === 0) {
    return json({
      ok: true,
      ignored: `${event.type}_no_matching_order`,
      outcomes,
    });
  }
  return json({
    ok: true,
    refund_reconciled: true,
    order_id: done[0]!.order_id,
    outcomes,
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: { "Access-Control-Allow-Origin": "*" } });
  }
  if (req.method !== "POST") {
    return json({ ok: false, error: "method_not_allowed" }, 405);
  }

  const supabaseUrl = (Deno.env.get("SUPABASE_URL") ?? "").replace(/\/$/, "");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

  if (!supabaseUrl || !serviceRoleKey) {
    console.error("stripe-webhook missing Supabase config");
    return json({ ok: false, error: "config" }, 500);
  }

  const verifySecrets = listStripeWebhookSecretsForVerify();
  if (verifySecrets.length === 0) {
    console.error("stripe-webhook missing webhook secrets (TEST/LIVE)");
    return json({ ok: false, error: "config" }, 500);
  }

  const signature = req.headers.get("stripe-signature");
  if (!signature) {
    return json({ ok: false, error: "missing_signature" }, 400);
  }

  const rawBody = await req.text();
  const cryptoProvider = Stripe.createSubtleCryptoProvider();
  // Cliente só para constructEvent — a chave API é escolhida após livemode.
  // Só para constructEventAsync (não chama a API Stripe com esta chave).
  const stripeProbe = new Stripe(
    "sk_test_00000000000000000000000000000000",
    {
      apiVersion: "2024-06-20",
      httpClient: Stripe.createFetchHttpClient(),
    },
  );

  let event: Stripe.Event | null = null;
  let matchedSource = "";
  for (const cand of verifySecrets) {
    try {
      event = await stripeProbe.webhooks.constructEventAsync(
        rawBody,
        signature,
        cand.secret,
        undefined,
        cryptoProvider,
      );
      matchedSource = cand.source;
      break;
    } catch {
      // tenta o próximo secret (TEST vs LIVE)
    }
  }
  if (!event) {
    console.error("stripe-webhook signature failed all secrets");
    return json({ ok: false, error: "invalid_signature" }, 400);
  }

  const eventMode = event.livemode === true ? "live" : "test";
  const stripeResolved = resolveStripeSecretForMode(eventMode);
  if (!stripeResolved.ok || !stripeResolved.key) {
    console.error(
      "stripe-webhook blocked mode",
      eventMode,
      stripeResolved.error,
      matchedSource,
    );
    return json({
      ok: false,
      error: stripeResolved.error ?? "stripe_mode_blocked",
      event_mode: eventMode,
    }, 403);
  }

  const stripe = new Stripe(stripeResolved.key, {
    apiVersion: "2024-06-20",
    httpClient: Stripe.createFetchHttpClient(),
  });

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false },
  });

  // Mission 268.1 / F-273B-P1-001 (274): ledger + terminal status + safe replay.
  let ledgerRowPresent = false;
  {
    const { error: ledgerErr } = await admin.from("stripe_webhook_events").insert({
      stripe_event_id: event.id,
      event_type: event.type,
      livemode: event.livemode === true,
      process_status: "received",
    });
    if (!ledgerErr) {
      ledgerRowPresent = true;
    } else {
      const code = String((ledgerErr as { code?: string }).code ?? "");
      const msg = String(ledgerErr.message ?? "");
      if (code === "23505" || /duplicate|unique/i.test(msg)) {
        const { data: existing } = await admin
          .from("stripe_webhook_events")
          .select("process_status, order_id")
          .eq("stripe_event_id", event.id)
          .maybeSingle();
        ledgerRowPresent = true;
        if (isLedgerTerminalSuccess(existing?.process_status)) {
          return json({
            ok: true,
            duplicate: true,
            ledger_complete: true,
            event_id: event.id,
            process_status: existing?.process_status ?? null,
            order_id: existing?.order_id ?? null,
          });
        }
        // received | error | unknown → continue handler (crash / failed replay).
      } else {
        console.error("stripe-webhook ledger insert failed", ledgerErr);
        // Fail-open on ledger only if table missing mid-rollout; continue settle.
      }
    }
  }

  const finish = async (res: Response): Promise<Response> => {
    if (!ledgerRowPresent) return res;
    return await respondWithLedger(
      admin,
      event.id,
      res,
      hintOrderIdFromEvent(event),
    );
  };

  // Isolamento sticky: se o evento aponta para uma order, livemode ↔ ops_stripe_mode.
  try {
    const obj = event.data.object as {
      metadata?: { order_id?: string };
      id?: string;
    };
    const metaOrderId = String(obj?.metadata?.order_id ?? "").trim();
    let orderId = metaOrderId;
    if (!orderId && typeof obj?.id === "string" && obj.id.startsWith("cs_")) {
      const { data: byCs } = await admin
        .from("orders")
        .select("id, ops_stripe_mode")
        .eq("stripe_checkout_session_id", obj.id)
        .maybeSingle();
      if (byCs?.id) {
        orderId = byCs.id as string;
        const orderMode = normalizeStripeMode(
          (byCs as { ops_stripe_mode?: string }).ops_stripe_mode,
        );
        const gate = webhookLivemodeAllowed(event.livemode === true, orderMode);
        if (!gate.ok) {
          console.error("stripe-webhook livemode/order mismatch", gate.error);
          return await finish(json({ ok: false, error: gate.error }, 403));
        }
      }
    } else if (orderId) {
      const { data: ord } = await admin
        .from("orders")
        .select("ops_stripe_mode")
        .eq("id", orderId)
        .maybeSingle();
      if (ord) {
        const orderMode = normalizeStripeMode(
          (ord as { ops_stripe_mode?: string }).ops_stripe_mode,
        );
        const gate = webhookLivemodeAllowed(event.livemode === true, orderMode);
        if (!gate.ok) {
          console.error("stripe-webhook livemode/order mismatch", gate.error);
          return await finish(json({ ok: false, error: gate.error }, 403));
        }
      }
    }
  } catch (isoErr) {
    console.warn("stripe-webhook isolation check soft-fail", isoErr);
  }

  if (
    event.type === "charge.dispute.created" ||
    event.type === "charge.dispute.updated" ||
    event.type === "charge.dispute.closed"
  ) {
    return await finish(await handleDisputeEvent(admin, stripe, event));
  }

  if (event.type === "account.updated") {
    return await finish(await handleAccountUpdated(admin, event));
  }

  if (
    event.type === "transfer.failed" ||
    event.type === "transfer.reversed" ||
    event.type === "transfer.canceled"
  ) {
    return await finish(await handleTransferFailed(admin, event));
  }

  if (event.type === "charge.refunded" || event.type === "refund.updated") {
    return await finish(await handleRefundEvent(admin, stripe, event));
  }

  if (event.type === "payment_intent.succeeded") {
    return await finish(
      await handlePaymentIntentSucceeded(
        supabaseUrl,
        serviceRoleKey,
        admin,
        event,
        stripe,
      ),
    );
  }

  const handledCheckout = new Set([
    "checkout.session.completed",
    "checkout.session.async_payment_succeeded",
  ]);
  if (!handledCheckout.has(event.type)) {
    return await finish(json({ ok: true, ignored: event.type }));
  }

  // ZIP 140/142 — diferença de portes: NUNCA cair em settle de venda.
  {
    const session = event.data.object as Stripe.Checkout.Session;
    const mode = String(session.metadata?.fleaber_mode ?? "").trim();
    if (mode === "shipping_delta") {
      try {
        const adjId = String(session.metadata?.adjustment_id ?? "").trim();
        const orderId = String(session.metadata?.order_id ?? "").trim();
        const pi = typeof session.payment_intent === "string"
          ? session.payment_intent
          : session.payment_intent?.id ?? "";
        if (!adjId || !pi) {
          return await finish(json({
            ok: false,
            error: "shipping_delta_missing_meta",
          }, 400));
        }
        // Idempotente: RPC mark paid é no-op se já paid.
        const { data: marked, error: markErr } = await admin.rpc(
          "batata_mark_shipping_adjustment_paid",
          {
            p_adjustment_id: adjId,
            p_payment_intent_id: pi,
            p_checkout_session_id: session.id,
          },
        );
        if (markErr) {
          console.error("shipping_delta mark failed", markErr);
          return await finish(json({ ok: false, error: "shipping_delta_mark_failed" }, 500));
        }
        try {
          const buyer = String(session.metadata?.buyer_id ?? "").trim();
          const seller = String(session.metadata?.seller_id ?? "").trim();
          const emit = async (
            recipient: string,
            kind: string,
            title: string,
            body: string,
            dedupe: string,
          ) => {
            const { data: nid } = await admin.rpc(
              "batata_emit_user_notification",
              {
                p_recipient_id: recipient,
                p_kind: kind,
                p_title: title,
                p_body: body,
                p_chat_id: null,
                p_product_id: null,
                p_offer_id: null,
                p_actor_id: null,
                p_dedupe_key: dedupe,
                p_order_id: orderId || null,
              },
            );
            if (nid) {
              fetch(`${supabaseUrl}/functions/v1/notify-dispatch`, {
                method: "POST",
                headers: {
                  Authorization: `Bearer ${serviceRoleKey}`,
                  apikey: serviceRoleKey,
                  "Content-Type": "application/json",
                },
                body: JSON.stringify({ notification_id: nid }),
              }).catch(() => {});
            }
          };
          if (seller) {
            await emit(
              seller,
              "shipping_delta_paid",
              "Diferença de portes paga",
              "O comprador pagou a diferença de portes. Podes preparar o envio.",
              `ship_delta:${orderId}:paid`,
            );
          }
          if (buyer) {
            await emit(
              buyer,
              "shipping_delta_paid",
              "Diferença de portes confirmada",
              "O pagamento da diferença de portes foi confirmado.",
              `ship_delta:${orderId}:paid:buyer`,
            );
          }
        } catch (nerr) {
          console.warn("shipping_delta notify soft-fail", nerr);
        }
        return await finish(json({
          ok: true,
          fleaber_mode: "shipping_delta",
          adjustment_id: adjId,
          marked,
          settled_as_sale: false,
          stock_touched: false,
          wallet_released: false,
          order_paid_emails: false,
          order_id: orderId || null,
        }));
      } catch (deltaErr) {
        console.error("shipping_delta webhook branch", deltaErr);
        // Fail-closed: NUNCA handleCheckoutSettle para shipping_delta.
        return await finish(json({
          ok: false,
          error: "shipping_delta_handler_failed",
          settled_as_sale: false,
        }, 500));
      }
    }
  }

  return await finish(
    await handleCheckoutSettle(supabaseUrl, serviceRoleKey, event),
  );
});
