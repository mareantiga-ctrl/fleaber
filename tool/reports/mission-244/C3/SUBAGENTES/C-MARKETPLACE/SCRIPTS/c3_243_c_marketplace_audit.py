"""C3-243 SUBAGENTE C — auditoria cega Marketplace/Stock/Entregas.

Só código + PROD + harness run_zip144_2_stripe_e2e_prod.py.
Sem DPD create comercial. Sem inventar PASS. TAG TESTE-C3-243-C + cleanup.
"""
from __future__ import annotations

import importlib.util
import json
import traceback
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

ROOT = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber")
OUT = Path(
    r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports"
    r"\243-C3-auditoria-independente\SUBAGENTES\C-MARKETPLACE"
)
PROVAS = OUT / "PROVAS"
PROVAS.mkdir(parents=True, exist_ok=True)
TAG = "TESTE-C3-243-C"
PUDO_QA = "PUDO-C3-243-C-QA"

spec = importlib.util.spec_from_file_location(
    "z1442", ROOT / "tool/run_zip144_2_stripe_e2e_prod.py"
)
z = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(z)
z.load_env()

matriz: list[dict[str, Any]] = []
provas: dict[str, Any] = {
    "mission": "C3-243",
    "subagent": "C-MARKETPLACE",
    "tag": TAG,
    "at": datetime.now(timezone.utc).isoformat(),
    "project": "bpmpkzwnrbmuqnhgdscf",
}


def verdict(tid: str, status: str, detail: Any) -> None:
    row = {
        "id": tid,
        "status": status,
        "detail": detail,
        "at": datetime.now(timezone.utc).isoformat(),
    }
    matriz.append(row)
    print(f"[{status}] {tid}: {json.dumps(detail, default=str)[:500]}")


def dump(name: str, obj: Any) -> Path:
    p = PROVAS / name
    p.write_text(json.dumps(obj, indent=2, default=str, ensure_ascii=False), encoding="utf-8")
    return p


def rpc_begin(
    jwt: str,
    product_id: str,
    shipping_method: str,
    delivery: dict,
    qty: int = 1,
    idem: str | None = None,
) -> tuple[int, Any]:
    url = z.os.environ["SUPABASE_URL"].rstrip("/")
    anon = z.os.environ["SUPABASE_ANON_KEY"]
    return z.http(
        "POST",
        f"{url}/rest/v1/rpc/batata_commerce_checkout_begin",
        {
            "apikey": anon,
            "Authorization": f"Bearer {jwt}",
            "Content-Type": "application/json",
        },
        {
            "p_lines": [{"product_id": product_id, "quantity": qty}],
            "p_shipping_method": shipping_method,
            "p_payment_rail": "stripe",
            "p_delivery": delivery,
            "p_live_id": None,
            "p_client_idempotency_key": idem or f"{TAG}-{uuid.uuid4()}",
            "p_confirm_remainder": False,
            "p_guest_token": None,
        },
    )


