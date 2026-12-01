# RECOMENDAÇÕES C1 — a partir de 243 C6

## BATATA — obrigatório (não ignorar)

- **Não remover, desactivar nem substituir** funcionalidades já PASS em QA.
- **Alterações mínimas** só nos ficheiros necessários ao bug; não refactorizar «por limpeza».
- **Não atalhar** fluxos (ex.: inject timeline no fundo ignorando cronologia; supersede bundle sem relistar stock).
- **Não mexer** em live player, carrossel Arena, Mux/LiveKit sem combinar.
- Bottom sheet «Criar» → só `FleaberCreateSheet`; CTAs teal → `FleaberPrimaryButton`; sombras → `FleaberElevation`.
- **Não reabrir buracos de segurança** (RLS, stream keys, refund seller-only, etc.) para contornar bugs — corrigir o fluxo sem enfraquecer a defesa.
- **Não deixar directo a correr** enquanto se edita código; fechar player do comprador. Redmi USB instável → Chrome como comprador.
- Relatório de testes = briefing director (esperado vs visto em ecrã + BD + outros sítios) — `.cursor/rules/qa-director-report.mdc`.
- Antes de entregar: `flutter analyze` nos ficheiros tocados; listar anti-regressões verificadas.

### PASS que não podem regredir (ronda 243 C6)

- F-001 reconcile anon 401  
- F-007 Connect/payout `seller_only`  
- F-008 DPD get_label buyer forbidden  
- F-011 consumer_withdrawal  
- F-012 catalog underprice begin  
- F-013 admin RPC gates  
- F-015 refund foreign  
- F-018 `user_type` elevation  
- F-023b profiles foreign phone  
- F-025 anonymize EXECUTE denied  
- F-029 auth-recover redirect allowlist  
- Hand begin `dpd_service=null` (242 P0-A)  
- Bundle coerce (242 P0-B)

---

## P0 — imediato

1. **C243-F-019/020** — Em `batata_commerce_quote_shipping_cents` (`91200`):  
   - Se o método **não** é hand (`batata_shipping_method_is_hand` / lista exact), **não** early-return 0 por `p_delivery.shipping_modality` / `dpd_service` ∈ hand.  
   - Preferível: se modality hand mas method carrier → `raise` `invalid_delivery` / `modality_method_mismatch`.  
   - Em `checkout_begin` + CPI: fail-closed se method DPD/carrier e `shipping_cents=0` sem flag server `free_shipping_sealed`.  
   - Reteste: quote DPD+hand → erro ou ≥299; begin não grava 0; order modality coerente.

## P2

2. **F-002** — `batata_set_order_delivery_hand`: exigir status unpaid allowlist + bloquear se method já carrier selado no attempt; espelhar gate de pickup.  
3. **F-006** — Mitigar enum GoTrue (SMTP/dashboard) ou documentar WONTFIX com dependência só em `auth-recover` Edge (já uniforme).  
4. **F-024** — Rate-limit + binding IP/device em guest revoke; ou one-time revoke token separado.  
5. **F-026** — Congelar colunas delivery para seller sempre (só buyer pré-snapshot ou service_role).

## P3

6. **F-027** — Restringir UPDATE `chats.last_message` a triggers server-side / allowlist mais estreita.

## Não fazer

- Não reabrir `dpd_service='hand'` no CHECK (reabre 242 P0-A).  
- Não pagar LIVE para provar F-020 — attempt+quote bastam; opcional Stripe TEST com abandon.  
- Não “fixar” F-019 forçando todos os checkouts a hand.
