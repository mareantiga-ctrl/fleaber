"""PROD RO: look for Stripe TEST secret location WITHOUT printing secrets.

Only reports: presence, prefix (sk_test/sk_live/other), length, source table.
Never writes. Never deploys Edge.
"""
from __future__ import annotations

import importlib.util
import json
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "tool" / "reports" / "mission-247" / "provas" / "a1"
OUT.mkdir(parents=True, exist_ok=True)

_spec = importlib.util.spec_from_file_location(
    "pg_credman", ROOT / "tool" / "reports" / "204-fecho" / "pg_credman.py"
)
assert _spec and _spec.loader
_pg = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_pg)


def prefix_of(secret: str | None) -> dict:
    if not secret:
        return {"present": False}
    s = str(secret)
    if s.startswith("sk_test"):
        kind = "sk_test"
    elif s.startswith("sk_live"):
        kind = "sk_live"
    elif s.startswith("whsec_"):
        kind = "whsec"
    else:
        kind = "other"
    return {"present": True, "kind": kind, "len": len(s), "prefix8": s[:8]}


def main() -> int:
    conn, where = _pg.connect()
    cur = conn.cursor()
    report: dict = {
        "at": datetime.now(timezone.utc).isoformat(),
        "db": where,
        "sources": {},
    }

    # 1) vault.secrets (if readable)
    try:
        cur.execute(
            """
            select name,
                   left(decrypted_secret, 8) as prefix8,
                   length(decrypted_secret) as len,
                   case
                     when decrypted_secret like 'sk_test%' then 'sk_test'
                     when decrypted_secret like 'sk_live%' then 'sk_live'
                     when decrypted_secret like 'whsec_%' then 'whsec'
                     else 'other'
                   end as kind
            from vault.decrypted_secrets
            where name ilike '%stripe%' or name ilike '%STRIPE%'
            order by name
            """
        )
        cols = [d[0] for d in cur.description]
        report["sources"]["vault_decrypted_secrets"] = [
            dict(zip(cols, r)) for r in cur.fetchall()
        ]
    except Exception as e:
        report["sources"]["vault_decrypted_secrets"] = {"error": str(e)[:300]}

    # 2) ops_env / app_config style tables
    for table in (
        "public.ops_env",
        "public.app_config",
        "public.batata_ops_env",
        "public.system_settings",
    ):
        try:
            cur.execute(
                f"""
                select column_name from information_schema.columns
                where table_schema='public' and table_name=%s
                """,
                (table.split(".")[-1],),
            )
            cols_exist = [r[0] for r in cur.fetchall()]
            if not cols_exist:
                report["sources"][table] = {"exists": False}
                continue
            # Probe text-like columns for stripe-ish values without dumping full rows
            cur.execute(
                f"""
                select * from {table} limit 5
                """
            )
            colnames = [d[0] for d in cur.description]
            rows = cur.fetchall()
            hits = []
            for row in rows:
                m = dict(zip(colnames, row))
                for k, v in m.items():
                    if v is None:
                        continue
                    sv = str(v)
                    if "sk_test" in sv or "sk_live" in sv or "stripe" in k.lower():
                        hits.append(
                            {
                                "column": k,
                                **prefix_of(sv if sv.startswith("sk_") or sv.startswith("whsec_") else None),
                                "key_hint": k,
                                "value_has_sk_test": "sk_test" in sv,
                                "value_has_sk_live": "sk_live" in sv,
                            }
                        )
            report["sources"][table] = {"exists": True, "cols": colnames, "hits": hits}
        except Exception as e:
            report["sources"][table] = {"error": str(e)[:300]}

    # 3) Check if zip143/zip1442 probe function already deployed (callable without redeploy)
    try:
        cur.execute(
            """
            select name, verify_jwt, created_at
            from storage.buckets limit 0
            """
        )
    except Exception:
        pass
    try:
        # edge functions aren't in PG usually; note for HTTP probe separately
        report["note_edge"] = (
            "Will HTTP-probe existing functions only if already deployed; "
            "will NOT deploy new ones (STOP PROD Edge)."
        )
    except Exception:
        pass

    out = OUT / "04_vault_stripe_probe.json"
    out.write_text(json.dumps(report, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps(report, indent=2, ensure_ascii=False, default=str)[:4000])
    cur.close()
    conn.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
