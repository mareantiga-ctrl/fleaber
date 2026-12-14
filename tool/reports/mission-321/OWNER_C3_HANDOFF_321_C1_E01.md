# Handoff Owner / C3 — 321-C1-E01

C1 FIXED_CODE está baked. **Não declarar PASS** sem prova UI+BD. Redmi a698 + TCL JRK7 com APK 3210 (rebake LM-00056, 2026-12-14 Europe/Lisbon).

## Builds

| Artefacto | Valor |
|---|---|
| Hub stamp | `321-C1-E01` |
| tip | `6233fe38bde498803e3993ca301a4524cede5836` |
| fleaber_build | `3210-c1-e01-post-e373-20261214_093404` |
| APK 3210 SHA256 | `F9A34A0ED6EC16AD24BC2039552915936F5B9CE691F4AAEBB270689FF626161E` · TCL+Redmi |
| ZIP | `00-fleahub-zips/321-C1-E01.zip` |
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
9. **Registo LM-00056** — Criar conta com email que peça confirmação → diálogo «Confirma o email» → OK → ecrã Entrar (não snackbar de erro); link do email abre Hub (não 404).
10. **APK** — 3210 nos dois telemóveis (já instalado nesta ronda).

## Já validado autónomo (não pedir de novo)

- draft∧listed = 0 + CHECK constraint
- CS leftovers cancelados = 0
- stale payment_processing / timed_out → cancelado
- cron auto-feedback activo
- FORCE RLS products/orders/chats
- Hub version tip live + stripe bridges 200 + LIVE_STAMP_OK
- APK 3210 TCL+Redmi installed + freed
- Hub JS contains «Confirma o email» após bake

## Gate

NO-GO · Stripe TEST · DPD comercial OFF · PROD only · C2/C3 standby até Owner pedir C3.
