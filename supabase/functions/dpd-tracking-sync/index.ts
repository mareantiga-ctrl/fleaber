/**
 * Sync DPD Trace → estados encomenda.
 * Gated: só corre se DPD_TRACKING_SYNC_ENABLED=1.
 * Não activar cron sem GO.
 */
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import {
  dpdTrackingSyncEnabled,
  fetchDpdTrace,
} from "../_shared/dpd_client.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

function json(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

function classifyEvent(desc: string): "accept" | "transit" | "pickup" | "delivered" | null {
  const d = desc.toLowerCase();
  if (
    d.includes("entregue") ||
    d.includes("delivered") ||
    d.includes("entrega efectuada")
  ) {
    return "delivered";
  }
  if (
    d.includes("dispon") ||
    d.includes("levantamento") ||
    d.includes("pickup") ||
    d.includes("ponto")
  ) {
    return "pickup";
  }
  if (
    d.includes("aceit") ||
    d.includes("recolh") ||
    d.includes("recepcion") ||
    d.includes("received") ||
    d.includes("hub")
  ) {
    return "accept";
  }
  if (d.includes("trânsito") || d.includes("transit") || d.includes("curso")) {
    return "transit";
  }
  return null;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: cors });
  }
  if (!dpdTrackingSyncEnabled()) {
    return json({
      ok: false,
      error: "tracking_sync_disabled",
      hint: "DPD_TRACKING_SYNC_ENABLED≠1 — sem cron/auto até GO.",
    }, 403);
  }

  const supabaseUrl = (Deno.env.get("SUPABASE_URL") ?? "").replace(/\/$/, "");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const admin = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false },
  });

  const { data: rows } = await admin
    .from("orders")
    .select(
      "id,status,dpd_tracking_code,dpd_accept_at,dpd_delivered_at,dpd_phase,dpd_transit_at,dpd_pickup_at",
    )
    .not("dpd_tracking_code", "is", null)
    // C1-308 A2: só encomendas em curso de transporte. Antes: qualquer status
    // não-cancelado → (a) limit(40) enchia com já entregues e nunca chegava às novas;
    // (b) 'delivered' podia repor 'entregue' sobre pedido_devolucao/em_devolucao.
    .in("status", ["pago", "enviado"])
    .order("created_at", { ascending: true })
    .limit(40);

  const phaseRank: Record<string, number> = {
    labeled: 1,
    accept: 2,
    transit: 3,
    pickup: 4,
    delivered: 5,
  };

  const updates: unknown[] = [];
  for (const order of rows ?? []) {
    const guide = String(order.dpd_tracking_code ?? "").trim();
    if (!guide) continue;
    const trace = await fetchDpdTrace({ guide });
    if (!trace.ok || trace.events.length === 0) continue;

    let best: ReturnType<typeof classifyEvent> = null;
    for (const ev of trace.events) {
      const c = classifyEvent(ev.description);
      if (c === "delivered") best = "delivered";
      else if (c === "pickup" && best !== "delivered") best = "pickup";
      else if (c === "accept" && best == null) best = "accept";
      else if (c === "transit" && (best == null || best === "accept")) {
        best = "transit";
      }
    }

    const patch: Record<string, unknown> = {};
    const status = String(order.status ?? "").toLowerCase();
    const nowIso = new Date().toISOString();
    const curPhase = String(order.dpd_phase ?? "").toLowerCase();
    const curRank = phaseRank[curPhase] ?? 0;

    if (best === "accept" || best === "transit" || best === "pickup") {
      if (!order.dpd_accept_at) {
        patch.dpd_accept_at = nowIso;
      }
      if (status === "pago") {
        // Aceitação física DPD → Enviado
        patch.status = "enviado";
      }
      // C1-307 A2: keep status=enviado across accept/transit/pickup;
      // expose intermediate UI via dpd_phase (not status CHECK expansion).
      if (best === "accept" && curRank < phaseRank.accept) {
        patch.dpd_phase = "accept";
      }
      if (best === "transit") {
        if (curRank < phaseRank.transit) patch.dpd_phase = "transit";
        if (!order.dpd_transit_at) patch.dpd_transit_at = nowIso;
        if (!order.dpd_accept_at && !patch.dpd_accept_at) {
          patch.dpd_accept_at = nowIso;
        }
      }
      if (best === "pickup") {
        if (curRank < phaseRank.pickup) patch.dpd_phase = "pickup";
        if (!order.dpd_pickup_at) patch.dpd_pickup_at = nowIso;
        if (!order.dpd_transit_at && !patch.dpd_transit_at) {
          patch.dpd_transit_at = nowIso;
        }
        if (!order.dpd_accept_at && !patch.dpd_accept_at) {
          patch.dpd_accept_at = nowIso;
        }
      }
    }
    if (best === "delivered") {
      patch.dpd_delivered_at = nowIso;
      if (!order.dpd_accept_at) {
        patch.dpd_accept_at = nowIso;
      }
      if (curRank < phaseRank.delivered) {
        patch.dpd_phase = "delivered";
      }
      // C1-308 A2: não saltar fases — pago → enviado (carimba shipped_at / notifica)
      // → entregue. Nunca repor 'entregue' sobre outros estados (devolução, etc.).
      if (status === "pago") {
        const { error: preErr } = await admin
          .from("orders")
          .update({
            status: "enviado",
            ...(order.dpd_accept_at ? {} : { dpd_accept_at: nowIso }),
          })
          .eq("id", order.id)
          .eq("status", "pago");
        if (!preErr) {
          updates.push({
            id: order.id,
            patch: { status: "enviado" },
            best: "delivered_via_enviado",
          });
          patch.status = "entregue";
        }
      } else if (status === "enviado") {
        patch.status = "entregue";
      }
    }
    if (Object.keys(patch).length > 0) {
      await admin.from("orders").update(patch).eq("id", order.id);
      updates.push({ id: order.id, patch, best });
    }
  }

  return json({ ok: true, scanned: (rows ?? []).length, updates });
});
