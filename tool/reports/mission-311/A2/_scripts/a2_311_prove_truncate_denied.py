#!/usr/bin/env python3
"""Clean behavioral proof: anon/authenticated cannot TRUNCATE user_blocks/user_reports on PROD."""
from __future__ import annotations

import json
import subprocess
from datetime import datetime, timezone
from pathlib import Path

import psycopg2
import psycopg2.extras

EXPECTED = "bpmpkzwnrbmuqnhgdscf"
OUT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-311\A2\provas")
TABLES = ("user_blocks", "user_reports")
ROLES = ("anon", "authenticated")


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA2311p {{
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
$r = [CredManA2311p]::Read('{target}')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return "\n".join(out.splitlines()[1:]).rstrip("\r\n")


def connect(pw: str):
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
    return conn


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    pw = credman("FleaberProdPostgres")
    conn = connect(pw)
    cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)

    catalog = []
    for table in TABLES:
        for role in ROLES:
            cur.execute(
                "select has_table_privilege(%s, %s, 'TRUNCATE') as can_truncate",
                (role, f"public.{table}"),
            )
            catalog.append(
                {
                    "table": table,
                    "role": role,
                    "has_truncate": bool(cur.fetchone()["can_truncate"]),
                }
            )

    cur.execute(
        """
        select c.relname as table_name
        from pg_class c
        join pg_namespace n on n.oid = c.relnamespace
        where n.nspname = 'public'
          and c.relkind = 'r'
          and has_table_privilege('anon', c.oid, 'TRUNCATE')
        order by 1
        """
    )
    anon_left = [r["table_name"] for r in cur.fetchall()]
    cur.close()
    conn.close()

    attempts = []
    for role in ROLES:
        for table in TABLES:
            c = connect(pw)
            c.autocommit = False
            cur = c.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
            entry = {"role": role, "table": table, "denied": None, "sqlstate": None, "error": None}
            try:
                cur.execute(f"set local role {role}")
                cur.execute("select current_user as u")
                entry["current_user"] = cur.fetchone()["u"]
                cur.execute(f"truncate table public.{table}")
                entry["denied"] = False
                entry["error"] = "UNEXPECTED_SUCCEEDED"
            except Exception as e:
                entry["denied"] = True
                entry["error"] = str(e).split("\n")[0][:300]
                pgcode = getattr(e, "pgcode", None)
                entry["sqlstate"] = pgcode
            finally:
                c.rollback()
                cur.close()
                c.close()
            attempts.append(entry)

    catalog_ok = all(not r["has_truncate"] for r in catalog)
    attempts_ok = all(
        a["denied"] is True and "permission denied" in (a["error"] or "").lower()
        for a in attempts
    )
    pass_all = catalog_ok and attempts_ok and anon_left == []

    proof = {
        "project": EXPECTED,
        "proved_at": datetime.now(timezone.utc).isoformat(),
        "catalog_has_table_privilege_truncate": catalog,
        "anon_truncate_public_tables_remaining": anon_left,
        "behavioral_truncate_attempts_rolled_back": attempts,
        "checks": {
            "catalog_no_truncate": catalog_ok,
            "behavioral_permission_denied": attempts_ok,
            "no_anon_truncate_public_left": anon_left == [],
            "pass": pass_all,
        },
    }
    path = OUT / "A2_311_TRUNCATE_DENIED_PROOF.json"
    path.write_text(json.dumps(proof, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps(proof, indent=2, ensure_ascii=False))
    print(f"wrote {path}")
    if not pass_all:
        raise SystemExit("PROOF_FAILED")
    print("OK")


if __name__ == "__main__":
    main()
