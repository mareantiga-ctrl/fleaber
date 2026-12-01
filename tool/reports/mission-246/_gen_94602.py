from pathlib import Path
import re

rev_src = Path(
    "supabase/migrations/20261112091300_c1_mission_revalidate_delivery_parity_batata.sql"
).read_text(encoding="utf-8")
m = re.search(
    r"CREATE OR REPLACE FUNCTION public\.batata_commerce_checkout_revalidate\(.*?\$function\$;?",
    rev_src,
    re.I | re.S,
)
assert m, "revalidate not found"
rev = m.group(0).replace("\r\n", "\n")
if not rev.rstrip().endswith(";"):
    rev = rev.rstrip() + ";"
pat = re.compile(
    r"begin\s+v_ship_cents := public\.batata_commerce_quote_shipping_cents\(\s*"
    r"p_shipping_method, p_lines, coalesce\(p_delivery, '\{\}'::jsonb\)\s*"
    r"\);\s*exception when others then\s*"
    r"return jsonb_build_object\(\s*"
    r"'ok', false,\s*"
    r"'error', 'invalid_shipping_method',\s*"
    r"'message', sqlerrm\s*"
    r"\);\s*end;",
    re.I | re.S,
)
new = """begin
    v_ship_cents := public.batata_commerce_quote_shipping_cents(
      p_shipping_method, p_lines, coalesce(p_delivery, '{}'::jsonb)
    );
  exception when others then
    -- ZIP246/C10-F245-01: map SQLERRM to real error codes
    return jsonb_build_object(
      'ok', false,
      'error', case
        when SQLERRM ilike '%pickup_point%' then 'pickup_point_required'
        when SQLERRM ilike '%weight_required%' then 'weight_required'
        when SQLERRM ilike '%modality_method_mismatch%' then 'modality_method_mismatch'
        when SQLERRM ilike '%missing_modality%' then 'missing_modality'
        when SQLERRM ilike '%invalid_shipping_method%' then 'invalid_shipping_method'
        else 'shipping_quote_failed'
      end,
      'message', left(SQLERRM, 180)
    );
  end;"""
rev2, n = pat.subn(new, rev, count=1)
if n != 1:
    raise SystemExit(f"revalidate block not found n={n}")
begin = Path("supabase/migrations/_tmp_begin_246.sql").read_text(encoding="utf-8")
hdr = """-- C1 ZIP 246 / C10 F245-01
-- Root: begin called revalidate WITHOUT p_delivery → pickup quote fails;
-- revalidate mapped ALL quote failures to invalid_shipping_method.
-- Fix: forward p_delivery; map real error codes.

"""
out = Path(
    "supabase/migrations/20261113094602_c1_246_begin_delivery_revalidate_batata.sql"
)
out.write_text(
    hdr + rev2 + "\n\n" + begin + "\n\nnotify pgrst, 'reload schema';\n",
    encoding="utf-8",
)
print("wrote", out, "bytes", out.stat().st_size)
