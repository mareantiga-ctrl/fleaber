#!/usr/bin/env python3
"""A1-311 read-only PROD probe: hub_published gates, handles, guest product parity."""
from __future__ import annotations
import json, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import cred_pg

OUT = Path(__file__).resolve().parents[1] / "provas"
OUT.mkdir(parents=True, exist_ok=True)

SQLS = {
  "ops_flags": """
    select
      (select count(*) from orders where coalesce(ops_stripe_mode,'') <> 'test') as orders_non_test,
      (select count(*) from orders) as orders_total,
      (select count(*) from lives where coalesce(is_active,false)=true or lower(coalesce(status,''))='live') as lives_active
  """,
  "hub_published_counts": """
    select
      count(*) filter (where coalesce(hub_published,false)=true) as hub_published_true,
      count(*) filter (where coalesce(hub_published,false)=false) as hub_published_false,
      count(*) filter (where handle is null or btrim(handle)='') as handle_empty,
      count(*) filter (where handle_suggested is not null and btrim(handle_suggested)<>'') as handle_suggested_set,
      count(*) as profiles_total
    from profiles
  """,
  "marketplace_vs_hub_view": """
    with app_mkt as (
      select id, seller_id from products
      where coalesce(is_draft,false)=false
        and coalesce(list_on_marketplace,false)=true
        and coalesce(is_sold,false)=false
        and coalesce(quantity,0)>0
    ),
    hub as (
      select id, seller_id from hub_products_public
    )
    select
      (select count(*) from app_mkt) as app_marketplace_count,
      (select count(*) from hub) as hub_products_public_count,
      (select count(*) from app_mkt a where not exists (select 1 from hub h where h.id=a.id)) as in_app_not_hub,
      (select count(*) from hub h where not exists (select 1 from app_mkt a where a.id=h.id)) as in_hub_not_app
  """,
  "in_app_not_hub_reasons": """
    with app_mkt as (
      select p.id, p.seller_id, p.title,
             coalesce(pr.hub_published,false) as hub_published,
             pr.handle,
             coalesce(pr.vacation_mode,false) as vacation_mode
      from products p
      join profiles pr on pr.id = p.seller_id
      where coalesce(p.is_draft,false)=false
        and coalesce(p.list_on_marketplace,false)=true
        and coalesce(p.is_sold,false)=false
        and coalesce(p.quantity,0)>0
    ),
    hub as (select id from hub_products_public)
    select
      count(*) filter (where not hub_published) as missing_due_hub_published_false,
      count(*) filter (where hub_published and (handle is null or btrim(handle)='')) as missing_due_no_handle,
      count(*) filter (where vacation_mode) as missing_due_vacation,
      count(*) as missing_total
    from app_mkt a
    where not exists (select 1 from hub h where h.id=a.id)
  """,
  "hub_profiles_def": """
    select pg_get_viewdef('public.hub_profiles_public'::regclass, true) as def
  """,
  "hub_products_def": """
    select pg_get_viewdef('public.hub_products_public'::regclass, true) as def
  """,
  "hub_lives_def": """
    select pg_get_viewdef('public.hub_lives_public'::regclass, true) as def
  """,
  "product_policies": """
    select polname, cmd, roles::text, qual::text as using_expr
    from pg_policies
    where schemaname='public' and tablename='products'
    order by polname
  """,
  "helpers_hub_published": """
    select p.proname, pg_get_functiondef(p.oid) as def
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public'
      and p.proname in (
        'batata_profile_is_hub_published',
        'batata_product_hub_sellable',
        'batata_hub_resolve_handle',
        'batata_resolve_hub_handle',
        'resolve_hub_handle'
      )
    order by p.proname
  """,
  "sample_missing": """
    with app_mkt as (
      select p.id, p.seller_id, left(p.title,60) as title,
             coalesce(pr.hub_published,false) as hub_published,
             pr.handle,
             coalesce(pr.vacation_mode,false) as vacation_mode,
             public.batata_product_hub_sellable(p.id) as sellable
      from products p
      join profiles pr on pr.id = p.seller_id
      where coalesce(p.is_draft,false)=false
        and coalesce(p.list_on_marketplace,false)=true
        and coalesce(p.is_sold,false)=false
        and coalesce(p.quantity,0)>0
    ),
    hub as (select id from hub_products_public)
    select * from app_mkt a
    where not exists (select 1 from hub h where h.id=a.id)
    order by hub_published, sellable
    limit 15
  """,
  "hold_wallets": """
    select id, balance, retained, risk_status, updated_at
    from wallets
    where id in (
      'ee7dbdb2-d2e1-4538-800f-7546d72f064a'::uuid
    )
  """,
  "order_48": """
    select id, status, price_total, amount_paid_cents, stripe_refund_id, wallet_release_processed_at, ops_stripe_mode
    from orders where id::text like '48fbe3f2%'
  """,
}

def main():
    conn = cred_pg.connect(read_only=True)
    out = {"project": "bpmpkzwnrbmuqnhgdscf", "read_only": True}
    for name, sql in SQLS.items():
        try:
            rows = cred_pg.q(conn, sql)
            # stringify non-jsonables
            clean = []
            for r in rows:
                clean.append({k: (str(v) if hasattr(v, 'isoformat') else v) for k, v in dict(r).items()})
            out[name] = clean
        except Exception as e:
            out[name] = {"error": str(e)}
    path = OUT / "A1_311_BASELINE_HUB_PUBLISHED.json"
    path.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
    print(path)
    print(json.dumps({k: (v if not isinstance(v, list) else (v[:3] if k.endswith('_def') or k=='helpers_hub_published' or k=='sample_missing' else v)) for k,v in out.items() if k not in ('helpers_hub_published','hub_profiles_def','hub_products_def','hub_lives_def')}, indent=2, default=str)[:4000])
    conn.close()

if __name__ == "__main__":
    main()
