#!/usr/bin/env python3
import json, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import cred_pg

conn = cred_pg.connect(read_only=True)
out = {}
out["fn"] = cred_pg.q(
    conn,
    """
    select pg_get_functiondef(p.oid) as def
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname='batata_products_owner_guard'
    """,
)
out["triggers"] = cred_pg.q(
    conn,
    """
    select tgname, pg_get_triggerdef(oid) as def
    from pg_trigger
    where tgrelid='public.products'::regclass and not tgisinternal
    order by tgname
    """,
)
out["price_null_targets"] = cred_pg.q(
    conn,
    """
    select count(*)::int as n,
           count(*) filter (where price is null)::int as price_null,
           count(*) filter (where coalesce(price,0) < 1)::int as price_lt1,
           min(price) as min_price, max(price) as max_price
    from products where state is null
    """,
)
out["sample_bad_price"] = cred_pg.q(
    conn,
    """
    select id, left(title,40) as title, price, is_draft, is_sold, list_on_marketplace
    from products
    where state is null and coalesce(price,0) < 1
    order by price nulls first
    limit 20
    """,
)
print(json.dumps(out, indent=2, default=str, ensure_ascii=False))
conn.close()
