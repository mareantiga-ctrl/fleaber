-- Mission 266 — ACTIVATE live_bag editable shipping quotes in PROD.
-- Owner GO: mission 266 (pré-lançamento; Stripe TEST only; no LIVE/DNS/DPD).
-- Claim + CPI path already wired (265). This turns the runtime gate ON.

insert into public.fleaber_feature_flags (key, enabled, note, updated_at)
values (
  'live_bag_editable_shipping_quote',
  true,
  '266 — ON: conjuntos editáveis + claim no checkout real (Stripe TEST)',
  now()
)
on conflict (key) do update
set enabled = true,
    note = excluded.note,
    updated_at = now();

-- Sanity: function must still read the flag.
comment on function public.batata_live_bag_quote_feature_on() is
  '266: returns fleaber_feature_flags.live_bag_editable_shipping_quote (ON in PROD).';
