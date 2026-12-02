/**
 * ZIP230 — payout reconcile: evidência Stripe verificável + list paginado.
 *
 * Stripe SDK em uso (esm.sh stripe@16.12.0): TransfersResource NÃO expõe `.search`.
 * Pesquisa = list paginado até has_more=false. Nunca assumir Search API completa.
 *
 * Binding de rejeição:
 * - NÃO basta copiar dados da tentativa para o objeto de evidência.
 * - Exige prova da operação Stripe: requestId válido + header Idempotency-Key
 *   igual ao da tentativa + type/code definitivos.
 * - Sem isso → pending_reconcile, sem recredit.
 *
 * Decisão financeira: só searchComplete=true (sem atalho listSearchSucceeded).
 */

export type RecoveredTransfer = { id: string } | null;

export type TransferCreateAttempt = {
  fleaberPayoutKey: string;
  stripeIdempotencyKey: string;
  destinationAccountId: string;
  amountCents: number;
  currency: string;
};

export type StripeCreateRejectionEvidence = {
  /**
   * true só com prova Stripe da operação (request + Idempotency-Key header).
   * Copiar attempt para este objeto NÃO torna boundToAttempt=true.
   */
  boundToAttempt: boolean;
  type?: string | null;
  code?: string | null;
  message?: string | null;
  requestId?: string | null;
  /** Valor do header Idempotency-Key devolvido/associado pela resposta Stripe. */
  stripeIdempotencyHeader?: string | null;
  fleaberPayoutKey?: string | null;
  stripeIdempotencyKey?: string | null;
  destinationAccountId?: string | null;
  amountCents?: number | null;
  currency?: string | null;
  unboundReason?: string | null;
};

export type TransferSearchResult = {
  complete: boolean;
  transfer: RecoveredTransfer;
  pagesScanned: number;
  method: "list_paginated" | "none";
  error?: string;
  /** Sempre false no SDK 16.12 — Transfers sem Search API. */
  usedSearchApi: false;
};

export type PayoutReconcileDecision =
  | { action: "finish_with_transfer"; transferId: string; recredit: false }
  | { action: "pending_reconcile"; recredit: false; reason: string }
  | {
    action: "fail_and_recredit";
    recredit: true;
    reason: string;
    evidence: {
      stripe_type: string;
      stripe_code: string;
      stripe_request_id: string;
      stripe_idempotency_header: string;
      fleaber_payout_key: string;
      stripe_idempotency_key: string;
      destination_account_id: string;
      amount_cents: number;
      search_complete: true;
      stripe_idempotency_header_matched: true;
    };
  };

const TRANSIENT_RE =
  /timeout|ETIMEDOUT|ECONNRESET|ENETUNREACH|EAI_AGAIN|network|socket|503|429|temporar|unavailable|gateway/i;

const DEFINITIVE_CODES = new Set([
  "account_invalid",
  "no_such_destination",
  "insufficient_capabilities",
  "transfers_not_allowed",
  "balance_insufficient",
  "amount_too_small",
  "currency_not_supported",
  "resource_missing",
  "parameter_invalid_empty",
  "parameter_invalid_integer",
]);

const DEFINITIVE_TYPES = new Set([
  "invalid_request_error",
  "idempotency_error",
]);

/** Stripe 16.12 Transfers: sem Search API tipada/exportada. */
export const STRIPE_TRANSFERS_SEARCH_SUPPORTED = false;

export function isTransientTransferError(message: string): boolean {
  return TRANSIENT_RE.test(message || "");
}

/**
 * Confirma se o client Stripe expõe transfers.search de forma utilizável.
 * No SDK 16.12.0 (Edge) → false. Não inventar complete via Search.
 */
export function isTransferSearchApiSupported(stripe: {
  transfers?: { search?: unknown };
}): boolean {
  if (STRIPE_TRANSFERS_SEARCH_SUPPORTED !== true) return false;
  return typeof stripe?.transfers?.search === "function";
}

function readErrField(
  err: Record<string, unknown>,
  ...keys: string[]
): string | null {
  for (const k of keys) {
    const v = err[k];
    if (v != null && String(v).trim() !== "") return String(v).trim();
  }
  const raw = err.raw as Record<string, unknown> | undefined;
  if (raw && typeof raw === "object") {
    for (const k of keys) {
      const v = raw[k];
      if (v != null && String(v).trim() !== "") return String(v).trim();
    }
  }
  return null;
}

