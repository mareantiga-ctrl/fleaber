-- C1 mission · C10-234-F-003/F-005
-- Client updates to chats.last_message with human PT previews were blocked by
-- ultra-tight allowlist → cancel request appears as "no effect" + technical error.
-- Expand allowlist with safe non-financial system previews only.

create or replace function public.batata_chat_client_notes_allowed(p_text text)
returns boolean
language sql
immutable
as $function$
  select
    length(trim(coalesce(p_text, ''))) = 0
    or lower(trim(p_text)) in (
      'stripe_paid_direct',
      'ok',
      'paguei',
      'pago',
      'comprovativo',
      'comprovativo anexo',
      'obrigado',
      'ja enviei',
      'já enviei',
      'segue o comprovativo anexo por favor',
      -- system / UX previews (non-payment claims)
      'pedido de cancelamento',
      'cancelamento aceite',
      'cancelamento recusado',
      'nova mensagem',
      'mensagem',
      'proposta',
      'nova proposta',
      'reserva',
      'encomenda',
      'foto',
      'imagem'
    );
$function$;
