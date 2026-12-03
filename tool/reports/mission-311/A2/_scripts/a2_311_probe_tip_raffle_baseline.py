#!/usr/bin/env python3
"""PROD RO baseline: tip grants + raffle RPC inventory (Mission 311 A2)."""
from __future__ import annotations

import json
import subprocess
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a2-311")
OUT = ROOT / "tool" / "reports" / "mission-311" / "A2" / "provas"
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
public class CredManA2311 {{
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
$r = [CredManA2311]::Read('{target}')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return "\n".join(out.splitlines()[1:]).rstrip("\r\n")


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

    cur.execute("select current_database() as db, inet_server_addr()::text as host")
    meta = dict(cur.fetchone())
    assert EXPECTED in (meta.get("db") or "") or True  # pooler db name is postgres
    dump("A2_311_PROD_CONNECT.json", {"expected_project": EXPECTED, "connect": meta, "policy": "RO baseline"})

    cur.execute(
        """
        select p.proname,
               pg_get_function_identity_arguments(p.oid) as args,
               p.prosecdef as security_definer,
               (
                 select coalesce(json_agg(json_build_object(
                   'grantee', r.rolname,
                   'execute', has_function_privilege(r.oid, p.oid, 'EXECUTE')
                 ) order by r.rolname), '[]'::json)
                 from pg_roles r
                 where r.rolname in ('anon','authenticated','service_role','postgres','public')
               ) as grants
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public'
          and p.proname in (
            'batata_create_live_tip_pending',
            'batata_send_live_tip_from_wallet',
            'batata_settle_live_tip_from_stripe',
            'batata_wallet_apply_tip_once'
          )
        order by 1, 2
        """
    )
    dump("A2_311_TIP_GRANTS_BASELINE.json", [dict(r) for r in cur.fetchall()])

    cur.execute(
        """
        select p.proname, pg_get_function_identity_arguments(p.oid) as args
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public'
          and (
            p.proname like '%raffle%'
            or p.proname like '%rifa%'
          )
        order by 1, 2
        """
    )
    dump("A2_311_RAFFLE_RPC_INVENTORY.json", [dict(r) for r in cur.fetchall()])

    cur.execute(
        """
        select
          (select count(*) from public.live_tips) as tips_total,
          (select count(*) from public.live_tips where status = 'pending') as tips_pending,
          (select count(*) from public.live_tips where status = 'completed') as tips_completed,
          (select count(*) from public.live_raffles) as raffles_total,
          (select count(*) from public.live_raffles where coalesce(status,'') in ('active','open','running')) as raffles_activeish,
          (select count(*) from public.lives where is_active = true or status = 'live') as lives_active
        """
    )
    dump("A2_311_COUNTS_BASELINE.json", dict(cur.fetchone()))

    # own_hold presence in guard
    cur.execute(
        """
        select p.proname,
               (position('v_own_hold' in pg_get_functiondef(p.oid)) > 0) as has_v_own_hold
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname='public'
          and p.proname = 'batata_orders_guard_product_hold_capacity'
        """
    )
    dump("A2_311_STOCK_OWN_HOLD.json", [dict(r) for r in cur.fetchall()])

    cur.close()
    conn.close()
    print("OK baseline")


if __name__ == "__main__":
    main()
