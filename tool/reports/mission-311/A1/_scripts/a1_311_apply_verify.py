#!/usr/bin/env python3
"""Apply A1-311 migration to PROD and verify parity."""
from __future__ import annotations
import json, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import cred_pg

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a1-311")
MIG = ROOT / "supabase/migrations/20261203193000_a1_311_unified_commerce_public_catalog_batata.sql"
OUT = Path(__file__).resolve().parents[1] / "provas"
OUT.mkdir(parents=True, exist_ok=True)

def main():
    sql = MIG.read_text(encoding="utf-8")
    # strip begin/commit for single execute with autocommit false
    body = sql
    for token in ("begin;", "BEGIN;", "commit;", "COMMIT;"):
        body = body.replace(token, "")

    conn = cred_pg.connect(read_only=False)
    conn.autocommit = False
    cur = conn.cursor()
    cur.execute("SET default_transaction_read_only = off")
    try:
        cur.execute(body)
        conn.commit()
        applied = True
        err = None
    except Exception as e:
        conn.rollback()
        applied = False
        err = str(e)
    finally:
        cur.close()

    # verify read-only
    conn2 = cred_pg.connect(read_only=True)
    verify = {}
    verify["applied"] = applied
    verify["error"] = err
    queries = {
      "parity": """
        with app_mkt as (
          select id from products
          where coalesce(is_draft,false)=false and coalesce(list_on_marketplace,false)=true
            and coalesce(is_sold,false)=false and coalesce(quantity,0)>0
        ),
        hub as (select id from hub_products_public)
        select (select count(*) from app_mkt) app_count,
               (select count(*) from hub) hub_count,
               (select count(*) from app_mkt a where not exists (select 1 from hub h where h.id=a.id)) missing
      """,
      "resolve_unpublished": """
        select public.batata_resolve_handle('h10-teste-completo') as res
      """,
      "hub_profiles_showcase_still": """
        select count(*) filter (where true) as showcase_count from hub_profiles_public
      """,
      "slug_no_pii_fn": """
        select public.batata_profile_public_slug(null, null, '06ed6f36-acfb-4c36-a3cf-d77a0eeeb451'::uuid) as slug
      """,
      "ops": """
        select count(*) filter (where coalesce(ops_stripe_mode,'')<>'test') non_test,
               count(*) total from orders
      """,
      "sample_was_missing": """
        select id, seller_handle from hub_products_public
        where id in (
          'b9aec2ff-56e3-4acd-9ff4-d6205ed1f40f'::uuid,
          'b9baaaa6-014f-4822-8a2b-ca7c2cc398ff'::uuid
        )
      """,
      "lives_rls_def": """
        select qual from pg_policies where tablename='lives' and policyname='lives_select_feed_or_owner'
      """,
    }
    for k,q in queries.items():
        try:
            verify[k] = cred_pg.q(conn2, q)
        except Exception as e:
            verify[k] = {"error": str(e)}
    path = OUT / "A1_311_APPLY_VERIFY.json"
    path.write_text(json.dumps(verify, indent=2, default=str), encoding="utf-8")
    print(json.dumps(verify, indent=2, default=str)[:5000])
    print("WROTE", path)
    conn2.close()
    conn.close()

if __name__ == "__main__":
    main()

