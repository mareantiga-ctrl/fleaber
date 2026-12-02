-- A2-310.2: allowlist inbox preview para cancelamento de reserva + entrega em mão.
-- Cliente já usa tokens 'encomenda enviada' / 'encomenda'; este SQL cobre
-- strings legítimas históricas e caminhos que ainda escrevem variantes PT.

CREATE OR REPLACE FUNCTION public.batata_chat_client_notes_allowed(p_text text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
AS $function$
  SELECT
    length(trim(coalesce(p_text, ''))) = 0
    OR lower(trim(p_text)) IN (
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
      'pedido de cancelamento',
      'cancelamento aceite',
      'cancelamento recusado',
      'nova mensagem',
      'mensagem',
      'proposta',
      'nova proposta',
      'reserva',
      'reserva cancelada',
      'reserva aceite',
      'reserva recusada',
      'reserva do conjunto cancelada',
      'encomenda',
      'encomenda enviada',
      'encomenda concluída',
      'encomenda concluida',
      'artigo enviado',
      'em trânsito',
      'em transito',
      'disponível no ponto',
      'disponivel no ponto',
      'aceitação dpd',
      'aceitacao dpd',
      'entrega em mão confirmada',
      'entrega em mao confirmada',
      'prémio da rifa · entrega em mão combinada',
      'premio da rifa · entrega em mao combinada',
      'foto',
      'imagem'
    );
$function$;
