#!/usr/bin/env python3
"""AD-311-03: seed marketplace product under temporarily no-handle QA seller (no PII)."""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(
    0, r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-311\A1\_scripts"
)
from cred_pg import connect, q  # noqa: E402

PROVAS = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-311\A3\provas")
EVID = Path(r"C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\311-work\a3-evidence")
SELLER = "838c3a00-c55a-4bb8-9256-07dec4ac9626"  # qa276-vendedor1 (trade-capable)
TITLE = "AD31103-NOHANDLE-SEED"
REF = "AD31103-NH-001"
IMG = "https://bpmpkzwnrbmuqnhgdscf.supabase.co/storage/v1/object/public/product-images/placeholder-qa.jpg"


def main() -> None:
    PROVAS.mkdir(parents=True, exist_ok=True)
    EVID.mkdir(parents=True, exist_ok=True)
    conn = connect(read_only=False)
    cur = conn.cursor()

    before = q(
        conn,
        """
        select id::text, handle, coalesce(hub_published,false) as hub_published,
               public.batata_profile_public_slug(handle, handle_suggested, id) as slug
        from profiles where id=%s::uuid
        """,
        (SELLER,),
    )
    if not before:
        raise SystemExit("seller missing")
    snap = before[0]
    orig_handle = snap["handle"]
    orig_hub = bool(snap["hub_published"])

    # Clear handle (requires batata.handle_rpc). Use one txn so local GUC applies.
    conn.autocommit = False
    cur.execute("select set_config('batata.handle_rpc', '1', true)")
    cur.execute(
        """
        update profiles
        set hub_published = false,
            handle = null,
            handle_suggested = null
        where id = %s::uuid
        """,
        (SELLER,),
    )
    conn.commit()
    conn.autocommit = True

    after_clear = q(
        conn,
        """
        select id::text,
               nullif(trim(coalesce(handle,'')),'') as handle,
               coalesce(hub_published,false) as hub_published,
               public.batata_profile_public_slug(handle, handle_suggested, id) as slug
        from profiles where id=%s::uuid
        """,
        (SELLER,),
    )[0]

    # Idempotent: reuse prior seed product if present
    existing = q(
        conn,
        """
        select id::text from products
        where seller_id=%s::uuid and ref_code=%s
        limit 1
        """,
        (SELLER, REF),
    )
    if existing:
        product_id = existing[0]["id"]
        cur.execute(
            """
            update products set
              title=%s, price=2.50, list_on_marketplace=true, is_draft=false,
              is_sold=false, quantity=1, state='Bom', category='Outros',
              image_urls=array[%s]::text[], available_for_live=false
            where id=%s::uuid
            """,
            (TITLE, IMG, product_id),
        )
    else:
        rows = q(
            conn,
            """
            insert into products (
              seller_id, title, price, ref_code, category, state, image_urls,
              list_on_marketplace, available_for_live, is_sold, quantity, is_draft
            ) values (
              %s::uuid, %s, 2.50, %s, 'Outros', 'Bom', array[%s]::text[],
              true, false, false, 1, false
            )
            returning id::text
            """,
            (SELLER, TITLE, REF, IMG),
        )
        product_id = rows[0]["id"]

    catalog = q(
        conn,
        """
        select id::text, seller_id::text, seller_handle, title, price, is_sold
        from hub_products_public where id=%s::uuid
        """,
        (product_id,),
    )
    slug = after_clear["slug"]
    resolve = q(conn, "select public.batata_resolve_handle(%s) as j", (slug,))[0]["j"]
    # ensure slug has no PII markers from full_name
    pii_check = q(
        conn,
        """
        select
          public.batata_profile_public_slug(null, null, %s::uuid) as u_slug,
          (public.batata_profile_public_slug(handle, handle_suggested, id)
             = public.batata_profile_public_slug(null, null, id)) as slug_is_uid_fallback
        from profiles where id=%s::uuid
        """,
        (SELLER, SELLER),
    )[0]

    # sellers with empty handle that now have catalog
    no_handle_catalog = q(
        conn,
        """
        select count(*)::int as n
        from profiles p
        where (p.handle is null or btrim(p.handle)='')
          and exists (select 1 from hub_products_public hp where hp.seller_id=p.id)
        """,
    )[0]["n"]

    proof = {
        "when_utc": datetime.now(timezone.utc).isoformat(),
        "when_lisbon": datetime.now().astimezone().strftime("%Y-%m-%d %H:%M Europe/Lisbon"),
        "track": "AD-311-03",
        "seller_id": SELLER,
        "orig_handle": orig_handle,
        "orig_hub_published": orig_hub,
        "after_clear": after_clear,
        "product_id": product_id,
        "title": TITLE,
        "ref_code": REF,
        "catalog_row": catalog[0] if catalog else None,
        "resolve": resolve,
        "pii_check": pii_check,
        "seller_profiles_no_handle_with_catalog": no_handle_catalog,
        "hub_urls": {
            "profile": f"https://fleaber.pt/fleahub/#/{slug}",
            "product_hash": f"https://fleaber.pt/fleahub/#/product/{product_id}",
            "product_path": f"https://fleaber.pt/fleahub/product/{product_id}",
        },
        "restore_pending": True,
        "verdict": "PASS"
        if (
            catalog
            and catalog[0]["seller_handle"] == slug
            and resolve.get("found") is True
            and resolve.get("hub_published") is False
            and after_clear["handle"] is None
            and pii_check["slug_is_uid_fallback"]
        )
        else "FAIL",
        "policy": "NO-GO · Stripe TEST · no PII in slug · FIXED≠C3 PASS",
    }

    out1 = PROVAS / "A3_311_AD31103_NO_HANDLE.json"
    out2 = EVID / "A3_311_AD31103_NO_HANDLE.json"
    text = json.dumps(proof, indent=2, ensure_ascii=False, default=str)
    out1.write_text(text, encoding="utf-8")
    out2.write_text(text, encoding="utf-8")
    print(text)
    conn.close()


if __name__ == "__main__":
    main()
