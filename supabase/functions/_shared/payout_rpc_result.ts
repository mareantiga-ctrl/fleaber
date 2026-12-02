/**
 * ZIP230.1 — verificação de resultados RPC payout (Edge).
 * error != null OU data.ok === false → falha; não declarar recredit/mark concluído.
 */

export type PayoutRpcResult = {
  data: unknown;
  error: { message?: string } | null;
};

export function payoutRpcFailed(r: PayoutRpcResult): boolean {
  if (r == null) return true;
  if (r.error != null) return true;
  if (r.data != null && typeof r.data === "object") {
    const d = r.data as { ok?: boolean };
    if (d.ok === false) return true;
  }
  return false;
}

export function payoutRpcErrorMessage(
  r: PayoutRpcResult,
  fallback = "rpc_failed",
): string {
  if (r?.error?.message) return String(r.error.message);
  if (r?.data != null && typeof r.data === "object") {
    const d = r.data as { ok?: boolean; error?: unknown };
    if (d.ok === false && d.error != null) return String(d.error);
  }
  return fallback;
}

/** Recredit (p_failed=true) só após finish OK com status failed (ou ok true). */
export function payoutFinishRecreditOk(r: PayoutRpcResult): boolean {
  if (payoutRpcFailed(r)) return false;
  if (r.data == null || typeof r.data !== "object") return false;
  const d = r.data as { ok?: boolean; status?: string; error?: unknown };
  if (d.ok === false || d.error != null) return false;
  if (d.status === "transferred") return false;
  if (d.status === "failed") return true;
  return d.ok === true;
}

/** record_verified_op devolve uuid string em sucesso. */
export function payoutRecordVerifiedOpOk(r: PayoutRpcResult): boolean {
  if (payoutRpcFailed(r)) return false;
  if (typeof r.data === "string" && r.data.length > 0) return true;
  if (r.data != null && typeof r.data === "object") {
    const d = r.data as { ok?: boolean; id?: string };
    if (d.ok === false) return false;
    if (d.id) return true;
  }
  return false;
}
