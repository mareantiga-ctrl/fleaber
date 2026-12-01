"""A5 RO: ops_env sessions, DPD flags, feature flags — no mutate."""
from __future__ import annotations

import importlib.util
import json
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = ROOT / "tool" / "reports" / "mission-247" / "provas" / "a5"
OUT.mkdir(parents=True, exist_ok=True)

_spec = importlib.util.spec_from_file_location(
    "pg_credman", ROOT / "tool" / "reports" / "204-fecho" / "pg_credman.py"
)
assert _spec and _spec.loader
_pg = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_pg)


def main() -> int:
    conn, where = _pg.connect()
    cur = conn.cursor()
    report = {"at": datetime.now(timezone.utc).isoformat(), "db": where}

    cur.execute(
        """
        select column_name, data_type
        from information_schema.columns
        where table_schema='public' and table_name='ops_env_sessions'
        order by ordinal_position
        """
    )
    report["ops_env_sessions_cols"] = [
        {"name": r[0], "type": r[1]} for r in cur.fetchall()
    ]

    # Generic open-session query — adapt to columns present
    cols = {c["name"] for c in report["ops_env_sessions_cols"]}
    if cols:
        select_bits = ["id::text"]
        for c in (
            "status",
            "closed_at",
            "ended_at",
            "created_at",
            "opened_at",
            "operator",
            "opened_by",
            "mode",
            "stripe_mode",
        ):
            if c in cols:
                select_bits.append(c)
        sql = f"select {', '.join(select_bits)} from public.ops_env_sessions order by 1 desc limit 20"
        try:
            cur.execute(sql)
            cnames = [d[0] for d in cur.description]
            rows = [dict(zip(cnames, r)) for r in cur.fetchall()]
            for r in rows:
                if "id" in r and r["id"]:
                    r["id"] = str(r["id"])[:8] + "…"
            report["ops_env_sessions_sample"] = rows
            openish = [
                r
                for r in rows
                if (r.get("closed_at") is None and r.get("ended_at") is None)
                or str(r.get("status", "")).lower() in ("open", "active", "live")
            ]
            report["ops_env_openish_count_sample"] = len(openish)
        except Exception as e:
            report["ops_env_sessions_sample"] = {"error": str(e)[:300]}

    for table in ("fleaber_feature_flags", "batata_uc_feature_flags"):
        try:
            cur.execute(f"select * from public.{table} limit 50")
            cnames = [d[0] for d in cur.description]
            rows = []
            for r in cur.fetchall():
                m = dict(zip(cnames, r))
                # redact any secret-looking values
                for k, v in list(m.items()):
                    sv = str(v) if v is not None else ""
                    if sv.startswith("sk_") or sv.startswith("whsec_"):
                        m[k] = sv[:8] + "…"
                rows.append(m)
            # filter DPD/stripe-ish
            dpdish = [
                m
                for m in rows
                if any(
                    "dpd" in str(x).lower() or "stripe" in str(x).lower() or "live" in str(x).lower()
                    for x in m.values()
                )
                or any("dpd" in str(k).lower() or "stripe" in str(k).lower() for k in m.keys())
            ]
            report[table] = {"rows": len(rows), "dpd_stripe_related": dpdish[:30]}
        except Exception as e:
            report[table] = {"error": str(e)[:300]}

    out = OUT / "ops_flags_ro.json"
    out.write_text(json.dumps(report, indent=2, ensure_ascii=False, default=str), encoding="utf-8")
    print(json.dumps(report, indent=2, ensure_ascii=False, default=str)[:4500])
    cur.close()
    conn.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
