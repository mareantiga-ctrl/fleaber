# Subagente D — DPD / entregas / externos (CEGO)

## Contrato portes

- Quote: exige PUDO para S2S; home sem PUDO; peso obrigatório (fail-open removido no quote actual).  
- Begin: dual-key `delivery_point_ref`∨`point_ref`; coerce provider dpd/pickup/pudo→`dpd_pickup`.  
- Seal: modalidade por hand / PUDO / home; cents do attempt.

## PROD RO

- S2S+delivery_point_ref → 299 (produto leve).  
- S2S sem PUDO → 400.  
- Legacy `shipping_cents('pickup')` → 400 (não 0).  
- Census orders s2s∧pudo null (não cancelado) → 0.

## Resíduos

- Histórico pode ter selos incoerentes pré-902.  
- DPD create/label paths (`dpd-expedition`) — não exercitados (STOP comercial).  
- Android envia dual keys; paths só `delivery_point_*` agora cobertos no begin SQL.

## P0–P3 (D)

- **P2** residual histórico modality/cents.  
- **P3** DPD externo falha parcial sem prova runtime nesta ronda.