/** Lê Idempotency-Key da resposta/erro Stripe (única prova de ligação à tentativa). */
export function readStripeIdempotencyHeader(err: unknown): string | null {
  if (err == null || typeof err !== "object") return null;
  const anyErr = err as Record<string, unknown>;
  const headers = (anyErr.headers ??
    (anyErr.raw as Record<string, unknown> | undefined)?.headers) as
      | Record<string, string>
      | undefined;
  if (!headers || typeof headers !== "object") return null;
  const raw =
    headers["idempotency-key"] ??
    headers["Idempotency-Key"] ??
    headers["idempotency_key"];
  return raw ? String(raw).trim() : null;
}

/**
 * Liga rejeição à operação Stripe concreta.
 * Sem header Idempotency-Key da Stripe igual ao da tentativa → NÃO bound
 * (mesmo com type/code/requestId e mesmo que a tentativa seja copiada para o objeto).
 */
export function bindStripeCreateRejection(
  err: unknown,
  attempt: TransferCreateAttempt,
): StripeCreateRejectionEvidence {
  const copiedAttempt = {
    fleaberPayoutKey: attempt?.fleaberPayoutKey ?? null,
    stripeIdempotencyKey: attempt?.stripeIdempotencyKey ?? null,
    destinationAccountId: attempt?.destinationAccountId ?? null,
    amountCents: attempt?.amountCents ?? null,
    currency: attempt?.currency ?? null,
  };

  const base: StripeCreateRejectionEvidence = {
    boundToAttempt: false,
    ...copiedAttempt,
  };

  if (err == null) {
    return { ...base, unboundReason: "null_error" };
  }
  if (
    !attempt?.fleaberPayoutKey?.trim() ||
    !attempt?.stripeIdempotencyKey?.trim() ||
    !attempt?.destinationAccountId?.trim() ||
    !(attempt.amountCents > 0) ||
    !attempt?.currency?.trim()
  ) {
    return { ...base, unboundReason: "attempt_context_incomplete" };
  }

  const anyErr = err as Record<string, unknown>;
  const type = readErrField(anyErr, "type");
  const code = readErrField(anyErr, "code");
  const message = readErrField(anyErr, "message");
  const requestId = readErrField(anyErr, "requestId", "request_id");
  const stripeIdemHeader = readStripeIdempotencyHeader(err);

  const partial: StripeCreateRejectionEvidence = {
    ...base,
    type,
    code,
    message,
    requestId,
    stripeIdempotencyHeader: stripeIdemHeader,
  };

  // Prova Stripe da operação — não “campos da tentativa copiados”.
  if (!requestId || !/^req_[A-Za-z0-9]+/.test(requestId)) {
    return { ...partial, unboundReason: "missing_or_invalid_stripe_request_id" };
  }
  if (!type || !code) {
    return { ...partial, unboundReason: "missing_stripe_type_or_code" };
  }
  if (!stripeIdemHeader) {
    return {
      ...partial,
      unboundReason: "missing_stripe_idempotency_header",
    };
  }
  if (stripeIdemHeader !== attempt.stripeIdempotencyKey) {
    return {
      ...partial,
      unboundReason: "idempotency_header_mismatch_vs_attempt",
    };
  }

  return {
    ...partial,
    boundToAttempt: true,
    unboundReason: null,
  };
}

/** @deprecated ZIP230 — usar bindStripeCreateRejection. */
export function extractStripeCreateRejection(
  err: unknown,
  attempt?: TransferCreateAttempt | null,
): StripeCreateRejectionEvidence {
  if (!attempt) {
    return {
      boundToAttempt: false,
      unboundReason: "attempt_context_required",
      message: err instanceof Error ? err.message : String(err ?? ""),
    };
  }
  return bindStripeCreateRejection(err, attempt);
}

export function isDefinitiveStripeCreateRejection(
  evidence: StripeCreateRejectionEvidence | null | undefined,
): boolean {
  if (!evidence?.boundToAttempt) return false;
  const code = (evidence.code || "").toLowerCase();
  const type = (evidence.type || "").toLowerCase();
  const msg = evidence.message || "";
  if (isTransientTransferError(msg)) return false;
  if (!evidence.requestId || !/^req_[A-Za-z0-9]+/.test(evidence.requestId)) {
    return false;
  }
  if (
    !evidence.stripeIdempotencyHeader ||
    evidence.stripeIdempotencyHeader !== evidence.stripeIdempotencyKey
  ) {
    return false;
  }
  if (!evidence.fleaberPayoutKey || !evidence.destinationAccountId) return false;
  if (!(Number(evidence.amountCents) > 0)) return false;
  if (code && DEFINITIVE_CODES.has(code)) return true;
  if (type && DEFINITIVE_TYPES.has(type) && code) return true;
  return false;
}

/**
 * Decisão financeira. ZIP230: removido listSearchSucceeded.
 * Só searchComplete===true (pesquisa efectivamente concluída) permite avançar
 * para fail_and_recredit (ainda com evidência bound).
 */
