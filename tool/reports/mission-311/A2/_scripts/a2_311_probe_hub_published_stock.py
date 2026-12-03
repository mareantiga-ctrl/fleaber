#!/usr/bin/env python3
"""PROD RO: hub_published usage in A2 stock/commerce RPCs after A1 contract."""
from __future__ import annotations

import json
import subprocess
from pathlib import Path

import psycopg2
import psycopg2.extras

OUT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a2-311\tool\reports\mission-311\A2\provas")
EXPECTED = "bpmpkzwnrbmuqnhgdscf"
FNS = (
    "batata_live_item_stock",
    "batata_product_held_qty",
    "batata_product_checkout_available",
    "batata_commerce_line_availability",
    "batata_commerce_checkout_begin",
    "batata_orders_guard_product_hold_capacity",
    "batata_reserve_with_policy",
)


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA2311h {{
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
$r = [CredManA2311h]::Read('{target}')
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

    rows = []
    for name in FNS:
        cur.execute(
            """
            select p.proname,
                   pg_get_function_identity_arguments(p.oid) as args,
                   position('hub_published' in pg_get_functiondef(p.oid)) > 0 as has_hub_published,
                   position('v_hub' in pg_get_functiondef(p.oid)) > 0 as has_v_hub
            from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
            where n.nspname='public' and p.proname = %s
            """,
            (name,),
        )
        for r in cur.fetchall():
            rows.append(dict(r))

    (OUT / "A2_311_HUB_PUBLISHED_IN_STOCK_FNS.json").write_text(
        json.dumps(rows, indent=2), encoding="utf-8"
    )
    print(json.dumps(rows, indent=2))

    # Extract hub-related snippets from live_item_stock
    cur.execute(
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname='public' and p.proname='batata_live_item_stock'
        """
    )
    d = cur.fetchone()["def"]
    lines = d.splitlines()
    snippets = []
    for i, line in enumerate(lines):
        if "hub" in line.lower() or "v_hub" in line or "visitor" in line.lower() or "opacity" in line.lower():
            snippets.append(f"{i+1}: {line}")
    (OUT / "A2_311_LIVE_ITEM_STOCK_HUB_SNIPPETS.txt").write_text(
        "\n".join(snippets), encoding="utf-8"
    )
    print("\n".join(snippets[:80]))

    # View defs that A2 commerce might join
    cur.execute(
        """
        select c.relname,
               position('hub_published' in pg_get_viewdef(c.oid, true)) > 0 as has_hub
        from pg_class c
        join pg_namespace n on n.oid = c.relnamespace
        where n.nspname='public'
          and c.relkind='v'
          and c.relname in (
            'hub_products_public',
            'hub_lives_public',
            'hub_recorded_public',
            'hub_profiles_public'
          )
        order by 1
        """
    )
    views = [dict(r) for r in cur.fetchall()]
    (OUT / "A2_311_PUBLIC_VIEWS_HUB_FLAG.json").write_text(
        json.dumps(views, indent=2), encoding="utf-8"
    )
    print(json.dumps(views, indent=2))
    cur.close()
    conn.close()


if __name__ == "__main__":
    main()
