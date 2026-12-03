#!/usr/bin/env python3
"""Apply A2 hub_published stock-gate assert migration on PROD."""
from __future__ import annotations

import json
import subprocess
from pathlib import Path

import psycopg2

EXPECTED = "bpmpkzwnrbmuqnhgdscf"
MIG = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a2-311\supabase\migrations"
    r"\20261203201000_a2_311_assert_stock_no_hub_published_gate_batata.sql"
)
OUT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a2-311\tool\reports\mission-311\A2\provas")


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA2311as {{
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
$r = [CredManA2311as]::Read('{target}')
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
    cur = conn.cursor()
    cur.execute(MIG.read_text(encoding="utf-8"))
    (OUT / "A2_311_HUB_PUBLISHED_ASSERT_APPLY.json").write_text(
        json.dumps({"ok": True, "migration": MIG.name}, indent=2),
        encoding="utf-8",
    )
    print("assert migration OK")
    cur.close()
    conn.close()


if __name__ == "__main__":
    main()
