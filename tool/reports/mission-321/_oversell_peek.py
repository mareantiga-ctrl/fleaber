import sys, json
from pathlib import Path
ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
sys.path.insert(0, str(ROOT / "tool" / "reports" / "204-fecho"))
from pg_credman import connect
conn, w = connect()
c = conn.cursor()
out = {"where": w}

# Oversell guards
c.execute("""
select tgname, pg_get_triggerdef(oid)
from pg_trigger
where not tgisinternal and tgrelid in (
  'public.orders'::regclass,
  'public.commerce_checkout_holds'::regclass,
  'public.products'::regclass,
  'public.live_items'::regclass
)
and (tgname ilike '%hold%' or tgname ilike '%stock%' or tgname ilike '%oversell%' or tgname ilike '%guard%')
order by 1
""")
out["stock_triggers"] = [{"name": a, "def": b[:200]} for a,b in c.fetchall()]

# Unique indexes that might relate to oversell
c.execute("""
select indexname, indexdef from pg_indexes
where schemaname='public'
and (indexdef ilike '%order_id%' or tablename in ('commerce_checkout_holds','orders','live_items'))
and (indexname ilike '%unique%' or indexdef ilike 'CREATE UNIQUE%')
order by 1 limit 40
""")
out["unique_idx"] = [{"name": a, "def": b} for a,b in c.fetchall()]

# orders paid without stripe ids (LM-01221 class)
c.execute("""
select count(*) from public.orders
where status ilike '%pago%'
  and coalesce(nullif(trim(stripe_payment_intent_id),''), nullif(trim(stripe_checkout_session_id),'')) is null
  and created_at > now() - interval '90 days'
""")
out["paid_no_stripe_90d"] = int(c.fetchone()[0])

# sample statuses
c.execute("""
select status, count(*) from public.orders
where created_at > now() - interval '30 days'
group by 1 order by 2 desc limit 20
""")
out["order_status_30d"] = [{"status": a, "n": int(b)} for a,b in c.fetchall()]

print(json.dumps(out, indent=2)[:6000])
Path("tool/reports/mission-321/provas/bd_oversell_guards_321.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
conn.close()
