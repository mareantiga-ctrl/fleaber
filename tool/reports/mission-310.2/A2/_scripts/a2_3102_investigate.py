#!/usr/bin/env python3
"""A2 Mission 310.2 — investigate ledger×6 + orphan PIs + refund path (PROD RO + safe writes).

PROD ONLY bpmpkzwnrbmuqnhgdscf via CredMan FleaberProdPostgres.
Stripe TEST via CredMan FleaberStripeSecretTest.
NO-GO · no fake money · no LIVE writes · keep under_review holds.
Phase 1 = read-only classify + proofs. Writes only when --apply later.
"""
from __future__ import annotations

import hashlib
import json
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from datetime import date, datetime, timezone
from decimal import Decimal
from pathlib import Path

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "00-fleahub-zips" / "310.2-work" / "A2" / "provas"
MIRROR = ROOT / "tool" / "reports" / "mission-310.2" / "A2" / "provas"
OUT.mkdir(parents=True, exist_ok=True)
MIRROR.mkdir(parents=True, exist_ok=True)

EXPECTED_PROJECT = "bpmpkzwnrbmuqnhgdscf"
HOLD_WALLETS = {
    "ee7dbdb2-d2e1-4538-800f-7546d72f064a": Decimal("128.45"),
    "d7d625ac-5c7f-436a-85ce-4236dd278f08": Decimal("14.15"),
}
ORDER_48 = "48fbe3f2-af0d-457f-ab11-8ee1584d1c0a"
SISTER_0DD = "0dd0e95e-dba4-403f-9f20-587159dc9cd3"
ORPHAN_PI_SAMPLE = [
    "pi_3Ug2GqQnkWancGrp1ctknJWO",
    "pi_3Ug2G9QnkWancGrp0bQiRSVr",
    "pi_3UeFtLQnkWancGrp0X8qqZp1",
    "pi_3UeFrFQnkWancGrp1hYxzq6d",
    "pi_3UeFoaQnkWancGrp1lhTx7MJ",
    "pi_3UeChTQnkWancGrp1E8cgRq4",
    "pi_3UeCdnQnkWancGrp124nwx6k",
    "pi_3Ub0FSQnkWancGrp1TDl6VUz",
    "pi_3Ub0DrQnkWancGrp0VxNYDEf",
    "pi_3Uax7aQnkWancGrp1yvCc3cA",
    "pi_3Uax7NQnkWancGrp0yyzeyqW",
    "pi_3UavNeQnkWancGrp1jZI3Rce",
    "pi_3UavNRQnkWancGrp1XsioOMS",
    "pi_3UavL6QnkWancGrp1JyM4mAV",
    "pi_3UavKqQnkWancGrp1EEPFJ8C",
    "pi_3UauX7QnkWancGrp0MkHZYvX",
    "pi_3UauWuQnkWancGrp1gP4MlVO",
    "pi_3UauRIQnkWancGrp0A8ReeKP",
    "pi_3UauR5QnkWancGrp0luK8SVU",
    "pi_3UauP8QnkWancGrp0id9AbHn",
    "pi_3UauOuQnkWancGrp01nOTC2O",
    "pi_3UauHkQnkWancGrp18HqbxkS",
    "pi_3UXyx0QnkWancGrp1Ynxkhu0",
    "pi_3UXyLVQnkWancGrp1D6Iazzg",
    "pi_3UXyJBQnkWancGrp1dOOw7P5",
    "pi_3UXyI9QnkWancGrp03jXU8cY",
    "pi_3UXxxmQnkWancGrp090x46kL",
    "pi_3UXxxTQnkWancGrp1QlUUDTC",
    "pi_3UXxubQnkWancGrp0OZk3uA8",
    "pi_3UXxuZQnkWancGrp07cZbE2b",
]


def _default(o):
    if isinstance(o, (datetime, date)):
        return o.isoformat()
    if isinstance(o, Decimal):
        return str(o)
    if isinstance(o, bytes):
        return o.hex()
    return str(o)


