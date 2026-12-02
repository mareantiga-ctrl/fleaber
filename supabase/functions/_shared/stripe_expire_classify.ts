/**
 * ZIP224 — classificação segura para expirar checkout após reconcile Stripe.
 * Cancelar só com estado terminal seguro. Nunca open / processing / paid.
 */

export type StripeEnv = "test" | "live" | "unknown";

export type ClassifyInput = {
  session?: {
    id?: string | null;
    status?: string | null; // open | complete | expired
    payment_status?: string | null; // paid | unpaid | no_payment_required
    livemode?: boolean | null;
    payment_intent?: string | { id?: string; status?: string } | null;
  } | null;
  paymentIntent?: {
    id?: string | null;
    status?: string | null;
    livemode?: boolean | null;
  } | null;
  secretMode: StripeEnv;
  attemptHasSessionId: boolean;
  attemptHasPiId: boolean;
  /**
   * A2-281-F02: after enough deferrals / past attempt TTL, force-expire open
   * unpaid sessions instead of defer:session_open forever.
   */
  forceExpireOpenSession?: boolean;
};

export type ClassifyResult =
  | { action: "skip_paid"; reason: string; terminal: true }
  | { action: "defer"; reason: string; terminal: false }
  | {
    action: "expire_ok";
    reason: string;
    terminal: true;
    stripeStatus: "session_expired" | "pi_canceled" | "no_stripe_objects";
  }
  | { action: "env_mismatch"; reason: string; terminal: false };

export function detectSecretMode(stripeSecretKey: string): StripeEnv {
  const k = (stripeSecretKey || "").trim();
  if (k.startsWith("sk_live_") || k.startsWith("rk_live_")) return "live";
  if (k.startsWith("sk_test_") || k.startsWith("rk_test_")) return "test";
  return "unknown";
}

export function detectObjectModeFromId(id: string | null | undefined): StripeEnv {
  const s = (id || "").trim();
  if (s.includes("_live_")) return "live";
  if (s.includes("_test_")) return "test";
  return "unknown";
}

export function envMatches(
  secretMode: StripeEnv,
  livemode: boolean | null | undefined,
  objectId?: string | null,
): boolean {
  if (secretMode === "unknown") return false;
  if (typeof livemode === "boolean") {
    return (livemode && secretMode === "live") ||
      (!livemode && secretMode === "test");
  }
  const fromId = detectObjectModeFromId(objectId);
  if (fromId === "unknown") return true; // PI ids sem _test_/_live_; confiar livemode se vier
  return fromId === secretMode;
}

const PI_IN_FLIGHT = new Set([
  "processing",
  "requires_action",
  "requires_confirmation",
  "requires_payment_method",
  "requires_capture",
]);

