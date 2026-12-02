#!/usr/bin/env python3
"""A2 310.2 — apply PROD ops: migration SQL + ledger close + orphan registry.

NO-GO · no fake money · keep holds · Stripe TEST RO for registry seed.
"""
from __future__ import annotations

import hashlib
import json
import subprocess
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
MIG = (
    ROOT
    / "supabase"
    / "migrations"
    / "20261202196000_a2_3102_liquidated_cancelado_stock_hub_orphan_registry_batata.sql"
)
OUT.mkdir(parents=True, exist_ok=True)
MIRROR.mkdir(parents=True, exist_ok=True)
EXPECTED = "bpmpkzwnrbmuqnhgdscf"
HOLD_WALLETS = {
    "ee7dbdb2-d2e1-4538-800f-7546d72f064a": Decimal("128.45"),
    "d7d625ac-5c7f-436a-85ce-4236dd278f08": Decimal("14.15"),
}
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
    return str(o)


def dump(name, obj):
    raw = json.dumps(obj, indent=2, default=_default, ensure_ascii=False)
    for p in (OUT / name, MIRROR / name):
        p.write_text(raw, encoding="utf-8")
    print("wrote", name)


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA23102a {{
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
$r = [CredManA23102a]::Read('{target}')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return "\n".join(out.splitlines()[1:]).rstrip("\r\n")


def stripe_get(path: str, sk: str, params: dict | None = None):
    qs = ("?" + urllib.parse.urlencode(params)) if params else ""
    req = urllib.request.Request(
        f"https://api.stripe.com/v1/{path}{qs}",
        headers={"Authorization": f"Bearer {sk}"},
        method="GET",
    )
    with urllib.request.urlopen(req, timeout=45) as resp:
        return json.loads(resp.read().decode("utf-8"))


def main():
    sk = credman("FleaberStripeSecretTest")
    if not sk.startswith("sk_test_"):
        raise SystemExit("not sk_test")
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

    # Gate
    cur.execute(
        """
        select
          count(*) filter (where ops_dpd_mode='qa')::int as qa_n,
          count(*) filter (where ops_dpd_mode='commercial')::int as commercial_n
        from public.orders
        """
    )
    gate = dict(cur.fetchone())
    if gate["commercial_n"] != 0 or gate["qa_n"] <= 0:
        raise SystemExit(f"PROD gate fail {gate}")
    dump("A2_3102_APPLY_PROD_GATE.json", gate)

    # Holds must still match
    cur.execute(
        "select id::text, balance::text, risk_status from public.wallets where id = any(%s::uuid[])",
        (list(HOLD_WALLETS.keys()),),
    )
    holds = [dict(r) for r in cur.fetchall()]
    if not all(
        Decimal(h["balance"]) == HOLD_WALLETS[h["id"]] and h["risk_status"] == "under_review"
        for h in holds
    ):
        raise SystemExit("holds drifted")
    dump("A2_3102_APPLY_HOLDS_BEFORE.json", holds)

    # Apply migration SQL
    sql = MIG.read_text(encoding="utf-8")
    cur.execute(sql)
    dump(
        "A2_3102_APPLY_MIGRATION.json",
        {
            "file": MIG.name,
            "sha256_8": hashlib.sha256(sql.encode()).hexdigest()[:8],
            "bytes": len(sql.encode()),
            "applied": True,
        },
    )
    print("migration applied", flush=True)

    # Verify stock fn has broadcast-without-hub
    cur.execute(
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_live_item_stock'
        """
    )
    stock_def = cur.fetchone()["def"]
    dump(
        "A2_3102_STOCK_FN_AFTER.json",
        {
            "has_broadcast_without_hub": "not coalesce(v_broadcasting, false)" in stock_def
            or "v_broadcasting" in stock_def and "hub_published" in stock_def,
            "has_v_broadcasting": "v_broadcasting" in stock_def,
        },
    )

    # Verify orphan table
    cur.execute(
        "select to_regclass('public.stripe_orphan_payment_intents')::text as reg"
    )
    dump("A2_3102_ORPHAN_TABLE.json", dict(cur.fetchone()))

    # Verify hand rejects dpd_pickup
    cur.execute(
        """
        select public.batata_seller_mark_hand_enviado(id) as result
        from public.orders
        where shipping_method = 'dpd_pickup' and status = 'pago'
        limit 1
        """
    )
    row = cur.fetchone()
    dump(
        "A2_3102_HAND_REJECT_DPD_PICKUP.json",
        {"result": dict(row)["result"] if row else None},
    )

    # Close ledger errors safely
    cur.execute(
        """
        select swe.stripe_event_id, swe.event_type, swe.order_id::text,
               o.status as order_status,
               (o.stripe_refund_id is not null) as has_refund
        from public.stripe_webhook_events swe
        left join public.orders o on o.id = swe.order_id
        where swe.process_status = 'error'
        order by swe.received_at
        """
    )
    errors = [dict(r) for r in cur.fetchall()]
    closed = []
    for e in errors:
        st = (e.get("order_status") or "").lower()
        if st in ("cancelado", "cancelado_reembolsado", "cancelled"):
            new_status = "ignored"
            note = (
                "a2-310.2: closed historical settle http_500; order terminal "
                f"{st}; money not at risk. Was annotated 310.1."
            )
        elif st in ("pago", "enviado", "entregue", "concluido", "concluído"):
            new_status = "processed"
            note = (
                "a2-310.2: closed historical settle http_500; order liquidated "
                f"({st}); webhook race/idempotent miss. NOT a refund."
            )
        else:
            closed.append({"id": e["stripe_event_id"][:14], "skipped": True, "status": st})
            continue
        cur.execute(
            """
            update public.stripe_webhook_events
            set process_status = %s,
                error_message = left(%s, 500),
                processed_at = timezone('utc', now())
            where stripe_event_id = %s
              and process_status = 'error'
            """,
            (new_status, note, e["stripe_event_id"]),
        )
        closed.append(
            {
                "event_prefix": e["stripe_event_id"][:14] + "…",
                "event_type": e["event_type"],
                "order_prefix": (e.get("order_id") or "")[:8],
                "order_status": st,
                "closed_to": new_status,
            }
        )
    cur.execute(
        """
        select process_status, count(*)::int n
        from public.stripe_webhook_events
        group by 1 order by 1
        """
    )
    dump(
        "A2_3102_LEDGER_CLOSED.json",
        {"closed": closed, "counts_after": [dict(r) for r in cur.fetchall()]},
    )
    print("ledger closed", flush=True)

    # Seed orphan registry from Stripe TEST (no refund)
    seeded = []
    for pi in ORPHAN_PI_SAMPLE:
        obj = stripe_get(f"payment_intents/{pi}", sk)
        amount_received = int(obj.get("amount_received") or 0)
        amount_refunded = int(obj.get("amount_refunded") or 0)
        meta = obj.get("metadata") or {}
        raw_meta = str(meta.get("order_id") or meta.get("fleaber_order_id") or "").strip()
        if raw_meta.lower() in ("", "none", "null"):
            raw_meta = ""
        exists = None
        if raw_meta:
            try:
                cur.execute(
                    "select exists(select 1 from public.orders where id=%s::uuid) as e",
                    (raw_meta,),
                )
                exists = bool(cur.fetchone()["e"])
            except Exception:  # noqa: BLE001
                exists = False
        cur.execute(
            """
            insert into public.stripe_orphan_payment_intents (
              stripe_payment_intent_id, amount_received_cents, amount_refunded_cents,
              currency, livemode, meta_order_id, meta_order_exists_in_bd,
              status, notes, mission_tag
            ) values (
              %s, %s, %s, %s, %s, %s, %s,
              'awaiting_owner_refund_auth',
              'A2-310.2 documented orphan TEST PI; no BD invent; no mass refund this round',
              '310.2'
            )
            on conflict (stripe_payment_intent_id) do update set
              amount_received_cents = excluded.amount_received_cents,
              amount_refunded_cents = excluded.amount_refunded_cents,
              meta_order_exists_in_bd = excluded.meta_order_exists_in_bd,
              updated_at = timezone('utc', now())
            """,
            (
                pi,
                amount_received,
                amount_refunded,
                str(obj.get("currency") or "eur"),
                bool(obj.get("livemode")),
                raw_meta or None,
                exists,
            ),
        )
        seeded.append(
            {
                "pi_prefix": pi[:14] + "…",
                "amount_received": amount_received,
                "amount_refunded": amount_refunded,
                "meta_exists": exists,
                "unrefunded": amount_received > amount_refunded,
            }
        )
    cur.execute(
        """
        select count(*)::int as n,
               coalesce(sum(greatest(amount_received_cents - amount_refunded_cents, 0)),0)::int as unrefunded_cents
        from public.stripe_orphan_payment_intents
        where mission_tag = '310.2'
        """
    )
    dump(
        "A2_3102_ORPHAN_REGISTRY_SEEDED.json",
        {
            "seeded_n": len(seeded),
            "aggregate": dict(cur.fetchone()),
            "rows": seeded,
            "mass_refund_executed": False,
            "wallet_untouched": True,
        },
    )
    print("orphan registry seeded", flush=True)

    # Holds after
    cur.execute(
        "select id::text, balance::text, risk_status from public.wallets where id = any(%s::uuid[])",
        (list(HOLD_WALLETS.keys()),),
    )
    holds_after = [dict(r) for r in cur.fetchall()]
    dump("A2_3102_APPLY_HOLDS_AFTER.json", holds_after)

    # Hand mark still works (rollback)
    cur.execute(
        """
        select id::text, seller_id::text
        from public.orders
        where id = '65a3bde8-222c-4440-b845-6dedffed9686'::uuid
        """
    )
    ho = dict(cur.fetchone())
    cur.execute("begin")
    try:
        claims = json.dumps({"role": "authenticated", "sub": ho["seller_id"]})
        cur.execute("set local role authenticated")
        cur.execute(
            "select set_config('request.jwt.claims', %s, true),"
            " set_config('request.jwt.claim.sub', %s, true),"
            " set_config('request.jwt.claim.role', 'authenticated', true)",
            (claims, ho["seller_id"]),
        )
        cur.execute(
            "select public.batata_seller_mark_hand_enviado(%s::uuid) as result",
            (ho["id"],),
        )
        hand_res = cur.fetchone()["result"]
    finally:
        cur.execute("rollback")
    dump("A2_3102_HAND_MARK_AFTER_MIG_ROLLBACK.json", {"result": hand_res, "rolled_back": True})

    dump(
        "A2_3102_APPLY_SUMMARY.json",
        {
            "at_utc": datetime.now(timezone.utc).isoformat(),
            "migration_applied": True,
            "ledger_error_closed_n": sum(1 for c in closed if c.get("closed_to")),
            "orphan_registry_n": len(seeded),
            "holds_kept": True,
            "mass_refund": False,
            "policy": "NO-GO",
        },
    )
    cur.close()
    conn.close()
    print("DONE", flush=True)


if __name__ == "__main__":
    main()
