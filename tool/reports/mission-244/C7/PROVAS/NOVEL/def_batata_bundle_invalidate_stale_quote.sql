CREATE OR REPLACE FUNCTION public.batata_bundle_invalidate_stale_quote(p_bundle_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_b public.product_bundles%rowtype;
  v_val jsonb;
  v_reason text;
begin
  select * into v_b from public.product_bundles where id = p_bundle_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_uid is not null
     and v_uid is distinct from v_b.buyer_id
     and v_uid is distinct from v_b.seller_id
     and not public.batata_notify_is_service_role() then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;

  v_val := public.batata_bundle_validate_quote(p_bundle_id);
  if coalesce((v_val->>'ok')::boolean, false) then
    return jsonb_build_object('ok', true, 'valid', true, 'bundle_id', p_bundle_id);
  end if;

  v_reason := coalesce(v_val->>'error', 'quote_invalid');
  if v_b.status = 'awaiting_payment' then
    update public.product_bundles set
      status = 'pending',
      quoted_at = null,
      articles_cents = null,
      shipping_cents = null,
      protection_cents = null,
      grand_total_cents = null,
      quote_fingerprint = null,
      quote_weight_kg = null,
      quote_weight_band = null,
      quote_shipping_method = null,
      quote_shipping_modality = null,
      quote_delivery_point_ref = null,
      pay_expires_at = null,
      checkout_attempt_id = null,
      quote_invalidated_at = timezone('utc', now()),
      quote_invalidation_reason = v_reason,
      seller_confirm_expires_at = timezone('utc', now()) + interval '48 hours',
      responded_at = null
    where id = p_bundle_id;

    begin
      perform public.batata_emit_user_notification_trusted(
        v_b.buyer_id, 'bundle_quote_invalidated',
        'Conjunto desatualizado',
        'Um artigo foi vendido ou o preço mudou. A vendedora tem de voltar a confirmar o conjunto.',
        v_b.chat_id, null, null, null,
        'bundle_quote_invalidated:' || p_bundle_id::text || ':' || v_reason
      );
      perform public.batata_emit_user_notification_trusted(
        v_b.seller_id, 'bundle_quote_invalidated',
        'Conjunto desatualizado',
        'A composição ou o preço mudou. Confirma de novo o peso e os portes.',
        v_b.chat_id, null, null, null,
        'bundle_quote_invalidated_seller:' || p_bundle_id::text || ':' || v_reason
      );
    exception when others then
      null;
    end;
  end if;

  return jsonb_build_object(
    'ok', true,
    'valid', false,
    'invalidated', (v_b.status = 'awaiting_payment'),
    'reason', v_reason,
    'validation', v_val
  );
end;
$function$