export function classifyStripeExpire(input: ClassifyInput): ClassifyResult {
  const session = input.session ?? null;
  const pi = input.paymentIntent ?? null;

  // Ambiente
  if (session) {
    if (
      !envMatches(input.secretMode, session.livemode ?? null, session.id)
    ) {
      return {
        action: "env_mismatch",
        reason: "session_livemode_mismatch",
        terminal: false,
      };
    }
  }
  if (pi) {
    if (!envMatches(input.secretMode, pi.livemode ?? null, pi.id)) {
      return {
        action: "env_mismatch",
        reason: "pi_livemode_mismatch",
        terminal: false,
      };
    }
  }

  const sessionPaid = (session?.payment_status || "").toLowerCase() === "paid";
  const piSucceeded = (pi?.status || "").toLowerCase() === "succeeded";
  if (sessionPaid || piSucceeded) {
    return { action: "skip_paid", reason: "payment_confirmed", terminal: true };
  }

  const sessionStatus = (session?.status || "").toLowerCase();
  const piStatus = (pi?.status || "").toLowerCase();

  // Sessão ainda aberta → normalmente defer; max-age force → expire_ok.
  if (sessionStatus === "open") {
    if (input.forceExpireOpenSession === true && !sessionPaid && !piSucceeded) {
      return {
        action: "expire_ok",
        reason: "session_open_max_age",
        terminal: true,
        stripeStatus: "session_expired",
      };
    }
    return { action: "defer", reason: "session_open", terminal: false };
  }

  // PI em voo → nunca cancelar.
  if (piStatus && PI_IN_FLIGHT.has(piStatus)) {
    return { action: "defer", reason: `pi_${piStatus}`, terminal: false };
  }

  // complete + unpaid: pode ser ainda a processar webhook — defer.
  if (sessionStatus === "complete" && !sessionPaid) {
    return {
      action: "defer",
      reason: "session_complete_unpaid",
      terminal: false,
    };
  }

  // ZIP225: com refs Stripe, PI tem de estar consultado antes de expirar.
  if (
    (input.attemptHasSessionId || input.attemptHasPiId) &&
    !session &&
    !pi
  ) {
    return { action: "defer", reason: "stripe_fetch_incomplete", terminal: false };
  }

  // Sessão expirada mas PI ainda em voo / succeeded → não cancelar local.
  if (sessionStatus === "expired" && !sessionPaid) {
    if (input.attemptHasPiId && !pi) {
      return { action: "defer", reason: "pi_required_before_expire", terminal: false };
    }
    if (piStatus && PI_IN_FLIGHT.has(piStatus)) {
      return { action: "defer", reason: `pi_${piStatus}`, terminal: false };
    }
    if (piStatus === "succeeded") {
      return { action: "skip_paid", reason: "pi_succeeded", terminal: true };
    }
    return {
      action: "expire_ok",
      reason: "session_expired_unpaid",
      terminal: true,
      stripeStatus: "session_expired",
    };
  }

  // Terminal seguro: PI cancelado (após inspecção).
  if (piStatus === "canceled" || piStatus === "cancelled") {
    return {
      action: "expire_ok",
      reason: "pi_canceled",
      terminal: true,
      stripeStatus: "pi_canceled",
    };
  }

  // Tentativa sem quaisquer objectos Stripe (drafted local) → pode expirar.
  if (!input.attemptHasSessionId && !input.attemptHasPiId && !session && !pi) {
    return {
      action: "expire_ok",
      reason: "no_stripe_objects",
      terminal: true,
      stripeStatus: "no_stripe_objects",
    };
  }

  // unpaid com sessão não-expired → defer (ainda recuperável).
  if ((session?.payment_status || "").toLowerCase() === "unpaid") {
    return { action: "defer", reason: "session_unpaid_not_expired", terminal: false };
  }

  return { action: "defer", reason: "unknown_non_terminal", terminal: false };
}

/**
 * Bearer de serviço (Mission 255 / D16-F002).
 *
 * Aceita:
 * 1) Exact match `Bearer <SUPABASE_SERVICE_ROLE_KEY>` (JWT legado ou `sb_secret_*`)
 * 2) JWT com `role=service_role` — quando `verify_jwt=true` o gateway já validou a
 *    assinatura; o runtime pode injectar `sb_secret_*` em SUPABASE_SERVICE_ROLE_KEY
 *    enquanto o cron/Vault ainda envia o JWT legado → exact-match falhava com 401.
 */
export function isStrictServiceBearer(
  authorizationHeader: string | null | undefined,
  serviceRoleKey: string,
): boolean {
  const auth = (authorizationHeader || "").trim();
  if (!auth.toLowerCase().startsWith("bearer ")) return false;
  const token = auth.slice(7).trim();
  if (!token) return false;

  const key = (serviceRoleKey || "").trim();
  if (key) {
    const expected = `Bearer ${key}`;
    if (auth.length === expected.length) {
      let diff = 0;
      for (let i = 0; i < auth.length; i++) {
        diff |= auth.charCodeAt(i) ^ expected.charCodeAt(i);
      }
      if (diff === 0) return true;
    }
  }

  // Gateway-verified service_role JWT (legacy eyJ… form).
  if (token.startsWith("eyJ")) {
    try {
      const parts = token.split(".");
      if (parts.length < 2) return false;
      const payloadB64 = parts[1].replace(/-/g, "+").replace(/_/g, "/");
      const pad = payloadB64.length % 4 === 0
        ? payloadB64
        : payloadB64 + "=".repeat(4 - (payloadB64.length % 4));
      const json = atob(pad);
      const payload = JSON.parse(json) as { role?: string; ref?: string };
      if ((payload.role || "").toLowerCase() === "service_role") {
        return true;
      }
    } catch {
      return false;
    }
  }

  return false;
}
