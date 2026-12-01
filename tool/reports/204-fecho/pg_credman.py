"""Connect to Fleaber PROD Postgres via Windows CredMan target FleaberProdPostgres."""
from __future__ import annotations

import json
import subprocess
import sys

try:
    import psycopg2
except ImportError:
    subprocess.check_call([sys.executable, "-m", "pip", "install", "psycopg2-binary", "-q"])
    import psycopg2


def credman_password(target: str) -> tuple[str, str]:
    # Use PowerShell CredentialManager / cmdkey + WinAPI via ctypes fallback
    ps = r"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class CredMan {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct CREDENTIAL {
    public uint Flags; public uint Type; public string TargetName; public string Comment;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten; public uint CredentialBlobSize;
    public IntPtr CredentialBlob; public uint Persist; public uint AttributeCount; public IntPtr Attributes;
    public string TargetAlias; public string UserName;
  }
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern bool CredRead(string target, uint type, uint flags, out IntPtr cred);
  [DllImport("advapi32.dll", SetLastError=true)]
  public static extern void CredFree(IntPtr cred);
  public static string[] Read(string target) {
    IntPtr p;
    if (!CredRead(target, 1, 0, out p)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
    try {
      var c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
      string secret = c.CredentialBlobSize > 0
        ? Marshal.PtrToStringUni(c.CredentialBlob, (int)c.CredentialBlobSize / 2)
        : "";
      return new string[] { c.UserName ?? "", secret ?? "" };
    } finally { CredFree(p); }
  }
}
"@
$r = [CredMan]::Read('FleaberProdPostgres')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    lines = out.splitlines()
    user = lines[0].strip() if lines else "postgres"
    pw = "\n".join(lines[1:]).rstrip("\r\n")
    return user, pw


def connect():
    user, pw = credman_password("FleaberProdPostgres")
    hosts = [
        # PROD pooler (2026-11): aws-1-eu-west-1 — db.* is IPv6-only from this LAN.
        ("aws-1-eu-west-1.pooler.supabase.com", 6543, f"postgres.bpmpkzwnrbmuqnhgdscf"),
        ("aws-0-eu-central-1.pooler.supabase.com", 6543, f"postgres.bpmpkzwnrbmuqnhgdscf"),
        ("aws-0-eu-west-1.pooler.supabase.com", 6543, f"postgres.bpmpkzwnrbmuqnhgdscf"),
        ("db.bpmpkzwnrbmuqnhgdscf.supabase.co", 5432, "postgres"),
    ]
    last = None
    for host, port, dbuser in hosts:
        try:
            conn = psycopg2.connect(
                host=host,
                port=port,
                dbname="postgres",
                user=dbuser if "pooler" in host else user,
                password=pw,
                sslmode="require",
                connect_timeout=20,
            )
            conn.autocommit = True
            return conn, f"{host}:{port}"
        except Exception as e:
            last = e
    raise RuntimeError(f"all hosts failed: {last}")


if __name__ == "__main__":
    sql = sys.argv[1] if len(sys.argv) > 1 else "select current_database(), current_user"
    conn, where = connect()
    print("CONNECTED", where, flush=True)
    with conn.cursor() as cur:
        cur.execute(sql)
        if cur.description:
            cols = [d[0] for d in cur.description]
            rows = cur.fetchall()
            print(json.dumps({"cols": cols, "rows": rows}, default=str, ensure_ascii=False))
        else:
            print(json.dumps({"status": "ok", "rowcount": cur.rowcount}))
    conn.close()
