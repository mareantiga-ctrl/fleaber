#!/usr/bin/env python3
"""Rebuild honest E373 remainder after Mission 321 FIXED_CODE claims."""
from __future__ import annotations

import csv
import json
import re
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
CSV = ROOT / "tool/reports/mission-321/_e373_extract/E373/FAIL_POR_REPARAR_LM.csv"
IDS = ROOT / "tool/reports/mission-321/IDS_REPARADOS_321_C1_E01.md"
CLS = ROOT / "tool/reports/mission-321/E373_LM_CLASSIFICATION_321.json"
OUT = ROOT / "tool/reports/mission-321/provas/honest_remainder_sweep_321.json"

ids_text = IDS.read_text(encoding="utf-8")
claimed = set(re.findall(r"LM-\d+", ids_text))
# Aliases like «LM-01226 / 01241 / 01243 / 01375»
for m in re.finditer(r"LM-(\d+)((?:\s*/\s*\d+)+)", ids_text):
    claimed.add(f"LM-{int(m.group(1)):05d}")
    for n in re.findall(r"/(\d+)", m.group(2)):
        claimed.add(f"LM-{int(n):05d}")

# Extra FIXED_CODE proved this tip / prior live (not always LM-prefixed in IDS)
EXTRA_FIXED = {
    "LM-00899",  # /g/pay live 200
    "LM-00933",  # stripe bridges + /g/pay live
    "LM-00935",  # apex / live 200
    "LM-00936",  # robots/sitemap/health live 200
    "LM-00976",  # legal index — OWN/legal FIXED_CODE
    "LM-00977",  # cookie banner — OWN FIXED_CODE
    "LM-01241",
    "LM-01243",
    "LM-01375",
    "LM-01421",  # /version JSON live this tip
    "LM-01301",  # a11y Semantics split (code; APK bake later)
    "LM-01262",  # same bell a11y
    "LM-01260",  # hide «O meu direto» on public cards
    "LM-00985",  # /diretos-web bridge published
    "LM-01600",  # OWN msg list sort on cancel
    "LM-01355",  # password client min 8
    "LM-01339",  # orders.checkout_attempt_id FK live PROD
    "LM-01402",  # quote claim requires checkout_attempt_id + Edge belt
    "LM-01248",  # ops Edges: no unsigned JWT role decode
    "LM-01390",  # CORS Allow-Headers no longer advertise ops secrets
    "LM-01469",  # lab fleaber_prod_defines.json anon JWT redacted
    "LM-01531",  # Caddy sensitiveProbe 404 live
    "LM-01388",  # same SPA catch-all hygiene (sensitive paths)
    "LM-01409",  # same HOST SPA mask for probe paths
    "LM-00699",  # guest purge cron scheduled + expired=0
    "LM-01618",  # auto-feedback cron active; concluido backlog 0
    "LM-01552",  # INFO bag vs attempt_total = split allocation by design
    "LM-01571",  # money write SECDEF EXECUTE not on authenticated
    "LM-01237",  # money write RPCs revoked from authenticated (probe)
    "LM-01419",  # Diretos bottom clearance vs Home nav
    "LM-01422",  # Diretos search = vendedora by design; Marketplace has title search
    "LM-01567",  # apex /register /shop /marketplace → Hub (not marketing SPA)
    "LM-01551",  # tip client amount capped €1–€250 (prior tip Edge)
    "LM-01424",  # TESTE-* SKUs unlisted from marketplace (36)
    "LM-01382",  # Hub archive main.dart.js anon JWTs redacted (74 files)
    "LM-01330",  # live Hub PROD fail-closed; staging ref is deny-check only
    "LM-01535",  # webhook ledger PK stripe_event_id + replay-safe settle path
    "LM-01536",  # refundSettleAmountMismatch on quote/settle disagree
    "LM-01608",  # stuck unpaid pendente>2d cancelled; listed_fully_held=0
    "LM-01117",  # maestroAutologin no longer unlocks via fleahub-lab path
    "LM-01553",  # INFO dual stamp cancelado_reembolsado by design
    "LM-01523",  # INFO guest/tips/prize residual — documented residual
    "LM-01161",  # no silent 2kg shipping fallback in PROD
    "LM-01279",  # profiles.phone anon SELECT denied
    "LM-01230",  # bundle total_eur catalog coerce trigger
    "LM-01232",  # expire matches cs_% on session id col
    "LM-01546",  # dispute freeze all bag orders sharing PI
    "LM-01368",  # shipping_cents_charged sealed once + residual healed
    "LM-01096",  # LRR live_item_id + requested_qty NOT NULL
    "LM-00954",  # phantom orphan worklist ID
    "LM-01391",  # auth-recover IP rate limit
    "LM-01534",  # SMS hook public surface 404
    "LM-01399",  # shared PI bag by design
    "LM-01061",  # cancel no wipe + cooldown
    "LM-01100",  # cancel trust wipe pair
    "LM-01109",  # LIVE qty teto per LRR line
    "LM-01246",  # fulfillAcceptedBundle client-only
    "LM-01564",  # finance quarantine money enforcement
    "LM-01236",  # client_idempotency unique already (paired 01362); null keys residual INFO
    "LM-01548",  # wallet_transactions ledger has no Stripe object cols by design (INFO)
    "LM-01242",  # device tokens hashed; no plaintext 6-digit codes
    "LM-01562",  # dual wallet stamps on cancelled w/ 0 txs healed
    "LM-00677",  # offer accept guards + no multi-pending residual
}
claimed |= EXTRA_FIXED

