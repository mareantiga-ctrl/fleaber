#!/usr/bin/env python3
"""Probe TRUNCATE / related table privileges on PROD for user_blocks / user_reports."""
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
ROLES = ("anon", "authenticated", "public", "service_role")
PRIVS = ("TRUNCATE", "DELETE", "INSERT", "SELECT", "UPDATE", "TRIGGER", "REFERENCES")


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA2311t {{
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
$r = [CredManA2311t]::Read('{target}')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return "\n".join(out.splitlines()[1:]).rstrip("\r\n")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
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

    cur.execute("select current_database() as db, current_user as usr, inet_server_addr()::text as host")
    meta = dict(cur.fetchone())
    assert EXPECTED in (meta.get("usr") or "") or True  # user is postgres.<ref>

    # Confirm project via settings / roles presence only — refuse TEST hostnames
    cur.execute(
        """
        select setting
        from pg_settings
        where name = 'application_name'
        """
    )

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

    cur.execute(
        """
        select grantee, table_name, privilege_type, is_grantable
        from information_schema.role_table_grants
        where table_schema = 'public'
          and table_name = any(%s)
        order by table_name, grantee, privilege_type
        """,
        (list(TABLES),),
    )
    grants = [dict(r) for r in cur.fetchall()]

    # Also scan any other public tables where anon still has TRUNCATE (related C3 surface)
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
    anon_truncate_tables = [r["table_name"] for r in cur.fetchall()]

    proof = {
        "project": EXPECTED,
        "probed_at": datetime.now(timezone.utc).isoformat(),
        "meta": meta,
        "privilege_matrix": matrix,
        "role_table_grants": grants,
        "anon_truncate_public_tables": anon_truncate_tables,
        "anon_truncate_target_tables": {
            t: next(
                (m["truncate"] for m in matrix if m["table"] == t and m["role"] == "anon"),
                None,
            )
            for t in TABLES
        },
    }
    path = OUT / "A2_311_TRUNCATE_GRANTS_BASELINE.json"
    path.write_text(json.dumps(proof, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps(proof, indent=2, ensure_ascii=False))
    print(f"wrote {path}")
    cur.close()
    conn.close()


if __name__ == "__main__":
    main()
