#!/usr/bin/env python3
"""Apply 20261214153000_nif_billing_seller_kind_321_batata.sql to PROD via CredMan."""
from __future__ import annotations

import sys
from pathlib import Path

# tool/reports may live on a moved volume (junction); locate repo via cwd/walk.
def _repo_root() -> Path:
    here = Path(__file__).resolve()
    for p in [Path.cwd(), *here.parents]:
        if (p / "supabase" / "migrations").is_dir() and (p / "pubspec.yaml").is_file():
            return p
    raise SystemExit("repo root not found")


ROOT = _repo_root()
for cand in (
    ROOT / "tool" / "reports" / "204-fecho",
    Path(r"D:\Movido-do-C\fleaber-tool-reports\204-fecho"),
):
    if (cand / "pg_credman.py").is_file():
        sys.path.insert(0, str(cand))
        break
from pg_credman import connect  # noqa: E402

SQL_PATH = ROOT / "supabase" / "migrations" / "20261214153000_nif_billing_seller_kind_321_batata.sql"


def main() -> int:
    sql = SQL_PATH.read_text(encoding="utf-8")
    conn, where = connect()
    print("connected", where)
    try:
        with conn.cursor() as cur:
            cur.execute(sql)
        conn.commit()
        with conn.cursor() as cur:
            cur.execute(
                """
                select column_name from information_schema.columns
                where table_schema='public' and table_name='profiles'
                  and column_name in (
                    'invoice_nif','invoice_name','want_invoice',
                    'prefer_consumidor_final','invoice_nif_country'
                  )
                order by 1
                """
            )
            print("profiles billing cols:", [r[0] for r in cur.fetchall()])
            cur.execute(
                """
                select column_name from information_schema.columns
                where table_schema='public' and table_name='seller_trade_profiles'
                  and column_name in (
                    'seller_kind','seller_kind_declared_at',
                    'dac7_notice_ack_at','dac7_notice_version'
                  )
                order by 1
                """
            )
            print("seller_kind cols:", [r[0] for r in cur.fetchall()])
            cur.execute(
                """
                select proname from pg_proc p
                join pg_namespace n on n.oid=p.pronamespace
                where n.nspname='public'
                  and proname in (
                    'seller_trade_declare_kind',
                    'seller_trade_can_sell',
                    'orders_snapshot_buyer_billing'
                  )
                order by 1
                """
            )
            print("rpcs/fns:", [r[0] for r in cur.fetchall()])
            cur.execute(
                """
                select seller_kind, count(*) from seller_trade_profiles
                group by 1 order by 1
                """
            )
            print("kind counts:", cur.fetchall())
        print("OK apply_nif_billing_seller_kind_321")
        return 0
    except Exception as e:
        conn.rollback()
        print("FAIL", e)
        return 1
    finally:
        conn.close()


if __name__ == "__main__":
    raise SystemExit(main())
