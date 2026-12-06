#!/usr/bin/env python3
"""A2 Mission 311 F-309-006 — PROD hand/gesto auto-conclude reprobe via CredMan.

PROD ONLY bpmpkzwnrbmuqnhgdscf. Never TEST. No backdate. Stripe TEST / NO-GO.
"""
from __future__ import annotations

import hashlib
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

import psycopg2
import psycopg2.extras

EXPECTED = "bpmpkzwnrbmuqnhgdscf"
FORBIDDEN = "fxdknzrqjenzqcvnwqqq"
OUT = Path(__file__).resolve().parent / "provas"
OUT.mkdir(parents=True, exist_ok=True)
SAMPLE = "d896fe22-d7f8-45ca-b2d8-a8bb494af541"


def credman_read(target: str) -> tuple[str, str]:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA2F006 {{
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
$r = [CredManA2F006]::Read('{target}')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    lines = out.splitlines()
    user = lines[0].strip() if lines else ""
    secret = "\n".join(lines[1:]).rstrip("\r\n")
    return user, secret


def connect_prod():
    _, pw = credman_read("FleaberProdPostgres")
    hosts = [
        ("aws-1-eu-west-1.pooler.supabase.com", 6543),
        ("aws-1-eu-west-1.pooler.supabase.com", 5432),
        ("aws-0-eu-west-1.pooler.supabase.com", 6543),
    ]
    last = None
    for host, port in hosts:
        try:
            conn = psycopg2.connect(
                host=host,
                port=port,
                dbname="postgres",
                user=f"postgres.{EXPECTED}",
                password=pw,
                sslmode="require",
                connect_timeout=25,
            )
            conn.autocommit = True
            return conn, f"{host}:{port}"
        except Exception as e:  # noqa: BLE001
            last = e
    raise RuntimeError(f"PROD connect failed: {last}")


def main() -> int:
    conn, via = connect_prod()
    cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)

    # Gate: confirm project
    cur.execute("select current_database() as db, inet_server_addr()::text as addr")
    gate = dict(cur.fetchone() or {})
    # pooler user embeds project ref
    assert FORBIDDEN not in via and FORBIDDEN not in str(gate), "REFUSED: TEST project"

    cur.execute(
        """
        select encode(extensions.digest(pg_get_functiondef(
          'public.batata_auto_conclude_delivery_cron(integer)'::regprocedure
        )::bytea, 'sha256'), 'hex') as cron_sha256,
        pg_get_functiondef(
          'public.batata_auto_conclude_delivery_cron(integer)'::regprocedure
        ) as body
        """
    )
    fn = dict(cur.fetchone() or {})
    body = fn.get("body") or ""
    cron_sha = fn.get("cron_sha256")
    markers = {
        "no_updated_at": "o.updated_at" not in body and "orders.updated_at" not in body,
        "has_shipped_at": "shipped_at" in body,
        "has_dpd_delivered_at": "dpd_delivered_at" in body,
        "no_delivered_at_bare": "delivered_at" not in body
        or "dpd_delivered_at" in body,  # dpd_ ok; bare delivered_at was the bug
    }
    # refine bare delivered_at check
    markers["no_bare_delivered_at"] = (
        "dpd_delivered_at" in body and "o.delivered_at" not in body
    )

    cur.execute(
        """
        select
          count(*) filter (
            where public.batata_shipping_method_is_hand(coalesce(o.shipping_method, ''))
              and lower(coalesce(o.status, '')) = 'enviado'
              and coalesce(o.shipped_at, o.created_at)
                  < timezone('utc', now()) - interval '3 days'
              and o.wallet_release_processed_at is null
              and coalesce(nullif(trim(o.stripe_refund_id), ''), '') = ''
          ) as eligible_hand_gt3d,
          count(*) filter (
            where lower(coalesce(o.status, '')) = 'entregue'
              and coalesce(o.dpd_delivered_at, o.shipped_at, o.created_at)
                  < timezone('utc', now()) - interval '7 days'
              and o.wallet_release_processed_at is null
              and coalesce(nullif(trim(o.stripe_refund_id), ''), '') = ''
          ) as eligible_entregue_gt7d,
          count(*) filter (
            where public.batata_shipping_method_is_hand(coalesce(o.shipping_method, ''))
              and lower(coalesce(o.status, '')) = 'enviado'
              and coalesce(o.shipped_at, o.created_at)
                  >= timezone('utc', now()) - interval '3 days'
              and o.wallet_release_processed_at is null
              and coalesce(nullif(trim(o.stripe_refund_id), ''), '') = ''
          ) as near_hand_lt3d_count
        from public.orders o
        """
    )
    counts = dict(cur.fetchone() or {})

    cur.execute(
        """
        select
          o.id::text as id,
          o.status::text as status,
          o.shipping_method,
          o.shipped_at,
          o.created_at,
          o.wallet_release_processed_at,
          o.stripe_refund_id,
          extract(epoch from (
            (coalesce(o.shipped_at, o.created_at) + interval '3 days')
            - timezone('utc', now())
          )) / 3600.0 as hours_until_eligible
        from public.orders o
        where public.batata_shipping_method_is_hand(coalesce(o.shipping_method, ''))
          and lower(coalesce(o.status, '')) = 'enviado'
          and coalesce(o.shipped_at, o.created_at)
              >= timezone('utc', now()) - interval '3 days'
          and o.wallet_release_processed_at is null
          and coalesce(nullif(trim(o.stripe_refund_id), ''), '') = ''
        order by coalesce(o.shipped_at, o.created_at) asc
        limit 10
        """
    )
    near_hand = [dict(r) for r in cur.fetchall()]
    for r in near_hand:
        for k in ("shipped_at", "created_at", "wallet_release_processed_at"):
            if r.get(k) is not None:
                r[k] = r[k].isoformat()
        if r.get("hours_until_eligible") is not None:
            r["hours_until_eligible"] = round(float(r["hours_until_eligible"]), 3)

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
          extract(epoch from (
            timezone('utc', now())
            - coalesce(o.shipped_at, o.created_at)
          )) / 86400.0 as age_days
        from public.orders o
        where public.batata_shipping_method_is_hand(coalesce(o.shipping_method, ''))
          and lower(coalesce(o.status, '')) = 'enviado'
          and coalesce(o.shipped_at, o.created_at)
              < timezone('utc', now()) - interval '3 days'
          and o.wallet_release_processed_at is null
          and coalesce(nullif(trim(o.stripe_refund_id), ''), '') = ''
        order by coalesce(o.shipped_at, o.created_at) asc
        limit 20
        """
    )
    safe_hand = [dict(r) for r in cur.fetchall()]
    for r in safe_hand:
        for k in ("shipped_at", "created_at", "wallet_release_processed_at"):
            if r.get(k) is not None:
                r[k] = r[k].isoformat()
        if r.get("age_days") is not None:
            r["age_days"] = round(float(r["age_days"]), 3)

    cur.execute(
        """
        select
          o.id::text as id,
          o.status::text as status,
          o.shipping_method,
          o.shipped_at,
          o.dpd_delivered_at,
          o.created_at,
          o.wallet_release_processed_at,
          o.stripe_refund_id
        from public.orders o
        where lower(coalesce(o.status, '')) = 'entregue'
          and coalesce(o.dpd_delivered_at, o.shipped_at, o.created_at)
              < timezone('utc', now()) - interval '7 days'
          and o.wallet_release_processed_at is null
          and coalesce(nullif(trim(o.stripe_refund_id), ''), '') = ''
        order by o.created_at asc
        limit 20
        """
    )
    safe_entregue = [dict(r) for r in cur.fetchall()]
    for r in safe_entregue:
        for k in (
            "shipped_at",
            "dpd_delivered_at",
            "created_at",
            "wallet_release_processed_at",
        ):
            if r.get(k) is not None:
                r[k] = r[k].isoformat()

    # Sample d896fe22… status (whether still relevant)
    cur.execute(
        """
        select
          o.id::text as id,
          o.status::text as status,
          o.shipping_method,
          o.shipped_at,
          o.created_at,
          o.wallet_release_processed_at,
          o.stripe_refund_id,
          public.batata_shipping_method_is_hand(coalesce(o.shipping_method, '')) as is_hand,
          case
            when lower(coalesce(o.status, '')) = 'enviado'
              and public.batata_shipping_method_is_hand(coalesce(o.shipping_method, ''))
              and coalesce(o.shipped_at, o.created_at)
                  < timezone('utc', now()) - interval '3 days'
              and o.wallet_release_processed_at is null
              and coalesce(nullif(trim(o.stripe_refund_id), ''), '') = ''
            then true else false
          end as currently_eligible_hand,
          extract(epoch from (
            timezone('utc', now()) - coalesce(o.shipped_at, o.created_at)
          )) / 86400.0 as age_days_from_ship_or_create
        from public.orders o
        where o.id = %s::uuid
        """,
        (SAMPLE,),
    )
    sample_row = cur.fetchone()
    sample = dict(sample_row) if sample_row else None
    if sample:
        for k in ("shipped_at", "created_at", "wallet_release_processed_at"):
            if sample.get(k) is not None:
                sample[k] = sample[k].isoformat()
        if sample.get("age_days_from_ship_or_create") is not None:
            sample["age_days_from_ship_or_create"] = round(
                float(sample["age_days_from_ship_or_create"]), 3
            )

    # Recently concluded hand orders (orders has no updated_at — use wallet_release)
    cur.execute(
        """
        select
          o.id::text as id,
          left(o.id::text, 8) as id_prefix,
          o.status::text as status,
          o.shipping_method,
          o.shipped_at,
          o.created_at,
          o.wallet_release_processed_at
        from public.orders o
        where public.batata_shipping_method_is_hand(coalesce(o.shipping_method, ''))
          and lower(coalesce(o.status, '')) = 'concluido'
          and o.shipped_at is not null
          and o.shipped_at < timezone('utc', now()) - interval '3 days'
          and o.wallet_release_processed_at is not null
          and o.wallet_release_processed_at >= timezone('utc', now()) - interval '4 days'
        order by o.wallet_release_processed_at desc nulls last
        limit 15
        """
    )
    recent_concluded = [dict(r) for r in cur.fetchall()]
    for r in recent_concluded:
        for k in ("shipped_at", "created_at", "wallet_release_processed_at"):
            if r.get(k) is not None and hasattr(r[k], "isoformat"):
                r[k] = r[k].isoformat()

    # pg_cron recent runs for auto-conclude job
    cur.execute(
        """
        select j.jobid, j.jobname, j.schedule, j.active, left(j.command, 120) as command_snip
        from cron.job j
        where j.command ilike '%batata_auto_conclude_delivery_cron%'
           or j.jobname ilike '%conclude%'
           or j.jobname ilike '%auto_conclude%'
        order by j.jobid
        """
    )
    jobs = [dict(r) for r in cur.fetchall()]

    recent_cron = []
    if jobs:
        job_ids = [j["jobid"] for j in jobs]
        cur.execute(
            """
            select
              d.jobid, d.status, d.return_message,
              d.start_time, d.end_time
            from cron.job_run_details d
            where d.jobid = any(%s)
            order by d.start_time desc nulls last
            limit 12
            """,
            (job_ids,),
        )
        recent_cron = [dict(r) for r in cur.fetchall()]
        for r in recent_cron:
            for k in ("start_time", "end_time"):
                if r.get(k) is not None:
                    r[k] = r[k].isoformat()

    soonest = near_hand[0] if near_hand else None
    soonest_hours = soonest["hours_until_eligible"] if soonest else None
    soonest_prefix = (soonest["id"][:8] + "…") if soonest else None

    out = {
        "meta": "F-309-006 gesto natural-window reprobe (CredMan)",
        "when_utc": datetime.now(timezone.utc).isoformat(),
        "project": EXPECTED,
        "via": via,
        "gate": gate,
        "cron_sha256": cron_sha,
        "cron_ok_markers": markers,
        "eligible_hand_gt3d": int(counts.get("eligible_hand_gt3d") or 0),
        "eligible_entregue_gt7d": int(counts.get("eligible_entregue_gt7d") or 0),
        "near_hand_lt3d_count": int(counts.get("near_hand_lt3d_count") or 0),
        "safe_hand": safe_hand,
        "safe_entregue": safe_entregue,
        "near_hand_sample": near_hand,
        "soonest_hours_until_eligible": soonest_hours,
        "soonest_id_prefix": soonest_prefix,
        "sample_d896fe22": sample,
        "recent_hand_concluido": recent_concluded,
        "cron_jobs": jobs,
        "recent_cron": recent_cron,
        "cron_call": None,
        "policy": {
            "no_backdate": True,
            "stripe_test": True,
            "no_go_comercial": True,
            "never_test_project": FORBIDDEN,
        },
    }

    path = OUT / "A2_311_F006_REPROBE.json"
    path.write_text(json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps({k: out[k] for k in out if k != "cron_ok_markers"}, indent=2, ensure_ascii=False, default=str)[:8000])
    print("--- markers ---")
    print(json.dumps(markers, indent=2))
    print(f"WROTE {path}")
    conn.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
