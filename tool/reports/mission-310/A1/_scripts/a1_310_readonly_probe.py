#!/usr/bin/env python3
"""Mission 310 A1 — PROD financial + env probe (read-only).

CredMan FleaberProdPostgres → postgres.bpmpkzwnrbmuqnhgdscf.
No Stripe money moves. LIVE Stripe used only for Balance/Account GET if present.
No secrets written to provas.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import re
import subprocess
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

CRED_PG = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-293.2\A2\_scripts\cred_pg.py"
)
REPO = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-310\A1\provas")
ZIP_OUT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\310-work\provas")

SEED = "ee7dbdb2-d2e1-4538-800f-7546d72f064a"
QA276 = "d7d625ac-5c7f-436a-85ce-4236dd278f08"  # teste@teste.pt on PROD (ex qa.seller2.276)
ORDER_48 = "48fbe3f2-af0d-457f-ab11-8ee1584d1c0a"
ORDER_0DD = "0dd0e95e-dba4-403f-9f20-587159dc9cd3"
SET_A = [
    "a74b50c8-7a8f-4430-b2de-d00ff947c20f",
    "88a6054f-d7cf-4a67-9459-1377d153aa02",
    "3e660c7f-8bc3-4cdb-a233-73c2a9adfd10",
]
SET_B = [
    "733e160b-af6c-4b32-89f4-f00e31c5a961",
    "05817a90-6361-46a5-918e-0f63ecb381ef",
    "70652ca0-9ce9-4f29-9a21-a2c60c7c316a",
]
SET_5298 = [
    "a3463c27-62c3-4fba-831a-b315ef253033",
    "8dc35302-dfa4-4e4e-ad60-c4e8e2946680",
    "df9e422c-c17f-479a-a12c-d3c08b2be4a4",
    "94101f79-6e70-4209-b236-e49447ace87b",
]
EVT6 = [
    "evt_1UfNuVQnkWancGrpYwIUclbY",
    "evt_3UfNuUQnkWancGrp07fxNm92",
    "evt_1UhNU4QnkWancGrpFw8ba7Mx",
    "evt_3UhNU3QnkWancGrp0f5TlVgl",
    "evt_1UhPfgQnkWancGrpffGAo4wU",
    "evt_3UhPffQnkWancGrp1Mhz22fF",
]
PI_ORPHAN_3081 = REPO / "tool/reports/mission-308.1/A1/provas/A1_3081_STRIPE_CLASSIFY.json"


def load_cred():
    spec = importlib.util.spec_from_file_location("cred_pg_a2", CRED_PG)
    if spec is None or spec.loader is None:
        raise RuntimeError("cred_pg spec failed")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def dump(name: str, obj) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    ZIP_OUT.mkdir(parents=True, exist_ok=True)
    text = json.dumps(obj, indent=2, default=str, ensure_ascii=False)
    for dest in (OUT / name, ZIP_OUT / name):
        dest.write_text(text, encoding="utf-8")
    print("wrote", name, "bytes", len(text.encode("utf-8")))


def redacted(s: str | None) -> str | None:
    if not s:
        return s
    if len(s) <= 12:
        return s[:4] + "…"
    return s[:8] + "…" + s[-4:]


def q(conn, sql: str, params=None):
    return load_cred().q(conn, sql, params)


def confirm_prod(conn) -> dict:
    rows = q(
        conn,
        """
        SELECT
          current_database() AS db,
          current_user AS db_user,
          inet_server_addr()::text AS server_addr,
          current_setting('default_transaction_read_only') AS ro,
          current_setting('server_version') AS pg_version
        """,
    )
    # Prove project via auth schema JWT issuer / config if present
    conf = q(
        conn,
        """
        SELECT name, setting
        FROM pg_settings
        WHERE name IN ('cluster_name', 'application_name')
        """,
    )
    # Presence of known PROD seed wallet
    seed = q(
        conn,
        "SELECT id::text, balance, risk_status FROM public.wallets WHERE id = %s",
        (SEED,),
    )
    return {
        "session": rows[0] if rows else {},
        "pg_settings": conf,
        "expected_project_ref": "bpmpkzwnrbmuqnhgdscf",
        "pooler_user_prefix": "postgres.bpmpkzwnrbmuqnhgdscf",
        "seed_wallet_present": bool(seed),
        "seed_wallet": seed[0] if seed else None,
        "read_only": (rows[0].get("ro") == "on") if rows else False,
        "verified_at_utc": datetime.now(timezone.utc).isoformat(),
    }


def order_brief(conn, oid: str) -> dict:
    rows = q(
        conn,
        """
        SELECT id::text, status, price_total, amount_paid_cents,
               stripe_payment_intent_id, stripe_checkout_session_id,
               stripe_refund_id, stripe_refunded_at,
               ops_stripe_mode, ops_dpd_mode, shipping_method, shipping_modality,
               shipped_at, wallet_release_processed_at,
               seller_id::text, buyer_id::text
        FROM public.orders WHERE id = %s
        """,
        (oid,),
    )
    if not rows:
        return {"id": oid, "found": False}
    o = dict(rows[0])
    for k in (
        "stripe_payment_intent_id",
        "stripe_checkout_session_id",
        "stripe_refund_id",
    ):
        if o.get(k):
            o[k + "_prefix"] = str(o[k])[:12]
            o[k] = redacted(str(o[k]))
    txs = q(
        conn,
        """
        SELECT count(*)::int AS n
        FROM public.wallet_transactions
        WHERE order_id = %s
        """,
        (oid,),
    )
    o["wallet_tx_count"] = txs[0]["n"] if txs else 0
    o["found"] = True
    return o


def orders_set(conn, ids: list[str]) -> dict:
    out = []
    total = 0.0
    for oid in ids:
        b = order_brief(conn, oid)
        out.append(b)
        if b.get("found") and b.get("price_total") is not None:
            total += float(b["price_total"])
    return {"orders": out, "sum_price_total": round(total, 2)}


def historical_amounts(conn) -> dict:
    seed_w = q(
        conn,
        """
        SELECT id::text, balance, held_balance, risk_status, risk_hold_reason,
               updated_at,
               stripe_account_id IS NOT NULL AS has_connect_id,
               stripe_connect_charges_enabled, stripe_connect_details_submitted,
               stripe_connect_payouts_enabled, stripe_connect_transfers_status,
               stripe_connect_synced_at
        FROM public.wallets WHERE id = %s
        """,
        (SEED,),
    )
    seed_tx = q(
        conn,
        """
        SELECT id::text, amount, type, description, order_id::text, tip_id::text,
               created_at
        FROM public.wallet_transactions
        WHERE wallet_id = %s
        ORDER BY created_at
        """,
        (SEED,),
    )
    for t in seed_tx:
        if t.get("description"):
            t["description"] = t["description"][:80]
    payout_n = q(
        conn,
        "SELECT count(*)::int AS n FROM public.wallet_payout_ledger WHERE user_id = %s",
        (SEED,),
    )
    payout_all = q(conn, "SELECT count(*)::int AS n FROM public.wallet_payout_ledger")
    qa276_w = q(
        conn,
        """
        SELECT w.id::text, w.balance, w.held_balance, w.risk_status, w.risk_hold_reason,
               w.updated_at,
               w.stripe_account_id IS NOT NULL AS has_connect_id,
               w.stripe_connect_charges_enabled, w.stripe_connect_details_submitted,
               w.stripe_connect_payouts_enabled, w.stripe_connect_transfers_status,
               w.stripe_connect_synced_at,
               p.handle, p.full_name, p.iban IS NOT NULL AS has_iban,
               p.external_payments_enabled,
               au.email
        FROM public.wallets w
        LEFT JOIN public.profiles p ON p.id = w.id
        LEFT JOIN auth.users au ON au.id = w.id
        WHERE w.id = %s
        """,
        (QA276,),
    )
    if qa276_w:
        em = qa276_w[0].get("email")
        if em:
            qa276_w[0]["email_domain"] = em.split("@")[-1] if "@" in em else None
            qa276_w[0]["email"] = redacted(em)

    amt_205 = {
        "wallets_balance_eq": q(
            conn, "SELECT count(*)::int AS n FROM public.wallets WHERE balance = 205.70"
        )[0]["n"],
        "wallet_tx_amount_eq": q(
            conn,
            "SELECT count(*)::int AS n FROM public.wallet_transactions WHERE amount = 205.70",
        )[0]["n"],
        "orders_price_eq": q(
            conn,
            "SELECT count(*)::int AS n FROM public.orders WHERE price_total = 205.70",
        )[0]["n"],
    }
    orphan_pi_hits = 0
    orphan_sample = []
    if PI_ORPHAN_3081.exists():
        raw = json.loads(PI_ORPHAN_3081.read_text(encoding="utf-8"))
        # tolerate several shapes
        pis = []
        if isinstance(raw, dict):
            for key in (
                "D_orphan_pi_unrefunded_sample",
                "orphan_pi_unrefunded_sample",
                "orphan_pis",
            ):
                if key in raw and isinstance(raw[key], list):
                    pis = raw[key]
                    break
            if not pis and "D_orphan_pi_unrefunded" in raw:
                block = raw["D_orphan_pi_unrefunded"]
                if isinstance(block, dict) and isinstance(block.get("sample"), list):
                    pis = block["sample"]
                elif isinstance(block, list):
                    pis = block
        for item in pis[:40]:
            pi = item if isinstance(item, str) else (item.get("id") or item.get("pi"))
            if not pi:
                continue
            hits = q(
                conn,
                "SELECT count(*)::int AS n FROM public.orders WHERE stripe_payment_intent_id = %s",
                (pi,),
            )[0]["n"]
            orphan_pi_hits += hits
            if len(orphan_sample) < 5:
                orphan_sample.append({"pi_prefix": str(pi)[:12], "order_hits": hits})

    return {
        "seed_12845": {
            "wallet": seed_w[0] if seed_w else None,
            "transactions": seed_tx,
            "tx_sum": round(sum(float(t["amount"]) for t in seed_tx), 2) if seed_tx else 0,
            "payout_ledger_rows": payout_n[0]["n"] if payout_n else 0,
            "global_payout_ledger_rows": payout_all[0]["n"] if payout_all else 0,
        },
        "qa276_14_15": qa276_w[0] if qa276_w else None,
        "set_a_3750": orders_set(conn, SET_A),
        "set_b_3750": orders_set(conn, SET_B),
        "set_5298": orders_set(conn, SET_5298),
        "amount_20570_in_db": amt_205,
        "orphan_pi_3081_sample_order_hits": orphan_pi_hits,
        "orphan_pi_sample": orphan_sample,
    }


def ledger_errors(conn) -> dict:
    counts = q(
        conn,
        """
        SELECT process_status, count(*)::int AS n
        FROM public.stripe_webhook_events
        GROUP BY process_status
        ORDER BY process_status
        """,
    )
    errs = q(
        conn,
        """
        SELECT stripe_event_id, event_type, process_status, error_message,
               order_id::text, received_at, processed_at, livemode
        FROM public.stripe_webhook_events
        WHERE process_status = 'error'
        ORDER BY received_at
        """,
    )
    for e in errs:
        if e.get("error_message"):
            e["error_message"] = str(e["error_message"])[:160]
    focused = []
    for eid in EVT6:
        rows = q(
            conn,
            """
            SELECT stripe_event_id, event_type, process_status, error_message,
                   order_id::text, received_at, livemode
            FROM public.stripe_webhook_events WHERE stripe_event_id = %s
            """,
            (eid,),
        )
        if rows:
            r = dict(rows[0])
            if r.get("error_message"):
                r["error_message"] = str(r["error_message"])[:160]
            if r.get("order_id"):
                r["order"] = order_brief(conn, r["order_id"])
            focused.append(r)
    annotated = q(
        conn,
        """
        SELECT count(*)::int AS n FROM public.stripe_webhook_events
        WHERE error_message ILIKE %s OR error_message ILIKE %s
           OR error_message ILIKE %s
        """,
        ("%a1b-3081%", "%a1-309%", "%a1-310%"),
    )
    return {
        "counts": counts,
        "error_rows": errs,
        "evt6_focus": focused,
        "annotated_a1_notes": annotated[0]["n"] if annotated else 0,
    }


def order_48_detail(conn) -> dict:
    o = order_brief(conn, ORDER_48)
    events = q(
        conn,
        """
        SELECT stripe_event_id, event_type, process_status, error_message, received_at, livemode
        FROM public.stripe_webhook_events
        WHERE order_id = %s
        ORDER BY received_at
        """,
        (ORDER_48,),
    )
    for e in events:
        if e.get("error_message"):
            e["error_message"] = str(e["error_message"])[:160]
    refund_events = q(
        conn,
        """
        SELECT stripe_event_id, event_type, process_status, received_at, livemode
        FROM public.stripe_webhook_events
        WHERE order_id = %s AND event_type ILIKE %s
        ORDER BY received_at
        """,
        (ORDER_48, "%refund%"),
    )
    sister = order_brief(conn, ORDER_0DD)
    # release function markers
    fn = q(
        conn,
        """
        SELECT md5(prosrc) AS md5, length(prosrc) AS len,
               (position('pi_test_2801_' in prosrc) > 0) AS rejects_synth_pi,
               (position('stripe_refund_id' in prosrc) > 0) AS checks_refund_id,
               (position('concluido' in prosrc) > 0) AS requires_concluido,
               (position('stripe.refund' in prosrc) > 0 OR position('stripe_api' in prosrc) > 0) AS calls_stripe
        FROM pg_proc
        WHERE proname = 'batata_release_seller_wallet_for_order'
        """,
    )
    debit = q(
        conn,
        """
        SELECT md5(prosrc) AS md5, length(prosrc) AS len,
               (position('risk_status' in prosrc) > 0) AS checks_risk,
               (position('held_balance' in prosrc) > 0) AS checks_held
        FROM pg_proc
        WHERE proname = 'batata_wallet_payout_debit'
        """,
    )
    return {
        "order": o,
        "events": events,
        "refund_events": refund_events,
        "sister_0dd0e95e": sister,
        "release_fn_markers": fn[0] if fn else None,
        "payout_debit_fn_markers": debit[0] if debit else None,
    }


def ops_flags(conn) -> dict:
    # common ops / feature flag tables — probe what exists
    tables = q(
        conn,
        """
        SELECT tablename FROM pg_tables
        WHERE schemaname = 'public'
          AND tablename IN (
            'ops_flags', 'app_config', 'feature_flags', 'signup_guard_config',
            'system_config', 'fleaber_ops_config'
          )
        """,
    )
    out: dict = {"tables_present": [t["tablename"] for t in tables]}
    if any(t["tablename"] == "ops_flags" for t in tables):
        out["ops_flags"] = q(conn, "SELECT * FROM public.ops_flags LIMIT 50")
    # order mode distribution
    out["order_stripe_modes"] = q(
        conn,
        """
        SELECT coalesce(ops_stripe_mode,'(null)') AS mode, count(*)::int AS n
        FROM public.orders GROUP BY 1 ORDER BY n DESC
        """,
    )
    out["order_dpd_modes"] = q(
        conn,
        """
        SELECT coalesce(ops_dpd_mode,'(null)') AS mode, count(*)::int AS n
        FROM public.orders GROUP BY 1 ORDER BY n DESC
        """,
    )
    # ship_by if column exists
    cols = q(
        conn,
        """
        SELECT column_name FROM information_schema.columns
        WHERE table_schema='public' AND table_name='orders'
          AND column_name ILIKE '%ship_by%'
        """,
    )
    out["ship_by_columns"] = [c["column_name"] for c in cols]
    if cols:
        out["ship_by_at_nonnull"] = q(
            conn,
            "SELECT count(*)::int AS n FROM public.orders WHERE ship_by_at IS NOT NULL",
        )[0]["n"]
        out["ship_clock_paused_nonnull"] = q(
            conn,
            "SELECT count(*)::int AS n FROM public.orders WHERE ship_clock_paused_at IS NOT NULL",
        )[0]["n"]
    return out


def code_authority() -> dict:
    files = {
        "stripe_webhook": REPO / "supabase/functions/stripe-webhook/index.ts",
        "refund_order": REPO / "supabase/functions/refund-order/index.ts",
        "create_connect": REPO / "supabase/functions/create-connect-account/index.ts",
        "supabase_dart": REPO / "lib/backend/supabase/supabase.dart",
        "deploy_safe": REPO / "tool/deploy_edge_functions_safe.ps1",
        "webhook_readme": REPO / "supabase/functions/stripe-webhook/README.md",
    }
    out = {}
    for k, p in files.items():
        if not p.exists():
            out[k] = {"exists": False}
            continue
        raw = p.read_bytes()
        norm = raw.replace(b"\r\n", b"\n").lstrip(b"\xef\xbb\xbf")
        text = norm.decode("utf-8", errors="replace")
        out[k] = {
            "exists": True,
            "path": str(p.relative_to(REPO)).replace("\\", "/"),
            "bytes": len(raw),
            "sha256_norm_lf": hashlib.sha256(norm).hexdigest(),
            "mentions_staging_fxdkn": "fxdknzrqjenzqcvnwqqq" in text,
            "mentions_prod_bpmp": "bpmpkzwnrbmuqnhgdscf" in text,
            "has_fromEnvironment": "fromEnvironment" in text
            or "String.fromEnvironment" in text,
        }
    return out


def credman_meta() -> dict:
    ps = REPO / "00-fleahub-zips/310-work/_a1_scratch/credman_meta.ps1"
    if not ps.exists():
        return {"error": "credman_meta.ps1 missing"}
    r = subprocess.run(
        ["powershell", "-NoProfile", "-File", str(ps)],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    lines = [ln.strip() for ln in r.stdout.splitlines() if ln.strip()]
    return {"lines": lines, "exit": r.returncode}


def stripe_live_ro() -> dict:
    """Read-only Stripe LIVE: Balance + account. No charges/transfers/refunds."""
    # CredMan secret via PowerShell — never dump key
    ps = r"""
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredStripe310 {
  [DllImport("advapi32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  public static extern bool CredRead(string target, int type, int flags, out IntPtr cred);
  [DllImport("advapi32.dll", SetLastError=true)] public static extern void CredFree(IntPtr cred);
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct CREDENTIAL {
    public int Flags; public int Type; public string TargetName; public string Comment;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten; public int CredentialBlobSize;
    public IntPtr CredentialBlob; public int Persist; public int AttributeCount; public IntPtr Attributes;
    public string TargetAlias; public string UserName;
  }
  public static string Pass(string target) {
    IntPtr p; if (!CredRead(target, 1, 0, out p)) return null;
    var c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
    string pass = Marshal.PtrToStringUni(c.CredentialBlob, c.CredentialBlobSize/2);
    CredFree(p); return pass;
  }
}
"@
$k = [CredStripe310]::Pass('FleaberStripeSecretLive')
if (-not $k) { Write-Output 'MISSING'; exit 2 }
# prefix only to stdout for mode detect
if ($k.StartsWith('sk_live_')) { Write-Output 'PREFIX=sk_live' }
elseif ($k.StartsWith('sk_test_')) { Write-Output 'PREFIX=sk_test' }
else { Write-Output 'PREFIX=other' }
$env:STRIPE_KEY_TMP = $k
"""
    r = subprocess.run(
        ["powershell", "-NoProfile", "-Command", ps],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    prefix_line = [ln for ln in r.stdout.splitlines() if ln.startswith("PREFIX=")]
    prefix = prefix_line[0].split("=", 1)[1] if prefix_line else "unknown"
    if "MISSING" in r.stdout or r.returncode == 2:
        return {"ok": False, "reason": "FleaberStripeSecretLive missing", "prefix": None}

    # Fetch key again inside a tightly scoped python via env from subprocess is messy;
    # do HTTP from PowerShell instead and return sanitized JSON.
    ps2 = r"""
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public class CredStripe310b {
  [DllImport("advapi32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  public static extern bool CredRead(string target, int type, int flags, out IntPtr cred);
  [DllImport("advapi32.dll", SetLastError=true)] public static extern void CredFree(IntPtr cred);
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct CREDENTIAL {
    public int Flags; public int Type; public string TargetName; public string Comment;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten; public int CredentialBlobSize;
    public IntPtr CredentialBlob; public int Persist; public int AttributeCount; public IntPtr Attributes;
    public string TargetAlias; public string UserName;
  }
  public static string Pass(string target) {
    IntPtr p; if (!CredRead(target, 1, 0, out p)) return null;
    var c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
    string pass = Marshal.PtrToStringUni(c.CredentialBlob, c.CredentialBlobSize/2);
    CredFree(p); return pass;
  }
}
"@
$k = [CredStripe310b]::Pass('FleaberStripeSecretLive')
$pair = "$k" + ':'
$b64 = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($pair))
$headers = @{ Authorization = "Basic $b64"; 'Stripe-Version' = '2023-10-16' }
try {
  $bal = Invoke-RestMethod -Uri 'https://api.stripe.com/v1/balance' -Headers $headers -Method GET
  $acct = Invoke-RestMethod -Uri 'https://api.stripe.com/v1/account' -Headers $headers -Method GET
  $obj = [ordered]@{
    ok = $true
    mode = 'LIVE_RO'
    key_prefix = if ($k.StartsWith('sk_live_')) { 'sk_live' } elseif ($k.StartsWith('sk_test_')) { 'sk_test' } else { 'other' }
    balance_available_eur_cents = @($bal.available | Where-Object { $_.currency -eq 'eur' } | ForEach-Object { $_.amount })
    balance_pending_eur_cents = @($bal.pending | Where-Object { $_.currency -eq 'eur' } | ForEach-Object { $_.amount })
    livemode_balance = $true
    account_id_prefix = ($acct.id.Substring(0, [Math]::Min(10, $acct.id.Length)) + '…')
    charges_enabled = [bool]$acct.charges_enabled
    payouts_enabled = [bool]$acct.payouts_enabled
    details_submitted = [bool]$acct.details_submitted
    country = $acct.country
    default_currency = $acct.default_currency
    note = 'GET only; no Transfer/Payout/Refund/Charge created'
  }
  $obj | ConvertTo-Json -Compress
} catch {
  (@{ ok = $false; error = $_.Exception.Message } | ConvertTo-Json -Compress)
}
"""
    r2 = subprocess.run(
        ["powershell", "-NoProfile", "-Command", ps2],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    try:
        return json.loads(r2.stdout.strip().splitlines()[-1])
    except Exception as e:
        return {
            "ok": False,
            "parse_error": str(e),
            "stdout_tail": r2.stdout[-300:],
            "stderr_tail": r2.stderr[-300:],
            "key_prefix_meta": prefix,
        }


def stripe_test_status() -> dict:
    return {
        "FleaberStripeSecretTest_credman": "MISSING",
        "FleaberStripeWebhookTest_credman": "PRESENT",
        "test_api_calls_this_round": "BLOCKED",
        "note": "Cannot reconfirm 205.70 orphan PIs or refund re_3Ug2Ag… without sk_test",
    }


def env_map() -> dict:
    return {
        "authorized_supabase": {
            "ref": "bpmpkzwnrbmuqnhgdscf",
            "url": "https://bpmpkzwnrbmuqnhgdscf.supabase.co",
            "access": "CredMan FleaberProdPostgres → aws-1-eu-west-1.pooler user postgres.bpmpkzwnrbmuqnhgdscf",
            "mcp_listed": False,
        },
        "test_supabase_linked_in_source": {
            "ref": "fxdknzrqjenzqcvnwqqq",
            "url": "https://fxdknzrqjenzqcvnwqqq.supabase.co",
            "hardcoded_in": "lib/backend/supabase/supabase.dart (no String.fromEnvironment on HEAD 87b3d43)",
            "apk_3081_hub_per_c3": "points here",
        },
        "mcp_visible_other_projects": [
            {"name": "Fleaber", "ref": "xmtzkvtnxnbxodjtxcbn", "status": "INACTIVE"},
            {"name": "Biscateiro Test", "ref": "nwhmxvndnhufzsclkuwl", "status": "ACTIVE"},
            {"name": "biscates", "ref": "juebwvhdkkmnqoxgucxm", "status": "ACTIVE"},
        ],
        "stripe": {
            "policy": "TEST inside prod until GO; no LIVE money moves",
            "credman_sk_test": "MISSING",
            "credman_sk_live": "PRESENT (RO only this round)",
            "credman_whsec_test": "PRESENT",
            "credman_whsec_live": "PRESENT",
        },
        "dpd": {"policy": "QA / commercial OFF"},
        "ops_env_files": {
            "tool/live_ops_production.env": "present (gitignored); ref bpmp…",
            "secrets_in_zip": "FORBIDDEN",
        },
    }


def main():
    cred = load_cred()
    conn = cred.connect(read_only=True)
    try:
        dump("A1_310_PROD_CONFIRM.json", confirm_prod(conn))
        dump("A1_310_ENV_MAP.json", env_map())
        dump("A1_310_CREDMAN_META.json", credman_meta())
        dump("A1_310_HISTORICAL_AMOUNTS.json", historical_amounts(conn))
        dump("A1_310_LEDGER_ERRORS.json", ledger_errors(conn))
        dump("A1_310_ORDER_48fbe3f2.json", order_48_detail(conn))
        dump("A1_310_OPS_FLAGS.json", ops_flags(conn))
        dump("A1_310_CODE_AUTHORITY.json", code_authority())
        dump("A1_310_STRIPE_TEST_STATUS.json", stripe_test_status())
        dump("A1_310_STRIPE_LIVE_RO.json", stripe_live_ro())
    finally:
        conn.close()
    print("DONE", datetime.now(timezone.utc).isoformat())


if __name__ == "__main__":
    main()
