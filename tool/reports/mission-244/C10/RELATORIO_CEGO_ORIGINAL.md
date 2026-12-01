# RELATÓRIO CEGO ORIGINAL — C10 Missão 243

**Congelado:** 2026-11-12  
**Baseline:** APK `1.0.0+2047` TCL `JRK7AINR9DIJEQ8P` · Hub stamp `237-mission-hub-basehref-fix-20261112`  
**Conta:** `geral+c3a199220437` (modo pessoal)  
**Método:** auditoria cega (239–242 **não** lidos até este congelamento) · provas device + Hub HTTP · sem código/PROD/LIVE/DPD  
**Pagamento:** João liquidou Stripe TEST Lagostina entrega em mão **71,53 €**

Este documento congela achados observados nesta ronda. Comparação histórica = ficheiro separado **após** este freeze.

---

## Veredicto preliminar (cego)

**SEM GO comercial** — há falhas P0/P1 de navegação, notificação e checkout (stock silencioso / CTA mentiroso), apesar de compra Stripe TEST bem-sucedida e Perfil/Encomendas recuperados.

---

## Superfícies testadas

### A — Auth / Perfis
- Sessão já autenticada; Perfil com Favoritos + **Encomendas e Compras** (PASS).
- Encomendas → Comprado lista Pago / Cancelado / Reembolso iniciado.
- Recuperação password: só mapa de código (NOT_TESTED UI).

### B — Marketplace
- Grelha 15/12/67,50 €; detalhe stock/CTAs; artigo Vendido.
- FAIL: placeholders de imagem nos seeds; copy `sku-*`/seed; 1.º tap card → player GRAVADO.
- Search/favorito toggle / filtro Conjuntos: NOT_TESTED funcional.

### C — Checkout / pagamentos
- Sheet Checkout OK (morada QA; 3 envios).
- Portes Ana 4,49/2,99 vs Lagostina 5,99/3,49.
- FAIL: Confirmar `sku-main` → erro stock só no log; UI muda; Encomendas sem pendente retómavel; stock UI ainda «5 unidades».
- PASS: Lagostina mão → Stripe TEST → João pagou → chat «Comprado! 71,53 €» → Encomendas **Pago**.
- Ref. histórica: `sku-qty1` **13,25 € Pago**.

### D — Diretos / Mensagens / Notificações
- Só GRAVADO sob «A decorrer agora»; player abre (vídeo cinza; sem artigos).
- FAIL: Back no player → launcher; tap notificação → Home Diretos; copy notif concatenada (like + encomenda).
- PASS: X fecha player; Mensagens 3 threads; sino abre Notificações.

### E — Hub / visual
- Stamp 237 + basehref `/fleahub/` PASS; shell Flutter carrega.
- FAIL: `version.json` build **2045** vs stamp APK **2047**; `manifest.json` 404; marketing `hub.html` embed partido.
- Carteira/studio: BLOCKED neste passe HTTP.

---

## Provas-chave

| Tema | Ficheiros |
|------|-----------|
| Baseline | `PROVAS/AMBIENTE.txt` |
| Perfil / Encomendas | `SA_11*`, `SA_13*`, `SC_32*` |
| Marketplace | `SB_02*`, `SB_12*`, `SB_18*`, `SB_22*` |
| Checkout fail silencioso | `SC_23*`, log stock |
| Stripe + pago | `SC_28*`, `SC_30*`, `SC_32*` (71,53 € Pago) |
| Diretos / notifs | `SD_02*`, `SD_04*`, `SD_06*`, `SD_27*`, `SD_29*`, `SD_31*` |
| Hub | `SUBAGENTES/E/PROVAS/SE_*` |

---

## Congelamento

`CHECKPOINTS/CP06_freeze_cego.md` · **não** consultar 239–242 antes desta linha temporal.
