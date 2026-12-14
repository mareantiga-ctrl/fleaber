#!/usr/bin/env python3
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\204-fecho")))
from pg_credman import connect

MIG = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\supabase\migrations\20261214123000_c1_321_restore_offer_min_eur1_batata.sql"
)
OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-321\provas\offer_min_eur1_321.json"
)


def main() -> int:
    sql = MIG.read_text(encoding="utf-8")
    conn, where = connect()
    out = {"where": where}
    with conn.cursor() as cur:
        cur.execute(sql)
        conn.commit()
        cur.execute(
            "select pg_get_functiondef('public.batata_product_offers_guard_authority()'::regprocedure)"
        )
        body = cur.fetchone()[0]
        out["has_min1"] = "new.amount < 1" in body
        out["has_40pct"] = "0.40" in body
        # Prove CHECK rejects <1 (table constraint)
        try:
            cur.execute(
                """
                insert into public.product_offers (
                  product_id, buyer_id, seller_id, offered_by, amount, status
                ) values (
                  '00000000-0000-0000-0000-000000000001',
                  '00000000-0000-0000-0000-000000000002',
                  '00000000-0000-0000-0000-000000000003',
                  'buyer', 0.01, 'pending'
                )
                """
            )
            conn.rollback()
            out["probe_insert_0_01"] = "UNEXPECTED_OK"
        except Exception as e:
            conn.rollback()
            out["probe_insert_0_01"] = type(e).__name__ + ": " + str(e)[:240]
    conn.close()
    OUT.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
