# Handoff Owner / C3 — 321-C1-E01

C1 FIXED_CODE está baked. **Não declarar PASS** sem prova UI+BD. Redmi a698 installed 3210 (2026-12-14).

## Builds

| Artefacto | Valor |
|---|---|
| Hub stamp | `321-C1-E01` |
| tip | `92f992ec` (docs head may be `9953c123`) |
| fleaber_build | `3210-c1-e01-post-e373-20261214_091108` |
| APK 3210 SHA256 | `FBEF0E627F8FD47D259BCB6D48B6FC7DE48B71AB7D8578DB974AA051DCB3DF31` · TCL+Redmi |
| ZIP | `00-fleahub-zips/321-C1-E01.zip` |
| ZIP SHA256 | `454876EE7473F76B85E1552D86D322837907EADD1166D9E500EE5E1AAF9E0234` |
| PR | https://github.com/mareantiga-ctrl/fleaber/pull/83 |

## Retestes prioritários (1 gesto / pacote REGRA X)

1. **Chat 1 cartão** — aceitar oferta → pagar → mão → receção → avaliar: um card activo, preço negociado no header, sem ×2 Avaliar.
2. **Encomendas** — pedido pago DPD: «Envio: DPD…» uma vez; painel sem repetir; sem «Gerar etiqueta» (DPD OFF).
3. **Ver conjunto Hub** — CTA «Pedir conjunto» visível sem scroll no summary.
4. **Guardar rascunho** — Novo anúncio → GUARDAR RASCUNHO → aparece em Rascunhos; não listado no marketplace.
5. **Heart marketplace** — coração marca favorito (não abre PDP).
6. **Search Hub** — card com product_id → PDP (não GRAVADO).
7. **Legal + cookies** — footer legal público; banner cookies; anónimo sem shell Conta.
8. **Notif Encomendas** — sino → lista Encomendas.
9. **Redmi** — APK 3210 instalado (a698) · ambos libertados (force-stop+HOME).

## Já validado autónomo (não pedir de novo)

- draft∧listed = 0 + CHECK constraint
- CS leftovers cancelados = 0
- stale payment_processing expired = 0
- cron auto-feedback activo
- FORCE RLS products/orders/chats
- Hub version tip live + stripe bridges 200
- TCL APK 3210 installed

## Gate

NO-GO · Stripe TEST · DPD comercial OFF · PROD only · C2/C3 standby até Owner pedir C3.

