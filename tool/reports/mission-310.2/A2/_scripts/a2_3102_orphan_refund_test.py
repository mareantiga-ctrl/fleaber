#!/usr/bin/env python3
"""A2 310.2 GO CONDICIONADO — refund orphan Stripe TEST PIs ≤205.70€.

Per-PI gates (all required):
  - sk_test_ only
  - livemode=false
  - PI status succeeded (or already refunded → idempotent skip)
  - amount_refunded < amount_received
  - no valid BD order by meta order_id / fleaber_order_id / PI id
  - no wallet obligation / verified_op for this PI
  - cumulative refund ≤ 20570 cents
  - idempotency key fleaber_orphan_3102_<pi>

Preserves registry evidence; status → refunded_test. No invent credits. KEEP holds.
"""
from __future__ import annotations

import json
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import date, datetime, timezone
from decimal import Decimal
from pathlib import Path

import psycopg2
import psycopg2.extras

WT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a2-3102")
OUT = WT / "00-fleahub-zips" / "310.2-work" / "A2" / "provas"
MIRROR = WT / "tool" / "reports" / "mission-310.2" / "A2" / "provas"
OUT.mkdir(parents=True, exist_ok=True)
MIRROR.mkdir(parents=True, exist_ok=True)
EXPECTED = "bpmpkzwnrbmuqnhgdscf"
CAP_CENTS = 20570
HOLD_WALLETS = {
    "ee7dbdb2-d2e1-4538-800f-7546d72f064a": Decimal("128.45"),
    "d7d625ac-5c7f-436a-85ce-4236dd278f08": Decimal("14.15"),
}


def _default(o):
    if isinstance(o, (datetime, date)):
        return o.isoformat()
    if isinstance(o, Decimal):
        return str(o)
    return str(o)


def dump(name: str, obj) -> None:
    raw = json.dumps(obj, indent=2, default=_default, ensure_ascii=False)
    for p in (OUT / name, MIRROR / name):
        p.write_text(raw, encoding="utf-8")
    print("wrote", name, flush=True)


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA23102orf {{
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
        ? Marshal.PtrToStringUni(c.CredentialBlob, (int)c.CredentialBlobSize / 2) : "";
      return new string[] {{ c.UserName ?? "", secret ?? "" }};
    }} finally {{ CredFree(p); }}
  }}
}}
"@
$r = [CredManA23102orf]::Read('{target}')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return "\n".join(out.splitlines()[1:]).rstrip("\r\n")


def stripe_req(method: str, path: str, sk: str, params: dict | None = None, idem: str | None = None):
    data = None
    url = f"https://api.stripe.com/v1/{path}"
    headers = {"Authorization": f"Bearer {sk}"}
    if idem:
        headers["Idempotency-Key"] = idem
    if params is not None:
        data = urllib.parse.urlencode(params, doseq=True).encode("utf-8")
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return json.loads(resp.read().decode("utf-8")), resp.status
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", errors="replace")
        try:
            parsed = json.loads(body)
        except Exception:
            parsed = {"raw": body}
        return parsed, e.code


def uuidish(s: str | None) -> bool:
    if not s:
        return False
    s = s.strip()
    return len(s) == 36 and s.count("-") == 4


