"""Mission 247 A1 — PROD RO financial truth for C8-N01..N04.

- DB read-only via FleaberProdPostgres
- Stripe object RO only if sk_test available (no deploy, no mutate)
- Never writes. Never creates refunds/payments.
"""
from __future__ import annotations

import importlib.util
import json
import os
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "tool" / "reports" / "mission-247" / "provas" / "a1"
OUT.mkdir(parents=True, exist_ok=True)

_pg_path = ROOT / "tool" / "reports" / "204-fecho" / "pg_credman.py"
_spec = importlib.util.spec_from_file_location("pg_credman", _pg_path)
assert _spec and _spec.loader
_pg = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_pg)
connect = _pg.connect

# Case IDs from C8 (full UUID for SQL; reports mask)
CASES = {
    "N01": "a10eae79-83f5-4952-a4d8-1de5f5ba1c06",
    "N02_attempt": "47940651-2231-4b8e-b278-fab4ce62a027",
    "N03_s2h": "44bed8e6-5a33-4149-a6eb-719b349cbcdb",
    "N04_null_amt": None,  # discover from query
}


def mask_id(v: str | None, keep: int = 8) -> str:
    if not v:
        return ""
    s = str(v)
    if len(s) <= keep + 1:
        return s[:4] + "…"
    return s[:keep] + "…"


def mask_stripe(v: str | None) -> str:
    if not v:
        return ""
    s = str(v)
    if "_" in s:
        pref, rest = s.split("_", 1)
        return f"{pref}_{rest[:6]}…"
    return s[:10] + "…"


