import { buildCorsHeaders } from "../_shared/cors.ts";
import { checkAnonRate } from "../_shared/anon_rate.ts";
import { sanitizeWebReturnOrigin } from "../_shared/web_return.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import Stripe from "https://esm.sh/stripe@16.12.0?target=deno";

let corsHeaders: Record<string, string> = { "Access-Control-Allow-Origin": "*" };

type LiveTipCheckoutRequest = {
  tip_id?: string;
  live_id?: string;
  seller_id?: string;
  amount_eur?: number;
  message?: string;
  playback_id?: string;
  is_live?: boolean;
  web_return_origin?: string;
};

function stripeReturnQuery(
  sessionId: string,
  options: {
    liveId?: string;
    playbackId?: string;
    isLive?: string;
    sellerId?: string;
  },
) {
  const params = new URLSearchParams({ session_id: sessionId });
  if (options.liveId) {
    params.set("liveId", options.liveId);
    params.set("live_id", options.liveId);
  }
  if (options.playbackId) params.set("playbackId", options.playbackId);
  if (options.isLive) params.set("isLive", options.isLive);
  if (options.sellerId) params.set("sellerId", options.sellerId);
  return params;
}

function fleaberDeepLinkUrl(
  sessionId: string,
  options: {
    liveId?: string;
    playbackId?: string;
    isLive?: string;
    sellerId?: string;
  },
) {
  // Align with create-payment-intent: emit fleaber.pt (App allowlist accepts .pt+.com+.app).
  return `fleaber://fleaber.pt/stripe-success?${stripeReturnQuery(sessionId, options).toString()}`;
}

/** Apex https://fleaber.pt → Hub SPA path (same contract as CPI). */
function normalizeWebStripeSuccessBase(origin: string): string {
  const raw = origin.trim().replace(/\/$/, "");
  if (!raw) return raw;
  try {
    const u = new URL(raw.includes("://") ? raw.split("#")[0]! : `https://${raw}`);
    const host = u.hostname.toLowerCase();
    if (
      (host === "fleaber.pt" || host === "www.fleaber.pt") &&
      !u.pathname.includes("/fleahub")
    ) {
      return `${u.origin}/fleahub/#`;
    }
  } catch {
    /* keep */
  }
  return raw;
}