def main() -> int:
    sk = credman("FleaberStripeSecretTest")
    if not sk.startswith("sk_test_"):
        raise SystemExit("REFUSE: not sk_test_")
    pw = credman("FleaberProdPostgres")
    conn = psycopg2.connect(
        host="aws-1-eu-west-1.pooler.supabase.com",
        port=6543,
        dbname="postgres",
        user=f"postgres.{EXPECTED}",
        password=pw,
        sslmode="require",
        connect_timeout=25,
    )
    conn.autocommit = True
    cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)

    # Holds must stay
    cur.execute(
        "select id::text, balance::text, risk_status from public.wallets where id = any(%s::uuid[])",
        (list(HOLD_WALLETS.keys()),),
    )
    holds_before = [dict(r) for r in cur.fetchall()]
    if not all(
        Decimal(h["balance"]) == HOLD_WALLETS[h["id"]] and h["risk_status"] == "under_review"
        for h in holds_before
    ):
        dump("A2_3102_ORPHAN_REFUND_ABORT_HOLDS.json", holds_before)
        raise SystemExit("REFUSE: holds drifted before refund")
    dump("A2_3102_ORPHAN_REFUND_HOLDS_BEFORE.json", holds_before)

    cur.execute(
        """
        select stripe_payment_intent_id, amount_received_cents, amount_refunded_cents,
               currency, livemode, meta_order_id, meta_order_exists_in_bd, status, notes, mission_tag
        from public.stripe_orphan_payment_intents
        where mission_tag = '310.2'
        order by stripe_payment_intent_id
        """
    )
    rows = [dict(r) for r in cur.fetchall()]
    if len(rows) < 1:
        raise SystemExit("no registry rows")

    results = []
    refunded_cents_total = 0
    skipped = 0
    refunded_n = 0
    already_n = 0
    failed = []

    for reg in rows:
        pi = reg["stripe_payment_intent_id"]
        entry = {
            "pi": pi,
            "registry_status_before": reg["status"],
            "action": None,
            "gates": {},
        }

        if reg["status"] == "refunded_test":
            entry["action"] = "skip_already_registry_refunded"
            already_n += 1
            results.append(entry)
            continue

        obj, code = stripe_req("GET", f"payment_intents/{pi}", sk)
        if code != 200:
            entry["action"] = "fail_stripe_get"
            entry["http"] = code
            entry["stripe"] = obj
            failed.append(entry)
            results.append(entry)
            continue

        livemode = bool(obj.get("livemode"))
        status = str(obj.get("status") or "")
        amount = int(obj.get("amount_received") or obj.get("amount") or 0)
        amount_refunded = int(obj.get("amount_refunded") or 0)
        currency = str(obj.get("currency") or "eur").lower()
        meta = obj.get("metadata") or {}
        if not isinstance(meta, dict):
            meta = {}
        meta_oid = (
            str(meta.get("order_id") or meta.get("fleaber_order_id") or "").strip()
            or None
        )

        entry["gates"] = {
            "livemode_false": livemode is False,
            "currency_eur": currency == "eur",
            "status_ok": status in ("succeeded", "canceled"),
            "has_unrefunded": amount > amount_refunded,
            "amount": amount,
            "amount_refunded": amount_refunded,
            "meta_order_id": meta_oid,
        }

        if livemode:
            entry["action"] = "refuse_livemode"
            failed.append(entry)
            results.append(entry)
            continue
        if currency != "eur":
            entry["action"] = "refuse_currency"
            failed.append(entry)
            results.append(entry)
            continue

        # Already fully refunded on Stripe → mark registry, no new refund
        if amount > 0 and amount_refunded >= amount:
            cur.execute(
                """
                update public.stripe_orphan_payment_intents
                set amount_refunded_cents = %s,
                    status = 'refunded_test',
                    notes = coalesce(notes,'') || ' | idempotent: already fully refunded on Stripe TEST',
                    updated_at = now()
                where stripe_payment_intent_id = %s
                """,
                (amount_refunded, pi),
            )
            entry["action"] = "mark_already_refunded_stripe"
            already_n += 1
            results.append(entry)
            continue

        if status not in ("succeeded",):
            # canceled with unrefunded is unusual; skip safely
            entry["action"] = "skip_status_" + status
            skipped += 1
            results.append(entry)
            continue

        unrefunded = max(amount - amount_refunded, 0)
        if unrefunded <= 0:
            entry["action"] = "skip_zero"
            skipped += 1
            results.append(entry)
            continue

        # BD order existence
        order_exists = False
        order_hit = None
        if uuidish(meta_oid):
            cur.execute(
                "select id::text, status, stripe_payment_intent_id from public.orders where id = %s::uuid",
                (meta_oid,),
            )
            order_hit = cur.fetchone()
            order_exists = order_hit is not None
        cur.execute(
            """
            select id::text, status from public.orders
            where stripe_payment_intent_id = %s
               or stripe_checkout_session_id = %s
            limit 3
            """,
            (pi, pi),
        )
        by_pi = [dict(r) for r in cur.fetchall()]
        if by_pi:
            order_exists = True

        # Obligations: verified_op / wallet txs referencing PI or meta order
        cur.execute(
            """
            select count(*)::int as n from public.batata_stripe_verified_ops
            where coalesce(stripe_object_id,'') = %s
               or coalesce(payload->>'payment_intent','') = %s
               or coalesce(payload->>'id','') = %s
               or (%s::text is not null and order_id::text = %s)
            """,
            (pi, pi, pi, meta_oid, meta_oid),
        )
        verified_n = cur.fetchone()["n"]

        # wallet_transactions: only order_id / tip_id / description — no invent credit for orphans
        wtx_n = 0
        if uuidish(meta_oid):
            cur.execute(
                """
                select count(*)::int as n from public.wallet_transactions
                where order_id = %s::uuid
                   or coalesce(description,'') ilike %s
                """,
                (meta_oid, f"%{pi}%"),
            )
            wtx_n = cur.fetchone()["n"]
        else:
            cur.execute(
                """
                select count(*)::int as n from public.wallet_transactions
                where coalesce(description,'') ilike %s
                """,
                (f"%{pi}%",),
            )
            wtx_n = cur.fetchone()["n"]

        entry["gates"]["order_exists"] = order_exists
        entry["gates"]["order_by_meta"] = dict(order_hit) if order_hit else None
        entry["gates"]["orders_by_pi"] = by_pi
        entry["gates"]["verified_ops_n"] = verified_n
        entry["gates"]["wallet_tx_n"] = wtx_n

        if order_exists:
            entry["action"] = "refuse_valid_order_exists"
            failed.append(entry)
            results.append(entry)
            continue
        if verified_n and verified_n > 0:
            entry["action"] = "refuse_verified_op"
            failed.append(entry)
            results.append(entry)
            continue
        if wtx_n and wtx_n > 0:
            entry["action"] = "refuse_wallet_obligation"
            failed.append(entry)
            results.append(entry)
            continue

        if refunded_cents_total + unrefunded > CAP_CENTS:
            entry["action"] = "refuse_cap_exceeded"
            entry["gates"]["would_total"] = refunded_cents_total + unrefunded
            failed.append(entry)
            results.append(entry)
            continue

        # List prior refunds on PI
        refunds_list, rcode = stripe_req(
            "GET",
            "refunds",
            sk,
            params={"payment_intent": pi, "limit": 10},
        )
        prior = []
        if rcode == 200 and isinstance(refunds_list, dict):
            prior = refunds_list.get("data") or []
        entry["gates"]["prior_refunds_n"] = len(prior)

        idem = f"fleaber_orphan_3102_{pi}"
        refund_body = {
            "payment_intent": pi,
            "amount": unrefunded,
            "reason": "requested_by_customer",
            "metadata[fleaber_orphan_regularization]": "310.2",
            "metadata[fleaber_mission]": "310.2",
            "metadata[fleaber_agent]": "A2",
            "metadata[fleaber_note]": "orphan_TEST_refund_go_condicionado",
        }
        refund, rstat = stripe_req(
            "POST", "refunds", sk, params=refund_body, idem=idem
        )
        entry["refund_http"] = rstat
        entry["refund"] = {
            "id": refund.get("id") if isinstance(refund, dict) else None,
            "status": refund.get("status") if isinstance(refund, dict) else None,
            "amount": refund.get("amount") if isinstance(refund, dict) else None,
            "error": (refund.get("error") if isinstance(refund, dict) else None),
        }

        if rstat in (200, 201) and isinstance(refund, dict) and refund.get("id"):
            rid = refund["id"]
            ram = int(refund.get("amount") or unrefunded)
            refunded_cents_total += ram
            refunded_n += 1
            cur.execute(
                """
                update public.stripe_orphan_payment_intents
                set amount_refunded_cents = greatest(amount_refunded_cents, %s),
                    status = 'refunded_test',
                    notes = left(
                      coalesce(notes,'') || ' | refunded_test ' || %s ||
                      ' amount=' || %s::text || ' mission=310.2 GO_CONDICIONADO',
                      2000
                    ),
                    updated_at = now()
                where stripe_payment_intent_id = %s
                """,
                (amount_refunded + ram, rid, ram, pi),
            )
            entry["action"] = "refunded"
            entry["refund_id"] = rid
            entry["refunded_cents"] = ram
        elif (
            isinstance(refund, dict)
            and refund.get("error", {}).get("code") == "charge_already_refunded"
        ):
            cur.execute(
                """
                update public.stripe_orphan_payment_intents
                set status = 'refunded_test',
                    amount_refunded_cents = greatest(amount_refunded_cents, %s),
                    notes = coalesce(notes,'') || ' | charge_already_refunded idempotent',
                    updated_at = now()
                where stripe_payment_intent_id = %s
                """,
                (amount, pi),
            )
            entry["action"] = "idempotent_already_refunded"
            already_n += 1
        else:
            entry["action"] = "fail_refund"
            failed.append(entry)
        results.append(entry)
        time.sleep(0.15)

    # Holds after
    cur.execute(
        "select id::text, balance::text, risk_status from public.wallets where id = any(%s::uuid[])",
        (list(HOLD_WALLETS.keys()),),
    )
    holds_after = [dict(r) for r in cur.fetchall()]
    holds_ok = all(
        Decimal(h["balance"]) == HOLD_WALLETS[h["id"]] and h["risk_status"] == "under_review"
        for h in holds_after
    )

    cur.execute(
        """
        select status, count(*)::int n,
               coalesce(sum(greatest(amount_received_cents-amount_refunded_cents,0)),0)::int unrefunded_cents
        from public.stripe_orphan_payment_intents
        where mission_tag='310.2'
        group by 1 order by 1
        """
    )
    by_status = [dict(r) for r in cur.fetchall()]
    cur.execute(
        """
        select count(*)::int n,
               coalesce(sum(greatest(amount_received_cents-amount_refunded_cents,0)),0)::int unrefunded_cents,
               coalesce(sum(amount_refunded_cents),0)::int refunded_cents
        from public.stripe_orphan_payment_intents where mission_tag='310.2'
        """
    )
    totals = dict(cur.fetchone())

    summary = {
        "when": datetime.now(timezone.utc).isoformat(),
        "zone_note": "Europe/Lisbon machine-local ≈ UTC+0",
        "cap_cents": CAP_CENTS,
        "refunded_cents_this_run": refunded_cents_total,
        "refunded_n": refunded_n,
        "already_n": already_n,
        "skipped": skipped,
        "failed_n": len(failed),
        "registry_by_status": by_status,
        "registry_totals": totals,
        "holds_ok": holds_ok,
        "holds_after": holds_after,
        "no_go": True,
        "no_wallet_invent": True,
        "sk_mode": "test",
    }
    dump("A2_3102_ORPHAN_REFUND_SUMMARY.json", summary)
    dump("A2_3102_ORPHAN_REFUND_RESULTS.json", {"results": results, "failed": failed})
    dump("A2_3102_ORPHAN_REFUND_HOLDS_AFTER.json", holds_after)

    conn.close()
    print(json.dumps(summary, indent=2, default=_default))
    if not holds_ok:
        return 2
    if failed:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
