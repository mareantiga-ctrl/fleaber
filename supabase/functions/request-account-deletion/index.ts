import { buildCorsHeaders } from "../_shared/cors.ts";
import { checkAnonRate } from "../_shared/anon_rate.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

/**
 * Produção: pedido de eliminação da própria conta (JWT).
 * Anonimiza PII via RPC; bane Auth (não apaga UUID — FK orders → auth.users).
 * Email de confirmação (Resend) é enviado **antes** de anonimizar o email Auth,
 * só com o código de referência — sem reter PII extra.
 * Staging nuke completo continua em delete-test-account.
 */

const CONFIRM_PHRASE = "ELIMINAR CONTA";

let corsHeaders: Record<string, string> = { "Access-Control-Allow-Origin": "*" };

Deno.serve(async (req) => {
  corsHeaders = buildCorsHeaders(req);
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonError("Method not allowed", 405);
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const serviceRole = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!supabaseUrl || !anon || !serviceRole) {
      return jsonError("Server misconfigured", 500);
    }

    const authHeader = req.headers.get("Authorization");
    if (!authHeader) return jsonError("Sessão em falta.", 401);

    const body = await req.json().catch(() => ({})) as {
      confirm?: string;
      confirmation_code?: string;
    };
    if ((body.confirm ?? "").trim() !== CONFIRM_PHRASE) {
      return jsonError(
        `Confirmação inválida. Escreve exactamente: ${CONFIRM_PHRASE}`,
        400,
      );
    }

    const userClient = createClient(supabaseUrl, anon, {
      global: { headers: { Authorization: authHeader } },
    });
    const {
      data: { user },
      error: userError,
    } = await userClient.auth.getUser();
    if (userError || !user) return jsonError("Sessão inválida.", 401);

    // Capturar destino do email **antes** da anonimização (RPC limpa PII).
    const notifyEmail = (user.email ?? "").trim().toLowerCase();

    const admin = createClient(supabaseUrl, serviceRole, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const rate = await checkAnonRate(
      admin,
      `acct_del:${user.id}`,
      "request-account-deletion",
      5,
    );
    if (rate.rateLimited) {
      return jsonError("Demasiados pedidos. Tenta mais tarde.", 429);
    }

    const code =
      (body.confirmation_code ?? "").trim() ||
      `APP-${Date.now().toString(36)}-${crypto.randomUUID().slice(0, 8)}`
        .toUpperCase();

    const { data: result, error: rpcError } = await admin.rpc(
      "batata_anonymize_account_for_deletion",
      {
        p_user_id: user.id,
        p_source: "app",
        p_confirmation_code: code,
        p_facebook_user_id: null,
        p_force_pii_only: false,
      },
    );
    if (rpcError) {
      return jsonError(rpcError.message, 500);
    }

    const map = (result ?? {}) as Record<string, unknown>;
    if (map.blocked === true) {
      return new Response(
        JSON.stringify({
          ok: false,
          blocked: true,
          status: map.status,
          confirmation_code: map.confirmation_code ?? code,
          obligations: map.obligations,
          message:
            "Não é possível eliminar a conta enquanto houver encomendas, " +
            "disputas, directos activos ou saldo na carteira. " +
            "Conclui ou resolve esses assuntos e tenta de novo, ou contacta legal@fleaber.pt.",
        }),
        {
          status: 409,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const confirmationCode = String(map.confirmation_code ?? code);

    // Email pós-sucesso com endereço capturado **antes** do wipe PII.
    // Falha SMTP não reverte a eliminação (já confirmada na app).
    let emailQueued = false;
    let emailError: string | undefined;
    if (notifyEmail.includes("@")) {
      const mail = await sendDeletionConfirmationEmail(
        notifyEmail,
        confirmationCode,
      );
      emailQueued = mail.ok;
      if (!mail.ok) emailError = mail.error;
    }

    // D18-F002/F003: ban + placeholder email (libera o email real) + revoke sessions.
    // Mantém UUID (FK orders). Placeholder único e não entregável.
    const placeholderEmail =
      `deleted+${user.id.replace(/-/g, "").slice(0, 24)}@deleted.fleaber.invalid`;
    const { error: banError } = await admin.auth.admin.updateUserById(user.id, {
      ban_duration: "876000h",
      email: placeholderEmail,
      email_confirm: true,
      user_metadata: {
        ...(user.user_metadata ?? {}),
        fleaber_account_deleted: true,
        fleaber_deletion_code: confirmationCode,
        fleaber_email_anonymized: true,
      },
      app_metadata: {
        ...(user.app_metadata ?? {}),
        fleaber_account_deleted: true,
      },
    });
    if (banError) {
      console.error("ban failed", banError);
      return jsonError(
        `Anonimização OK mas ban Auth falhou: ${banError.message}`,
        500,
      );
    }

    let sessionsRevoked = false;
    try {
      const { error: signOutErr } = await admin.auth.admin.signOut(user.id);
      sessionsRevoked = !signOutErr;
      if (signOutErr) {
        console.error("signOut after deletion", signOutErr);
      }
    } catch (e) {
      console.error("signOut after deletion threw", e);
    }

    return new Response(
      JSON.stringify({
        ok: true,
        status: map.status ?? "anonymized",
        confirmation_code: confirmationCode,
        email_queued: emailQueued,
        sessions_revoked: sessionsRevoked,
        ...(emailError ? { email_error: emailError.slice(0, 120) } : {}),
        result: map,
      }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (e) {
    return jsonError(e instanceof Error ? e.message : String(e), 500);
  }
});

async function sendDeletionConfirmationEmail(
  to: string,
  confirmationCode: string,
): Promise<{ ok: boolean; error?: string }> {
  const apiKey = (Deno.env.get("RESEND_API_KEY") ?? "").trim();
  const from = (Deno.env.get("MAIL_FROM") ?? "").trim();
  if (!apiKey || !from) {
    return { ok: false, error: "mail_not_configured" };
  }
  const subject = "Fleaber — confirmação de eliminação de conta";
  const text =
    "A tua conta Fleaber foi eliminada (dados pessoais anonimizados).\n\n" +
    `Código de referência: ${confirmationCode}\n\n` +
    "Guarda este código se precisares de contactar legal@fleaber.pt.\n" +
    "Se não pediste esta eliminação, contacta-nos de imediato.\n";
  try {
    const res = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ from, to: [to], subject, text }),
    });
    if (!res.ok) {
      const body = await res.text();
      return { ok: false, error: body.slice(0, 200) };
    }
    return { ok: true };
  } catch (e) {
    return { ok: false, error: String(e).slice(0, 200) };
  }
}

function jsonError(message: string, status: number): Response {
  return new Response(JSON.stringify({ ok: false, error: message }), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