export function decidePayoutAfterTransferError(input: {
  recoveredTransfer: RecoveredTransfer;
  searchComplete: boolean;
  createRejection?: StripeCreateRejectionEvidence | null;
  emptyList?: boolean;
}): PayoutReconcileDecision {
  if (input.recoveredTransfer?.id) {
    return {
      action: "finish_with_transfer",
      transferId: input.recoveredTransfer.id,
      recredit: false,
    };
  }

  if (input.searchComplete !== true) {
    return {
      action: "pending_reconcile",
      recredit: false,
      reason: "stripe_search_incomplete",
    };
  }

  if (isDefinitiveStripeCreateRejection(input.createRejection ?? null)) {
    const ev = input.createRejection!;
    return {
      action: "fail_and_recredit",
      recredit: true,
      reason: "definitive_stripe_create_rejection_bound_to_stripe_operation",
      evidence: {
        stripe_type: String(ev.type || ""),
        stripe_code: String(ev.code || ""),
        stripe_request_id: String(ev.requestId || ""),
        stripe_idempotency_header: String(ev.stripeIdempotencyHeader || ""),
        fleaber_payout_key: String(ev.fleaberPayoutKey || ""),
        stripe_idempotency_key: String(ev.stripeIdempotencyKey || ""),
        destination_account_id: String(ev.destinationAccountId || ""),
        amount_cents: Number(ev.amountCents),
        search_complete: true,
        stripe_idempotency_header_matched: true,
      },
    };
  }

  return {
    action: "pending_reconcile",
    recredit: false,
    reason: input.createRejection && !input.createRejection.boundToAttempt
      ? `unbound_rejection:${input.createRejection.unboundReason || "unknown"}`
      : input.emptyList
      ? "empty_search_not_proof_without_bound_stripe_operation"
      : "ambiguous_awaiting_stripe_evidence",
  };
}

type StripeListPage = {
  data: Array<{ id: string; metadata?: Record<string, string> | null }>;
  has_more?: boolean;
};

type StripeLike = {
  transfers: {
    list: (params: Record<string, unknown>) => Promise<StripeListPage>;
    search?: (params: Record<string, unknown>) => Promise<unknown>;
  };
};

/**
 * Pesquisa completa por fleaber_payout_key via list paginado.
 * Search API de Transfers: NÃO suportada no stripe@16.12.0 — não usar.
 */
export async function findTransferByPayoutKey(
  stripe: StripeLike,
  payoutKey: string,
  opts?: { pageSize?: number; maxPages?: number },
): Promise<TransferSearchResult> {
  const key = (payoutKey || "").trim();
  if (!key) {
    return {
      complete: false,
      transfer: null,
      pagesScanned: 0,
      method: "none",
      error: "missing_payout_key",
      usedSearchApi: false,
    };
  }

  // ZIP230: mesmo que exista .search em runtime futuro, SDK pinado 16.12
  // não documenta Transfers search — forçar list até suporte confirmado.
  if (isTransferSearchApiSupported(stripe)) {
    // reservado; atualmente unreachable (STRIPE_TRANSFERS_SEARCH_SUPPORTED=false)
  }

  const pageSize = Math.min(Math.max(opts?.pageSize ?? 100, 1), 100);
  const maxPages = Math.min(Math.max(opts?.maxPages ?? 50, 1), 200);

  let pages = 0;
  let startingAfter: string | undefined;
  try {
    while (pages < maxPages) {
      const params: Record<string, unknown> = { limit: pageSize };
      if (startingAfter) params.starting_after = startingAfter;
      const page = await stripe.transfers.list(params);
      pages += 1;
      const hit = (page.data || []).find((t) =>
        (t.metadata?.fleaber_payout_key || "") === key
      );
      if (hit) {
        return {
          complete: true,
          transfer: { id: hit.id },
          pagesScanned: pages,
          method: "list_paginated",
          usedSearchApi: false,
        };
      }
      if (page.has_more === true) {
        startingAfter = page.data?.[page.data.length - 1]?.id;
        if (!startingAfter) {
          return {
            complete: false,
            transfer: null,
            pagesScanned: pages,
            method: "list_paginated",
            error: "pagination_cursor_missing",
            usedSearchApi: false,
          };
        }
        continue;
      }
      return {
        complete: true,
        transfer: null,
        pagesScanned: pages,
        method: "list_paginated",
        usedSearchApi: false,
      };
    }
    return {
      complete: false,
      transfer: null,
      pagesScanned: pages,
      method: "list_paginated",
      error: "max_pages_reached_incomplete",
      usedSearchApi: false,
    };
  } catch (e) {
    return {
      complete: false,
      transfer: null,
      pagesScanned: pages,
      method: "list_paginated",
      error: e instanceof Error ? e.message : String(e),
      usedSearchApi: false,
    };
  }
}
