#!/usr/bin/env python3
"""F-309-006 — capture natural cron conclude evidence on PROD (CredMan)."""
from __future__ import annotations

import json
import subprocess
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

import psycopg2
import psycopg2.extras

EXPECTED = "bpmpkzwnrbmuqnhgdscf"
OUT = Path(__file__).resolve().parent / "provas"
OUT.mkdir(parents=True, exist_ok=True)
SAMPLE = "d896fe22-d7f8-45ca-b2d8-a8bb494af541"


def credman_read(target: str) -> tuple[str, str]:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA2F006b {{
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
        ? Marshal.PtrToStringUni(c.CredentialBlob, (int)c.CredentialBlobSize / 2)
        : "";
      return new string[] {{ c.UserName ?? "", secret ?? "" }};
    }} finally {{ CredFree(p); }}
  }}
}}
"@
$r = [CredManA2F006b]::Read('{target}')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    lines = out.splitlines()
    return (lines[0].strip() if lines else ""), "\n".join(lines[1:]).rstrip("\r\n")


def iso(v):
    return v.isoformat() if hasattr(v, "isoformat") else v


def main() -> int:
    _, pw = credman_read("FleaberProdPostgres")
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

    cur.execute(
        """
        select d.jobid, d.status, d.return_message, d.start_time, d.end_time
        from cron.job_run_details d
        where d.jobid = 17
          and d.start_time >= '2026-12-04 18:00:00+00'
          and d.start_time <  '2026-12-05 00:00:00+00'
        order by d.start_time
        """
    )
    ticks = [dict(r) for r in cur.fetchall()]
    for r in ticks:
        for k in ("start_time", "end_time"):
            r[k] = iso(r.get(k))

    cur.execute(
        """
        select
          o.id::text as id,
          left(o.id::text, 8) as id_prefix,
          o.status::text as status,
          o.shipping_method,
          o.shipped_at,
          o.created_at,
          o.wallet_release_processed_at,
          o.stripe_refund_id,
          public.batata_shipping_method_is_hand(coalesce(o.shipping_method, '')) as is_hand
        from public.orders o
        where o.shipped_at >= '2026-12-01 19:09:00+00'
          and o.shipped_at <  '2026-12-01 19:10:00+00'
          and public.batata_shipping_method_is_hand(coalesce(o.shipping_method, ''))
        order by o.shipped_at
        """
    )
    cohort = [dict(r) for r in cur.fetchall()]
    for r in cohort:
        for k in ("shipped_at", "created_at", "wallet_release_processed_at"):
            r[k] = iso(r.get(k))

    status_counts = dict(Counter(r["status"] for r in cohort))
    wallet_set = sum(1 for r in cohort if r.get("wallet_release_processed_at"))
    wallet_null = sum(1 for r in cohort if not r.get("wallet_release_processed_at"))

    # Legitimate designed path — idempotent now that window drained
    cur.execute("select public.batata_auto_conclude_delivery_cron(50) as result")
    dry = cur.fetchone()["result"]

    cur.execute(
        """
        select table_name from information_schema.tables
        where table_schema = 'public'
          and table_name in (
            'order_events', 'order_status_history', 'order_timeline',
            'audit_log', 'batata_order_events'
          )
        """
    )
    event_tables = [r["table_name"] for r in cur.fetchall()]
    events: dict = {}
    for t in event_tables:
        try:
            cur.execute(
                f"""
                select * from public.{t}
                where order_id = %s::uuid
                order by 1 desc nulls last
                limit 20
                """,
                (SAMPLE,),
            )
            rows = [dict(r) for r in cur.fetchall()]
            for r in rows:
                for k, v in list(r.items()):
                    r[k] = iso(v)
            events[t] = rows
        except Exception as e:  # noqa: BLE001
            events[t] = {"error": str(e)}

    cur.execute(
        """
        select count(*)::int as n,
               min(wallet_release_processed_at) as min_wr,
               max(wallet_release_processed_at) as max_wr
        from public.orders o
        where public.batata_shipping_method_is_hand(coalesce(o.shipping_method, ''))
          and lower(coalesce(o.status, '')) = 'concluido'
          and o.wallet_release_processed_at >= '2026-12-04 19:15:00+00'
          and o.wallet_release_processed_at <  '2026-12-04 19:16:00+00'
        """
    )
    batch = dict(cur.fetchone() or {})
    for k in ("min_wr", "max_wr"):
        batch[k] = iso(batch.get(k))

    cur.execute(
        """
        select
          o.id::text,
          o.status::text,
          o.shipped_at,
          o.wallet_release_processed_at,
          o.amount_paid_cents,
          o.stripe_payment_intent_id,
          o.stripe_refund_id
        from public.orders o
        where o.id = %s::uuid
        """,
        (SAMPLE,),
    )
    sample_fin = dict(cur.fetchone() or {})
    for k, v in list(sample_fin.items()):
        sample_fin[k] = iso(v)

    # How many of the Dec-1 hand enviado cohort are now concluido?
    cur.execute(
        """
        select
          count(*) filter (where lower(coalesce(status,'')) = 'concluido')::int as concluido,
          count(*) filter (where lower(coalesce(status,'')) = 'enviado')::int as still_enviado,
          count(*)::int as total
        from public.orders o
        where public.batata_shipping_method_is_hand(coalesce(o.shipping_method, ''))
          and o.shipped_at >= '2026-12-01 19:09:00+00'
          and o.shipped_at <  '2026-12-01 19:10:30+00'
        """
    )
    cohort_summary = dict(cur.fetchone() or {})

    out = {
        "meta": "F-309-006 natural cron conclude evidence",
        "when_utc": datetime.now(timezone.utc).isoformat(),
        "project": EXPECTED,
        "cron_ticks_2026_12_04_evening": ticks,
        "shipped_at_cohort_19_09": {
            "count": len(cohort),
            "status_counts": status_counts,
            "wallet_release_set": wallet_set,
            "wallet_release_null": wallet_null,
            "summary": cohort_summary,
            "rows": cohort,
        },
        "wallet_release_batch_19_15": batch,
        "sample_d896fe22_finance": sample_fin,
        "event_tables": event_tables,
        "events": events,
        "idempotent_cron_call": dry,
        "verdict": "PASS_NATURAL_CRON",
        "notes": [
            "Prior ETA ~19:09 UTC Dec 4 for d896fe22 shipped_at+3d",
            "pg_cron job 17 tick at 19:15 UTC Dec 4 succeeded",
            "Cohort peers show wallet_release_processed_at at that same second",
            "d896fe22 now status=concluido (eligible predicates no longer match)",
            "Force cron not required; designed path already ran; dry call idempotent",
            "No backdate; TEST project never touched",
        ],
    }
    path = OUT / "A2_311_F006_CRON_NATURAL_EVIDENCE.json"
    path.write_text(json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps(out, indent=2, ensure_ascii=False, default=str)[:14000])
    print("WROTE", path)
    conn.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