def dump(name: str, obj) -> Path:
    p = OUT / name
    p.write_text(json.dumps(obj, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    return p


def stripe_get(sk: str, path: str) -> dict:
    req = urllib.request.Request(
        f"https://api.stripe.com/v1/{path}",
        headers={"Authorization": f"Bearer {sk}"},
        method="GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", errors="replace")
        return {"error": True, "status": e.code, "body": body[:500]}


def load_sk_test() -> tuple[str | None, str]:
    """Return (sk, source). Never print full secret."""
    # 1) process env
    for k in ("STRIPE_SECRET_KEY_TEST", "STRIPE_SECRET_KEY", "FLEABER_STRIPE_SK_TEST"):
        v = (os.environ.get(k) or "").strip()
        if v.startswith("sk_test"):
            return v, f"env:{k}"
        if v.startswith("sk_live"):
            return None, f"env:{k}=sk_live_blocked_for_test_objects"
    # 2) CredMan candidates (UTF-16 via pg helper + UTF-8 via PS)
    candidates = [
        "FleaberStripeSecretTest",
        "FleaberStripeTest",
        "FleaberStripeSecretTEST",
        "Fleaber:STRIPE_SECRET_KEY_TEST",
    ]
    for target in candidates:
        ps = rf"""
Add-Type @"
using System; using System.Text; using System.Runtime.InteropServices;
public class CredUtf8A1 {{
  [DllImport("Advapi32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  public static extern bool CredReadW(string target, int type, int flags, out IntPtr cred);
  [DllImport("Advapi32.dll", SetLastError=true)] public static extern void CredFree(IntPtr cred);
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct CREDENTIAL {{
    public int Flags; public int Type; public IntPtr TargetName; public IntPtr Comment;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten; public int CredentialBlobSize;
    public IntPtr CredentialBlob; public int Persist; public int AttributeCount; public IntPtr Attributes;
    public IntPtr TargetAlias; public IntPtr UserName;
  }}
  public static string ReadUtf8(string target) {{
    IntPtr p; if (!CredReadW(target, 1, 0, out p)) return "";
    try {{
      var c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
      byte[] b = new byte[c.CredentialBlobSize];
      Marshal.Copy(c.CredentialBlob, b, 0, c.CredentialBlobSize);
      return Encoding.UTF8.GetString(b).TrimEnd((char)0).Trim();
    }} finally {{ CredFree(p); }}
  }}
}}
"@
[Console]::Out.Write([CredUtf8A1]::ReadUtf8('{target}'))
"""
        try:
            import subprocess

            out = subprocess.check_output(
                ["powershell", "-NoProfile", "-Command", ps],
                text=True,
                encoding="utf-8",
                errors="replace",
            ).strip()
        except Exception:
            out = ""
        if out.startswith("sk_test"):
            return out, f"credman:{target}"
        if out.startswith("sk_live"):
            return None, f"credman:{target}=sk_live"
    return None, "missing_sk_test_credman_and_env"


def _q_dict(cur, sql: str, params=None):
    cur.execute(sql, params or ())
    cols = [d[0] for d in cur.description] if cur.description else []
    row = cur.fetchone()
    return dict(zip(cols, row)) if row else None


def _q_list(cur, sql: str, params=None):
    cur.execute(sql, params or ())
    cols = [d[0] for d in cur.description] if cur.description else []
    return [dict(zip(cols, r)) for r in cur.fetchall()]


def fetch_order_bundle(cur, order_id: str) -> dict:
    order = _q_dict(
        cur,
        """
        select id, status, amount_paid_cents, shipping_cents_charged,
               stripe_payment_intent_id, stripe_checkout_session_id, stripe_refund_id,
               stripe_refunded_at, checkout_attempt_id, shipping_modality, dpd_service,
               delivery_line1, delivery_city, delivery_country, delivery_postal_code,
               delivery_snapshot_at, wallet_release_processed_at, stock_units_applied,
               payment_method, created_at
        from public.orders where id = %s::uuid
        """,
        (order_id,),
    )

    attempt = None
    if order and order.get("checkout_attempt_id"):
        attempt = _q_dict(
            cur,
            """
            select id, status, total_cents, stripe_payment_intent_id, stripe_checkout_session_id,
                   expires_at, updated_at, created_at
            from public.commerce_checkout_attempts where id = %s::uuid
            """,
            (order["checkout_attempt_id"],),
        )

    wallets = []
    try:
        wallets = _q_list(
            cur,
            """
            select id, amount_cents, kind, created_at
            from public.wallet_transactions
            where (meta->>'order_id') = %s OR (meta->>'source_order_id') = %s
            order by created_at desc limit 20
            """,
            (order_id, order_id),
        )
    except Exception as e:
        cur.connection.rollback() if not cur.connection.autocommit else None
        wallets = [{"error": str(e)[:200]}]

    holds = []
    attempt_id = (order or {}).get("checkout_attempt_id")
    if attempt_id:
        try:
            holds = _q_list(
                cur,
                """
                select id, status, released_at, expires_at, qty, product_id, attempt_id
                from public.commerce_stock_holds
                where attempt_id = %s::uuid
                order by created_at desc nulls last limit 20
                """,
                (attempt_id,),
            )
        except Exception as e:
            holds = [{"error": str(e)[:200]}]

    return {"order": order, "attempt": attempt, "wallet_txs": wallets, "holds": holds}


def discover_n04(cur) -> list[str]:
    cur.execute(
        """
        select id::text
        from public.orders
        where status = 'pago' and amount_paid_cents is null
        order by created_at desc
        limit 10
        """
    )
    return [r[0] for r in cur.fetchall()]


def main() -> int:
    sk, sk_source = load_sk_test()
    stripe_meta = {
        "sk_available": bool(sk),
        "sk_prefix": (sk[:7] if sk else None),
        "source": sk_source,
    }
    dump("00_stripe_access.json", stripe_meta)

    conn, where = connect()
    conn.autocommit = True
    cur = conn.cursor()
    dump("00b_db_host.json", {"where": where, "readonly": True})

    report_rows = []
    bundles = {}

    # N01
    b1 = fetch_order_bundle(cur, CASES["N01"])
    bundles["N01"] = b1
    # N03 companion
    b3 = fetch_order_bundle(cur, CASES["N03_s2h"])
    bundles["N03"] = b3
    # N02 attempt alone
    cur.execute(
        """
        select id, status, total_cents, stripe_payment_intent_id, stripe_checkout_session_id,
               expires_at, updated_at, created_at
        from public.commerce_checkout_attempts where id = %s::uuid
        """,
        (CASES["N02_attempt"],),
    )
    acols = [d[0] for d in cur.description]
    arow = cur.fetchone()
    bundles["N02_attempt"] = dict(zip(acols, arow)) if arow else None

    n04_ids = discover_n04(cur)
    bundles["N04_ids"] = n04_ids
    n04_bundles = {oid: fetch_order_bundle(cur, oid) for oid in n04_ids[:5]}
    bundles["N04"] = n04_bundles

    # Stripe RO for objects we know (TEST ids)
    stripe_objects = {"blocked": not bool(sk), "reason": sk_source if not sk else None, "objects": {}}
    if sk:
        o = b1.get("order") or {}
        for kind, sid in [
            ("payment_intent", o.get("stripe_payment_intent_id")),
            ("refund", o.get("stripe_refund_id")),
            ("checkout_session", o.get("stripe_checkout_session_id")),
        ]:
            if not sid:
                continue
            path = {
                "payment_intent": f"payment_intents/{sid}",
                "refund": f"refunds/{sid}",
                "checkout_session": f"checkout/sessions/{sid}",
            }[kind]
            raw = stripe_get(sk, path)
            stripe_objects["objects"][kind] = {
                "id_masked": mask_stripe(sid),
                "status": raw.get("status") if isinstance(raw, dict) else None,
                "amount": raw.get("amount") if isinstance(raw, dict) else None,
                "livemode": raw.get("livemode") if isinstance(raw, dict) else None,
                "error": raw.get("error") if isinstance(raw, dict) else None,
                "http_status": raw.get("status") if isinstance(raw, dict) and raw.get("error") else None,
                "charge_status": (raw.get("charges", {}) or {}).get("data", [{}])[0].get("status")
                if isinstance(raw, dict) and kind == "payment_intent"
                else None,
            }
        o3 = b3.get("order") or {}
        if o3.get("stripe_payment_intent_id"):
            raw = stripe_get(sk, f"payment_intents/{o3['stripe_payment_intent_id']}")
            stripe_objects["objects"]["N03_payment_intent"] = {
                "id_masked": mask_stripe(o3["stripe_payment_intent_id"]),
                "status": raw.get("status"),
                "amount": raw.get("amount"),
                "error": raw.get("error"),
            }

    dump("01_db_bundles_raw_masked.json", {
        "note": "IDs truncated in table below; full local-only for agent",
        "n01_status": (b1.get("order") or {}).get("status"),
        "n01_refund": mask_stripe((b1.get("order") or {}).get("stripe_refund_id")),
        "n01_pi": mask_stripe((b1.get("order") or {}).get("stripe_payment_intent_id")),
        "n01_amount": (b1.get("order") or {}).get("amount_paid_cents"),
        "n01_wallet_release": (b1.get("order") or {}).get("wallet_release_processed_at"),
        "n01_attempt_status": (b1.get("attempt") or {}).get("status"),
        "n01_delivery_line1_null": (b1.get("order") or {}).get("delivery_line1") is None,
        "n03_status": (b3.get("order") or {}).get("status"),
        "n03_delivery_line1_null": (b3.get("order") or {}).get("delivery_line1") is None,
        "n03_amount": (b3.get("order") or {}).get("amount_paid_cents"),
        "n02_attempt_status": (bundles["N02_attempt"] or {}).get("status"),
        "n02_attempt_pi": mask_stripe((bundles["N02_attempt"] or {}).get("stripe_payment_intent_id")),
        "n04_count": len(n04_ids),
        "n04_sample": [
            {
                "id": mask_id(oid),
                "status": (n04_bundles[oid].get("order") or {}).get("status"),
                "amount": (n04_bundles[oid].get("order") or {}).get("amount_paid_cents"),
                "method": (n04_bundles[oid].get("order") or {}).get("payment_method"),
                "pi": mask_stripe((n04_bundles[oid].get("order") or {}).get("stripe_payment_intent_id")),
                "attempt": (n04_bundles[oid].get("attempt") or {}).get("status"),
                "attempt_total": (n04_bundles[oid].get("attempt") or {}).get("total_cents"),
            }
            for oid in n04_ids[:5]
        ],
        "n01_wallet_tx_count": len(b1.get("wallet_txs") or []),
        "n01_holds": [
            {"status": h.get("status"), "released_at_set": h.get("released_at") is not None}
            for h in (b1.get("holds") or [])
        ],
    })
    # Keep unmasked locally for scripts (gitignored path under reports ok)
    dump("_agent_only_bundles.json", bundles)
    dump("02_stripe_objects.json", stripe_objects)

    # Build reconciliation table rows
    def row(**kwargs):
        report_rows.append(kwargs)

    o = b1.get("order") or {}
    stripe_refund_status = (stripe_objects.get("objects") or {}).get("refund", {}).get("status")
    stripe_pi_status = (stripe_objects.get("objects") or {}).get("payment_intent", {}).get("status")
    if not sk:
        evid_stripe = "BLOCKED_EXTERNAL_EVIDENCE: missing sk_test (CredMan/env); DB truth only"
        state_n01 = "BLOCKED_EXTERNAL_EVIDENCE"
    else:
        evid_stripe = f"PI={stripe_pi_status} refund={stripe_refund_status}"
        state_n01 = "OPEN"  # heal STOP; code guard FIXED separately

    row(
        case="C8-N01",
        order_masked=mask_id(o.get("id")),
        discrepancy="status=pago + stripe_refund_id set; stripe_refunded_at null; wallet_release null",
        db_status=o.get("status"),
        db_amount=o.get("amount_paid_cents"),
        stripe_evidence=evid_stripe,
        proposed_heal=(
            "IF Stripe refund succeeded: set status=cancelado_reembolsado, "
            "stripe_refunded_at=refund.created; reverse stock if needed; NO double wallet credit"
        ),
        risk="HIGH — may ship refunded order / seller expects funds",
        state=state_n01,
        code_fix="94604 guard (FIXED_CODE pending FIXED_TESTED in isolated)",
    )

    att = bundles["N02_attempt"] or {}
    row(
        case="C8-N02",
        order_masked=mask_id(o.get("id")),
        attempt_masked=mask_id(att.get("id")),
        discrepancy="attempt timed_out with null PI/CS while linked order has PI/CS/refund",
        db_attempt_status=att.get("status"),
        db_order_status=o.get("status"),
        stripe_evidence=evid_stripe if sk else "BLOCKED_EXTERNAL_EVIDENCE: sk_test missing",
        proposed_heal=(
            "Mirror order.stripe_* onto attempt when order already paid/refunded; "
            "set attempt status paid/refunded_terminal; never re-expire holds"
        ),
        risk="MED — cron/report blind to real money",
        state="OPEN" if sk else "BLOCKED_EXTERNAL_EVIDENCE",
        code_fix="prepare idempotent mirror script; STOP PROD apply",
    )

    o3 = b3.get("order") or {}
    row(
        case="C8-N03",
        order_masked=mask_id(o3.get("id")),
        discrepancy="shop_to_home pago with delivery_line1/city/country null",
        db_status=o3.get("status"),
        db_amount=o3.get("amount_paid_cents"),
        modality=o3.get("shipping_modality"),
        stripe_evidence=(
            "see N03_payment_intent" if sk else "BLOCKED_EXTERNAL_EVIDENCE: sk_test missing"
        ),
        proposed_heal=(
            "Do NOT invent address. Ops: contact buyer OR refund. "
            "Code: 94601 blocks post-pay modality mutation; begin seals snapshot"
        ),
        risk="HIGH ops — cannot ship; money collected",
        state="BLOCKED_HUMAN_ACTION",
        code_fix="94601 delivery gate FIXED_CODE",
    )

    for oid in n04_ids[:5]:
        ob = (n04_bundles[oid].get("order") or {})
        row(
            case="C8-N04",
            order_masked=mask_id(oid),
            discrepancy="pago with amount_paid_cents NULL",
            db_status=ob.get("status"),
            payment_method=ob.get("payment_method"),
            pi=mask_stripe(ob.get("stripe_payment_intent_id")),
            attempt_status=(n04_bundles[oid].get("attempt") or {}).get("status"),
            attempt_total=(n04_bundles[oid].get("attempt") or {}).get("total_cents"),
            stripe_evidence=(
                "needs sk_test per-PI amount" if not sk else "pending per-PI fetch"
            ),
            proposed_heal=(
                "Classify: Pagamento na App / hand → set amount from attempt.total_cents; "
                "stripe → set from PI.amount_received; else leave OPEN"
            ),
            risk="MED — ledger incomplete",
            state="BLOCKED_EXTERNAL_EVIDENCE" if not sk else "OPEN",
            code_fix="constraint/guard future pagos; heal STOP",
        )

    dump("03_reconcile_table.json", {
        "at": datetime.now(timezone.utc).isoformat(),
        "stripe_access": stripe_meta,
        "rows": report_rows,
    })

    # Markdown table for delivery
    lines = [
        "# A1 — Reconciliação financeira (RO)",
        "",
        f"- Gerado: {datetime.now(timezone.utc).isoformat()}",
        f"- Stripe sk_test: **{'SIM' if sk else 'NÃO'}** (`{sk_source}`)",
        f"- Ambiente DB: PROD RO `bpmpkzwnrbmuqnhgdscf`",
        "",
        "| Caso | Encomenda | Discrepância | Evidência Stripe | Correção proposta | Risco | Estado |",
        "|------|-----------|--------------|------------------|-------------------|-------|--------|",
    ]
    for r in report_rows:
        lines.append(
            "| {case} | {oid} | {disc} | {sev} | {fix} | {risk} | {st} |".format(
                case=r.get("case"),
                oid=r.get("order_masked") or r.get("attempt_masked") or "—",
                disc=(r.get("discrepancy") or "").replace("|", "/"),
                sev=(r.get("stripe_evidence") or "").replace("|", "/"),
                fix=(r.get("proposed_heal") or "")[:80].replace("|", "/"),
                risk=r.get("risk"),
                st=r.get("state"),
            )
        )
    if not sk:
        lines += [
            "",
            "## Bloqueio Stripe",
            "",
            "Falta credencial `sk_test` local (CredMan só tem `FleaberStripeSecretLive`).",
            "Deploy de Edge probe **proibido** nesta missão (STOP PROD Edge).",
            "Classificação: `BLOCKED_EXTERNAL_EVIDENCE` até existir `FleaberStripeSecretTest` ou GO para probe.",
            "",
        ]
    md = OUT / "A1_RECONCILE_TABLE.md"
    md.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(md.read_text(encoding="utf-8"))
    cur.close()
    conn.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
