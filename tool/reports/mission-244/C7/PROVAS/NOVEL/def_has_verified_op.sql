CREATE OR REPLACE FUNCTION public.batata_stripe_has_verified_op(p_op_kind text, p_stripe_object_id text, p_order_id uuid DEFAULT NULL::uuid, p_tip_id uuid DEFAULT NULL::uuid, p_amount_cents integer DEFAULT NULL::integer, p_payout_key text DEFAULT NULL::text, p_attempt_id uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_obj text := nullif(trim(coalesce(p_stripe_object_id, '')), '');
  v_need_amount boolean;
begin
  if v_obj is null or p_op_kind is null then
    return false;
  end if;

  v_need_amount := p_op_kind in ('refund', 'tip_settle', 'payout_finish');
  if v_need_amount and (p_amount_cents is null or p_amount_cents <= 0) then
    return false;
  end if;

  return exists (
    select 1
    from public.batata_stripe_verified_ops v
    where v.op_kind = p_op_kind
      and v.stripe_object_id = v_obj
      and v.order_id is not distinct from p_order_id
      and v.tip_id is not distinct from p_tip_id
      and v.attempt_id is not distinct from p_attempt_id
      and v.payout_idempotency_key is not distinct from nullif(trim(coalesce(p_payout_key, '')), '')
      and (
        case when v_need_amount then v.amount_cents = p_amount_cents
             else v.amount_cents is not distinct from p_amount_cents
        end
      )
  );
end;
$function$
