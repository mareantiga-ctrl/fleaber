#!/usr/bin/env python3
"""Probe whether 304/308 hand+preview+dispute+stock are live on PROD."""
from __future__ import annotations

import json
import subprocess
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "00-fleahub-zips" / "310.2-work" / "A2" / "provas"
OUT.mkdir(parents=True, exist_ok=True)
EXPECTED = "bpmpkzwnrbmuqnhgdscf"


def _default(o):
    if isinstance(o, (datetime, date)):
        return o.isoformat()
    if isinstance(o, Decimal):
        return str(o)
    return str(o)


def dump(name, obj):
    p = OUT / name
    p.write_text(json.dumps(obj, indent=2, default=_default, ensure_ascii=False), encoding="utf-8")
    print("wrote", name)


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA23102f {{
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
$r = [CredManA23102f]::Read('{target}')
Write-Output ($r[0] + "`n" + $r[1])
"""
    out = subprocess.check_output(
        ["powershell", "-NoProfile", "-Command", ps],
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return "\n".join(out.splitlines()[1:]).rstrip("\r\n")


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

    # forged preview allowlist
    cur.execute(
        """
        select
          public.batata_chat_is_forged_inbox_preview('Encomenda enviada') as forged_enviada,
          public.batata_chat_is_forged_inbox_preview('encomenda enviada') as forged_enviada_l,
          public.batata_chat_client_notes_allowed('Encomenda enviada') as notes_enviada,
          public.batata_chat_client_notes_allowed('encomenda enviada') as notes_enviada_l
        """
    )
    dump("A2_3102_PREVIEW_ALLOWLIST.json", dict(cur.fetchone()))

    # status chat card uses allowlist?
    cur.execute(
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_orders_ensure_status_chat_card'
        """
    )
    defn = cur.fetchone()["def"]
    dump(
        "A2_3102_STATUS_CHAT_CARD_LIVE.json",
        {
            "has_client_notes_allowed": "batata_chat_client_notes_allowed" in defn,
            "has_encomenda_enviada": "Encomenda enviada" in defn or "encomenda enviada" in defn.lower(),
            "head": defn[:1800],
        },
    )

    # seller mark hand - pickup regex
    cur.execute(
        """
        select pg_get_functiondef(p.oid) as def
        from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='batata_seller_mark_hand_enviado'
        """
    )
    hand_def = cur.fetchone()["def"]
    dump(
        "A2_3102_HAND_MARK_LIVE.json",
        {
            "has_dpd_pickup_reject": "dpd_pickup" in hand_def,
            "has_hand_only": "hand" in hand_def and "pickup" in hand_def,
            "has_guc": "allow_internal_order_cols" in hand_def,
            "len": len(hand_def),
            "head": hand_def[:2200],
        },
    )

    # dispute table grants specifically
    privs = {}
    for table in (
        "stripe_disputes",
        "stripe_dispute_evidence_uploads",
    ):
        cur.execute(
            """
            select
              has_table_privilege('service_role', %s, 'SELECT') as sel,
              has_table_privilege('service_role', %s, 'INSERT') as ins,
              has_table_privilege('service_role', %s, 'UPDATE') as upd,
              to_regclass(%s) is not null as exists
            """,
            (f"public.{table}", f"public.{table}", f"public.{table}", f"public.{table}"),
        )
        privs[table] = dict(cur.fetchone())
    dump("A2_3102_DISPUTE_PRIVS.json", privs)

    # Try hand mark on pago hand order in ROLLBACK with seller JWT simulation
    # We need seller id from the order
    cur.execute(
        """
        select id::text, seller_id::text, buyer_id::text, status,
               shipping_method, shipping_modality
        from public.orders
        where id = '65a3bde8-222c-4440-b845-6dedffed9686'::uuid
        """
    )
    hand_order = dict(cur.fetchone() or {})
    dump("A2_3102_HAND_ORDER_65a3.json", hand_order)

    if hand_order.get("seller_id"):
        cur.execute("begin")
        try:
            # Simulate seller JWT
            claims = json.dumps(
                {
                    "role": "authenticated",
                    "sub": hand_order["seller_id"],
                }
            )
            cur.execute("set local role authenticated")
            cur.execute(
                "select set_config('request.jwt.claims', %s, true),"
                " set_config('request.jwt.claim.sub', %s, true),"
                " set_config('request.jwt.claim.role', 'authenticated', true)",
                (claims, hand_order["seller_id"]),
            )
            cur.execute(
                "select public.batata_seller_mark_hand_enviado(%s::uuid) as result",
                (hand_order["id"],),
            )
            result = cur.fetchone()["result"]
            cur.execute(
                "select status, shipped_at is not null as has_shipped from public.orders where id=%s::uuid",
                (hand_order["id"],),
            )
            after = dict(cur.fetchone())
            dump(
                "A2_3102_HAND_MARK_ROLLBACK_PROBE.json",
                {
                    "result": result,
                    "after_uncommitted": after,
                    "rolled_back": True,
                },
            )
        except Exception as e:  # noqa: BLE001
            dump(
                "A2_3102_HAND_MARK_ROLLBACK_PROBE.json",
                {"error": str(e)[:400], "rolled_back": True},
            )
        finally:
            cur.execute("rollback")

    # hub gate: buyer JWT on hub_false during broadcasting (sample)
    cur.execute(
        """
        select li.id::text as live_item_id,
               li.status as item_status,
               l.status as live_status,
               coalesce(p.hub_published,false) as hub_published,
               public.batata_live_is_broadcasting(li.live_id) as broadcasting
        from public.live_items li
        join public.lives l on l.id = li.live_id
        left join public.profiles p on p.id = coalesce(l.seller_id, l.vendedor_id)
        where lower(coalesce(li.status,'')) = 'available'
        order by coalesce(p.hub_published,false), li.created_at desc nulls last
        limit 8
        """
    )
    dump("A2_3102_STOCK_HUB_MATRIX_SAMPLE.json", [dict(r) for r in cur.fetchall()])

    # ledger error event ids full for close
    cur.execute(
        """
        select stripe_event_id, event_type, order_id::text,
               left(error_message, 80) as err
        from public.stripe_webhook_events
        where process_status = 'error'
        order by received_at
        """
    )
    dump("A2_3102_LEDGER_ERROR_IDS.json", [dict(r) for r in cur.fetchall()])

    cur.close()
    conn.close()
    print("OK")


if __name__ == "__main__":
    main()
