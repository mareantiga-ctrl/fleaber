"""A2-310: PROD Postgres via CredMan FleaberProdPostgres. No secrets on disk."""
from __future__ import annotations

import json
import subprocess
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path
from typing import Any

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
A2 = ROOT / "tool/reports/mission-310/A2"
PROVAS = A2 / "provas"
WORK = ROOT / "00-fleahub-zips/310-work"
WORK_A2 = WORK / "A2"
WORK_PROVAS = WORK_A2 / "provas"
PROVAS.mkdir(parents=True, exist_ok=True)
WORK_PROVAS.mkdir(parents=True, exist_ok=True)

PS = r"""
Add-Type @"
using System; using System.Runtime.InteropServices;
public class CredA2310 {
  [DllImport("Advapi32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  public static extern bool CredRead(string target, int type, int flags, out IntPtr cred);
  [DllImport("Advapi32.dll", SetLastError=true)] public static extern bool CredFree(IntPtr cred);
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct CREDENTIAL {
    public int Flags; public int Type; public string TargetName; public string Comment;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten; public int CredentialBlobSize;
    public IntPtr CredentialBlob; public int Persist; public int AttributeCount; public IntPtr Attributes;
    public string TargetAlias; public string UserName;
  }
  public static string Read(string target) {
    IntPtr p; if (!CredRead(target, 1, 0, out p)) return "";
    try {
      var c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
      if (c.CredentialBlob == IntPtr.Zero || c.CredentialBlobSize <= 0) return "";
      return Marshal.PtrToStringUni(c.CredentialBlob, c.CredentialBlobSize / 2);
    } finally { CredFree(p); }
  }
}
"@
foreach ($t in @('FleaberProdPostgres','LegacyGeneric:target=FleaberProdPostgres')) {
  $p = [CredA2310]::Read($t); if ($p) { [Console]::Out.Write($p); break }
}
"""

EXPECTED_PROJECT = "bpmpkzwnrbmuqnhgdscf"
POOLER_USER = f"postgres.{EXPECTED_PROJECT}"


def postgres_password() -> str:
    pw = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", PS], text=True
    ).strip()
    if not pw:
        raise RuntimeError("CredMan FleaberProdPostgres empty/missing")
    return pw


def connect(*, autocommit: bool = True, read_only: bool = False):
    conn = psycopg2.connect(
        host="aws-1-eu-west-1.pooler.supabase.com",
        port=5432,
        dbname="postgres",
        user=POOLER_USER,
        password=postgres_password(),
        sslmode="require",
        connect_timeout=30,
    )
    conn.autocommit = autocommit
    if read_only:
        cur = conn.cursor()
        cur.execute("SET default_transaction_read_only = on")
        cur.close()
    return conn


def confirm_prod(conn) -> dict[str, Any]:
    """Confirm CredMan target is PROD bpmp…. Pooler session user often shows as plain postgres."""
    cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
    cur.execute(
        """
        select current_database() as db,
               current_user as usr,
               session_user as session_usr,
               inet_server_addr()::text as server_addr
        """
    )
    row = dict(cur.fetchone())
    # Fingerprint: PROD has fleaber_feature_flags + orders.ops_dpd_mode (QA-only history).
    cur.execute(
        """
        select
          exists(
            select 1 from information_schema.tables
            where table_schema='public' and table_name='fleaber_feature_flags'
          ) as has_flags,
          exists(
            select 1 from information_schema.columns
            where table_schema='public' and table_name='orders' and column_name='ops_dpd_mode'
          ) as has_ops_dpd_mode,
          (
            select count(*)::int from public.orders
            where coalesce(ops_dpd_mode,'') = 'qa'
          ) as orders_qa_n,
          (
            select count(*)::int from public.orders
            where coalesce(ops_dpd_mode,'') = 'commercial'
          ) as orders_commercial_n
        """
    )
    fp = dict(cur.fetchone())
    row.update(fp)
    row["expected_project"] = EXPECTED_PROJECT
    row["pooler_user_used"] = POOLER_USER
    row["credman_target"] = "FleaberProdPostgres"
    # Refuse silent test fallback: connection user MUST be postgres.bpmp…
    ok = (
        POOLER_USER.endswith(EXPECTED_PROJECT)
        and fp.get("has_flags") is True
        and fp.get("has_ops_dpd_mode") is True
        and int(fp.get("orders_commercial_n") or 0) == 0
    )
    row["prod_confirmed"] = bool(ok)
    if not ok:
        raise RuntimeError(
            f"Refused: PROD gate failed identity={row} — never fall back to test Supabase"
        )
    return row


def q(conn, sql: str, params=None) -> list[dict[str, Any]]:
    cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
    cur.execute(sql, params)
    if cur.description is None:
        return []
    return [dict(r) for r in cur.fetchall()]


def _default(o):
    if isinstance(o, (datetime, date)):
        return o.isoformat()
    if isinstance(o, Decimal):
        return float(o)
    return str(o)


def dump(name: str, obj) -> Path:
    text = json.dumps(obj, indent=2, default=_default, ensure_ascii=False)
    p1 = PROVAS / name
    p2 = WORK_PROVAS / name
    p1.write_text(text, encoding="utf-8")
    p2.write_text(text, encoding="utf-8")
    return p1
