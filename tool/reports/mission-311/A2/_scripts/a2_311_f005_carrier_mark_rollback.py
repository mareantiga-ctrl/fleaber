#!/usr/bin/env python3
"""F-309-005 behavioural ROLLBACK: hand RPC rejects DPD; carrier RPC marks labeled DPD."""
from __future__ import annotations

import json
import subprocess
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path
from uuid import uuid4

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a2-311-remaining")
OUT = ROOT / "tool" / "reports" / "mission-311" / "A2" / "provas"
OUT.mkdir(parents=True, exist_ok=True)
EXPECTED = "bpmpkzwnrbmuqnhgdscf"


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA2311c {{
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
$r = [CredManA2311c]::Read('{target}')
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


def main():
    pw = credman("FleaberProdPostgres")
    conn = psycopg2.connect(
        host="aws-1-eu-west-1.pooler.supabase.com",
        port=5432,
        dbname="postgres",
        user=f"postgres.{EXPECTED}",
        password=pw,
        sslmode="require",
        connect_timeout=25,
    )
    conn.autocommit = False
    cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
    out = {"meta": "F-309-005 carrier mark ROLLBACK"}

    # Find a real pago order we can mutate inside txn (prefer with product/seller)
    cur.execute(
        """
        select id, seller_id, buyer_id, product_id, status, shipping_method
        from public.orders
        where seller_id is not null
          and product_id is not null
          and lower(coalesce(status,'')) in ('pago','paid','aguarda_envio')
        order by created_at desc
        limit 1
        """
    )
    row = cur.fetchone()
    if not row:
        out["verdict"] = "SKIP_NO_ORDER"
        (OUT / "A2_311_F005_CARRIER_MARK_ROLLBACK.json").write_text(
            json.dumps(out, indent=2, default=_default), encoding="utf-8"
        )
        conn.rollback()
        return

    oid = str(row["id"])
    seller = str(row["seller_id"])
    out["order_id"] = oid
    out["seller_id"] = seller
    out["baseline_status"] = row["status"]

    # Bypass capacity while we force shipping fields
    cur.execute("select set_config('batata.allow_internal_order_cols','1',true)")
    cur.execute("select set_config('batata.allow_order_status_transition','1',true)")
    cur.execute("select set_config('batata.allow_capacity_bypass','1',true)")

    # Force carrier + label, clear accept, keep pago
    cur.execute(
        """
        update public.orders
        set shipping_method = 'dpd_home',
            dpd_label_url = 'https://example.invalid/a2-311-f005-label.pdf',
            dpd_tracking_code = 'A2311F005TEST',
            dpd_accept_at = null,
            dpd_phase = 'labeled',
            status = 'pago',
            shipped_at = null
        where id = %s
        """,
        (oid,),
    )

    def as_seller():
        cur.execute("reset role")
        cur.execute("set local role authenticated")
        cur.execute(
            "select set_config('request.jwt.claims', %s, true), "
            "set_config('request.jwt.claim.sub', %s, true), "
            "set_config('request.jwt.claim.role', 'authenticated', true)",
            (json.dumps({"role": "authenticated", "sub": seller}), seller),
        )

    # Without label → label_required (before marking)
    as_seller()
    cur.execute("savepoint sp_nolabel")
    cur.execute("reset role")
    cur.execute("select set_config('batata.allow_internal_order_cols','1',true)")
    cur.execute(
        """
        update public.orders
        set dpd_label_url=null, dpd_tracking_code=null
        where id=%s
        """,
        (oid,),
    )
    as_seller()
    cur.execute("select public.batata_seller_mark_carrier_enviado(%s::uuid) v", (oid,))
    out["carrier_without_label"] = cur.fetchone()["v"]
    cur.execute("rollback to savepoint sp_nolabel")
    cur.execute("release savepoint sp_nolabel")

    # Restore label after savepoint rollback of label clear
    cur.execute("reset role")
    cur.execute("select set_config('batata.allow_internal_order_cols','1',true)")
    cur.execute(
        """
        update public.orders
        set dpd_label_url = 'https://example.invalid/a2-311-f005-label.pdf',
            dpd_tracking_code = 'A2311F005TEST'
        where id = %s
        """,
        (oid,),
    )

    # Hand RPC must refuse DPD
    as_seller()
    cur.execute("select public.batata_seller_mark_hand_enviado(%s::uuid) v", (oid,))
    hand = cur.fetchone()["v"]
    out["hand_on_dpd"] = hand

    # Carrier RPC marks enviado (two-step accept)
    cur.execute("select public.batata_seller_mark_carrier_enviado(%s::uuid) v", (oid,))
    carrier = cur.fetchone()["v"]
    out["carrier_on_labeled"] = carrier

    cur.execute(
        "select status, dpd_accept_at is not null as has_accept, shipped_at is not null as has_shipped "
        "from public.orders where id=%s",
        (oid,),
    )
    after = dict(cur.fetchone())
    out["after"] = after

    hand_ok = isinstance(hand, dict) and hand.get("error") == "not_hand_delivery"
    carrier_ok = (
        isinstance(carrier, dict)
        and carrier.get("ok") is True
        and after.get("status") == "enviado"
        and after.get("has_accept") is True
    )
    label_ok = (
        isinstance(out["carrier_without_label"], dict)
        and out["carrier_without_label"].get("error") == "label_required"
    )
    out["verdict"] = "PASS" if hand_ok and carrier_ok and label_ok else "FAIL"
    out["checks"] = {
        "hand_rejects_dpd": hand_ok,
        "carrier_marks_enviado": carrier_ok,
        "label_required": label_ok,
    }

    (OUT / "A2_311_F005_CARRIER_MARK_ROLLBACK.json").write_text(
        json.dumps(out, indent=2, default=_default, ensure_ascii=False), encoding="utf-8"
    )
    print(json.dumps(out["checks"], indent=2), "verdict", out["verdict"])
    conn.rollback()
    cur.close()
    conn.close()


if __name__ == "__main__":
    main()
