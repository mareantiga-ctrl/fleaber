# RECOMENDAÇÕES C1 — 243 (sem implementação aqui)

## BATATA — obrigatório

- Não remover funcionalidades PASS; alterações mínimas; não atalhar live/Mux; FleaberCreateSheet / PrimaryButton / Elevation; sem enfraquecer RLS; sem directo aberto em edições; relatório director; `flutter analyze` nos ficheiros tocados.

## Prioridade

1. **F-243-01** — Em `batata_commerce_quote_shipping_cents`: se `batata_shipping_method_is_pickup(m)` então entrar no ramo DPD (agregar peso, exigir `delivery_point_ref`, modality `shop_to_shop`). Não passar por `shipping_cents` raise cego. Alinhar CPI para chamar a mesma quote. Teste: pickup+ref+peso = carrier S2S+ref.
2. **F-243-02** — Sem modality/ref: `invalid_shipping` ou exigir modality; evitar default silencioso S2H se o produto for PUDO-first.
3. **F-243-03** — Revogar EXECUTE anon em guest_session_* ou rate fail-closed documentado.

## Anti-regressão (IDs a não reabrir)

- Tip settle grants / verified_op  
- Bundle `bundle_total_below_catalog`  
- Pickup ≠ 0 € silencioso  
- Seal / tip pending service_only  
- Expire com evidência `cs_`  
- Fee 65+5%  
