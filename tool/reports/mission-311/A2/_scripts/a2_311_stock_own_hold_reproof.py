#!/usr/bin/env python3
"""A2-311 autonomous re-proof of F-A4-301-003/004 own_hold (ROLLBACK only).

Reuses mission-308.2 T2 idea against CURRENT PROD guard body:
- titular with accepted LRR covering need → checkout ok
- third party at available=0 → blocked
No phones. No permanent writes.
"""
from __future__ import annotations

import json
import subprocess
import sys
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path

import psycopg2
import psycopg2.extras

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a2-311-remaining")
OUT = ROOT / "tool" / "reports" / "mission-311" / "A2" / "provas"
OUT.mkdir(parents=True, exist_ok=True)
EXPECTED = "bpmpkzwnrbmuqnhgdscf"

# Stable QA fixtures from 308.2 T2 (seller + live items)
S = "838c3a00-c55a-4bb8-9256-07dec4ac9626"
P1, I1, L1 = (
    "e8f033ad-36a0-4c27-abb0-3af4e2fe7d11",
    "fc1ea85d-ea49-4824-9d79-5e5d0a4f2a6e",
    "12042b70-f422-45c1-8101-09840181533f",
)


def credman(target: str) -> str:
    ps = rf"""
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredManA2311s {{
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
$r = [CredManA2311s]::Read('{target}')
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


def dump(name, obj):
    p = OUT / name
    p.write_text(json.dumps(obj, indent=2, default=_default, ensure_ascii=False), encoding="utf-8")
    print("wrote", p)
    return p


def as_user(cur, uid, role="authenticated"):
    cur.execute("set local role " + role)
    cur.execute(
        "select set_config('request.jwt.claims', %s, true), set_config('request.jwt.claim.sub', %s, true), "
        "set_config('request.jwt.claim.role', %s, true)",
        (json.dumps({"role": role, "sub": str(uid)}), str(uid), role),
    )


def reset(cur):
    cur.execute("reset role")
    cur.execute(
        "select set_config('request.jwt.claims','',true), set_config('request.jwt.claim.sub','',true), "
        "set_config('request.jwt.claim.role','',true)"
    )


def try_sql(cur, sql, args=None, sp="sp_try"):
    cur.execute(f"savepoint {sp}")
    try:
        cur.execute(sql, args)
        rows = cur.fetchall() if cur.description else []
        cur.execute(f"release savepoint {sp}")
        return True, rows
    except Exception as e:
        cur.execute(f"rollback to savepoint {sp}")
        return False, str(e).split("\n")[0][:300]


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
    out = {"meta": "A2-311 own_hold reproof ROLLBACK", "project": EXPECTED}

    cur.execute(
        "select pg_get_functiondef('public.batata_orders_guard_product_hold_capacity()'::regprocedure) d"
    )
    live_def = cur.fetchone()["d"]
    out["has_v_own_hold"] = "v_own_hold" in live_def
    out["has_v_own_hold_prod"] = "v_own_hold_prod" in live_def
    out["fail_closed_marker"] = "live_stock_check_failed" in live_def

    # Fixture presence
    cur.execute(
        "select exists(select 1 from live_items where id=%s) as i1, exists(select 1 from profiles where id=%s) as seller",
        (I1, S),
    )
    out["fixtures"] = dict(cur.fetchone())
    if not out["fixtures"]["i1"] or not out["fixtures"]["seller"]:
        out["verdict"] = "SKIP_NO_FIXTURES"
        dump("A2_311_STOCK_OWN_HOLD_REPROOF.json", out)
        conn.rollback()
        return

    cur.execute(
        "select p.id from profiles p where p.id<>%s order by p.created_at desc limit 8",
        (S,),
    )
    buyers = [str(r["id"]) for r in cur.fetchall()]
    out["buyer_candidates"] = len(buyers)
    if len(buyers) < 2:
        out["verdict"] = "SKIP_NO_BUYERS"
        dump("A2_311_STOCK_OWN_HOLD_REPROOF.json", out)
        conn.rollback()
        return

    # Override broadcasting inside txn so reserve/checkout can run without open live
    cur.execute(
        """
        create or replace function public.batata_live_is_broadcasting(p_live_id uuid)
        returns boolean language sql stable security definer set search_path to 'public'
        as $$ select true $$
        """
    )
    cur.execute(
        "update seller_reservation_settings set policy_mode='auto', untrusted_mode='approval' where seller_id=%s",
        (S,),
    )

    B0, B1 = buyers[0], buyers[1]

    def reserve(buyer, item, live):
        reset(cur)
        as_user(cur, buyer)
        ok, rows = try_sql(
            cur,
            "select public.batata_reserve_with_policy(%s,%s,%s,%s,1,'fleaber_live',null,true,null,'buyer',null) v",
            (S, buyer, live, item),
            sp="sp_r",
        )
        reset(cur)
        return rows[0]["v"] if ok else {"EXC": rows}

    def checkout(buyer, prod, item, live, rid=None, tag="x"):
        reset(cur)
        as_user(cur, buyer)
        line = {"product_id": prod, "quantity": 1, "live_item_id": item}
        if rid:
            line["reservation_request_id"] = rid
        ok, rows = try_sql(
            cur,
            "select public.batata_commerce_checkout_begin(%s::jsonb,'hand','stripe','{}'::jsonb,%s,%s,false,null) v",
            (json.dumps([line]), live, f"a2-311-stock-{tag}-{buyer[:6]}"),
            sp="sp_c",
        )
        reset(cur)
        if not ok:
            return {"EXC": rows}
        v = rows[0]["v"]
        return {k: v.get(k) for k in ("ok", "error", "status", "total_cents", "all_unavailable") if k in v}

    g = reserve(B0, I1, L1)
    rid = g.get("request_id") if isinstance(g, dict) else None
    out["1_guaranteed"] = (
        {k: g.get(k) for k in ("outcome", "status", "request_id", "EXC") if k in g}
        if isinstance(g, dict)
        else g
    )
    out["2_holder_checkout"] = checkout(B0, P1, I1, L1, rid, "h")
    cur.execute("savepoint sp_third")
    out["3_third_party"] = checkout(B1, P1, I1, L1, None, "t")
    cur.execute("rollback to savepoint sp_third")
    cur.execute("release savepoint sp_third")

    holder_ok = out["2_holder_checkout"].get("ok") is True or out["2_holder_checkout"].get(
        "status"
    ) in ("payment_processing", "pago", "pending_payment")
    third_blocked = (
        out["3_third_party"].get("ok") is not True
        or out["3_third_party"].get("all_unavailable") is True
        or out["3_third_party"].get("error")
        or "EXC" in out["3_third_party"]
    )
    out["F_A4_301_003_titular"] = "PASS" if holder_ok else "FAIL"
    out["F_A4_301_004_third"] = "PASS" if third_blocked else "FAIL"
    out["verdict"] = (
        "PASS"
        if out["has_v_own_hold"] and holder_ok and third_blocked
        else "FAIL"
    )

    dump("A2_311_STOCK_OWN_HOLD_REPROOF.json", out)
    conn.rollback()
    cur.close()
    conn.close()
    print("verdict", out["verdict"])
    sys.exit(0 if out["verdict"] == "PASS" else 1)


if __name__ == "__main__":
    main()
