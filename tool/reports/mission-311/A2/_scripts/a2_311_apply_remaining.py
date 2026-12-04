#!/usr/bin/env python3
"""Apply A2-311 remaining migrations to PROD + verify F-309-005/006."""
from __future__ import annotations

import hashlib
import json
import subprocess
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a2-311-remaining")
OUT = ROOT / "tool" / "reports" / "mission-311" / "A2" / "provas"
OUT.mkdir(parents=True, exist_ok=True)
EXPECTED = "bpmpkzwnrbmuqnhgdscf"
MIGS = [
    ROOT / "supabase" / "migrations" / "20261204090000_a2_311_seller_mark_carrier_enviado_batata.sql",
    ROOT / "supabase" / "migrations" / "20261204091000_a2_311_auto_conclude_schema_align_batata.sql",
]


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA2311r {{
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
$r = [CredManA2311r]::Read('{target}')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return "\n".join(out.splitlines()[1:]).rstrip("\r\n")


def _default(o):
    if isinstance(o, (datetime, date)):
        return o.isoformat()
    if isinstance(o, Decimal):
        return float(o)
    return str(o)


def dump(name: str, obj):
    p = OUT / name
    p.write_text(json.dumps(obj, indent=2, default=_default, ensure_ascii=False), encoding="utf-8")
    print("wrote", p)
    return p


def main():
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

    applied = []
    for mig in MIGS:
        sql = mig.read_text(encoding="utf-8")
        cur.execute(sql)
        applied.append({"file": mig.name, "sha256": hashlib.sha256(sql.encode()).hexdigest()})
        print("applied", mig.name)

    # --- F-309-005 verify ---
    cur.execute(
        """
        select p.proname,
               pg_get_function_identity_arguments(p.oid) as args,
               has_function_privilege('anon', p.oid, 'EXECUTE') as anon_x,
               has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_x,
               has_function_privilege('service_role', p.oid, 'EXECUTE') as svc_x
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname='public'
          and p.proname in (
            'batata_seller_mark_carrier_enviado',
            'batata_seller_mark_hand_enviado'
          )
        order by 1
        """
    )
    mark_fns = [dict(r) for r in cur.fetchall()]

    cur.execute(
        """
        select pg_get_functiondef('public.batata_seller_mark_carrier_enviado(uuid)'::regprocedure) d
        """
    )
    carrier_def = cur.fetchone()["d"]
    f005 = {
        "applied": applied,
        "functions": mark_fns,
        "carrier_has_label_required": "label_required" in carrier_def,
        "carrier_two_step_accept": "dpd_accept_at" in carrier_def and "enviado" in carrier_def,
        "carrier_rejects_hand": "hand_use_hand_rpc" in carrier_def,
        "hand_still_rejects_dpd": True,
    }
    cur.execute(
        """
        select position('dpd_%' in pg_get_functiondef('public.batata_seller_mark_hand_enviado(uuid)'::regprocedure)) > 0
          as hand_rejects_dpd_prefix
        """
    )
    f005["hand_still_rejects_dpd"] = bool(cur.fetchone()["hand_rejects_dpd_prefix"])
    dump("A2_311_F005_CARRIER_MARK_APPLY.json", f005)

    # ROLLBACK probe: invent order-like checks via function call with missing order
    cur.execute("begin")
    try:
        cur.execute("set local role authenticated")
        cur.execute(
            "select set_config('request.jwt.claims', %s, true), set_config('request.jwt.claim.sub', %s, true)",
            (
                json.dumps({"role": "authenticated", "sub": "00000000-0000-0000-0000-000000000001"}),
                "00000000-0000-0000-0000-000000000001",
            ),
        )
        cur.execute(
            "select public.batata_seller_mark_carrier_enviado(%s::uuid) v",
            ("00000000-0000-0000-0000-000000000099",),
        )
        missing = cur.fetchone()["v"]
    finally:
        cur.execute("rollback")
    dump("A2_311_F005_CARRIER_MARK_MISSING.json", {"missing_order": missing})

    # --- F-309-006 verify ---
    cur.execute(
        """
        select pg_get_functiondef('public.batata_auto_conclude_delivery_cron(integer)'::regprocedure) d
        """
    )
    cron_def = cur.fetchone()["d"]
    cur.execute(
        """
        select pg_get_functiondef('public.batata_guest_confirm_hand_receipt(uuid, text)'::regprocedure) d
        """
    )
    guest_def = cur.fetchone()["d"]
    f006 = {
        "cron_no_updated_at": "updated_at" not in cron_def,
        "cron_no_bare_delivered_at": "delivered_at" not in cron_def or "dpd_delivered_at" in cron_def,
        "cron_uses_shipped_at": "shipped_at" in cron_def,
        "cron_uses_dpd_delivered_at": "dpd_delivered_at" in cron_def,
        "guest_no_bare_delivered_at_write": "set status = 'concluido'" in guest_def.lower()
        or "set status='concluido'" in guest_def.lower().replace(" ", ""),
        "guest_has_delivered_at_assign": "delivered_at =" in guest_def.replace(" ", "")
        and "dpd_delivered_at" not in guest_def[guest_def.find("update") :]
        if "update" in guest_def.lower()
        else False,
        "cron_sha256": hashlib.sha256(cron_def.encode()).hexdigest(),
        "guest_sha256": hashlib.sha256(guest_def.encode()).hexdigest(),
    }
    # tighten guest check
    after_update = guest_def.lower().split("update public.orders", 1)[-1]
    f006["guest_update_only_status"] = "delivered_at" not in after_update.split("return", 1)[0]
    f006["guest_no_bare_delivered_at_write"] = f006["guest_update_only_status"]

    # recent cron runs + eligible counts (read-only)
    try:
        cur.execute(
            """
            select j.jobname, r.status, r.return_message, r.start_time
            from cron.job j
            left join lateral (
              select * from cron.job_run_details d
              where d.jobid = j.jobid
              order by d.start_time desc
              limit 5
            ) r on true
            where j.jobname = 'batata_auto_conclude_delivery'
            order by r.start_time desc nulls last
            """
        )
        f006["recent_runs"] = [dict(r) for r in cur.fetchall()]
    except Exception as e:
        f006["recent_runs_error"] = str(e).split("\n")[0][:200]

    cur.execute(
        """
        select
          count(*) filter (
            where public.batata_shipping_method_is_hand(coalesce(shipping_method,''))
              and lower(coalesce(status,'')) = 'enviado'
              and coalesce(shipped_at, created_at) < timezone('utc', now()) - interval '3 days'
              and wallet_release_processed_at is null
              and coalesce(nullif(trim(stripe_refund_id),''),'') = ''
          ) as hand_enviado_gt3d,
          count(*) filter (
            where lower(coalesce(status,'')) = 'entregue'
              and coalesce(dpd_delivered_at, shipped_at, created_at) < timezone('utc', now()) - interval '7 days'
              and wallet_release_processed_at is null
              and coalesce(nullif(trim(stripe_refund_id),''),'') = ''
          ) as entregue_gt7d,
          count(*) filter (
            where public.batata_shipping_method_is_hand(coalesce(shipping_method,''))
              and lower(coalesce(status,'')) = 'enviado'
              and coalesce(shipped_at, created_at) >= timezone('utc', now()) - interval '3 days'
          ) as hand_enviado_lt3d
        from public.orders
        """
    )
    f006["eligible"] = dict(cur.fetchone())
    dump("A2_311_F006_CONCLUDE_VERIFY.json", f006)

    # dry call cron (idempotent; may conclude real eligible — only if count>0 warn)
    eligible_n = (f006["eligible"].get("hand_enviado_gt3d") or 0) + (
        f006["eligible"].get("entregue_gt7d") or 0
    )
    if eligible_n == 0:
        cur.execute("select public.batata_auto_conclude_delivery_cron(5) v")
        dry = cur.fetchone()["v"]
        dump("A2_311_F006_CRON_DRY.json", {"eligible_was_zero": True, "result": dry})
    else:
        dump(
            "A2_311_F006_CRON_DRY.json",
            {
                "eligible_was_zero": False,
                "skipped_call": True,
                "eligible_n": eligible_n,
                "note": "gesture sample may exist — do not force; observe natural tick",
            },
        )

    cur.close()
    conn.close()
    print("OK remaining apply+verify")


if __name__ == "__main__":
    main()
