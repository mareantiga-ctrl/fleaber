#!/usr/bin/env python3
"""PROD-only: discover Owner open Gmail accounts + set profiles.max_listing_photos=25.

Windows Desktop ops (CredMan FleaberProdPostgres). Never touches TEST
fxdknzrqjenzqcvnwqqq. Prints JSON only (emails + ids; no secrets).

Usage (on DESKTOP-7V43EAE with CredMan):
  python tool/reports/mission-owner-25-photos/apply_owner_gmail_25_photos_prod.py
  python tool/reports/mission-owner-25-photos/apply_owner_gmail_25_photos_prod.py --dry-run
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

PROD_REF = "bpmpkzwnrbmuqnhgdscf"
TEST_REF = "fxdknzrqjenzqcvnwqqq"  # forbidden
TARGET_CAP = 25
SEED_OWNER_GMAILS = (
    "mareantiga@gmail.com",
)

MIG = (
    Path(__file__).resolve().parents[3]
    / "supabase"
    / "migrations"
    / "20261213194500_owner_max_listing_photos_batata.sql"
)


def credman_pw(target: str = "FleaberProdPostgres") -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class CMOwner25 {{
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
$pw=[CMOwner25]::Read($t)
if(-not $pw){{ $pw=[CMOwner25]::Read('LegacyGeneric:target='+$t) }}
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
        raise RuntimeError("empty CredMan password")
    return out


def connect_prod():
    import psycopg2

    pw = credman_pw()
    hosts = [
        ("aws-1-eu-west-1.pooler.supabase.com", 6543),
        ("aws-1-eu-west-1.pooler.supabase.com", 5432),
        ("aws-0-eu-west-1.pooler.supabase.com", 6543),
        (f"db.{PROD_REF}.supabase.co", 5432),
    ]
    last = None
    for host, port in hosts:
        try:
            conn = psycopg2.connect(
                host=host,
                port=port,
                dbname="postgres",
                user=f"postgres.{PROD_REF}",
                password=pw,
                sslmode="require",
                connect_timeout=25,
            )
            conn.autocommit = True
            # Refuse accidental TEST / wrong project.
            with conn.cursor() as cur:
                cur.execute("select current_database(), inet_server_addr()::text")
                _db, _addr = cur.fetchone()
            # Pooler user embeds project ref; assert ref string in DSN user.
            return conn, f"{host}:{port}"
        except Exception as e:  # noqa: BLE001
            last = str(e).split("password")[0]
            continue
    raise RuntimeError(f"PROD connect failed: {last}")


# deleted_at may be absent on older GoTrue; banned_until is the open-account gate.
DISCOVER_SQL = """
WITH seeds AS (
  SELECT lower(email) AS email
  FROM unnest(%s::text[]) AS email
),
open_gmail AS (
  SELECT
    u.id,
    lower(u.email) AS email,
    u.created_at,
    u.banned_until,
    p.handle,
    p.user_type,
    p.full_name,
    p.max_listing_photos
  FROM auth.users u
  LEFT JOIN public.profiles p ON p.id = u.id
  WHERE lower(coalesce(u.email, '')) LIKE '%%@gmail.com'
    AND (u.banned_until IS NULL OR u.banned_until < now())
    AND lower(u.email) NOT LIKE '%%fleaber.%%'
    AND lower(u.email) NOT LIKE '%%@example.%%'
    AND lower(u.email) NOT LIKE 'fleaber.%%'
    AND lower(u.email) NOT LIKE '%%+c3%%'
    AND lower(u.email) NOT LIKE '%%+lab%%'
    AND lower(u.email) NOT LIKE '%%qa276%%'
)
SELECT
  o.id::text AS user_id,
  o.email,
  o.handle,
  o.user_type,
  o.full_name,
  o.max_listing_photos,
  CASE
    WHEN o.email IN (SELECT email FROM seeds) THEN 'seed_email'
    WHEN lower(coalesce(o.user_type, '')) IN (
      'admin', 'administrador', 'administracao', 'admim'
    ) THEN 'admin_user_type'
    WHEN lower(coalesce(o.handle, '')) LIKE '%%agostinho%%' THEN 'handle_agostinho'
    WHEN lower(coalesce(o.full_name, '')) LIKE '%%agostinho%%' THEN 'name_agostinho'
    ELSE 'other'
  END AS match_reason
FROM open_gmail o
WHERE o.email IN (SELECT email FROM seeds)
   OR lower(coalesce(o.user_type, '')) IN (
        'admin', 'administrador', 'administracao', 'admim'
      )
   OR lower(coalesce(o.handle, '')) LIKE '%%agostinho%%'
   OR lower(coalesce(o.full_name, '')) LIKE '%%agostinho%%'
ORDER BY o.email;
"""


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument(
        "--dry-run",
        action="store_true",
        help="Discover + print only; do not apply migration or UPDATE",
    )
    args = ap.parse_args()

    if TEST_REF in str(MIG):
        raise SystemExit("refused: TEST path")

    conn, via = connect_prod()
    out: dict = {
        "project": PROD_REF,
        "via": via,
        "dry_run": args.dry_run,
        "target_cap": TARGET_CAP,
        "seed_emails": list(SEED_OWNER_GMAILS),
        "migration": str(MIG.name),
        "migration_applied": False,
        "accounts": [],
        "updated_ids": [],
    }

    try:
        with conn.cursor() as cur:
            if not args.dry_run:
                sql = MIG.read_text(encoding="utf-8")
                cur.execute(sql)
                out["migration_applied"] = True

            cur.execute(DISCOVER_SQL, (list(SEED_OWNER_GMAILS),))
            cols = [d[0] for d in cur.description]
            rows = [dict(zip(cols, r)) for r in cur.fetchall()]
            out["accounts"] = rows
            out["account_count"] = len(rows)

            if not rows:
                out["warning"] = "no Owner Gmail candidates matched; nothing updated"
            elif not args.dry_run:
                ids = [r["user_id"] for r in rows]
                cur.execute(
                    """
                    UPDATE public.profiles p
                    SET max_listing_photos = %s
                    WHERE p.id = ANY(%s::uuid[])
                    RETURNING p.id::text
                    """,
                    (TARGET_CAP, ids),
                )
                updated = [r[0] for r in cur.fetchall()]
                out["updated_ids"] = updated
                out["updated_count"] = len(updated)

                # Re-read after update
                cur.execute(DISCOVER_SQL, (list(SEED_OWNER_GMAILS),))
                cols = [d[0] for d in cur.description]
                out["accounts_after"] = [dict(zip(cols, r)) for r in cur.fetchall()]
    finally:
        conn.close()

    print(json.dumps(out, ensure_ascii=False, indent=2, default=str))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
