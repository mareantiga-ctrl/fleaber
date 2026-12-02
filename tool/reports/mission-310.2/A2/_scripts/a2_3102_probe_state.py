#!/usr/bin/env python3
"""PROD RO probes for stock/hand/RPC signatures (310.2 A2)."""
from __future__ import annotations

import json
import subprocess
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "00-fleahub-zips" / "310.2-work" / "A2" / "provas"
OUT.mkdir(parents=True, exist_ok=True)
EXPECTED = "bpmpkzwnrbmuqnhgdscf"


def _default(o):
    if isinstance(o, (datetime, date)):
        return o.isoformat()
    if isinstance(o, Decimal):
        return str(o)
    return str(o)


def dump(name, obj):
    p = OUT / name
    p.write_text(json.dumps(obj, indent=2, default=_default, ensure_ascii=False), encoding="utf-8")
    print("wrote", p)


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA23102p {{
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
$r = [CredManA23102p]::Read('{target}')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return "\n".join(out.splitlines()[1:]).rstrip("\r\n")


def as_service(cur):
    cur.execute("set local role service_role")
    cur.execute(
        "select set_config('request.jwt.claims', %s, true),"
        " set_config('request.jwt.claim.role', 'service_role', true)",
        (json.dumps({"role": "service_role"}),),
    )


def main():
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

    cur.execute(
        """
        select p.proname, pg_get_function_identity_arguments(p.oid) as args
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public'
          and p.proname in (
            'batata_stripe_record_verified_op',
            'batata_finalize_stripe_order_refund',
            'batata_live_item_stock',
            'batata_guest_confirm_hand_receipt',
            'batata_mark_order_shipped',
            'batata_orders_ensure_status_chat_card'
          )
        order by 1, 2
        """
    )
    dump("A2_3102_RPC_SIGNATURES.json", [dict(r) for r in cur.fetchall()])

    # stock sample
    cur.execute("begin")
    try:
        as_service(cur)
        cur.execute(
            """
            with sample as (
              select id, status
              from public.live_items
              where lower(coalesce(status, '')) in ('available', 'broadcasting')
              order by created_at desc nulls last
              limit 50
            )
            select
              count(*)::int as n,
              count(*) filter (where (s.r->>'ok') = 'true')::int as ok_n,
              count(*) filter (where s.r->>'error' = 'live_item_not_found')::int as not_found_n,
              count(*) filter (
                where s.r->>'error' is not null
                  and s.r->>'error' <> 'live_item_not_found'
              )::int as other_err_n,
              array_agg(distinct s.r->>'error')
                filter (where s.r->>'error' is not null) as errors
            from sample li
            cross join lateral (select public.batata_live_item_stock(li.id) as r) s
            """
        )
        stock = dict(cur.fetchone())
    finally:
        cur.execute("rollback")
    dump("A2_3102_STOCK_SAMPLE.json", stock)

    # stock function definition head
    cur.execute(
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public' and p.proname = 'batata_live_item_stock'
        limit 1
        """
    )
    stock_def = cur.fetchone()["def"]
    dump(
        "A2_3102_STOCK_FN_HEAD.json",
        {
            "len": len(stock_def),
            "has_hub_published": "hub_published" in stock_def,
            "has_force_rls": "row_security" in stock_def.lower() or "force" in stock_def.lower(),
            "head": stock_def[:2500],
            "tail": stock_def[-1500:],
        },
    )

    # hand pago
    cur.execute(
        """
        select
          count(*)::int as pago_n,
          count(*) filter (
            where lower(coalesce(shipping_method, '')) ~ '(hand|mao|mão|pickup|levant)'
               or lower(coalesce(shipping_modality, '')) ~ '(hand|mao|mão|pickup|levant)'
          )::int as handish_pago_n
        from public.orders
        where status = 'pago'
        """
    )
    hand_counts = dict(cur.fetchone())
    cur.execute(
        """
        select id::text, status, shipping_method, shipping_modality,
               left(coalesce(ops_stripe_mode, ''), 8) as mode,
               amount_paid_cents, price_total::text
        from public.orders
        where status = 'pago'
          and (
            lower(coalesce(shipping_method, '')) ~ '(hand|mao|mão|pickup|levant)'
            or lower(coalesce(shipping_modality, '')) ~ '(hand|mao|mão|pickup|levant)'
          )
        order by created_at desc nulls last
        limit 20
        """
    )
    dump(
        "A2_3102_HAND_PAGO.json",
        {"counts": hand_counts, "sample": [dict(r) for r in cur.fetchall()]},
    )

    # open CS for cancelado orders
    cur.execute(
        """
        select id::text, status,
               left(coalesce(stripe_checkout_session_id, ''), 18) as cs_prefix,
               left(coalesce(stripe_payment_intent_id, ''), 14) as pi_prefix,
               ops_stripe_mode
        from public.orders
        where status in ('cancelado', 'cancelado_reembolsado')
          and stripe_checkout_session_id is not null
          and stripe_checkout_session_id like 'cs_test_%'
        order by created_at desc nulls last
        limit 15
        """
    )
    dump("A2_3102_CANCELADO_WITH_CS.json", [dict(r) for r in cur.fetchall()])

    # dispute evidence grants
    cur.execute(
        """
        select grantee, privilege_type
        from information_schema.role_table_grants
        where table_schema = 'public'
          and table_name in ('stripe_dispute_evidence', 'stripe_disputes', 'order_dispute_evidence')
        order by table_name, grantee, privilege_type
        """
    )
    dump("A2_3102_DISPUTE_GRANTS.json", [dict(r) for r in cur.fetchall()])

    # chat preview forbid trigger defs
    cur.execute(
        """
        select p.proname, left(pg_get_functiondef(p.oid), 1200) as head
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public'
          and (
            p.proname ilike '%chat_inbox_preview%'
            or p.proname ilike '%ensure_status_chat%'
            or p.proname ilike '%status_chat_card%'
          )
        order by 1
        """
    )
    dump("A2_3102_CHAT_PREVIEW_FNS.json", [dict(r) for r in cur.fetchall()])

    cur.close()
    conn.close()
    print("OK")


if __name__ == "__main__":
    main()
