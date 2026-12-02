-- Fix quote to use weight_band column + over_10kg without LEAST cap.
create or replace function public.batata_dpd_quote_shipping(
  p_modality text,
  p_weight_kg numeric default null,
  p_band text default null,
  p_free_by_seller boolean default false
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v_kg numeric;
  v_band text;
  v_rates_live boolean;
  v_home_ok boolean;
  v_price numeric;
  v_legacy numeric := 3.49;
  v_mod text;
begin
  if p_free_by_seller then
    return jsonb_build_object('ok', true, 'price_eur', 0, 'free_by_seller', true, 'modality', p_modality);
  end if;
  select enabled into v_rates_live from public.fleaber_feature_flags where key = 'dpd_shipping_rates_live';
  v_rates_live := coalesce(v_rates_live, false);
  select enabled into v_home_ok from public.fleaber_feature_flags where key = 'dpd_home_charges_enabled';
  v_home_ok := coalesce(v_home_ok, false);
  v_mod := p_modality;
  if v_mod not in ('shop_to_shop', 'shop_to_home', 'carrier') then
    return jsonb_build_object('ok', false, 'error', 'invalid_modality');
  end if;
  if v_mod = 'carrier' then
    v_mod := 'shop_to_home';
  end if;
  v_kg := public.batata_dpd_effective_weight_kg(p_weight_kg, p_band);
  if v_kg is null then
    return jsonb_build_object('ok', false, 'error', 'weight_required', 'message', 'Indica peso ou escalão (máx. 10 kg).');
  end if;
  if v_kg > 10 then
    return jsonb_build_object('ok', false, 'error', 'over_10kg', 'message', 'Envio DPD indisponível acima de 10 kg por expedição.');
  end if;
  v_band := public.batata_dpd_weight_band(v_kg);
  if v_band = 'over_10' then
    return jsonb_build_object('ok', false, 'error', 'over_10kg');
  end if;
  if not v_rates_live then
    return jsonb_build_object(
      'ok', true, 'price_eur', v_legacy, 'legacy', true, 'rates_live', false,
      'modality', v_mod, 'weight_kg', v_kg, 'weight_band', v_band,
      'note', 'rates_live off — 3,49 €'
    );
  end if;
  if v_mod = 'shop_to_home' and not v_home_ok then
    return jsonb_build_object('ok', false, 'error', 'home_charges_disabled');
  end if;
  select price_eur into v_price
  from public.dpd_shipping_rates
  where modality = v_mod and weight_band = v_band and active = true
  limit 1;
  if v_price is null then
    return jsonb_build_object('ok', false, 'error', 'rate_missing');
  end if;
  return jsonb_build_object(
    'ok', true, 'price_eur', v_price, 'legacy', false, 'rates_live', true,
    'modality', v_mod, 'weight_kg', v_kg, 'weight_band', v_band
  );
end;
$fn$;

-- Persist status check expansion in migration history (already applied live).
alter table public.commerce_checkout_attempts
  drop constraint if exists commerce_checkout_attempts_status_check;
alter table public.commerce_checkout_attempts
  add constraint commerce_checkout_attempts_status_check
  check (status = any (array[
    'drafted','payment_started_valid','payment_processing','payment_succeeded',
    'payment_failed_technical','payment_abandoned','timed_out','ops_quarantined_orphan'
  ]));
