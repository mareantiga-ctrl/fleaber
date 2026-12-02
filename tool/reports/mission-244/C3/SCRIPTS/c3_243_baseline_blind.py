"""C3-243 baseline PROD — Fase1 CEGA. Sem ler relatórios 239–242."""
from __future__ import annotations

import importlib.util
import json
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\243-C3-auditoria-independente\PROVAS")
OUT.mkdir(parents=True, exist_ok=True)

spec = importlib.util.spec_from_file_location("z", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py")
z = importlib.util.module_from_spec(spec)
spec.loader.exec_module(z)
z.load_env()

conn, Cur = z.pg()
cur = conn.cursor(cursor_factory=Cur)
out: dict = {
    "auditor": "C3",
    "mission": "243",
    "phase": "1_blind",
    "at": datetime.now(timezone.utc).isoformat(),
    "project": "bpmpkzwnrbmuqnhgdscf",
    "claimed": {"apk": "2047", "hub": "237", "mig": "93300-93600", "hand_paid_eur": 13.25},
}

# migration fingerprints via helpers / proc names mentioning 93xxx if any comments
cur.execute(
    """
    select p.proname
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public'
      and (
        p.proname ilike '%is_hand%'
        or p.proname ilike '%is_pickup%'
        or p.proname ilike '%is_sealed%'
        or p.proname ilike '%dpd_service%'
        or p.proname = 'batata_commerce_checkout_begin'
        or p.proname = 'batata_commerce_quote_shipping_cents'
      )
    order by 1
    """
)
out["key_functions"] = [r["proname"] for r in cur.fetchall()]

# orders_dpd_service_chk def
cur.execute(
    """
    select pg_get_constraintdef(oid) as def
    from pg_constraint
    where conrelid='public.orders'::regclass and conname='orders_dpd_service_chk'
    """
)
row = cur.fetchone()
out["orders_dpd_service_chk"] = row["def"] if row else None

# hand begin smoke later via REST; first find Ana Marques seller / paid hand order 13.25€
cur.execute(
    """
    select column_name from information_schema.columns
    where table_schema='public' and table_name='profiles'
    order by ordinal_position
    """
)
pcols = [r["column_name"] for r in cur.fetchall()]
out["profiles_columns_sample"] = pcols[:40]
name_col = "full_name" if "full_name" in pcols else ("display_name" if "display_name" in pcols else None)
if name_col:
    cur.execute(
        f"""
        select id::text, {name_col} as name
        from public.profiles
        where {name_col} ilike %s
        limit 10
        """,
        ("%Ana Marques%",),
    )
    out["ana_profiles"] = [dict(r) for r in cur.fetchall()]
else:
    out["ana_profiles"] = []
    out["ana_profiles_note"] = "no name column"

cur.execute(
    """
    select o.id::text, o.status, o.amount_paid_cents, o.shipping_method, o.shipping_modality,
           o.dpd_service, o.stripe_payment_intent_id, o.stripe_checkout_session_id,
           o.created_at::text, o.buyer_id::text, o.seller_id::text,
           left(coalesce(p.title,''),80) as product_title
    from public.orders o
    left join public.products p on p.id=o.product_id
    where o.amount_paid_cents in (1325, 13250)
       or (lower(coalesce(o.status,''))='pago' and o.amount_paid_cents between 1300 and 1400
           and (
             lower(coalesce(o.shipping_method,'')) like '%mao%'
             or lower(coalesce(o.shipping_method,'')) like '%mão%'
             or lower(coalesce(o.shipping_modality,'')) like '%hand%'
             or o.dpd_service is null and lower(coalesce(o.shipping_method,'')) in ('mao','entrega em mão','hand')
           ))
    order by o.created_at desc
    limit 20
    """
)
out["hand_paid_candidates"] = [dict(r) for r in cur.fetchall()]

# broader: recent pago 1325
cur.execute(
    """
    select o.id::text, o.status, o.amount_paid_cents, o.shipping_method, o.shipping_modality,
           o.dpd_service, o.stripe_payment_intent_id is not null as has_pi,
           o.stripe_checkout_session_id is not null as has_cs,
           o.created_at::text, s.full_name as seller_name
    from public.orders o
    left join public.profiles s on s.id=o.seller_id
    where o.amount_paid_cents = 1325
    order by o.created_at desc
    limit 15
    """
)
out["orders_1325_cents"] = [dict(r) for r in cur.fetchall()]

# grants sample P0
fns = [
    "batata_finalize_stripe_order_refund",
    "batata_settle_live_tip_from_stripe",
    "batata_wallet_payout_finish",
    "staging_nuke_user_data",
    "batata_commerce_checkout_begin",
]
grants = {}
for fn in fns:
    cur.execute(
        """
        select has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec,
               has_function_privilege('authenticated', p.oid, 'EXECUTE') as auth_exec
        from pg_proc p
        join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname=%s
        """,
        (fn,),
    )
    grants[fn] = [dict(r) for r in cur.fetchall()]
out["grants_sample"] = grants

# cron
cur.execute(
    """
    select jobid, jobname, schedule, active, left(command,140) as command
    from cron.job
    order by jobid
    """
)
out["cron_jobs"] = [dict(r) for r in cur.fetchall()]
try:
    cur.execute("select public.batata_verify_cron_jobs() as v")
    out["verify_cron"] = cur.fetchone()["v"]
except Exception as e:
    conn.rollback()
    out["verify_cron_err"] = str(e)[:200]

# hand vs pickup quote + begin hand after auth
buyer = z.auth_password(
    z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
    z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
)
url = z.os.environ["SUPABASE_URL"].rstrip("/")
anon = z.os.environ["SUPABASE_ANON_KEY"]
headers = {
    "apikey": anon,
    "Authorization": f"Bearer {buyer['access_token']}",
    "Content-Type": "application/json",
}

# product with weight
cur.execute(
    """
    select id::text, seller_id::text, title, price
    from public.products
    where coalesce(list_on_marketplace,false)=true
      and coalesce(is_draft,false)=false
      and shipping_weight_kg is not null
      and quantity > 0
    order by created_at desc nulls last
    limit 1
    """
)
prod = cur.fetchone()
quotes = {}
if prod:
    pid = prod["id"]
    for name, method, delivery in [
        ("pickup_bare", "pickup", {}),
        ("hand", "mao", {"shipping_modality": "hand_delivery"}),
        (
            "carrier_s2s",
            "carrier",
            {"shipping_modality": "shop_to_shop", "delivery_point_ref": "PUDO_C3_243"},
        ),
    ]:
        code, data = z.http(
            "POST",
            f"{url}/rest/v1/rpc/batata_commerce_quote_shipping_cents",
            headers,
            {
                "p_shipping_method": method,
                "p_lines": [{"product_id": pid, "quantity": 1}],
                "p_delivery": delivery,
            },
        )
        quotes[name] = {"http": code, "body": data}
out["quote_smoke"] = quotes
out["quote_product"] = dict(prod) if prod else None

(OUT / "baseline_blind_243.json").write_text(
    json.dumps(out, indent=2, ensure_ascii=False, default=str), encoding="utf-8"
)
print(
    json.dumps(
        {
            "orders_1325_n": len(out.get("orders_1325_cents") or []),
            "orders_1325": out.get("orders_1325_cents"),
            "dpd_chk": out.get("orders_dpd_service_chk"),
            "quote_smoke": {
                k: (v.get("body") if isinstance(v, dict) else v) for k, v in quotes.items()
            },
            "cron_n": len(out.get("cron_jobs") or []),
            "verify_ok": (out.get("verify_cron") or {}).get("ok")
            if isinstance(out.get("verify_cron"), dict)
            else out.get("verify_cron_err"),
            "key_fn_n": len(out.get("key_functions") or []),
        },
        indent=2,
        default=str,
    )
)
conn.close()
