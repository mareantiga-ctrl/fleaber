#!/usr/bin/env python3
import json, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import cred_pg
conn = cred_pg.connect(read_only=True)
out = {}
out["fns"] = cred_pg.q(conn, """
select p.proname, pg_get_function_identity_arguments(p.oid) as args
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public'
  and pg_get_functiondef(p.oid) ilike '%hub_published%'
order by 1
""")
# dump key function defs
for name in [
  'batata_live_item_stock_visibility',
  'batata_live_item_stock',
  'batata_get_live_item_stock',
]:
    rows = cred_pg.q(conn, """
      select p.proname, pg_get_function_identity_arguments(p.oid) args, pg_get_functiondef(p.oid) def
      from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and p.proname=%s
    """, (name,))
    out[name] = rows
# which fn from migration 308
rows = cred_pg.q(conn, """
select p.proname, pg_get_function_identity_arguments(p.oid) args
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and pg_get_functiondef(p.oid) ilike '%live_item_not_found%'
order by 1
""")
out["live_item_not_found_fns"] = rows
for r in rows:
    d = cred_pg.q(conn, """
      select pg_get_functiondef(p.oid) def
      from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and p.proname=%s
        and pg_get_function_identity_arguments(p.oid)=%s
    """, (r['proname'], r['args']))
    out[f"def_{r['proname']}"] = d[0]['def'] if d else None

out["products_after"] = cred_pg.q(conn, """
select count(*) as after_fix from products pr
join profiles p on p.id=pr.seller_id
where coalesce(pr.list_on_marketplace,false)
  and not coalesce(pr.is_sold,false)
  and not coalesce(pr.is_draft,false)
  and batata_product_hub_sellable(pr.id)
  and coalesce(p.vacation_mode,false) is not true
""")
out["lives_discovery_now"] = cred_pg.q(conn, "select count(*) c from hub_lives_discovery_public")
out["lives_all_publicish"] = cred_pg.q(conn, """
select count(*) c from lives l
join profiles p on p.id=coalesce(l.seller_id,l.vendedor_id)
where lower(trim(coalesce(l.status,''))) in ('live','ended')
  and coalesce(p.vacation_mode,false)=false
""")
path = Path(__file__).resolve().parents[1] / "provas" / "A1_311_HUB_PUB_FN_MAP.json"
path.write_text(json.dumps(out, indent=2, default=str), encoding="utf-8")
print(path)
print("fns mentioning hub_published:", len(out["fns"]))
for r in out["fns"]:
    print("-", r["proname"], r["args"])
print("live_item_not_found:", out["live_item_not_found_fns"])
print("products_after", out["products_after"])
print("lives", out["lives_discovery_now"], out["lives_all_publicish"])
conn.close()