OWNER_DEFER = {
    "LM-00683": "Owner Stripe TEST cancel→expire→resume",
    "LM-00684": "Owner Stripe TEST cancel→expire→resume",
    "LM-00719": "Owner Stripe TEST cancel→expire→resume",
    "LM-01381": "Platform publishable anon JWT (long-lived) — Owner/platform",
    "LM-01324": "Owner-assist finance heal historical orphan pago",
    "LM-01221": "Same as LM-01324 orphan population",
    "LM-01351": "Owner-assist finance — historical pago without money signals (no C1 money mutate)",
    "LM-01361": "Owner-assist finance — pago without PaymentIntent (historical data)",
    "LM-01369": "Owner-assist finance — residual pago without payment proof",
    "LM-01537": "Owner-assist finance — pago with cents but no Stripe CS/PI",
    "LM-01541": "Owner-assist finance — legacy pago/enviado/entregue null Stripe",
    "LM-01565": "AASA TEAMID — Owner iOS Team ID / pre-launch",
    "LM-01529": "AASA — Owner TEAMID / Apple association (paired with LM-01565)",
    "LM-01561": "Owner workstation — local plaintext secrets (not repo PROD)",
    "LM-01396": "Owner network — DB direct host IPv6-only from this network",
    "LM-01386": "Owner ops — many QA APKs retained under trees (disk hygiene)",
    "LM-01162": "Owner/platform — Staging↔PROD drift is intentional until TEST retired",
    "LM-00706": "DPD OFF / NO-GO flags",
    "LM-01532": "Owner/platform — GoTrue /auth/v1/settings public with anon key (SDK needs)",
    "LM-01544": "Owner/platform — auth settings metadata (paired LM-01532)",
    "LM-01349": "Owner — incomplete credential rotation after secret-probe removal",
    "LM-01360": "Owner ops — seller deadline / weight / delta automation flags OFF",
    "LM-01371": "Owner ops — hourly Edge HTTP 5s timeouts (platform/cron budget)",
    "LM-01225": "Owner ops — schema_migrations tracking not exposed on pooler",
    "LM-01228": "Owner ops — local 20261112 mig drift vs PROD (paired 01225)",
    "LM-01563": "Owner-assist finance — paid without stripe events/modality (historical)",
    "LM-01517": "Owner/platform — pg_net net.* PUBLIC ACL owned by supabase_admin (postgres cannot revoke)",
}

