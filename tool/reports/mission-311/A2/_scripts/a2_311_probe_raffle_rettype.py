#!/usr/bin/env python3
"""PROD RO: raffle RPC return types for sunset wrappers."""
from __future__ import annotations

import json
import subprocess
from pathlib import Path

import psycopg2
import psycopg2.extras

OUT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a2-311\tool\reports\mission-311\A2\provas")
EXPECTED = "bpmpkzwnrbmuqnhgdscf"
NAMES = (
    "batata_create_live_raffle",
    "batata_activate_live_raffle",
    "batata_join_live_raffle",
    "batata_claim_live_raffle_share_intent",
    "batata_award_live_raffle_purchase_bonus",
    "batata_ensure_live_raffle_referral_link",
    "batata_register_live_raffle_referral_visit",
    "batata_qualify_live_raffle_referral_visits",
    "batata_award_live_raffle_tickets",
    "batata_get_live_raffle_state",
)


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA2311r {{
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
$r = [CredManA2311r]::Read('{target}')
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
    cur.execute(
        """
        select p.proname,
               pg_get_function_identity_arguments(p.oid) as args,
               pg_catalog.format_type(p.prorettype, null) as ret
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public'
          and p.proname = any(%s)
        order by 1, 2
        """,
        (list(NAMES),),
    )
    rows = [dict(r) for r in cur.fetchall()]
    (OUT / "A2_311_RAFFLE_RETTYPES.json").write_text(
        json.dumps(rows, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    print(json.dumps(rows, indent=2))

    cur.execute(
        """
        select position('full_name' in pg_get_functiondef(p.oid)) > 0 as has_full_name,
               position('handle' in pg_get_functiondef(p.oid)) > 0 as has_handle
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname='public' and p.proname='batata_get_live_raffle_state'
        """
    )
    g = dict(cur.fetchone())
    (OUT / "A2_311_RAFFLE_STATE_PII.json").write_text(
        json.dumps(g, indent=2), encoding="utf-8"
    )
    print("get_state", g)
    cur.close()
    conn.close()


if __name__ == "__main__":
    main()
