#!/usr/bin/env python3
"""Apply A2-311 TRUNCATE revoke migration to PROD and write post-proof."""
from __future__ import annotations

import json
import subprocess
from datetime import datetime, timezone
from pathlib import Path

import psycopg2
import psycopg2.extras

EXPECTED = "bpmpkzwnrbmuqnhgdscf"
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
MIG = (
    ROOT
    / "supabase"
    / "migrations"
    / "20261206103000_a2_311_revoke_anon_truncate_user_moderation_batata.sql"
)
OUT = ROOT / "tool" / "reports" / "mission-311" / "A2" / "provas"
TABLES = ("user_blocks", "user_reports")
ROLES = ("anon", "authenticated", "service_role")
PRIVS = ("TRUNCATE", "TRIGGER", "REFERENCES", "SELECT", "INSERT", "DELETE", "UPDATE")


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA2311tr {{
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
$r = [CredManA2311tr]::Read('{target}')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return "\n".join(out.splitlines()[1:]).rstrip("\r\n")


def privilege_matrix(cur) -> list[dict]:
    matrix = []
    for table in TABLES:
        for role in ROLES:
            row = {"table": table, "role": role}
            for priv in PRIVS:
                cur.execute(
                    "select has_table_privilege(%s, %s, %s) as ok",
                    (role, f"public.{table}", priv),
                )
                row[priv.lower()] = bool(cur.fetchone()["ok"])
            matrix.append(row)
    return matrix


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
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
    applied_at = datetime.now(timezone.utc).isoformat()
    print("migration applied", MIG.name)

    matrix = privilege_matrix(cur)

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
    anon_truncate_left = [r["table_name"] for r in cur.fetchall()]
    cur.close()
    conn.close()

    # Behavioral proof uses a fresh connection per attempt (see a2_311_prove_truncate_denied.py).
    # Catalog proof is durable here.
    anon_ok = all(
        (not m["truncate"])
        for m in matrix
        if m["role"] == "anon" and m["table"] in TABLES
    )
    auth_ok = all(
        (not m["truncate"])
        for m in matrix
        if m["role"] == "authenticated" and m["table"] in TABLES
    )
    pass_all = anon_ok and auth_ok and anon_truncate_left == []

    proof = {
        "project": EXPECTED,
        "migration": MIG.name,
        "applied_at": applied_at,
        "privilege_matrix": matrix,
        "anon_truncate_public_tables_remaining": anon_truncate_left,
        "note": "Behavioral SET ROLE + TRUNCATE denial is in A2_311_TRUNCATE_DENIED_PROOF.json",
        "checks": {
            "anon_has_no_truncate_on_targets": anon_ok,
            "authenticated_has_no_truncate_on_targets": auth_ok,
            "no_public_anon_truncate_left": anon_truncate_left == [],
            "pass": pass_all,
        },
    }
    path = OUT / "A2_311_TRUNCATE_REVOKE_POST_APPLY.json"
    path.write_text(json.dumps(proof, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps(proof, indent=2, ensure_ascii=False))
    print(f"wrote {path}")
    if not pass_all:
        raise SystemExit("PROOF_FAILED")
    print("OK")



if __name__ == "__main__":
    main()
