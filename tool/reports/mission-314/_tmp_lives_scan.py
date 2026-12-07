"""Mission 314 — PROD lives scan + end orphans (no secrets logged)."""
from __future__ import annotations

import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

EV = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\314-work\a3-evidence")
EV.mkdir(parents=True, exist_ok=True)


def credman_pw(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class CM314 {{
  [DllImport("advapi32.dll", EntryPoint="CredReadW", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern bool CredRead(string target, int type, int reservedFlag, out IntPtr credentialPtr);
  [DllImport("advapi32.dll", SetLastError=true)]
  public static extern void CredFree(IntPtr cred);
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct CREDENTIAL {{
    public int Flags; public int Type; public string TargetName; public string Comment;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
    public int CredentialBlobSize; public IntPtr CredentialBlob; public int Persist;
    public int AttributeCount; public IntPtr Attributes; public string TargetAlias; public string UserName;
  }}
  public static string Read(string target) {{
    IntPtr p;
    if (!CredRead(target, 1, 0, out p)) return null;
    try {{
      var c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
      if (c.CredentialBlob == IntPtr.Zero || c.CredentialBlobSize <= 0) return null;
      return Marshal.PtrToStringUni(c.CredentialBlob, c.CredentialBlobSize / 2);
    }} finally {{ CredFree(p); }}
  }}
}}
"@
$t='{target}'
$pw=[CM314]::Read($t)
if(-not $pw){{ $pw=[CM314]::Read('LegacyGeneric:target='+$t) }}
if(-not $pw){{ throw 'cred miss' }}
Write-Output $pw
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    ).strip()
    if not out:
        raise RuntimeError("empty password")
    return out


def main() -> int:
    import psycopg2

    pw = credman_pw("FleaberProdPostgres")
    hosts = [
        ("aws-1-eu-west-1.pooler.supabase.com", 6543),
        ("aws-1-eu-west-1.pooler.supabase.com", 5432),
        ("aws-0-eu-west-1.pooler.supabase.com", 6543),
        ("db.bpmpkzwnrbmuqnhgdscf.supabase.co", 5432),
    ]
    conn = None
    last_err = None
    for host, port in hosts:
        try:
            conn = psycopg2.connect(
                host=host,
                port=port,
                dbname="postgres",
                user="postgres.bpmpkzwnrbmuqnhgdscf",
                password=pw,
                sslmode="require",
                connect_timeout=25,
            )
            conn.autocommit = True
            break
        except Exception as e:  # noqa: BLE001
            last_err = str(e).split("password")[0]
            if host.startswith("db."):
                try:
                    conn = psycopg2.connect(
                        host=host,
                        port=port,
                        dbname="postgres",
                        user="postgres",
                        password=pw,
                        sslmode="require",
                        connect_timeout=25,
                    )
                    conn.autocommit = True
                    break
                except Exception as e2:  # noqa: BLE001
                    last_err = str(e2).split("password")[0]
    if conn is None:
        (EV / "lives_scan_error.txt").write_text(f"connect_fail {last_err}", encoding="utf-8")
        print("CONNECT_FAIL")
        return 2

    out = {
        "project": "bpmpkzwnrbmuqnhgdscf",
        "at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "ended": [],
        "remaining_active": [],
    }
    with conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                select id::text, status, is_active, coalesce(title,'') as title
                from public.lives
                where is_active = true or status = 'live'
                order by created_at desc nulls last
                limit 50
                """
            )
            rows = cur.fetchall()
            for live_id, status, is_active, title in rows:
                cur.execute(
                    """
                    update public.lives
                    set is_active = false,
                        status = 'ended',
                        ended_at = coalesce(ended_at, now())
                    where id = %s::uuid
                    returning id::text
                    """,
                    (live_id,),
                )
                out["ended"].append(
                    {
                        "id": live_id,
                        "was_status": status,
                        "was_active": bool(is_active),
                        "title": (title or "")[:80],
                    }
                )
            cur.execute(
                """
                select count(*) from public.lives
                where is_active = true or status = 'live'
                """
            )
            remaining = cur.fetchone()[0]
            out["remaining_count"] = int(remaining)
            if remaining:
                cur.execute(
                    """
                    select id::text, status, is_active
                    from public.lives
                    where is_active = true or status = 'live'
                    limit 20
                    """
                )
                out["remaining_active"] = [
                    {"id": r[0], "status": r[1], "is_active": bool(r[2])} for r in cur.fetchall()
                ]

    (EV / "lives_scan.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps({"ended": len(out["ended"]), "remaining": out["remaining_count"]}))
    return 0 if out["remaining_count"] == 0 else 3


if __name__ == "__main__":
    sys.exit(main())
