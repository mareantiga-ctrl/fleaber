from pathlib import Path

rev = Path(
    "supabase/migrations/20261112091300_c1_mission_revalidate_delivery_parity_batata.sql"
).read_text(encoding="utf-8").replace("\r\n", "\n")
start = rev.index("CREATE OR REPLACE FUNCTION public.batata_commerce_checkout_revalidate")
# skip opening AS $function$
open_tag = rev.index("AS $function$", start) + len("AS $function$")
end = rev.index("$function$", open_tag) + len("$function$")
fn = rev[start:end] + ";"
needle = "'error', 'invalid_shipping_method'"
print("fn_len", len(fn), "has_needle", needle in fn)
assert needle in fn
repl = """'error', case
        when SQLERRM ilike '%pickup_point%' then 'pickup_point_required'
        when SQLERRM ilike '%weight_required%' then 'weight_required'
        when SQLERRM ilike '%modality_method_mismatch%' then 'modality_method_mismatch'
        when SQLERRM ilike '%missing_modality%' then 'missing_modality'
        when SQLERRM ilike '%invalid_shipping_method%' then 'invalid_shipping_method'
        else 'shipping_quote_failed'
      end"""
fn2 = fn.replace(needle, repl, 1)
fn2 = fn2.replace("'message', sqlerrm", "'message', left(SQLERRM, 180)", 1)
begin = Path("supabase/migrations/_tmp_begin_246.sql").read_text(encoding="utf-8")
hdr = (
    "-- C1 ZIP 246 / C10 F245-01\n"
    "-- begin forwards p_delivery to revalidate; revalidate maps real quote errors.\n\n"
)
out = Path(
    "supabase/migrations/20261113094602_c1_246_begin_delivery_revalidate_batata.sql"
)
out.write_text(
    hdr + fn2 + "\n\n" + begin + "\n\nnotify pgrst, 'reload schema';\n",
    encoding="utf-8",
)
print("wrote", out, out.stat().st_size)