def main() -> int:
    seller_id = z.os.environ["PROD_TEST_SELLER_ID"]
    buyer_id = z.os.environ["PROD_TEST_BUYER_H1132_ID"]
    url = z.os.environ["SUPABASE_URL"].rstrip("/")
    anon = z.os.environ["SUPABASE_ANON_KEY"]

    buyer = z.auth_password(
        z.os.environ["PROD_TEST_BUYER_H1132_EMAIL"],
        z.os.environ["PROD_TEST_BUYER_H1132_PASSWORD"],
    )
    seller = z.auth_password(
        z.os.environ["PROD_TEST_SELLER_EMAIL"],
        z.os.environ["PROD_TEST_SELLER_PASSWORD"],
    )
    buyer_jwt = buyer["access_token"]
    seller_jwt = seller["access_token"]
    verdict("AUTH", "PASS", {"buyer": buyer_id, "seller": seller_id})

    conn, Cur = z.pg()
    cur = conn.cursor(cursor_factory=Cur)
    created_products: list[str] = []
    created_orders: list[str] = []
    created_attempts: list[str] = []
    created_bundles: list[str] = []

    try:
        # ------------------------------------------------------------------ 8) mig evidence 93300–93600
        mig_ev: dict[str, Any] = {"schema_migrations": None, "objects": {}}
        try:
            cur.execute(
                """
                select version
                from supabase_migrations.schema_migrations
                where version::text like '20261112093%'
                order by version
                """
            )
            mig_ev["schema_migrations"] = [r["version"] for r in cur.fetchall()]
        except Exception as e:
            mig_ev["schema_migrations_error"] = str(e)[:200]
            conn.rollback()
            cur = conn.cursor(cursor_factory=Cur)

        # runtime fingerprint: hand setter returns dpd_service null (93300)
        cur.execute(
            """
            select pg_get_functiondef(p.oid) as def
            from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
            where n.nspname='public' and p.proname='batata_set_order_delivery_hand'
            """
        )
        hand_def = (cur.fetchone() or {}).get("def") or ""
        mig_ev["objects"]["hand_setter_sets_dpd_null"] = (
            "dpd_service = null" in hand_def.lower()
            or "dpd_service=null" in hand_def.lower().replace(" ", "")
        )
        mig_ev["objects"]["hand_setter_writes_hand_literal"] = (
            "dpd_service = 'hand'" in hand_def.lower()
            or "dpd_service='hand'" in hand_def.lower().replace(" ", "")
        )

        cur.execute(
            """
            select pg_get_functiondef(p.oid) as def
            from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
            where n.nspname='public'
              and p.proname='batata_commerce_seal_attempt_orders_shipping'
            """
        )
        seal_def = (cur.fetchone() or {}).get("def") or ""
        mig_ev["objects"]["seal_hand_dpd_null"] = (
            "v_mod = 'hand'" in seal_def
            and ("dpd_service = null" in seal_def.lower() or "dpd_service=null" in seal_def.lower().replace(" ", ""))
        )
        mig_ev["objects"]["seal_hand_dpd_hand_literal"] = (
            "dpd_service = 'hand'" in seal_def.lower()
            or "dpd_service='hand'" in seal_def.lower().replace(" ", "")
        )

        cur.execute(
            """
            select pg_get_functiondef(p.oid) as def
            from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
            where n.nspname='public'
              and p.proname='batata_expire_stale_commerce_checkouts'
            order by p.oid desc limit 1
            """
        )
        exp_def = (cur.fetchone() or {}).get("def") or ""
        mig_ev["objects"]["expire_reads_order_cs"] = "cs_%" in exp_def
        mig_ev["objects"]["expire_includes_payment_processing"] = (
            "payment_processing" in exp_def
        )

        cur.execute(
            """
            select pg_get_functiondef(p.oid) as def
            from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
            where n.nspname='public' and p.proname='batata_product_bundles_guard_write'
            """
        )
        bun_def = (cur.fetchone() or {}).get("def") or ""
        mig_ev["objects"]["bundle_guard_catalog_coerce_insert"] = (
            "batata_product_bundles_catalog_subtotal" in bun_def
        )

        cur.execute(
            """
            select pg_get_functiondef(p.oid) as def
            from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
            where n.nspname='public' and p.proname='batata_verify_cron_jobs'
            """
        )
        cron_def = (cur.fetchone() or {}).get("def") or ""
        mig_ev["objects"]["verify_cron_aliases_reconcile"] = (
            "reconcile_stale_checkouts" in cron_def
        )

        cur.execute(
            """
            select pg_get_constraintdef(oid) as def
            from pg_constraint
            where conrelid='public.orders'::regclass
              and conname='orders_dpd_service_chk'
            """
        )
        chk = cur.fetchone()
        mig_ev["orders_dpd_service_chk"] = chk["def"] if chk else None
        dump("08_mig_93300_93600_runtime.json", mig_ev)
        sm = mig_ev.get("schema_migrations")
        objs_ok = all(
            [
                mig_ev["objects"].get("hand_setter_sets_dpd_null"),
                mig_ev["objects"].get("seal_hand_dpd_null"),
                not mig_ev["objects"].get("hand_setter_writes_hand_literal"),
                not mig_ev["objects"].get("seal_hand_dpd_hand_literal"),
                mig_ev["objects"].get("expire_reads_order_cs"),
                mig_ev["objects"].get("bundle_guard_catalog_coerce_insert"),
                mig_ev["objects"].get("verify_cron_aliases_reconcile"),
            ]
        )
        if objs_ok:
            verdict(
                "C8-mig-93300-93600",
                "PASS",
                {
                    "schema_migrations": sm,
                    "objects": mig_ev["objects"],
                    "chk": mig_ev["orders_dpd_service_chk"],
                },
            )
        else:
            verdict(
                "C8-mig-93300-93600",
                "FAIL" if not objs_ok else "PASS_COM_AVISO",
                {
                    "schema_migrations": sm,
                    "objects": mig_ev["objects"],
                    "chk": mig_ev["orders_dpd_service_chk"],
                },
            )

        # ------------------------------------------------------------------ 1) helpers hand≠pickup≠sealed
        helpers: dict[str, Any] = {"cases": []}
        cases = [
            ("hand", True, False, True),
            ("mao", True, False, True),
            ("entrega em mão", True, False, True),
            ("pickup", False, True, True),
            ("levantamento", False, True, True),
            ("dpd_pickup", False, True, True),
            ("shop_to_shop", False, True, True),
            ("carrier", False, False, True),
            ("shop_to_home", False, False, True),
            ("Envio Transportadora (DPD)", False, False, True),
            ("", False, False, False),
            ("garbage_xyz", False, False, False),
        ]
        overlap_fail = False
        for method, exp_h, exp_p, exp_s in cases:
            cur.execute(
                """
                select
                  public.batata_shipping_method_is_hand(%s) as is_hand,
                  public.batata_shipping_method_is_pickup(%s) as is_pickup,
                  public.batata_shipping_method_is_sealed(%s) as is_sealed
                """,
                (method, method, method),
            )
            r = dict(cur.fetchone())
            ok = (
                bool(r["is_hand"]) == exp_h
                and bool(r["is_pickup"]) == exp_p
                and bool(r["is_sealed"]) == exp_s
            )
            both = bool(r["is_hand"]) and bool(r["is_pickup"])
            if both:
                overlap_fail = True
            helpers["cases"].append(
                {
                    "method": method,
                    "got": r,
                    "expected": {"hand": exp_h, "pickup": exp_p, "sealed": exp_s},
                    "ok": ok,
                    "hand_and_pickup": both,
                }
            )
        dump("01_helpers_hand_pickup_sealed.json", helpers)
        all_ok = all(c["ok"] for c in helpers["cases"]) and not overlap_fail
        verdict(
            "C1-helpers-contract",
            "PASS" if all_ok else "FAIL",
            {
                "all_ok": all_ok,
                "overlap_hand_pickup": overlap_fail,
                "n": len(helpers["cases"]),
            },
        )

        # ------------------------------------------------------------------ 2) quotes
        # need a product with weight for S2S/carrier quotes
        z.as_postgres(cur)
        p_quote = str(uuid.uuid4())
        cur.execute(
            """
            insert into public.products (
              id, title, price, seller_id, quantity, is_draft, is_sold,
              shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
            ) values (
              %s::uuid, %s, 7.50, %s::uuid, 5, false, false,
              1.5, '0_3', true, %s
            )
            """,
            (p_quote, f"{TAG} quote weight", seller_id, TAG),
        )
        created_products.append(p_quote)
        lines = json.dumps([{"product_id": p_quote, "quantity": 1}])

        quote_cases: dict[str, Any] = {}

        def try_quote(name: str, method: str, delivery: dict) -> dict:
            try:
                cur.execute(
                    """
                    select public.batata_commerce_quote_shipping_cents(
                      %s, %s::jsonb, %s::jsonb
                    ) as cents
                    """,
                    (method, lines, json.dumps(delivery)),
                )
                row = cur.fetchone()
                return {"ok": True, "cents": row["cents"] if row else None}
            except Exception as e:
                conn.rollback()
                # reconnect cursor after rollback
                return {"ok": False, "error": str(e)}

        # refresh cursor after possible rollback
        cur = conn.cursor(cursor_factory=Cur)

        quote_cases["hand"] = try_quote("hand", "hand", {"shipping_modality": "hand"})
        cur = conn.cursor(cursor_factory=Cur)
        quote_cases["pickup_no_pudo"] = try_quote(
            "pickup_no_pudo", "pickup", {"shipping_modality": "shop_to_shop"}
        )
        cur = conn.cursor(cursor_factory=Cur)
        quote_cases["levantamento_no_pudo"] = try_quote(
            "levantamento_no_pudo",
            "levantamento",
            {"shipping_modality": "shop_to_shop"},
        )
        cur = conn.cursor(cursor_factory=Cur)
        quote_cases["s2s_with_pudo"] = try_quote(
            "s2s_with_pudo",
            "carrier",
            {
                "shipping_modality": "shop_to_shop",
                "delivery_point_ref": PUDO_QA,
            },
        )
        cur = conn.cursor(cursor_factory=Cur)
        quote_cases["s2h"] = try_quote(
            "s2h",
            "carrier",
            {"shipping_modality": "shop_to_home", "delivery_point_provider": "home"},
        )
        cur = conn.cursor(cursor_factory=Cur)
        # spoof weight as authenticated-ish (no service_role trust): delivery weight must be ignored
        z.as_user(cur, buyer_id)
        quote_cases["spoof_weight_auth"] = try_quote(
            "spoof_weight_auth",
            "carrier",
            {
                "shipping_modality": "shop_to_home",
                "delivery_point_provider": "home",
                "shipping_weight_kg": "0.01",
                "shipping_weight_band": "0_3",
            },
        )
        # lines with product weight should still succeed; spoof alone without lines fails
        cur = conn.cursor(cursor_factory=Cur)
        z.as_user(cur, buyer_id)
        try:
            cur.execute(
                """
                select public.batata_commerce_quote_shipping_cents(
                  %s, '[]'::jsonb, %s::jsonb
                ) as cents
                """,
                (
                    "carrier",
                    json.dumps(
                        {
                            "shipping_modality": "shop_to_home",
                            "shipping_weight_kg": "0.01",
                            "shipping_weight_band": "0_3",
                        }
                    ),
                ),
            )
            row = cur.fetchone()
            quote_cases["spoof_weight_empty_lines"] = {
                "ok": True,
                "cents": row["cents"] if row else None,
                "note": "UNEXPECTED: auth trusted delivery weight",
            }
        except Exception as e:
            conn.rollback()
            cur = conn.cursor(cursor_factory=Cur)
            quote_cases["spoof_weight_empty_lines"] = {
                "ok": False,
                "error": str(e),
                "note": "expected fail-closed without catalog weight",
            }

        dump("02_quotes.json", quote_cases)

        hand_ok = quote_cases["hand"].get("ok") and quote_cases["hand"].get("cents") == 0
        verdict(
            "C2-quote-hand-0",
            "PASS" if hand_ok else "FAIL",
            quote_cases["hand"],
        )

        pickup_fc = (
            not quote_cases["pickup_no_pudo"].get("ok")
            and "pickup_point_required"
            in str(quote_cases["pickup_no_pudo"].get("error", "")).lower()
        ) or (
            not quote_cases["levantamento_no_pudo"].get("ok")
            and "pickup_point_required"
            in str(quote_cases["levantamento_no_pudo"].get("error", "")).lower()
        )
        # also accept shipping_quote path that raises
        if not pickup_fc:
            pickup_fc = (not quote_cases["pickup_no_pudo"].get("ok")) and (
                not quote_cases["levantamento_no_pudo"].get("ok")
            )
        verdict(
            "C2-quote-pickup-failclosed",
            "PASS" if pickup_fc else "FAIL",
            {
                "pickup": quote_cases["pickup_no_pudo"],
                "levantamento": quote_cases["levantamento_no_pudo"],
            },
        )

        s2s_ok = (
            quote_cases["s2s_with_pudo"].get("ok")
            and isinstance(quote_cases["s2s_with_pudo"].get("cents"), int)
            and quote_cases["s2s_with_pudo"]["cents"] > 0
        )
        verdict(
            "C2-quote-s2s-pudo",
            "PASS" if s2s_ok else "FAIL",
            quote_cases["s2s_with_pudo"],
        )

        spoof = quote_cases["spoof_weight_empty_lines"]
        spoof_ok = not spoof.get("ok")
        # with lines, cents should follow catalog weight not spoof — compare to s2h baseline
        spoof_lines = quote_cases["spoof_weight_auth"]
        s2h = quote_cases["s2h"]
        spoof_lines_ok = (
            spoof_lines.get("ok")
            and s2h.get("ok")
            and spoof_lines.get("cents") == s2h.get("cents")
        )
        verdict(
            "C2-quote-spoof-peso",
            "PASS" if spoof_ok and spoof_lines_ok else ("PASS_COM_AVISO" if spoof_ok else "FAIL"),
            {
                "empty_lines_failclosed": spoof,
                "with_lines_matches_catalog": {
                    "spoof": spoof_lines,
                    "baseline_s2h": s2h,
                    "match": spoof_lines_ok,
                },
            },
        )

        # ------------------------------------------------------------------ 3) begin mão vs carrier
        z.as_postgres(cur)
        p_hand = str(uuid.uuid4())
        p_carrier = str(uuid.uuid4())
        for pid, title, qty in (
            (p_hand, f"{TAG} begin hand", 3),
            (p_carrier, f"{TAG} begin carrier", 3),
        ):
            cur.execute(
                """
                insert into public.products (
                  id, title, price, seller_id, quantity, is_draft, is_sold,
                  shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
                ) values (
                  %s::uuid, %s, 6.00, %s::uuid, %s, false, false,
                  1.0, '0_3', true, %s
                )
                """,
                (pid, title, seller_id, qty, TAG),
            )
            created_products.append(pid)

        # hand begin
        code_h, body_h = rpc_begin(
            buyer_jwt,
            p_hand,
            "hand",
            {"shipping_modality": "hand"},
        )
        hand_begin: dict[str, Any] = {"http": code_h, "body": body_h}
        if isinstance(body_h, dict) and body_h.get("ok") and body_h.get("order_ids"):
            oid = body_h["order_ids"][0]
            created_orders.append(str(oid))
            aid_h = body_h.get("checkout_attempt_id") or body_h.get("attempt_id")
            if aid_h:
                created_attempts.append(str(aid_h))
            cur.execute(
                """
                select id::text, status, shipping_method, shipping_modality,
                       dpd_service, shipping_cents_charged, delivery_point_ref
                from public.orders where id=%s::uuid
                """,
                (oid,),
            )
            hand_begin["order"] = dict(cur.fetchone() or {})
            # setter path also
            z.as_user(cur, buyer_id)
            cur.execute(
                "select public.batata_set_order_delivery_hand(%s::uuid) as j",
                (oid,),
            )
            hand_begin["setter"] = cur.fetchone()["j"]
            cur.execute(
                """
                select dpd_service, shipping_modality, shipping_method, shipping_cents_charged
                from public.orders where id=%s::uuid
                """,
                (oid,),
            )
            hand_begin["order_after_setter"] = dict(cur.fetchone() or {})
        dump("03_begin_hand.json", hand_begin)

        order_h = hand_begin.get("order") or {}
        try:
            hand_cents = int(order_h.get("shipping_cents_charged"))
        except (TypeError, ValueError):
            hand_cents = -1
        hand_pass = (
            code_h < 300
            and isinstance(body_h, dict)
            and body_h.get("ok") is True
            and order_h.get("shipping_modality") == "hand"
            and order_h.get("dpd_service") is None
            and hand_cents == 0
        )
        if isinstance(body_h, dict) and body_h.get("ok") is not True:
            err = json.dumps(body_h, default=str).lower()
            if "dpd_service" in err or "check" in err or "23514" in err:
                hand_pass = False
        verdict(
            "C3-begin-hand-dpd-null",
            "PASS" if hand_pass else "FAIL",
            {
                "http": code_h,
                "ok": body_h.get("ok") if isinstance(body_h, dict) else None,
                "error": body_h.get("error") if isinstance(body_h, dict) else body_h,
                "order": order_h,
                "setter": hand_begin.get("setter"),
            },
        )

        # carrier S2S begin
        code_c, body_c = rpc_begin(
            buyer_jwt,
            p_carrier,
            "carrier",
            {
                "shipping_modality": "shop_to_shop",
                "delivery_point_ref": PUDO_QA,
                "delivery_point_label": f"{TAG} pudo",
                "delivery_point_provider": "dpd_pickup",
            },
        )
        carrier_begin: dict[str, Any] = {"http": code_c, "body": body_c}
        if isinstance(body_c, dict) and body_c.get("ok") and body_c.get("order_ids"):
            oid = body_c["order_ids"][0]
            created_orders.append(str(oid))
            aid_c = body_c.get("checkout_attempt_id") or body_c.get("attempt_id")
            if aid_c:
                created_attempts.append(str(aid_c))
            cur.execute(
                """
                select id::text, status, shipping_method, shipping_modality,
                       dpd_service, shipping_cents_charged, delivery_point_ref
                from public.orders where id=%s::uuid
                """,
                (oid,),
            )
            carrier_begin["order"] = dict(cur.fetchone() or {})
            if aid_c:
                cur.execute(
                    """
                    select id::text, status, shipping_cents, shipping_method,
                           delivery_point_ref
                    from public.commerce_checkout_attempts where id=%s::uuid
                    """,
                    (aid_c,),
                )
                carrier_begin["attempt"] = dict(cur.fetchone() or {})
        dump("03_begin_carrier_s2s.json", carrier_begin)
        order_c = carrier_begin.get("order") or {}
        try:
            carrier_cents = int(order_c.get("shipping_cents_charged"))
        except (TypeError, ValueError):
            carrier_cents = 0
        carrier_pass = (
            code_c < 300
            and isinstance(body_c, dict)
            and body_c.get("ok") is True
            and order_c.get("dpd_service") in ("shop_to_shop", "shop_to_home")
            and order_c.get("shipping_modality") in ("shop_to_shop", "shop_to_home")
            and carrier_cents > 0
            and order_c.get("delivery_point_ref") == PUDO_QA
        )
        verdict(
            "C3-begin-carrier-s2s",
            "PASS" if carrier_pass else "FAIL",
            {
                "http": code_c,
                "ok": body_c.get("ok") if isinstance(body_c, dict) else None,
                "error": body_c.get("error") if isinstance(body_c, dict) else body_c,
                "order": order_c,
            },
        )

        # carrier S2S without PUDO must fail
        p_nopudo = str(uuid.uuid4())
        z.as_postgres(cur)
        cur.execute(
            """
            insert into public.products (
              id, title, price, seller_id, quantity, is_draft, is_sold,
              shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
            ) values (
              %s::uuid, %s, 6.00, %s::uuid, 2, false, false,
              1.0, '0_3', true, %s
            )
            """,
            (p_nopudo, f"{TAG} begin no pudo", seller_id, TAG),
        )
        created_products.append(p_nopudo)
        code_np, body_np = rpc_begin(
            buyer_jwt,
            p_nopudo,
            "pickup",
            {"shipping_modality": "shop_to_shop"},
        )
        dump(
            "03_begin_pickup_no_pudo.json",
            {"http": code_np, "body": body_np},
        )
        np_ok = isinstance(body_np, dict) and body_np.get("ok") is not True
        err_blob = json.dumps(body_np, default=str).lower()
        np_msg = "pickup_point" in err_blob or "shipping_quote_failed" in err_blob
        verdict(
            "C3-begin-pickup-no-pudo",
            "PASS" if np_ok and np_msg else ("PASS_COM_AVISO" if np_ok else "FAIL"),
            {"http": code_np, "body": body_np},
        )

        # ------------------------------------------------------------------ 4) conjuntos / bundles até pay se possível
        bundle_ev: dict[str, Any] = {}
        z.as_postgres(cur)
        pb1 = str(uuid.uuid4())
        pb2 = str(uuid.uuid4())
        for pid, title, price in (
            (pb1, f"{TAG} bundle A", 4.00),
            (pb2, f"{TAG} bundle B", 5.00),
        ):
            cur.execute(
                """
                insert into public.products (
                  id, title, price, seller_id, quantity, is_draft, is_sold,
                  shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
                ) values (
                  %s::uuid, %s, %s, %s::uuid, 2, false, false,
                  1.0, '0_3', true, %s
                )
                """,
                (pid, title, price, seller_id, TAG),
            )
            created_products.append(pid)

        # buyer creates bundle via REST (guard coerce)
        bid = str(uuid.uuid4())
        code_bi, body_bi = z.http(
            "POST",
            f"{url}/rest/v1/product_bundles",
            {
                "apikey": anon,
                "Authorization": f"Bearer {buyer_jwt}",
                "Content-Type": "application/json",
                "Prefer": "return=representation",
            },
            {
                "id": bid,
                "buyer_id": buyer_id,
                "seller_id": seller_id,
                "product_ids": [pb1, pb2],
                "status": "pending",
                "total_eur": 1.00,  # hostile — must be coerced from catalog
                "subtotal_eur": 1.00,
                "discount_pct": 0,
            },
        )
        bundle_ev["insert"] = {"http": code_bi, "body": body_bi}
        if code_bi < 300:
            created_bundles.append(bid)
            cur.execute(
                """
                select id::text, status, total_eur, subtotal_eur, discount_eur,
                       articles_cents, grand_total_cents, quote_fingerprint
                from public.product_bundles where id=%s::uuid
                """,
                (bid,),
            )
            bundle_ev["row_after_insert"] = dict(cur.fetchone() or {})
            row = bundle_ev["row_after_insert"]
            coerce_ok = (
                float(row.get("subtotal_eur") or 0) == 9.0
                and float(row.get("total_eur") or 0) == 9.0
            )
            # PROD identity args: p_bundle_id, p_weight_kg, p_weight_band,
            # p_shipping_modality, p_shipping_method, p_delivery_point_ref
            # Nota: mig 93400 remapeia modality fora de S2S/S2H → shop_to_shop;
            # hand literal não é modalidade de quote de conjunto neste RPC.
            code_q, body_q = z.http(
                "POST",
                f"{url}/rest/v1/rpc/batata_bundle_seller_confirm_quote",
                {
                    "apikey": anon,
                    "Authorization": f"Bearer {seller_jwt}",
                    "Content-Type": "application/json",
                },
                {
                    "p_bundle_id": bid,
                    "p_weight_kg": 2.0,
                    "p_weight_band": "0_3",
                    "p_shipping_modality": "shop_to_shop",
                    "p_shipping_method": "dpd_pickup",
                    "p_delivery_point_ref": PUDO_QA,
                },
            )
            bundle_ev["confirm_quote"] = {"http": code_q, "body": body_q}
            cur.execute(
                """
                select status, articles_cents, shipping_cents, protection_cents,
                       grand_total_cents, quote_fingerprint, pay_expires_at::text
                from public.product_bundles where id=%s::uuid
                """,
                (bid,),
            )
            bundle_ev["row_after_quote"] = dict(cur.fetchone() or {})
            quoted = bundle_ev["row_after_quote"]
            rpc_ok = (
                code_q < 300
                and isinstance(body_q, dict)
                and body_q.get("ok") is True
                and int(body_q.get("articles_cents") or 0) == 900
                and int(body_q.get("shipping_cents") or 0) > 0
            )
            try:
                art_db = (
                    int(quoted.get("articles_cents"))
                    if quoted.get("articles_cents") is not None
                    else None
                )
            except (TypeError, ValueError):
                art_db = None
            try:
                ship_db = (
                    int(quoted.get("shipping_cents"))
                    if quoted.get("shipping_cents") is not None
                    else None
                )
            except (TypeError, ValueError):
                ship_db = None
            persist_ok = art_db == 900 and ship_db is not None and ship_db > 0
            bundle_ev["quote_rpc_ok"] = rpc_ok
            bundle_ev["quote_persist_ok"] = persist_ok
            bundle_ev["finding_cents_wiped"] = rpc_ok and not persist_ok

            # Pay path alinhado ao app: begin + CPI com order_id/buyer_id
            # (CPI exige buyer_id+order_id; bundle_id sozinho → Missing payment metadata)
            pay_ev: dict[str, Any] = {}
            if persist_ok:
                code_b, body_b = rpc_begin(
                    buyer_jwt,
                    pb1,
                    "carrier",
                    {
                        "shipping_modality": "shop_to_shop",
                        "delivery_point_ref": PUDO_QA,
                        "bundle_id": bid,
                    },
                )
                pay_ev["begin"] = {"http": code_b, "body": body_b}
                if isinstance(body_b, dict) and body_b.get("ok") and body_b.get("order_ids"):
                    oid_pay = body_b["order_ids"][0]
                    created_orders.append(str(oid_pay))
                    aid_pay = body_b.get("checkout_attempt_id")
                    if aid_pay:
                        created_attempts.append(str(aid_pay))
                    code_pay, body_pay = z.http(
                        "POST",
                        f"{url}/functions/v1/create-payment-intent",
                        {
                            "apikey": anon,
                            "Authorization": f"Bearer {buyer_jwt}",
                            "Content-Type": "application/json",
                        },
                        {
                            "buyer_id": buyer_id,
                            "seller_id": seller_id,
                            "order_id": oid_pay,
                            "product_id": pb1,
                            "amount": body_b.get("total_cents"),
                            "currency": "eur",
                            "shipping_method": "carrier",
                            "bundle_id": bid,
                            "checkout_attempt_id": aid_pay,
                        },
                    )
                    pay_ev["cpi"] = {
                        "http": code_pay,
                        "error": (
                            body_pay.get("error") or body_pay.get("message")
                            if isinstance(body_pay, dict)
                            else str(body_pay)[:300]
                        ),
                        "has_client_secret": bool(
                            isinstance(body_pay, dict)
                            and (
                                body_pay.get("clientSecret")
                                or body_pay.get("client_secret")
                            )
                        ),
                    }
            else:
                # prova negativa: CPI sem order_id
                code_pay, body_pay = z.http(
                    "POST",
                    f"{url}/functions/v1/create-payment-intent",
                    {
                        "apikey": anon,
                        "Authorization": f"Bearer {buyer_jwt}",
                        "Content-Type": "application/json",
                    },
                    {
                        "buyer_id": buyer_id,
                        "bundle_id": bid,
                        "amount": 1324,
                        "currency": "eur",
                    },
                )
                pay_ev["cpi_bundle_only"] = {
                    "http": code_pay,
                    "error": (
                        body_pay.get("error") or body_pay.get("message")
                        if isinstance(body_pay, dict)
                        else str(body_pay)[:300]
                    ),
                    "note": "esperado: Missing payment metadata sem order_id",
                }
            bundle_ev["pay"] = pay_ev
            dump("04_bundle_conjunto.json", bundle_ev)
            if coerce_ok and rpc_ok and persist_ok and pay_ev.get("cpi", {}).get(
                "has_client_secret"
            ):
                verdict(
                    "C4-conjunto-ate-pay",
                    "PASS",
                    {
                        "coerce_ok": coerce_ok,
                        "rpc_ok": rpc_ok,
                        "persist_ok": persist_ok,
                        "pay": pay_ev,
                    },
                )
            elif coerce_ok and rpc_ok and not persist_ok:
                verdict(
                    "C4-conjunto-ate-pay",
                    "FAIL",
                    {
                        "coerce_ok": coerce_ok,
                        "rpc_ok": rpc_ok,
                        "persist_ok": persist_ok,
                        "finding": "confirm_quote devolve cents no JSON mas BD fica articles_cents/shipping_cents NULL (guard wipe sem GUC internal)",
                        "rpc_body": body_q if isinstance(body_q, dict) else body_q,
                        "row": quoted,
                        "pay": pay_ev,
                    },
                )
            elif coerce_ok and rpc_ok and persist_ok:
                verdict(
                    "C4-conjunto-ate-pay",
                    "PASS_COM_AVISO",
                    {
                        "coerce_ok": coerce_ok,
                        "persist_ok": persist_ok,
                        "pay": pay_ev,
                        "note": "quote persistido; CPI sem client_secret",
                    },
                )
            else:
                verdict(
                    "C4-conjunto-ate-pay",
                    "FAIL",
                    {
                        "coerce_ok": coerce_ok,
                        "rpc_ok": rpc_ok,
                        "persist_ok": persist_ok,
                        "quote": bundle_ev.get("confirm_quote"),
                        "row": quoted,
                    },
                )
        else:
            dump("04_bundle_conjunto.json", bundle_ev)
            verdict(
                "C4-conjunto-ate-pay",
                "FAIL",
                {"insert_http": code_bi, "body": body_bi},
            )

        # ------------------------------------------------------------------ 5) stock holds / expire / race qty=1
        stock_ev: dict[str, Any] = {}
        z.as_postgres(cur)
        p_stock = str(uuid.uuid4())
        cur.execute(
            """
            insert into public.products (
              id, title, price, seller_id, quantity, is_draft, is_sold,
              shipping_weight_kg, shipping_weight_band, list_on_marketplace, description
            ) values (
              %s::uuid, %s, 5.50, %s::uuid, 1, false, false,
              1.0, '0_3', true, %s
            )
            """,
            (p_stock, f"{TAG} stock qty1", seller_id, TAG),
        )
        created_products.append(p_stock)

        code_s1, body_s1 = rpc_begin(
            buyer_jwt,
            p_stock,
            "hand",
            {"shipping_modality": "hand"},
            qty=1,
            idem=f"{TAG}-stock-a-{uuid.uuid4()}",
        )
        stock_ev["begin1"] = {"http": code_s1, "body": body_s1}
        attempt1 = None
        if isinstance(body_s1, dict) and body_s1.get("ok"):
            if body_s1.get("order_ids"):
                created_orders.append(str(body_s1["order_ids"][0]))
            attempt1 = body_s1.get("checkout_attempt_id") or body_s1.get("attempt_id")
            if attempt1:
                created_attempts.append(str(attempt1))
            # discover hold columns once
            cur.execute(
                """
                select column_name from information_schema.columns
                where table_schema='public' and table_name='commerce_checkout_holds'
                """
            )
            hold_cols = {r["column_name"] for r in cur.fetchall()}
            stock_ev["hold_columns"] = sorted(hold_cols)
            if attempt1 and "attempt_id" in hold_cols:
                cur.execute(
                    """
                    select id::text, status, quantity, product_id::text, attempt_id::text
                    from public.commerce_checkout_holds
                    where attempt_id=%s::uuid
                    """,
                    (attempt1,),
                )
                stock_ev["holds_after_begin1"] = [dict(r) for r in cur.fetchall()]
            elif attempt1:
                cur.execute(
                    """
                    select id::text, status, quantity, product_id::text
                    from public.commerce_checkout_holds
                    where product_id=%s::uuid and status='active'
                    """,
                    (p_stock,),
                )
                stock_ev["holds_after_begin1"] = [dict(r) for r in cur.fetchall()]
            cur.execute(
                """
                select public.batata_product_checkout_available(
                  %s::uuid, %s::uuid, 1, null::uuid[]
                ) as j
                """,
                (p_stock, buyer_id),
            )
            stock_ev["available_after_hold"] = cur.fetchone()["j"]

        # race: second begin same qty=1
        code_s2, body_s2 = rpc_begin(
            buyer_jwt,
            p_stock,
            "hand",
            {"shipping_modality": "hand"},
            qty=1,
            idem=f"{TAG}-stock-b-{uuid.uuid4()}",
        )
        stock_ev["begin2_race"] = {"http": code_s2, "body": body_s2}
        if isinstance(body_s2, dict) and body_s2.get("ok") and body_s2.get("order_ids"):
            created_orders.append(str(body_s2["order_ids"][0]))
            aid2 = body_s2.get("checkout_attempt_id") or body_s2.get("attempt_id")
            if aid2:
                created_attempts.append(str(aid2))

        race_blocked = isinstance(body_s2, dict) and body_s2.get("ok") is not True

        # expire holds: force attempt past expires_at without stripe evidence
        if attempt1:
            z.as_postgres(cur)
            cur.execute(
                """
                update public.commerce_checkout_attempts
                set expires_at = timezone('utc', now()) - interval '2 minutes',
                    status = 'payment_processing',
                    stripe_checkout_session_id = null,
                    stripe_payment_intent_id = null
                where id=%s::uuid
                """,
                (attempt1,),
            )
            cur.execute(
                """
                update public.orders
                set stripe_checkout_session_id = null,
                    stripe_payment_intent_id = null
                where checkout_attempt_id=%s::uuid
                """,
                (attempt1,),
            )
            cur.execute(
                "select public.batata_expire_stale_commerce_checkouts(50) as j"
            )
            stock_ev["expire_result"] = cur.fetchone()["j"]
            cur.execute(
                """
                select status, released_at is not null as released
                from public.commerce_checkout_holds where attempt_id=%s::uuid
                """,
                (attempt1,),
            )
            stock_ev["holds_after_expire"] = [dict(r) for r in cur.fetchall()]
            # also by product if empty
            if not stock_ev["holds_after_expire"]:
                cur.execute(
                    """
                    select status, released_at is not null as released
                    from public.commerce_checkout_holds
                    where product_id=%s::uuid
                    order by created_at desc nulls last limit 5
                    """,
                    (p_stock,),
                )
                stock_ev["holds_after_expire"] = [dict(r) for r in cur.fetchall()]
            cur.execute(
                """
                select status from public.commerce_checkout_attempts where id=%s::uuid
                """,
                (attempt1,),
            )
            stock_ev["attempt_after_expire"] = dict(cur.fetchone() or {})
            cur.execute(
                """
                select public.batata_product_checkout_available(
                  %s::uuid, %s::uuid, 1, null::uuid[]
                ) as j
                """,
                (p_stock, buyer_id),
            )
            stock_ev["available_after_expire"] = cur.fetchone()["j"]

        dump("05_stock_holds_expire_race.json", stock_ev)
        avail = stock_ev.get("available_after_hold") or {}
        hold_ok = (
            bool(stock_ev.get("holds_after_begin1"))
            or (
                isinstance(avail, dict)
                and int(avail.get("held") or 0) >= 1
                and int(avail.get("available") or 0) == 0
            )
        )
        expire_holds = stock_ev.get("holds_after_expire") or []
        attempt_to = stock_ev.get("attempt_after_expire", {}).get("status") == "timed_out"
        holds_released = (
            all(h.get("status") == "released" for h in expire_holds)
            if expire_holds
            else False
        )
        avail_after = stock_ev.get("available_after_expire") or {}
        stock_freed = (
            isinstance(avail_after, dict)
            and int(avail_after.get("held") or 0) == 0
            and int(avail_after.get("available") or 0) >= 1
        )
        expire_ok = bool(attempt1) and attempt_to and (holds_released or stock_freed)
        begin1_ok = isinstance(body_s1, dict) and body_s1.get("ok") is True
        if begin1_ok and hold_ok and expire_ok and race_blocked:
            verdict(
                "C5-stock-holds-expire-race",
                "PASS",
                {
                    "hold_ok": hold_ok,
                    "expire_ok": expire_ok,
                    "race_blocked": race_blocked,
                    "available": stock_ev.get("available_after_hold"),
                    "available_after_expire": stock_ev.get("available_after_expire"),
                },
            )
        elif begin1_ok and hold_ok and race_blocked:
            verdict(
                "C5-stock-holds-expire-race",
                "PASS_COM_AVISO",
                {
                    "hold_ok": hold_ok,
                    "expire_ok": expire_ok,
                    "race_blocked": race_blocked,
                    "expire": stock_ev.get("expire_result"),
                    "attempt": stock_ev.get("attempt_after_expire"),
                    "note": "hold+race OK; expire parcial ou holds sem row visível",
                },
            )
        else:
            verdict(
                "C5-stock-holds-expire-race",
                "FAIL",
                {
                    "begin1_ok": begin1_ok,
                    "hold_ok": hold_ok,
                    "expire_ok": expire_ok,
                    "race_blocked": race_blocked,
                    "expire": stock_ev.get("expire_result"),
                    "attempt": stock_ev.get("attempt_after_expire"),
                    "available": stock_ev.get("available_after_hold"),
                },
            )

        # ------------------------------------------------------------------ 6) payment_processing zombies readonly
        zom: dict[str, Any] = {}
        cur.execute(
            """
            select a.id::text, a.status, a.expires_at::text,
                   a.stripe_checkout_session_id, a.stripe_payment_intent_id,
                   (
                     select count(*) from public.commerce_checkout_holds h
                     where h.attempt_id=a.id and h.status='active'
                   ) as active_holds,
                   (
                     select count(*) from public.orders o
                     where o.checkout_attempt_id=a.id
                       and lower(trim(coalesce(o.status,''))) in (
                         'reserva_pendente','pendente','aguarda_pagamento',
                         'aguarda_confirmacao','reservado'
                       )
                   ) as open_orders
            from public.commerce_checkout_attempts a
            where lower(trim(coalesce(a.status,''))) = 'payment_processing'
              and a.expires_at < timezone('utc', now())
            order by a.expires_at asc
            limit 40
            """
        )
        zombies = [dict(r) for r in cur.fetchall()]
        zom["stale_payment_processing"] = zombies
        zom["count"] = len(zombies)
        # with holds still active = zombie risk
        zom["with_active_holds"] = [z for z in zombies if int(z.get("active_holds") or 0) > 0]
        dump("06_payment_processing_zombies_ro.json", zom)
        # readonly observation — PASS if query works; WARN if zombies with holds
        if zom["with_active_holds"]:
            verdict(
                "C6-zombies-ro",
                "PASS_COM_AVISO",
                {
                    "stale_pp": zom["count"],
                    "with_active_holds": len(zom["with_active_holds"]),
                    "sample": zom["with_active_holds"][:5],
                    "note": "readonly: expires com hold activo ainda presente",
                },
            )
        else:
            verdict(
                "C6-zombies-ro",
                "PASS",
                {
                    "stale_pp": zom["count"],
                    "with_active_holds": 0,
                    "note": "sem holds activos em payment_processing expirado (amostra 40)",
                },
            )

        # ------------------------------------------------------------------ 7) DPD QA quote only — sem create comercial
        dpd_ev: dict[str, Any] = {}
        # SQL quote table
        cur.execute(
            """
            select public.batata_dpd_quote_shipping('shop_to_shop', 1.5, '0_3', false) as s2s,
                   public.batata_dpd_quote_shipping('shop_to_home', 1.5, '0_3', false) as s2h
            """
        )
        dpd_ev["sql_quote"] = dict(cur.fetchone() or {})
        # edge pudo-list (read-only) if available
        code_pudo, body_pudo = z.http(
            "POST",
            f"{url}/functions/v1/dpd-pudo-list",
            {
                "apikey": anon,
                "Authorization": f"Bearer {buyer_jwt}",
                "Content-Type": "application/json",
            },
            {"zip_code": "1000-001", "city": "Lisboa"},
        )
        dpd_ev["pudo_list"] = {
            "http": code_pudo,
            "ok": body_pudo.get("ok") if isinstance(body_pudo, dict) else None,
            "n": (
                len(body_pudo.get("pudos") or body_pudo.get("points") or [])
                if isinstance(body_pudo, dict)
                else None
            ),
            "error": (
                body_pudo.get("error") or body_pudo.get("message")
                if isinstance(body_pudo, dict)
                else str(body_pudo)[:200]
            ),
        }
        # explicitly do NOT call dpd-expedition / dpd-qa-rui-create
        dpd_ev["commercial_create_invoked"] = False
        dump("07_dpd_qa_quote_only.json", dpd_ev)
        s2s_q = dpd_ev["sql_quote"].get("s2s") or {}
        s2h_q = dpd_ev["sql_quote"].get("s2h") or {}
        dpd_ok = (
            isinstance(s2s_q, dict)
            and s2s_q.get("ok") is True
            and isinstance(s2h_q, dict)
            and s2h_q.get("ok") is True
            and dpd_ev["commercial_create_invoked"] is False
        )
        verdict(
            "C7-dpd-quote-only",
            "PASS" if dpd_ok else "FAIL",
            {
                "s2s": s2s_q,
                "s2h": s2h_q,
                "pudo_http": code_pudo,
                "commercial_create": False,
            },
        )

    except Exception as e:
        verdict("FATAL", "FAIL", {"error": str(e), "tb": traceback.format_exc()[-1500:]})
    finally:
        # ------------------------------------------------------------------ cleanup TAG
        cleanup: dict[str, Any] = {"tag": TAG}
        try:
            z.as_postgres(cur)
            if created_attempts:
                cur.execute(
                    """
                    update public.commerce_checkout_holds
                    set status='released', released_at=timezone('utc', now())
                    where attempt_id = any(%s::uuid[]) and status='active'
                    """,
                    (created_attempts,),
                )
                cur.execute(
                    """
                    update public.commerce_checkout_attempts
                    set status='timed_out', updated_at=timezone('utc', now())
                    where id = any(%s::uuid[])
                      and status is distinct from 'payment_succeeded'
                    """,
                    (created_attempts,),
                )
            if created_orders:
                cur.execute(
                    """
                    update public.orders
                    set status='cancelado'
                    where id = any(%s::uuid[])
                      and lower(trim(coalesce(status,''))) not in
                        ('pago','enviado','concluido','entregue','cancelado')
                    """,
                    (created_orders,),
                )
            # also by TAG description / title
            cur.execute(
                """
                update public.orders o
                set status='cancelado'
                from public.products p
                where o.product_id = p.id
                  and p.description = %s
                  and lower(trim(coalesce(o.status,''))) not in
                    ('pago','enviado','concluido','entregue','cancelado')
                """,
                (TAG,),
            )
            if created_bundles:
                cur.execute(
                    """
                    update public.product_bundles
                    set status='cancelled'
                    where id = any(%s::uuid[])
                    """,
                    (created_bundles,),
                )
            cur.execute(
                """
                update public.product_bundles
                set status='cancelled'
                where status in ('pending','quoted','awaiting_payment')
                  and (
                    id = any(%s::uuid[])
                    or exists (
                      select 1 from public.products p
                      where p.id = any(product_ids) and p.description = %s
                    )
                  )
                """,
                (created_bundles or ["00000000-0000-0000-0000-000000000000"], TAG),
            )
            cur.execute(
                """
                update public.products
                set list_on_marketplace=false, is_draft=true, is_sold=true
                where description = %s or title like %s
                """,
                (TAG, f"{TAG}%"),
            )
            # release leftover holds by product tag
            cur.execute(
                """
                update public.commerce_checkout_holds h
                set status='released', released_at=timezone('utc', now())
                from public.products p
                where h.product_id = p.id
                  and p.description = %s
                  and h.status='active'
                """,
                (TAG,),
            )
            cleanup["products"] = created_products
            cleanup["orders"] = created_orders
            cleanup["attempts"] = created_attempts
            cleanup["bundles"] = created_bundles
            cleanup["ok"] = True
        except Exception as e:
            cleanup["ok"] = False
            cleanup["error"] = str(e)
        dump("99_cleanup.json", cleanup)
        try:
            conn.close()
        except Exception:
            pass

    # write matriz + relatório skeleton data
    dump("00_matriz_rows.json", matriz)
    provas["matriz"] = matriz
    dump("00_run_summary.json", provas)

    # CSV
    csv_lines = ["id,status,summary"]
    for r in matriz:
        summary = json.dumps(r.get("detail"), default=str).replace('"', "'")[:200]
        csv_lines.append(f'{r["id"]},{r["status"]},"{summary}"')
    (OUT / "MATRIZ.csv").write_text("\n".join(csv_lines) + "\n", encoding="utf-8")

    fails = [r for r in matriz if r["status"] == "FAIL"]
    warns = [r for r in matriz if r["status"] == "PASS_COM_AVISO"]
    passes = [r for r in matriz if r["status"] == "PASS"]
    return 0 if not fails else 1


if __name__ == "__main__":
    raise SystemExit(main())