function htmlResponse(
  title: string,
  message: string,
  options?: { appUrl?: string; status?: number; autoOpenApp?: boolean },
) {
  const appUrl = options?.appUrl ?? "fleaber://fleaber.pt/";
  const esc = (s: string) =>
    s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  const safeTitle = esc(title);
  const safeMessage = esc(message);
  const safeAppUrl = appUrl.replace(/"/g, "%22");
  const autoOpenScript = options?.autoOpenApp === true
    ? `<script>window.setTimeout(function(){ window.location.href = "${safeAppUrl}"; }, 250);</script>`
    : "";
  const html =
    `<!DOCTYPE html><html lang="pt"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Fleaber</title>${autoOpenScript}</head>` +
    `<body style="margin:0;background:#F1F4F8;font-family:Arial,sans-serif;color:#101518;">` +
    `<div style="min-height:100vh;display:flex;align-items:center;justify-content:center;padding:24px;box-sizing:border-box;">` +
    `<div style="width:100%;max-width:420px;background:#fff;border-radius:18px;padding:24px;text-align:center;box-shadow:0 10px 30px rgba(0,0,0,.08);">` +
    `<h1 style="margin:0 0 10px;color:#007782;font-size:28px;">${safeTitle}</h1>` +
    `<p style="margin:0 0 18px;line-height:1.45;color:#57636C;">${safeMessage}</p>` +
    `<a href="${safeAppUrl}" style="display:block;background:#007782;color:white;text-decoration:none;padding:14px 16px;border-radius:12px;font-weight:700;">Voltar &agrave; app Fleaber</a>` +
    `<p style="margin:14px 0 0;color:#7A858C;font-size:12px;">Se a app n&atilde;o abrir, volta manualmente &agrave; Fleaber.</p>` +
    `</div></div></body></html>`;
  const headers = new Headers(corsHeaders);
  headers.delete("Content-Type");
  headers.delete("content-type");
  headers.set("Content-Type", "text/html; charset=utf-8");
  headers.set("Cache-Control", "no-store");
  headers.delete("X-Content-Type-Options");
  return new Response(html, {
    status: options?.status ?? 200,
    headers,
  });
}

/** Browser-facing settle messages: HTML, never bare text/plain. */
function textResponse(message: string, status = 200) {
  return htmlResponse("Fleaber", message, {
    status,
    appUrl: "fleaber://fleaber.pt/",
    autoOpenApp: false,
  });
}

/** Mission 317 G9: Hub only when session set web_return_origin; else App deep-link. */
function tipPaidReturnResponse(
  sessionId: string,
  returnOptions: {
    liveId?: string;
    playbackId?: string;
    isLive?: string;
    sellerId?: string;
  },
  sessionMetadata?: Record<string, string> | null,
) {
  const webReturnOrigin = normalizeWebStripeSuccessBase(
    sanitizeWebReturnOrigin(sessionMetadata?.web_return_origin ?? "") ?? "",
  );
  if (webReturnOrigin) {
    const base = webReturnOrigin.replace(/\/$/, "");
    const webReturn =
      `${base}/stripe-success?${stripeReturnQuery(sessionId, returnOptions).toString()}`;
    return new Response(null, {
      status: 303,
      headers: {
        ...corsHeaders,
        Location: webReturn,
        "Cache-Control": "no-store",
      },
    });
  }
  // Mission 320 G9: same App contract as CPI — apex HTTPS for App Links.
  const q = stripeReturnQuery(sessionId, returnOptions).toString();
  const apex = `https://fleaber.pt/stripe-success?${q}`;
  const deep = fleaberDeepLinkUrl(sessionId, returnOptions);
  return new Response(null, {
    status: 303,
    headers: {
      ...corsHeaders,
      Location: apex,
      "Cache-Control": "no-store",
      "X-Fleaber-App-Url": deep,
    },
  });
}

/** Human-readable error (never "[object Object]"). */
function errorMessage(error: unknown): string {
  if (error instanceof Error && error.message.trim()) return error.message.trim();
  if (typeof error === "string" && error.trim()) return error.trim();
  if (error && typeof error === "object") {
    const rec = error as Record<string, unknown>;
    for (const key of ["message", "error", "msg", "hint", "details"]) {
      const v = rec[key];
      if (typeof v === "string" && v.trim()) return v.trim();
    }
    try {
      return JSON.stringify(error);
    } catch {
      /* fall through */
    }
  }
  return "Não foi possível processar a gorjeta.";
}

function jsonError(message: string, status = 400) {
  return new Response(JSON.stringify({ error: message }), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  corsHeaders = buildCorsHeaders(req);
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const stripeSecretKey = Deno.env.get("STRIPE_SECRET_KEY");
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!stripeSecretKey) {
      throw new Error("STRIPE_SECRET_KEY is not configured.");
    }
    // NO-GO comercial: reject LIVE Stripe secret in this tip path.
    if (stripeSecretKey.startsWith("sk_live_")) {
      throw new Error("Stripe LIVE bloqueado (NO-GO comercial). Usa Stripe TEST.");
    }
    if (!supabaseUrl || !serviceRoleKey) {
      throw new Error("Supabase is not configured.");
    }

    const stripe = new Stripe(stripeSecretKey, {
      apiVersion: "2024-06-20",
      httpClient: Stripe.createFetchHttpClient(),
    });
    // Service-role client (no user JWT) — required for tip pending + settle RPCs.
    const supabase = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const functionUrl = `${supabaseUrl}/functions/v1/create-live-tip-checkout`;

    if (req.method === "GET") {
      const url = new URL(req.url);
      const sessionId = url.searchParams.get("session_id");
      if (!sessionId) {
        return textResponse("Sessão Stripe em falta.", 400);
      }

      const tipRate = await checkAnonRate(
        supabase,
        `tip_settle:${sessionId.slice(0, 64)}`,
        "create-live-tip-checkout-get",
        20,
      );
      if (tipRate.rateLimited) {
        return textResponse(
          "Demasiados pedidos. Volta à app Fleaber e espera um momento.",
          429,
        );
      }

      const session = await stripe.checkout.sessions.retrieve(sessionId);
      const tipId = session.metadata?.tip_id;
      const liveId = session.metadata?.live_id ?? "";
      const playbackId = session.metadata?.playback_id ?? "";
      const isLive = session.metadata?.is_live ?? "true";
      const sellerId = session.metadata?.seller_id ?? "";
      const returnOptions = {
        liveId,
        playbackId,
        isLive,
        sellerId,
      };

      let settleError = "";
      if (
        url.searchParams.get("checkout_return") === "success" &&
        session.payment_status === "paid" &&
        tipId
      ) {
        try {
          if (session.livemode === true) {
            throw new Error("Stripe LIVE bloqueado (NO-GO comercial).");
          }
          const paidCents = Number(session.amount_total ?? 0);
          if (!Number.isFinite(paidCents) || paidCents < 100) {
            throw new Error("Montante Stripe da gorjeta inválido.");
          }

          // Credit only after durable Stripe proof (idempotent).
          const { error: verifyErr } = await supabase.rpc(
            "batata_stripe_record_verified_op",
            {
              p_op_kind: "tip_settle",
              p_stripe_object_id: sessionId,
              p_order_id: null,
              p_tip_id: tipId,
              p_payout_idempotency_key: null,
              p_attempt_id: null,
              p_amount_cents: paidCents,
              // Must match batata_stripe_verified_ops_source_check
              // (edge_stripe_api | stripe_webhook | edge_reconcile).
              p_source: "edge_stripe_api",
              p_payload: {
                purpose: "live_tip",
                payment_status: session.payment_status,
                buyer_id: session.metadata?.buyer_id ?? null,
              },
              p_stripe_livemode: false,
            },
          );
          if (verifyErr) throw verifyErr;

          const { data, error } = await supabase.rpc(
            "batata_settle_live_tip_from_stripe",
            {
              p_tip_id: tipId,
              p_stripe_session_id: sessionId,
              p_paid_amount_cents: paidCents,
            },
          );
          if (error) throw error;
          if (data !== true) {
            throw new Error("Não foi possível concluir a gorjeta.");
          }
        } catch (error) {
          settleError = errorMessage(error);
        }
      }

      const paid = session.payment_status === "paid";
      if (paid && settleError.length === 0) {
        return tipPaidReturnResponse(
          sessionId,
          returnOptions,
          session.metadata as Record<string, string> | null,
        );
      }
      if (paid && settleError.length > 0) {
        return htmlResponse(
          "Pagamento recebido",
          `Erro ao registar gorjeta: ${settleError}. Volta à app Fleaber.`,
          {
            status: 500,
            appUrl: fleaberDeepLinkUrl(sessionId, returnOptions),
            autoOpenApp: true,
          },
        );
      }
      return textResponse(
        "Pagamento ainda não confirmado. Se já pagaste, aguarda alguns segundos e volta à app Fleaber.",
        402,
      );
    }

    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      throw new Error("Missing authorization.");
    }

    const body = (await req.json()) as LiveTipCheckoutRequest;
    const sellerId = body.seller_id?.trim();
    const amountEur = Number(body.amount_eur);
    // LM-01249: client-chosen tip must be capped (min €1, max €250).
    const TIP_MAX_EUR = 250;
    if (!sellerId) {
      throw new Error("Missing seller_id.");
    }
    if (!Number.isFinite(amountEur) || amountEur < 1 || amountEur > TIP_MAX_EUR) {
      throw new Error("Invalid tip amount.");
    }

    // Auth only: verify JWT with service key + caller Authorization.
    const supabaseForAuth = createClient(supabaseUrl, serviceRoleKey, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const {
      data: { user },
      error: userError,
    } = await supabaseForAuth.auth.getUser();
    if (userError || !user) {
      throw new Error("Invalid checkout user.");
    }

    const tipCreateRate = await checkAnonRate(
      supabase,
      `tip_create:${user.id}`,
      "create-live-tip-checkout-post",
      30,
    );
    if (tipCreateRate.rateLimited) {
      return jsonError("Demasiadas gorjetas. Tenta daqui a pouco.", 429);
    }

    const amountCents = Math.round(amountEur * 100);
    if (amountCents < 100 || amountCents > TIP_MAX_EUR * 100) {
      throw new Error("Invalid tip amount.");
    }

    const liveId = body.live_id?.trim() || null;
    const message = body.message?.trim() || null;
    const playbackId = body.playback_id?.trim() || "";
    const isLive = body.is_live === false ? "false" : "true";
    // Only persist allowlisted Hub origin — never invent Hub from env for App tips.
    const webReturnOrigin =
      sanitizeWebReturnOrigin(body.web_return_origin) ?? "";

    let tipId = body.tip_id?.trim();
    if (!tipId) {
      // F-309-001: call as service_role (not buyer JWT). Buyer is trusted p_buyer_id.
      const { data: createdTipId, error: createTipError } = await supabase.rpc(
        "batata_create_live_tip_pending",
        {
          p_live_id: liveId,
          p_seller_id: sellerId,
          p_amount: amountEur,
          p_message: message,
          p_stripe_session_id: null,
          p_buyer_id: user.id,
        },
      );
      if (createTipError || !createdTipId) {
        throw createTipError ?? new Error("Could not create pending tip.");
      }
      tipId = String(createdTipId);
    } else {
      // Existing tip must belong to this buyer and stay pending.
      const { data: tipRow, error: tipErr } = await supabase
        .from("live_tips")
        .select("id, buyer_id, status, amount")
        .eq("id", tipId)
        .maybeSingle();
      if (tipErr) throw tipErr;
      if (!tipRow || tipRow.buyer_id !== user.id) {
        throw new Error("Gorjeta inválida para este utilizador.");
      }
      if (String(tipRow.status) !== "pending") {
        throw new Error("Esta gorjeta já não está pendente.");
      }
    }

    const checkoutSession = await stripe.checkout.sessions.create({
      mode: "payment",
      payment_method_types: ["card"],
      success_url:
        `${functionUrl}?checkout_return=success&session_id={CHECKOUT_SESSION_ID}`,
      cancel_url:
        `${functionUrl}?checkout_return=cancel&session_id={CHECKOUT_SESSION_ID}`,
      line_items: [
        {
          price_data: {
            currency: "eur",
            product_data: {
              name: "Gorjeta Fleaber",
              description: "Gorjeta ao vendedor em direto",
            },
            unit_amount: amountCents,
          },
          quantity: 1,
        },
      ],
      metadata: {
        purpose: "live_tip",
        tip_id: tipId,
        buyer_id: user.id,
        seller_id: sellerId,
        live_id: liveId ?? "",
        playback_id: playbackId,
        is_live: isLive,
        amount_eur: String(amountEur),
        ...(webReturnOrigin.length > 0
          ? { web_return_origin: webReturnOrigin }
          : {}),
      },
    });

    await supabase
      .from("live_tips")
      .update({ stripe_session_id: checkoutSession.id })
      .eq("id", tipId)
      .eq("buyer_id", user.id);

    return new Response(
      JSON.stringify({
        checkoutUrl: checkoutSession.url,
        checkoutSessionId: checkoutSession.id,
        tipId,
      }),
      {
        headers: { ...corsHeaders, "Content-Type": "application/json" },
        status: 200,
      },
    );
  } catch (error) {
    return jsonError(errorMessage(error), 400);
  }
});
