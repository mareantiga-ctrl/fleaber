# Subagente C — Portes, DPD, mão, Pickup

## Método
`prod_probe_C_shipping.py`, `prod_probe_novel.py`, defs quote/shipping_cents/is_hand/is_pickup.

## Resultados
- Hand exact → 0 ¢. Helpers: pickup ≠ hand.
- Pickup bare → `pickup_point_required` (**não** 0 ¢).
- **F-243-01:** `pickup`+ref **ainda** raise — método não entra no ramo DPD da quote.
- Carrier+S2S+ref / Envio DPD+S2S+ref → 499 ¢ (SKU pesado).
- Carrier bare → S2H (899/449) — **F-243-02**.
- Override cliente autenticado: preço justo (override ignorado), não 1 ¢.
- Weightless+carrier → erro peso; weightless+pickup → pickup_point_required (sem bypass €0).

## Achados
F-243-01 (P1), F-243-02 (P2).
