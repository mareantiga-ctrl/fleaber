# TESTES recomendados (regressão)

## T-243-01 Pickup PUDO
1. Produto com `shipping_weight_kg` > 0.  
2. `batata_commerce_quote_shipping_cents('pickup', lines, {delivery_point_ref, shipping_modality:shop_to_shop})`.  
3. Esperado: cents == mesma chamada com method `carrier`.  
4. Sem ref → `pickup_point_required`.

## T-243-02 Weightless
1. Produto sem peso + pickup+ref → erro peso (não 0 ¢).  
2. Mesmo + hand → 0 ¢ (mão legítima).

## T-243-03 Carrier bare
1. Documentar ou falhar se delivery vazio.  
2. Assert S2H vs S2S deltas conhecidos.

## T-243-04 Tip settle
1. RPC JWT → `forbidden_tip_settle`.  
2. Sem verified_op → não credita.

## T-243-05 Bundle
1. `total_eur` hostil abaixo catálogo → `bundle_total_below_catalog`.
