# Falhas — Missão 245 (APK 2048 + Hub 244.2)

Legenda: **NOVA** = não confirmada como bloqueio activo na 243 com esta severidade; **CONHECIDA** = já em 218/234/243; **REGRESSÃO** = piorou vs ronda anterior; **MELHORIA** = corrigido vs 243.

---

## P0 — bloqueia compra / confiança / superfície pública

### F245-01 · Pickup → `invalid_shipping_method` + erro silencioso — **NOVA (P0)**
- **Onde:** Android checkout produto Lagostina Frigideiras
- **Passos:** Pickup → City Lockers Chiado → Confirmar compra
- **Log:** `shipping_method":"dpd_pickup"` → `Exception: invalid_shipping_method`
- **UI:** sheet permanece igual; **zero** snackbar/toast no dump
- **Prova:** `C02_*`…`C05_*`, `C04_logcat.txt`
- **Impacto:** utilizador não consegue pagar com Pickup; pensa que o botão está partido

### F245-02 · `hub.html` não carrega FleaHub — **CONHECIDA / ainda P0**
- **Onde:** https://fleaber.pt/hub.html
- **Visto:** «Não foi possível carregar o FleaHub» + texto FTP
- **Prova:** `H01_hub_html_fail.png`
- **Nota:** 244.2 corrigiu `version.json`/`manifest`, mas **esta entrada** continua morta

### F245-03 · Catálogo Hub vazio vs Marketplace Android cheio — **NOVA (P0 consistência)**
- **Android:** pesquisa Lagostina encontra artigos
- **Hub** `fleahub/` Diretos + Marketplace: «Ainda não há diretos nem artigos no Marketplace.»
- **Prova:** `B02_*`, `H02_*`, `H03_hub_marketplace_empty.png`
- **Impacto:** comprador web não vê o mesmo mercado que a app

### F245-04 · Encomendas Hub ≠ Android (mesma conta) — **NOVA (P0 consistência)**
- **Android Comprado:** Pedido de Reserva Lagostina 87,71 € + Pago 71,53 € + cancelados
- **Hub Comprado:** só `TESTE-C3-239-C` cancelados (15/12 €); **sem** Lagostinas
- **Prova:** `E03_*`, `H05_hub_encomendas_comprado.png`
- **Impacto:** pós-venda e suporte web mentem ao utilizador

---

## P1 — prejudica gravemente UX / fluxos

### F245-05 · `#/marketplace` → 404 — **NOVA**
- **URL:** `https://fleaber.pt/fleahub/#/marketplace`
- **Visto:** «Esta página não existe»
- **Prova:** `H07_hub_marketplace_404.png`

### F245-06 · `stripe-success.html` 404 — **CONHECIDA**
- **Prova:** `H00_hub_probe.txt`, `H04_web_probe2.txt`

### F245-07 · Abandono Stripe cria reserva + stock preso — **CONHECIDA (armadilha stock)**
- Mão → Stripe TEST → fechar → «Reserva a aguardar confirmação» / Pedido de Reserva 87,71 €
- **Prova:** `C06_*`, `C07_*`, `E03_*`
- Cancelar: snack «Já existe um pedido de cancelamento pendente» sem limpar estado imediatamente — **NOVA nuance**

### F245-08 · Back após Custom Tab Stripe → launcher — **CONHECIDA / parcial**
- Dois Back após fechar Stripe saíram para launcher Android
- **Prova:** `D01_home_after_abort` (launcher)

### F245-09 · Notificações duplicadas — **NOVA**
- 2× Mariana + 2× Ana «Reserva a aguardar pagamento»
- **Prova:** `F02_notifs_list.*`

### F245-10 · Secção «Vendas e FleaHub» no Perfil Android inacessível sob a bottom nav — **NOVA**
- Header «Vendas e FleaHub» visível em y≈1320 mas itens (Saldo, Novo anúncio) não expandem/scroll
- **Prova:** `E07_*`, `E08_*`, `E09_*`

### F245-11 · Log `shipping_method=hand` com `delivery_mode=pickup` — **NOVA (dados)**
- **Prova:** `C06_hand_logcat.txt` — inconsistência de campos no submit

---

## P2 — confusão / a11y / polish

### F245-12 · Header Home a11y «Fleaber / Notificações» — **CONHECIDA/polish**
- Um único nó cobre título+sino; tap imprevisível

### F245-13 · Tab Encomendas abre em «Vendido» por defeito (conta comprador) — **NOVA UX**
- Mensagem «Ainda não tens encomendas» até mudar para Comprado
- **Prova:** `E02_*` vs `E03_*` (também Hub)

### F245-14 · Cards Marketplace «Sem foto» — **CONHECIDA a11y** (confirmado em 245 search)

### F245-15 · Criar sheet OK — **PASS** (Novo Anúncio / Novo Direto)

---

## Melhorias vs 243 (não são falhas)

| Item | 243 | 245 |
|------|-----|-----|
| Back GRAVADO | FAIL → launcher | **PASS** → Home in-app (`L02_*`) |
| Tap notificação | FAIL → Home | **PASS** → Encomendas (`F03_*`) |
| Hub version.json | errado/2045 | **PASS** 2048 + stamp 244.2 |
| Hub manifest | falha | **PASS** |
| Pickup UI lojas | duvidoso | **PASS UI** (picker Chiado) — backend FAIL F245-01 |

---

## Não classificado como FAIL de produto
- Stripe TEST abriu (`cs_test_…`) — esperado; **não** se pagou LIVE
- Saldo Hub 0,00 € + «Completar verificação» — estado conta QA, não bug isolado
