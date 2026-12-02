-- C1-308 / A1 — RT-A4-2931-HUB-MSG-PII (hub_live_messages_public)
-- Problema: a view só mascarava mensagens `system` com prefixo 🛍️ / ↩.
--   Emissor batata_live_purchase_broadcast escreve «✅ <handle> comprou …»
--   (+ legado «Buyer H03 reservou …», «Comprador Perfil … comprou …») → nome visível no Hub.
-- Correcção (camada BD, retroactiva para linhas históricas):
--   * mascarar também prefixos ✅ / 💳;
--   * mascarar legado «Buyer|Comprador <nome> (pediu|reservou|…)» sem emoji.
-- Não altera: colunas, grants, RLS de live_messages, emissor (seller panel continua a ver nome),
--   nem sender_label/chat (decisão owner C1-294: username em chat/tip).
-- Rollback: reaplicar a definição em 20261124160000_c1_294_integral_fixes_batata.sql.

create or replace view public.hub_live_messages_public
with (security_barrier = true, security_invoker = true)
as
select
  m.id,
  m.live_id,
  m.kind,
  case
    when m.kind = 'system' then
      regexp_replace(
        regexp_replace(
          regexp_replace(
            m.body,
            '^(🛍️ |↩ |✅ |💳 )(.+?)( (pediu|reservou|cancelou|adicionou|comprou)\M)',
            E'\\1Um comprador\\3',
            'g'
          ),
          '^(Buyer|Comprador) (.+?)( (pediu|reservou|cancelou|adicionou|comprou)\M)',
          E'Um comprador\\3',
          'g'
        ),
        ' · [^·]+ tem 5 dias para pagar$',
        ' · Um comprador tem 5 dias para pagar'
      )
    else m.body
  end as body,
  case
    when m.kind in ('chat', 'tip') then
      case
        when m.user_id is not null and m.user_id = hl.seller_id then
          coalesce(nullif(trim(hl.seller_handle), ''), 'Vendedor')
        else
          coalesce(nullif(trim(hp.handle), ''), 'Um comprador')
      end
    else 'Sistema'
  end as sender_label,
  m.tip_amount,
  m.created_at,
  coalesce(m.channel, 'fleaber') as channel
from public.live_messages m
join public.hub_lives_public hl on hl.id = m.live_id
left join public.hub_profiles_public hp on hp.id = m.user_id
where m.kind in ('chat', 'tip', 'system')
  and lower(trim(coalesce(m.channel, 'fleaber'))) in ('fleaber', 'hub');

comment on view public.hub_live_messages_public is
  'C1-308: chat público Hub — system purchase/reserve mascarados (✅/💳/🛍️/↩/legado Buyer); handle só em chat/tip (owner C1-294).';

grant select on public.hub_live_messages_public to anon, authenticated;

notify pgrst, 'reload schema';
