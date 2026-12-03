#!/usr/bin/env python3
"""Apply Mission 311 A2 tip+raffle migration to PROD (bpmpkzwnrbmuqnhgdscf)."""
from __future__ import annotations

import json
import subprocess
from pathlib import Path

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a2-311")
MIG = ROOT / "supabase" / "migrations" / "20261203200000_a2_311_tip_pending_buyer_raffle_sunset_batata.sql"
OUT = ROOT / "tool" / "reports" / "mission-311" / "A2" / "provas"
EXPECTED = "bpmpkzwnrbmuqnhgdscf"


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA2311m {{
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
$r = [CredManA2311m]::Read('{target}')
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
    sql = MIG.read_text(encoding="utf-8")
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
    cur.execute(sql)
    print("migration applied")

    cur.execute(
        """
        select p.proname,
               pg_get_function_identity_arguments(p.oid) as args,
               has_function_privilege('anon', p.oid, 'EXECUTE') as anon_x,
               has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_x,
               has_function_privilege('service_role', p.oid, 'EXECUTE') as svc_x
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname='public'
          and p.proname in (
            'batata_create_live_tip_pending',
            'batata_wallet_apply_tip_once',
            'batata_create_live_raffle',
            'batata_join_live_raffle',
            'batata_assert_new_raffles_discontinued'
          )
        order by 1,2
        """
    )
    tip = [dict(r) for r in cur.fetchall()]
    (OUT / "A2_311_TIP_RAFFLE_POST_APPLY.json").write_text(
        json.dumps(tip, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    print(json.dumps(tip, indent=2))

    cur.execute(
        """
        select position('full_name' in pg_get_functiondef(p.oid)) > 0 as has_full_name
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname='public' and p.proname='batata_get_live_raffle_state'
        """
    )
    print("get_state full_name?", dict(cur.fetchone()))

    # Dry create should fail discontinued
    cur.execute("begin")
    try:
        cur.execute("set local role authenticated")
        cur.execute(
            "select set_config('request.jwt.claims', %s, true)",
            (json.dumps({"role": "authenticated", "sub": "00000000-0000-0000-0000-000000000001"}),),
        )
        try:
            cur.execute(
                "select public.batata_create_live_raffle(%s::uuid, 'x', null, null, null, 1, null, true, true, null)",
                ("00000000-0000-0000-0000-000000000099",),
            )
            print("unexpected create ok", cur.fetchone())
        except Exception as e:
            print("create blocked:", str(e).split("\n")[0][:200])
            conn.rollback()
            cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
    finally:
        try:
            cur.execute("rollback")
        except Exception:
            pass

    cur.close()
    conn.close()
    print("OK")


if __name__ == "__main__":
    main()
