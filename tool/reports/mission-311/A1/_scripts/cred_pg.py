#!/usr/bin/env python3
"""CredMan helper + read-only Postgres for Mission 283 A1 (Security auditor)."""
from __future__ import annotations

import json
import re
import subprocess
from pathlib import Path
from typing import Any

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-283\A1")
PROVAS = ROOT / "PROVAS"
BRIDGE = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\website\auth-bridge-config.js")

PS_CRED = r"""
$code = @"
using System; using System.Runtime.InteropServices;
public class CredA1283 {
  [DllImport("advapi32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  public static extern bool CredRead(string target, int type, int flags, out IntPtr cred);
  [DllImport("advapi32.dll", SetLastError=true)] public static extern void CredFree(IntPtr cred);
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct CREDENTIAL {
    public int Flags; public int Type; public string TargetName; public string Comment;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten; public int CredentialBlobSize;
    public IntPtr CredentialBlob; public int Persist; public int AttributeCount; public IntPtr Attributes;
    public string TargetAlias; public string UserName;
  }
  public static string Pass(string target) {
    IntPtr p; if (!CredRead(target, 1, 0, out p)) return null;
    var c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
    string pass = Marshal.PtrToStringUni(c.CredentialBlob, c.CredentialBlobSize/2);
    CredFree(p); return pass;
  }
}
"@
Add-Type -TypeDefinition $code -ErrorAction SilentlyContinue | Out-Null
foreach ($t in @('FleaberProdPostgres','LegacyGeneric:target=FleaberProdPostgres')) {
  $p = [CredA1283]::Pass($t); if ($p) { Write-Output $p; break }
}
"""


def postgres_password() -> str:
    r = subprocess.run(
        ["powershell", "-NoProfile", "-Command", PS_CRED],
        capture_output=True,
        text=True,
    )
    lines = [ln.strip() for ln in r.stdout.splitlines() if ln.strip()]
    if not lines:
        raise RuntimeError(f"CredRead failed stderr={r.stderr[-300:]}")
    return lines[-1]


def connect(*, read_only: bool = True):
    conn = psycopg2.connect(
        host="aws-1-eu-west-1.pooler.supabase.com",
        port=5432,
        dbname="postgres",
        user="postgres.bpmpkzwnrbmuqnhgdscf",
        password=postgres_password(),
        sslmode="require",
        connect_timeout=30,
    )
    conn.autocommit = True
    cur = conn.cursor()
    if read_only:
        cur.execute("SET default_transaction_read_only = on")
    return conn


def q(conn, sql: str, params=None) -> list[dict[str, Any]]:
    cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
    cur.execute(sql, params)
    if cur.description is None:
        return []
    return [dict(r) for r in cur.fetchall()]


def anon_key() -> str:
    m = re.search(r"eyJhbGciOi[A-Za-z0-9_\-\.]+", BRIDGE.read_text(encoding="utf-8"))
    if not m:
        raise RuntimeError("anon JWT not found in auth-bridge-config.js")
    return m.group(0)


def write_proof(rel: str, obj: Any) -> Path:
    path = PROVAS / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        json.dumps(obj, indent=2, default=str, ensure_ascii=False), encoding="utf-8"
    )
    return path


if __name__ == "__main__":
    conn = connect(read_only=True)
    rows = q(conn, "SELECT current_user, current_setting('default_transaction_read_only') AS ro")
    print(json.dumps(rows, indent=2))
    print("anon_len", len(anon_key()))
    conn.close()
