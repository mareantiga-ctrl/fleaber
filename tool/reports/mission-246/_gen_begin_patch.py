from pathlib import Path
import re

src = Path(
    "supabase/migrations/20261112094400_c1_244_quote_hand_modality_mismatch_batata.sql"
).read_text(encoding="utf-8")
m = re.search(
    r"create or replace function public\.batata_commerce_checkout_begin\(.*?\$function\$;",
    src,
    re.I | re.S,
)
assert m, "begin not found"
chunk = m.group(0)
# Patch both revalidate calls to pass p_delivery as 5th arg
# Pattern: revalidate(\n    p_lines, p_shipping_method, X, p_guest_token\n  )
patched = re.sub(
    r"batata_commerce_checkout_revalidate\(\s*"
    r"p_lines,\s*p_shipping_method,\s*([^,]+),\s*p_guest_token\s*\)",
    r"batata_commerce_checkout_revalidate(\n"
    r"    p_lines, p_shipping_method, \1, p_guest_token, p_delivery\n"
    r"  )",
    chunk,
)
assert patched != chunk, "no change"
assert patched.count("p_delivery") >= chunk.count("p_delivery") + 2
out = Path("supabase/migrations/_tmp_begin_246.sql")
out.write_text(patched + "\n", encoding="utf-8")
print("wrote", out, "len", len(patched))
print("delivery forwards", patched.count(", p_delivery"))