# Only real DPD label/create/carrier-ops Owner-defer (not every logistics title)
DPD_OWNER = re.compile(
    r"etiqueta|label create|Gerar etiqueta|DPD legacy|carrier charge|peso DPD|shipping delta|quote claimed|Twin order|Combo peso|oversell key|Hand delivery / off-platform|substring mao|Classificação «entrega em mão»|fixture apagada",
    re.I,
)

cls = json.loads(CLS.read_text(encoding="utf-8"))
bucket_of = {}
for bucket, items in (cls.get("groups") or {}).items():
    for it in items:
        bucket_of[it.get("id")] = bucket

rows = list(csv.DictReader(CSV.open(encoding="utf-8")))
still = []
for r in rows:
    lid = ""
    for k, v in r.items():
        if "lm_seq" in k.lower() and str(v).startswith("LM-"):
            lid = str(v).strip()
            break
    if not lid:
        continue
    title = (r.get("descricao") or r.get("funcionalidade") or "")[:200]
    modulo = r.get("modulo") or ""
    if lid in claimed and lid not in OWNER_DEFER:
        continue
    reason = None
    status = "open_c1"
    if lid in OWNER_DEFER:
        status = "owner_defer"
        reason = OWNER_DEFER[lid]
    elif DPD_OWNER.search(title) or (
        "logística/DPD" in modulo and DPD_OWNER.search(title + " " + modulo)
    ):
        status = "owner_defer"
        reason = "DPD OFF / NO-GO (label/carrier/ops)"
    # owner_assist_retest that are PASS revalidation only
    elif bucket_of.get(lid) == "owner_assist_retest" and "PASS_ATUAL" in title:
        status = "owner_assist_retest"
        reason = "Owner/C3 PASS FIRME retest — code already claimed elsewhere or historical PASS"
    still.append(
        {
            "id": lid,
            "modulo": modulo,
            "title": title[:160],
            "bucket": bucket_of.get(lid),
            "status": status,
            "reason": reason,
        }
    )

for lid, reason in OWNER_DEFER.items():
    if not any(x["id"] == lid for x in still):
        still.append(
            {
                "id": lid,
                "modulo": "",
                "title": "",
                "bucket": bucket_of.get(lid),
                "status": "owner_defer",
                "reason": reason,
            }
        )

open_c1 = [x for x in still if x["status"] == "open_c1"]
owner_def = [x for x in still if x["status"] == "owner_defer"]
owner_retest = [x for x in still if x["status"] == "owner_assist_retest"]

out = {
    "csv_total": len(rows),
    "ids_claimed_count": len(claimed),
    "open_c1_count": len(open_c1),
    "owner_defer_count": len(owner_def),
    "owner_assist_retest_count": len(owner_retest),
    "open_c1": sorted(open_c1, key=lambda x: x["id"]),
    "owner_defer": sorted(owner_def, key=lambda x: x["id"]),
    "owner_assist_retest": sorted(owner_retest, key=lambda x: x["id"]),
    "extra_fixed_this_sweep": sorted(EXTRA_FIXED),
}
OUT.write_text(json.dumps(out, indent=2, ensure_ascii=False), encoding="utf-8")
print(
    json.dumps(
        {
            "csv_total": out["csv_total"],
            "claimed": out["ids_claimed_count"],
            "open_c1": out["open_c1_count"],
            "owner_defer": out["owner_defer_count"],
            "owner_assist_retest": out["owner_assist_retest_count"],
            "open_ids": [x["id"] for x in out["open_c1"]],
            "owner_defer_ids": [x["id"] for x in out["owner_defer"]],
        },
        indent=2,
        ensure_ascii=False,
    )
)