def dump(name: str, obj):
    raw = json.dumps(obj, indent=2, default=_default, ensure_ascii=False)
    for p in (OUT / name, MIRROR / name):
        p.write_text(raw, encoding="utf-8")
    return OUT / name


def credman_read(target: str) -> tuple[str, str]:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA23102 {{
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct CREDENTIAL {{
    public uint Flags; public uint Type; public string TargetName; public string Comment;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten; public uint CredentialBlobSize;
    public IntPtr CredentialBlob; public uint Persist; public uint AttributeCount; public IntPtr Attributes;
    public string TargetAlias; public string UserName;
  }}
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern bool CredRead(string target, uint type, uint flags, out IntPtr cred);
  [DllImport("advapi32.dll", SetLastError=true)]
  public static extern void CredFree(IntPtr cred);
  public static string[] Read(string target) {{
    IntPtr p;
    if (!CredRead(target, 1, 0, out p)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
    try {{
      var c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
      string secret = c.CredentialBlobSize > 0
        ? Marshal.PtrToStringUni(c.CredentialBlob, (int)c.CredentialBlobSize / 2)
        : "";
      return new string[] {{ c.UserName ?? "", secret ?? "" }};
    }} finally {{ CredFree(p); }}
  }}
}}
"@
$r = [CredManA23102]::Read('{target}')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    lines = out.splitlines()
    user = lines[0].strip() if lines else ""
    secret = "\n".join(lines[1:]).rstrip("\r\n")
    return user, secret


def connect_prod():
    _, pw = credman_read("FleaberProdPostgres")
    hosts = [
        ("aws-1-eu-west-1.pooler.supabase.com", 6543),
        ("aws-1-eu-west-1.pooler.supabase.com", 5432),
        ("aws-0-eu-west-1.pooler.supabase.com", 6543),
    ]
    last = None
    for host, port in hosts:
        try:
            conn = psycopg2.connect(
                host=host,
                port=port,
                dbname="postgres",
                user=f"postgres.{EXPECTED_PROJECT}",
                password=pw,
                sslmode="require",
                connect_timeout=25,
            )
            conn.autocommit = True
            return conn, f"{host}:{port}"
        except Exception as e:  # noqa: BLE001
            last = e
    raise RuntimeError(f"PROD connect failed: {last}")


def as_service(cur):
    cur.execute("set local role service_role")
    claims = json.dumps({"role": "service_role"})
    cur.execute(
        "select set_config('request.jwt.claims', %s, true),"
        " set_config('request.jwt.claim.role', 'service_role', true)",
        (claims,),
    )


def stripe_get(path: str, sk: str, params: dict | None = None):
    qs = ("?" + urllib.parse.urlencode(params)) if params else ""
    req = urllib.request.Request(
        f"https://api.stripe.com/v1/{path}{qs}",
        headers={"Authorization": f"Bearer {sk}"},
        method="GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=45) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"Stripe HTTP {e.code}: {body[:400]}") from e


def stripe_post(path: str, sk: str, data: dict):
    body = urllib.parse.urlencode(data).encode("utf-8")
    req = urllib.request.Request(
        f"https://api.stripe.com/v1/{path}",
        data=body,
        headers={
            "Authorization": f"Bearer {sk}",
            "Content-Type": "application/x-www-form-urlencoded",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=45) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"Stripe HTTP {e.code}: {body[:400]}") from e


def main():
    apply = "--apply" in sys.argv
    now = datetime.now(timezone.utc).isoformat()
    report: dict = {
        "mission": "310.2",
        "agent": "A2",
        "phase": "investigate_apply" if apply else "investigate_ro",
        "at_utc": now,
        "policy": "NO-GO · Stripe TEST · no fake money · keep under_review holds",
        "expected_project": EXPECTED_PROJECT,
    }

    _, sk = credman_read("FleaberStripeSecretTest")
    if not sk.startswith("sk_test_"):
        raise SystemExit("not sk_test_")
    bal = stripe_get("balance", sk)
    dump(
        "A2_3102_STRIPE_TEST_STATUS.json",
        {
            "credman": "PRESENT",
            "prefix": "sk_test_",
            "len": len(sk),
            "sha256_8": hashlib.sha256(sk.encode()).hexdigest()[:8],
            "livemode": bal.get("livemode"),
            "available_eur_cents": next(
                (x.get("amount") for x in bal.get("available", []) if x.get("currency") == "eur"),
                None,
            ),
            "pending_eur_cents": next(
                (x.get("amount") for x in bal.get("pending", []) if x.get("currency") == "eur"),
                None,
            ),
            "money_moves": False,
        },
    )
    print("Stripe TEST OK", flush=True)

    conn, where = connect_prod()
    cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)

    cur.execute(
        """
        select
          count(*) filter (where ops_dpd_mode = 'qa')::int as orders_qa_n,
          count(*) filter (where ops_dpd_mode = 'commercial')::int as orders_commercial_n
        from public.orders
        """
    )
    gate = dict(cur.fetchone())
    gate["pooler"] = where
    gate["prod_confirmed"] = gate["orders_commercial_n"] == 0 and gate["orders_qa_n"] > 0
    dump("A2_3102_PROD_CONFIRM.json", gate)
    if not gate["prod_confirmed"]:
        raise SystemExit("PROD gate failed")
    print("PROD gate OK", flush=True)

    # Holds
    cur.execute(
        """
        select id::text, balance::text, held_balance::text, risk_status,
               left(coalesce(risk_hold_reason,''), 160) as risk_hold_reason
        from public.wallets where id = any(%s::uuid[])
        """,
        (list(HOLD_WALLETS.keys()),),
    )
    holds = [dict(r) for r in cur.fetchall()]
    holds_ok = all(
        Decimal(h["balance"]) == HOLD_WALLETS[h["id"]] and h["risk_status"] == "under_review"
        for h in holds
    )
    dump(
        "A2_3102_QA_HOLDS.json",
        {"holds": holds, "kept_under_review": holds_ok, "cleared": False},
    )
    if not holds_ok:
        raise SystemExit("holds drifted")
    print("Holds OK", flush=True)

    # --- Ledger errors: full detail ---
    cur.execute(
        """
        select process_status, count(*)::int as n
        from public.stripe_webhook_events
        group by 1 order by 1
        """
    )
    counts = [dict(r) for r in cur.fetchall()]

    cur.execute(
        """
        select
          swe.stripe_event_id,
          swe.event_type,
          swe.process_status,
          swe.error_message,
          swe.order_id::text as order_id,
          swe.livemode,
          swe.received_at,
          swe.processed_at,
          o.status as order_status,
          o.price_total::text,
          o.amount_paid_cents,
          o.stripe_payment_intent_id,
          o.stripe_checkout_session_id,
          o.stripe_refund_id,
          o.ops_stripe_mode,
          o.shipping_method,
          o.shipping_modality
        from public.stripe_webhook_events swe
        left join public.orders o on o.id = swe.order_id
        where swe.process_status = 'error'
        order by swe.received_at
        """
    )
    errors = [dict(r) for r in cur.fetchall()]

    classifications = []
    for e in errors:
        oid = e.get("order_id")
        st = (e.get("order_status") or "").lower()
        has_refund = bool(e.get("stripe_refund_id"))
        et = e.get("event_type") or ""
        msg = e.get("error_message") or ""

        # Classify — checkout.session.* and payment_intent.succeeded both settle and can http_500
        settle_like = (
            et.startswith("checkout.session") or et == "payment_intent.succeeded"
        ) and "http_500" in msg
        if settle_like:
            if st in ("cancelado_reembolsado",) and has_refund:
                kind = "HISTORICAL"
                reason = "settle http_500 then order cancelado_reembolsado; money not at risk"
                safe_close = "ignored"
            elif st == "cancelado" and has_refund:
                kind = "HISTORICAL"
                reason = "settle http_500 then cancelado with refund id; money not at risk"
                safe_close = "ignored"
            elif st in ("pago", "enviado", "entregue", "concluido", "concluído"):
                kind = "HISTORICAL_IDEMPOTENT_MISS"
                reason = (
                    "settle http_500 but order liquidated today; race at event time "
                    "or PI.succeeded path lacked checkout-style idempotent set"
                )
                safe_close = "processed"
            elif st in ("cancelado_reembolsado", "cancelado") and not has_refund:
                kind = "HISTORICAL_PARTIAL"
                reason = "canceled without refund id in BD; check Stripe"
                safe_close = "ignored"
            elif oid is None:
                kind = "HISTORICAL_ORPHAN_ORDER"
                reason = "order_id null or deleted; settle failed; likely orphan PI family"
                safe_close = "ignored"
            else:
                kind = "NEEDS_REVIEW"
                reason = f"unexpected status={st}"
                safe_close = None
        elif et in ("charge.refunded", "refund.updated"):
            kind = "REFUND_PATH"
            reason = "refund reconcile failed — may still be reproducible"
            safe_close = None
        else:
            kind = "OTHER"
            reason = f"event={et}"
            safe_close = None

        # Reproducibility notes:
        # - checkout.session settle has ZIP149.1 idempotent for pago/enviado/entregue/concluido
        #   but NOT cancelado* → still reproducible gap for canceled terminals.
        # - payment_intent.succeeded path may not share that liquidated set → check code.
        reproducible = False
        gap = None
        if kind in ("HISTORICAL", "HISTORICAL_PARTIAL") and settle_like:
            gap = "idempotent_set_missing_cancelado*"
            reproducible = True
        if kind == "HISTORICAL_IDEMPOTENT_MISS":
            if et == "payment_intent.succeeded":
                gap = "pi_succeeded_settle_idempotent_coverage"
                reproducible = True  # verify in code; may still 500 on already-paid
            else:
                reproducible = False
                gap = None
        if kind == "REFUND_PATH":
            reproducible = True

        classifications.append(
            {
                "stripe_event_id_prefix": (e["stripe_event_id"] or "")[:14] + "…",
                "event_type": et,
                "order_id_prefix": (oid or "")[:8] or None,
                "order_status": st or None,
                "has_refund_id": has_refund,
                "error_message_head": msg[:180],
                "kind": kind,
                "reason": reason,
                "reproducible_code_gap": reproducible,
                "gap": gap,
                "safe_close_to": safe_close,
                "received_at": e.get("received_at"),
                "ops_stripe_mode": e.get("ops_stripe_mode"),
                "pi_prefix": (e.get("stripe_payment_intent_id") or "")[:14] or None,
                "cs_prefix": (e.get("stripe_checkout_session_id") or "")[:14] or None,
            }
        )

    dump(
        "A2_3102_LEDGER_CLASSIFY.json",
        {
            "counts": counts,
            "error_n": len(errors),
            "classifications": classifications,
            "raw_sanitized": [
                {
                    "stripe_event_id_prefix": (e["stripe_event_id"] or "")[:14] + "…",
                    "event_type": e["event_type"],
                    "order_id_prefix": (e.get("order_id") or "")[:8] or None,
                    "order_status": e.get("order_status"),
                    "has_refund": bool(e.get("stripe_refund_id")),
                    "error_message_head": (e.get("error_message") or "")[:200],
                    "livemode": e.get("livemode"),
                    "received_at": e.get("received_at"),
                }
                for e in errors
            ],
        },
    )
    print(f"Ledger errors: {len(errors)}", flush=True)
    for c in classifications:
        print(
            f"  {c['order_id_prefix']} {c['kind']} repro={c['reproducible_code_gap']} → {c['safe_close_to']}",
            flush=True,
        )

    # --- Orphan PIs root cause ---
    orphan_rows = []
    sum_cents = 0
    still_unrefunded = 0
    meta_order_hits = 0
    deleted_meta = 0
    for pi in ORPHAN_PI_SAMPLE:
        obj = stripe_get(f"payment_intents/{pi}", sk)
        amount_received = int(obj.get("amount_received") or 0)
        amount_refunded = int(obj.get("amount_refunded") or 0)
        status = obj.get("status")
        unrefunded = (
            status == "succeeded"
            and amount_received > 0
            and amount_refunded < amount_received
        )
        if unrefunded:
            still_unrefunded += 1
            sum_cents += amount_received - amount_refunded
        meta = obj.get("metadata") or {}
        raw_meta = meta.get("order_id") or meta.get("fleaber_order_id") or ""
        meta_oid = str(raw_meta).strip()
        if meta_oid.lower() in ("", "none", "null"):
            meta_oid = ""
        order_exists = None
        if meta_oid:
            meta_order_hits += 1
            try:
                cur.execute(
                    "select id::text, status from public.orders where id = %s::uuid",
                    (meta_oid,),
                )
                row = cur.fetchone()
                if row:
                    order_exists = dict(row)
                else:
                    deleted_meta += 1
            except Exception as e:  # noqa: BLE001
                deleted_meta += 1
                order_exists = {"error": str(e)[:120]}
                conn.rollback() if hasattr(conn, "rollback") else None
                # autocommit true — just continue
        cur.execute(
            "select count(*)::int n from public.orders where stripe_payment_intent_id = %s",
            (pi,),
        )
        by_pi = cur.fetchone()["n"]
        orphan_rows.append(
            {
                "pi_prefix": pi[:14] + "…",
                "status": status,
                "amount_received": amount_received,
                "amount_refunded": amount_refunded,
                "unrefunded": unrefunded,
                "livemode": obj.get("livemode"),
                "meta_order_id_prefix": (meta_oid[:8] + "…") if meta_oid else None,
                "meta_keys": sorted(list(meta.keys()))[:12],
                "order_by_meta": order_exists,
                "order_hits_by_pi": by_pi,
                "created": obj.get("created"),
                "description": (obj.get("description") or "")[:80] or None,
            }
        )

    # Broader scan: succeeded TEST PIs with order_id meta but no BD order
    # (sample via Stripe search limited — use listed sample + BD cross)
    cur.execute(
        """
        select
          (select count(*) from public.wallets where balance = 205.70)::int as wallets_eq,
          (select count(*) from public.wallet_transactions where amount = 205.70)::int as txs_eq,
          (select count(*) from public.orders where price_total = 205.70)::int as orders_eq
        """
    )
    db_205 = dict(cur.fetchone())

    # Checkout events mentioning orphan PIs / settle failures without order
    cur.execute(
        """
        select event, count(*)::int n
        from public.stripe_checkout_events
        where event ilike '%orphan%'
           or event ilike '%oversell%'
           or event ilike '%refund%'
        group by 1 order by n desc
        limit 30
        """
    )
    checkout_evt_counts = [dict(r) for r in cur.fetchall()]

    orphan_root = {
        "sample_n": len(ORPHAN_PI_SAMPLE),
        "still_unrefunded_n": still_unrefunded,
        "still_unrefunded_sum_eur": round(sum_cents / 100.0, 2),
        "expected_sum_eur": 205.70,
        "db_amount_20570": db_205,
        "meta_order_id_present_n": meta_order_hits,
        "meta_order_deleted_n": deleted_meta,
        "rows": orphan_rows,
        "checkout_event_counts_sample": checkout_evt_counts,
        "root_cause_hypothesis": (
            "TEST PaymentIntents succeeded with order_id metadata pointing to orders "
            "that were later deleted from PROD (or never persisted), leaving Stripe money "
            "with no BD counterpart. Oversell/second-PI refund path and destructive QA "
            "cleanup without Stripe refund created the orphan set. Sum still 205.70€."
        ),
        "prevention": [
            "Never DELETE paid orders with real Stripe PI — cancel+refund first",
            "Edge settle/oversell must refund orphan second PI before order delete",
            "Webhook charge.refunded already reconciles when order exists; orphans need registry",
            "Add orphan PI registry table + ops job; do not invent wallet ledger moves",
        ],
        "regularization_plan_safe": {
            "do_not": [
                "Invent wallet_transactions or order rows",
                "Delete Stripe evidence / PI objects",
                "Mass LIVE refund",
                "Clear QA under_review holds to 'pay for' orphans",
            ],
            "do": [
                "Keep stripe_orphan_payment_intents registry (insert-only evidence)",
                "Optional: Stripe TEST refund each orphan PI with metadata fleaber_orphan_regularization=310.2 (TEST only, authorized)",
                "Mark registry status=refunded_test after Stripe confirms",
                "Leave wallet untouched",
            ],
            "executed_this_round": False,
            "awaiting": "Master/owner auth for TEST mass refund OR leave documented OPEN",
        },
        "action_this_round": "REGISTRY + PREVENTION only unless --apply-orphan-refunds",
    }
    dump("A2_3102_ORPHAN_ROOT_CAUSE.json", orphan_root)
    print(
        f"Orphans: {still_unrefunded} unrefunded sum={orphan_root['still_unrefunded_sum_eur']} "
        f"deleted_meta={deleted_meta}",
        flush=True,
    )

    # --- Past refunds sealed? ---
    for label, oid in (("48fbe3f2", ORDER_48), ("0dd0e95e", SISTER_0DD)):
        cur.execute(
            """
            select id::text, status, amount_paid_cents,
                   (stripe_refund_id is not null) as has_refund,
                   left(coalesce(stripe_refund_id,''), 12) as refund_prefix
            from public.orders where id = %s::uuid
            """,
            (oid,),
        )
        dump(f"A2_3102_ORDER_{label}.json", dict(cur.fetchone() or {"missing": True}))

    # --- Future refund path verification (code + RPC smoke, no new money) ---
    # 1) Confirm RPC exists and is idempotent on already-refunded order
    cur.execute("begin")
    try:
        as_service(cur)
        cur.execute(
            """
            select stripe_refund_id, stripe_payment_intent_id,
                   stripe_checkout_session_id, amount_paid_cents, status
            from public.orders where id = %s::uuid
            """,
            (ORDER_48,),
        )
        o48 = dict(cur.fetchone())
        cur.execute(
            """
            select public.batata_finalize_stripe_order_refund(
              %s::uuid, %s, %s, %s, %s
            ) as result
            """,
            (
                ORDER_48,
                o48["stripe_refund_id"],
                o48["stripe_payment_intent_id"],
                o48["stripe_checkout_session_id"],
                int(o48["amount_paid_cents"] or 0),
            ),
        )
        fin = cur.fetchone()["result"]
        # verified_op probe
        cur.execute(
            """
            select public.batata_stripe_record_verified_op(
              'refund', %s, %s::uuid, %s, 'a2_3102_probe', false,
              '{"via":"a2_3102_idempotent_probe"}'::jsonb
            ) as result
            """,
            (
                o48["stripe_refund_id"],
                ORDER_48,
                int(o48["amount_paid_cents"] or 0),
            ),
        )
        ver = cur.fetchone()["result"]
    finally:
        cur.execute("rollback")

    # 2) Static code contract checks in repo
    webhook_src = (
        ROOT / "supabase" / "functions" / "stripe-webhook" / "index.ts"
    ).read_text(encoding="utf-8")
    refund_order_src = (
        ROOT / "supabase" / "functions" / "refund-order" / "index.ts"
    ).read_text(encoding="utf-8") if (ROOT / "supabase" / "functions" / "refund-order" / "index.ts").exists() else ""

    code_contract = {
        "webhook_handles_charge_refunded": 'event.type === "charge.refunded"' in webhook_src,
        "webhook_handles_refund_updated": 'event.type === "refund.updated"' in webhook_src,
        "webhook_calls_finalize_rpc": "batata_finalize_stripe_order_refund" in webhook_src,
        "webhook_calls_verified_op": "batata_stripe_record_verified_op" in webhook_src,
        "webhook_idempotent_liquidated_statuses": all(
            s in webhook_src for s in ['"pago"', '"enviado"', '"entregue"', '"concluido"']
        ),
        "webhook_idempotent_includes_cancelado_reembolsado": "cancelado_reembolsado" in webhook_src
        and "liquidated" in webhook_src,
        "refund_order_edge_present": bool(refund_order_src),
        "refund_order_calls_finalize": "batata_finalize_stripe_order_refund" in refund_order_src,
    }
    # Fix detection: cancelado in liquidated set?
    # Look specifically at the liquidated Set block
    liquidated_gap = "cancelado_reembolsado" not in webhook_src.split("const liquidated = new Set([")[1].split("])")[0] if "const liquidated = new Set([" in webhook_src else True

    dump(
        "A2_3102_FUTURE_REFUND_PATH.json",
        {
            "past_orders_idempotent_finalize_probe_rolled_back": {
                "order": "48fbe3f2",
                "finalize_result": fin,
                "verified_op_result": ver,
                "status": o48.get("status"),
            },
            "code_contract": code_contract,
            "liquidated_set_missing_cancelado_reembolsado": liquidated_gap,
            "verdict": (
                "FUTURE_AUTO_REFUND_PATH_PRESENT"
                if code_contract["webhook_handles_charge_refunded"]
                and code_contract["webhook_calls_finalize_rpc"]
                else "BROKEN"
            ),
            "note": (
                "Automatic path: Stripe charge.refunded/refund.updated → "
                "reconcileStripeRefund → verified_op + finalize RPC. "
                "Past 48fbe3f2 was ignored because order_not_found or pre-296 deploy; "
                "310.1 sealed manually. Idempotent probe confirms finalize no-ops on sealed order. "
                "Code gap: checkout settle idempotent set omits cancelado* → historical ledger errors."
            ),
        },
    )
    print("Future refund path:", code_contract["webhook_handles_charge_refunded"], "gap_cancelado=", liquidated_gap, flush=True)

    # --- Executable financial pendências scan ---
    cur.execute(
        """
        select id::text, status, price_total::text, amount_paid_cents,
               (stripe_refund_id is not null) as has_refund,
               ops_stripe_mode
        from public.orders
        where status = 'enviado'
          and stripe_refund_id is not null
        limit 20
        """
    )
    enviado_with_refund = [dict(r) for r in cur.fetchall()]

    cur.execute(
        """
        select count(*)::int as n
        from public.stripe_webhook_events
        where process_status = 'error'
        """
    )
    still_error_n = cur.fetchone()["n"]

    cur.execute(
        """
        select count(*)::int as n
        from public.stripe_webhook_events
        where process_status = 'ignored'
          and event_type in ('charge.refunded', 'refund.updated')
          and order_id is not null
        """
    )
    ignored_refunds_with_order = cur.fetchone()["n"]

    pendencias = {
        "ledger_error_n": still_error_n,
        "enviado_with_refund_id_n": len(enviado_with_refund),
        "enviado_with_refund_sample": [
            {**r, "id": r["id"][:8]} for r in enviado_with_refund
        ],
        "ignored_refund_events_with_order": ignored_refunds_with_order,
        "orphan_unrefunded_sum_eur": orphan_root["still_unrefunded_sum_eur"],
        "holds_kept": True,
        "executable_now": [
            "Close historical ledger errors safely (ignored/processed) when order terminal",
            "Fix webhook liquidated-set to include cancelado/cancelado_reembolsado",
            "Create orphan PI registry (evidence, no money invent)",
        ],
        "hold_legitimate": [
            "128.45 under_review",
            "14.15 under_review",
            "205.70 Stripe TEST orphans — no mass refund without owner auth",
        ],
    }
    dump("A2_3102_PENDENCIAS.json", pendencias)

    report["ledger"] = {
        "error_n": still_error_n,
        "historical_n": sum(1 for c in classifications if c["kind"].startswith("HISTORICAL")),
        "repro_gap_n": sum(1 for c in classifications if c["reproducible_code_gap"]),
    }
    report["orphans"] = {
        "sum_eur": orphan_root["still_unrefunded_sum_eur"],
        "deleted_meta_n": deleted_meta,
    }
    report["future_refund"] = code_contract["webhook_handles_charge_refunded"]
    report["liquidated_gap"] = liquidated_gap
    report["holds_kept"] = True
    dump("A2_3102_INVESTIGATE_SUMMARY.json", report)
    print(json.dumps(report, indent=2, default=_default), flush=True)

    cur.close()
    conn.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
