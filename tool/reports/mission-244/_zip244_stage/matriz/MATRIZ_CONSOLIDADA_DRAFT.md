# MATRIZ CONSOLIDADA DRAFT — Missão 244 (ZIPs 243: C3 · C6 · C7 · C8 · C10)

**Fontes:** RESUMO / VEREDICTO / MATRIZ_FALHAS / RECOMENDACOES (+ adendas / FALHAS subagentes) dos pacotes extraídos em `tool/reports/mission-244/{C3,C6,C7,C8,C10}/`.  
**Regra:** só achados **FAIL / OPEN / PARTIAL com severidade P0–P3** (PASS omitidos). Deduplicação por **root cause**; `original_ids` conserva todos os IDs reportados.  
**Baseline 243:** APK 2047 · Hub stamp 237 · migs 93300–93600 · PROD `bpmpkzwnrbmuqnhgdscf`.  
**Veredictos 243:** todos **NO-GO / SEM GO comercial**.

**Legenda `already_fixed_in_239_242`:**  
`yes` = causa fechada e revalidada · `partial` = 239/242 mitigou sintoma adjacente mas residual aberto · `no` = ainda aberto / novo em 243.

**Legenda `fix_priority`:** ordem sugerida para C1 (1 = primeiro).

---

## Tabela consolidada (P0 → P3)

| canon_id | original_ids | auditor | severity | domain | symptom | root_cause_hypothesis | already_fixed_in_239_242 | fix_priority |
|---|---|---|---|---|---|---|---|---|
| **P0-QUOTE-HAND-MODALITY-BYPASS** | C243-F-019; C243-F-020; (afín. F240-002) | C6 | P0 | Commerce / Money | Comprador força portes **0 €** em checkout **DPD/carrier** injectando `p_delivery.shipping_modality`/`dpd_service=hand`; quote→0; begin grava `shipping_cents=0` com modality S2S | `batata_commerce_quote_shipping_cents` (~91200) early-return 0 por modality hand **sem** exigir method hand; begin/CPI não fail-closed se method DPD + shipping 0 | **no** (242 fechou CHECK hand/`dpd_service`; **não** este vetor) | **1** |
| **P0-BUNDLE-CONFIRM-QUOTE-PERSIST** | C3-243-C4-BUNDLE-QUOTE | C3 | P0 | Conjuntos / Stripe | `batata_bundle_seller_confirm_quote` OK na RPC mas BD fica com cents NULL → CPI 400 | Confirm-quote não persiste `articles/shipping/protection/grand_total_cents` + fingerprint/`pay_expires_at` antes do CPI | **partial** (242 P0-B: underpay INSERT/catalog coerce; **não** E2E confirm-quote→pay) | **2** |
| **P0-EXPIRE-QUEUE-EDGE-DRAIN** | C8-243-N01; C8-243-N04; C8-243-N05; C8-243-P0D; C3-243-EXPIRE-QUEUE (aviso) | C8 (+C3) | P0 | Ops / Edge / SQL | Fila expire **~35** claimable; Edge `reconcile_stale_checkouts` “enabled” **não drena**; attempts `timed_out` sem Stripe ficam órfãos; `verify_cron` ok enquanto fila estagna | Path HTTP/Vault/auth do cron Edge partido **ou** sem GC `processed_at` para terminais sem cs_/pi_; gate mede install≠eficácia; 242 P0-D SQL parcial | **partial** (242/93500: expire vê `cs_` + zombies hold=0; **Edge drain + GC** abertos) | **3** |
| **P0-CHECKOUT-STOCK-SILENT-UI** | C10-243-F001; C-F1 | C10 | P0 | Checkout UX | Confirmar compra: log «já não disponível… abre Encomendas» **sem** snackbar UI; Encomendas **sem** retoma; detalhe ainda mostra stock/Comprar | Erro de stock/hold só no log; CTA Encomendas mentiroso; reserva fantasma / UI não sync | **no** (eco 218 C10 falha silenciosa) | **4** |
| **P0-GRAVADO-BACK-LAUNCHER** ⭐ João | C10-243-F002; D-F01 | C10 | P0 | Diretos / Nav | Back no player **GRAVADO** sai para **launcher** Android (X fecha OK) | `WillPop`/route stack do player VOD não `pop` para Diretos; task finish | **no** | **5** |
| **P1-PICKUP-QUOTE-DEAD** | F-243-01 | C7 | P1 | Commerce / DPD | `shipping_method=pickup` **nunca** cotiza mesmo com PUDO `delivery_point_ref` → `pickup_point_required` | Quote exclui pickup do ramo DPD; `is_pickup` não usado; raise cego em `shipping_cents` | **partial** (234 pickup€0 mitigado → colateral: PUDO via `pickup` inacessível) | **6** |
| **P1-NOTIF-DEEPLINK-WRONG** ⭐ João | C10-243-F003; D-F02; C3-243-D-NOTIF-CHAT | C10+C3 | P1 | Notificações / Nav | Tap notif («Abre Encomendas…» / like) → **Home Diretos**; C3: abriu **artigo** não chat | Deep link / route map notif → destino default Home; payload sem target Encomendas/chat | **no** | **7** |
| **P1-NOTIF-COPY-CONCAT** ⭐ João | C10-243-F004; D-F03 | C10 | P1 | Notificações | Copy mistura «gostou do artigo» + «encomenda pendente» no mesmo bloco | Template/merge de dois tipos de notif; falta 1 intenção por row | **no** | **8** |
| **P1-NOTIF-ORDER-PAID-MISSING** ⭐ João | C3-243-NOTIF-PAID | C3 | P1 | Notificações / Settle | Sem `order_paid_*` na janela da order baseline 13,25 € | Settle/webhook não emite notifs buyer/seller pós-pago | **no** (novo 243) | **9** |
| **P1-MONEY-STATE-CANCELADO-PAID** | C8-243-N02 | C8 | P1 | Money state / SQL | Encomenda `cancelado` com **amount_paid** + refund; attempt `timed_out`; stock nunca aplicado | Overload de status `cancelado`; dual-write PI; expire libertou hold sem consumir stock | **no** (amostra nova) | **10** |
| **P1-PI-ORDER-ATTEMPT-GAP** | C8-243-N03 | C8 | P1 | Stripe sync | Order tem PI; attempt do mesmo checkout tem PI **null** | Espelho CPI→attempt residual pós-242 | **partial** (adjacente 242 P0-D) | **11** |
| **P1-PICKUP-SUBMIT-METHOD-MISMATCH** | C10-243-F013; C-F2 | C10 | P1 | Checkout | UI Pickup (locker) seleccionado; log `shipping_method=carrier` | Client envia method errado **ou** mapper Pickup→carrier no submit | **no** | **12** |
| **P1-MKT-CARD-OPENS-GRAVADO** ⭐ João | C10-243-F006; B-F3 | C10 | P1 | Marketplace / Nav | Tap card produto abre player **GRAVADO** em vez do detalhe | Hit-test / overlay live sobre cards; gesture arena | **no** | **13** |
| **P1-MKT-IMAGE-PLACEHOLDERS** | C10-243-F005; B-F1 | C10 | P1 | Marketplace | Seeds sem foto (caixa cinzenta) ao lado de artigos reais | Seed sem `image_url` / fallback UX fraco | **no** (dados QA; impacto UX) | **14** |
| **P1-HUB-VERSION-DRIFT** | C10-243-F007; E-F1; (C3 D-02 nota) | C10 (+C3) | P1 | Hub | `version.json` `build_number=2045` vs stamp/APK **2047** | Artefacto Hub não republicado com meta alinhada | **no** | **15** |
| **P1-HUB-EMBED-FAIL** | C10-243-F008; E-F3 | C10 | P1 | Hub / Marketing | `hub.html` «Não foi possível carregar o FleaHub» (FTP msg); `/fleahub/` OK | Embed iframe/path/basehref na página marketing partido | **no** | **16** |
| **P2-GOTRUE-RECOVER-ENUM** | C3-243-A-GOTRUE; C243-F-006; A-20; (C218-F-085) | C3+C6 | P2 | Auth | `/auth/v1/recover`: email existe → **500**; inexistente → **200** (enum) | SMTP/GoTrue; Edge `auth-recover` já mascara | **no** (conhecido aberto 220→243) | **17** |
| **P2-STRIPE-SUCCESS-404** | C3-243-STRIPE-SUCCESS | C3 | P2 | Hub / Stripe UX | `fleaber.pt/stripe-success` **404** (hosted return) | Rota/redirect Hub não publicada | **no** (conhecido 239) | **18** |
| **P2-SET-ORDER-DELIVERY-HAND** | C243-F-002; (F240-010) | C6 | P2 | Commerce ACL | Buyer `batata_set_order_delivery_hand` zera portes pré-selo sem gate status/amount | RPC sem allowlist unpaid + sem bloquear method carrier já selado | **no** (residual 240) | **19** |
| **P2-GUEST-SESSION-HARDENING** | C243-F-024; F-243-03 | C6+C7 | P2 | Guest / ACL | Anon EXECUTE em guest_session_*; revoke world-exec com bearer → DoS checkout guest | Grants anon largos; revoke sem rate/bind device | **no** | **20** |
| **P2-SELLER-PATCH-DELIVERY-PII** | C243-F-026 | C6 | P2 | IDOR / PII | Seller PATCH `delivery_phone` pré-snapshot/pago | Guard só pós snapshot; falta freeze colunas delivery | **no** | **21** |
| **P2-CARRIER-DEFAULT-S2H** | F-243-02 | C7 | P2 | Commerce quote | Carrier sem modality → default **S2H** (+~1,50 € vs S2S) | `CASE else shop_to_home` silencioso | **no** | **22** |
| **P2-HUB-MANIFEST-404** | C10-243-F009; E-F2 | C10 | P2 | Hub PWA | `manifest.json` 404 apesar de link no `index.html` | Asset não deployado / path errado | **no** | **23** |
| **P2-MKT-SEED-TECH-COPY** | C10-243-F010; B-F2 | C10 | P2 | Marketplace | Títulos `sku-*` / desc «seed product…» visíveis | Dados seed em catálogo «público» de teste | **no** | **24** |
| **P2-DIRETOS-LIVE-SECTION** ⭐ João | C10-243-F011; D-A01 | C10 | P2 | Diretos UX | «A decorrer agora» só com **GRAVADO**; sem empty «não há directos» | Secção mistura live/VOD; copy enganosa | **no** | **25** |
| **P2-GRAVADO-CARD-TITLE** ⭐ João | C10-243-F012; D-A02 | C10 | P2 | Diretos UX | Cards de outros vendedores com título «O meu direto» | String hard-coded / falta título do owner | **no** | **26** |
| **P2-MSGS-OVERLAY-DUAL-UI** ⭐ João | D-A04; (rel. SD_09/15/17/18/21) | C10 | P2 | Mensagens / Nav | Overlay `clickable` full-screen em Mensagens; taps tab Notificações abrem chat/Detalhe com stack sujo; bottom nav label «Vender» vs Home | Dual surface Mensagens\|Notificações + hit-target overlay; stack navigation | **no** | **27** |
| **P2-SEEK-GRAVADOS** ⭐ João | C3 D-09; C10 B-08; D-A03; (239 SEEK) | C3+C10 | P2 | Diretos / VOD | Scrubber presente mas seek exacto **não** provado; player cinza / VOD duvidoso | Playback/asset VOD; seek bar sem prova de salto; 239 SEEK FAIL residual | **partial** / conhecido aberto (não fechado 242) | **28** |
| **P2-PORTES-NO-LEGEND** | C10-243-F014; C-F3 | C10 | P2 | Checkout UX | Portes Ana≠Mariana sem legenda peso/escalão | UI sem breakdown; pode ser regra correcta sem copy | **no** | **29** |
| **P2-BELL-A11Y** ⭐ João | C10-243-F015; D-A05 | C10 | P2 | A11y / Topbar | Sino Home sem `content-desc` (função OK) | Semantics em falta no ícone topbar | **no** | **30** |
| **P2-CHAT-EMPTY-STATE** ⭐ João | D-A07 | C10 | P2 | Mensagens | Thread quase branca + «Escreve uma mensagem…» sem empty/histórico claro | Loading/empty state fraco no chat | **no** | **31** |
| **P2-PERFIL-HITBOX** | A-F1 | C10 | P2 | Nav | Tab Perfil bounds estreitos (~51×80) — taps falham | Hitbox bottom nav | **no** | **32** |
| **P3-CHAT-LAST-MESSAGE-SPOOF** | C243-F-027 | C6 | P3 | Chat ACL | Participante PATCH `chats.last_message` (engenharia social inbox) | UPDATE allowlist demasiado larga; falta trigger server-only | **no** | **33** |
| **P3-PAIRING-ANON-EXECUTE** | A-18 | C3 | P3 | ACL | Anon tem EXECUTE `batata_ps_create_pairing` (runtime soft-deny `not_authenticated`) | Grant anon residual; deny só em runtime | **no** | **34** |

---

## ⭐ Destaque João — UX (notificações, mensagens dual UI, topbar, nav, seek gravados)

| Tema | canon_ids | O que o utilizador vê | Prioridade |
|---|---|---|---|
| Notificações deeplink | P1-NOTIF-DEEPLINK-WRONG | CTA «Encomendas» / like → cai em Diretos (ou artigo) | Alta |
| Notificações copy | P1-NOTIF-COPY-CONCAT | Like + encomenda pendente no mesmo texto | Alta |
| Notificações pós-pago | P1-NOTIF-ORDER-PAID-MISSING | Sem aviso `order_paid_*` após pagar | Alta |
| Nav Back GRAVADO | P0-GRAVADO-BACK-LAUNCHER | Back = sair da app | **P0** |
| Marketplace → GRAVADO | P1-MKT-CARD-OPENS-GRAVADO | Tap produto abre gravação | Alta |
| Mensagens dual UI | P2-MSGS-OVERLAY-DUAL-UI; P2-CHAT-EMPTY-STATE | Overlay rouba taps; tabs Mensagens\|Notificações instáveis; chat vazio fraco | Média |
| Topbar / a11y | P2-BELL-A11Y | Sino sem content-desc | Baixa |
| Diretos copy | P2-DIRETOS-LIVE-SECTION; P2-GRAVADO-CARD-TITLE | «A decorrer» só VOD; «O meu direto» alheio | Média |
| Seek gravados | P2-SEEK-GRAVADOS | Barra presente; seek/VOD não confirmados (cinza) | Média |
| Nav Perfil | P2-PERFIL-HITBOX | Tab difícil de acertar | Baixa |

**Nota A5 / João Stripe:** C3 deixou A5 PARTIAL; C10 **exercitou** pagamento Stripe TEST (Lagostina mão **71,53 € Pago**) — caminho mão+Stripe device **PASS** nesta ronda. Não entra como P0 aberto; manter regressão anti-A5.

---

## Bugs PROD SQL / RPC / Edge confirmados → **precisam migração / deploy**

| # | canon_id | Camada | Acção mínima (C1) | Migração / deploy |
|---|---|---|---|---|
| 1 | P0-QUOTE-HAND-MODALITY-BYPASS | RPC `batata_commerce_quote_shipping_cents` + `checkout_begin` / CPI | Se method ≠ hand → **não** early-return 0 por modality/dpd_service hand; prefer `raise invalid_delivery`; fail-closed DPD+shipping_cents=0 | **Sim — SQL mig** (+ gate begin) |
| 2 | P0-BUNDLE-CONFIRM-QUOTE-PERSIST | RPC `batata_bundle_seller_confirm_quote` + persistência BD | Persistir cents/fingerprint/`pay_expires_at` antes CPI; CPI só com row coerente | **Sim — SQL mig** (+ prova E2E) |
| 3 | P0-EXPIRE-QUEUE-EDGE-DRAIN | Edge `reconcile_stale_checkouts` + SQL queue GC | Diagnosticar invoke (Vault/Bearer/logs); GC `processed_at` para timed_out sem Stripe; métrica `open_count` no verify | **Sim — Edge deploy + SQL mig** GC/métrica |
| 4 | P1-PICKUP-QUOTE-DEAD | RPC quote shipping | `is_pickup` → ramo DPD + peso + exigir PUDO ref; alinhar CPI | **Sim — SQL mig** |
| 5 | P1-MONEY-STATE-CANCELADO-PAID | Estados order/attempt/stock | Status terminal explícito (`refunded` / `cancelado_pago`); invariante stock applied | **Sim — SQL mig** (+ alerta) |
| 6 | P1-PI-ORDER-ATTEMPT-GAP | CPI / attempt mirror | Espelhar PI attempt↔order no mesmo checkout | **Sim — SQL/Edge** (espelho) |
| 7 | P2-SET-ORDER-DELIVERY-HAND | RPC `batata_set_order_delivery_hand` | Gate status unpaid + bloquear carrier selado | **Sim — SQL mig** |
| 8 | P2-GUEST-SESSION-HARDENING | Grants guest_session_* | Revogar EXECUTE anon **ou** rate fail-closed; harden revoke | **Sim — SQL grants** (+ opcional Edge) |
| 9 | P2-SELLER-PATCH-DELIVERY-PII | RLS/trigger orders delivery cols | Freeze delivery para seller; só buyer pré-snapshot / service | **Sim — SQL mig** |
| 10 | P2-CARRIER-DEFAULT-S2H | RPC quote | Sem modality → erro ou exigir modality (não S2H silencioso) | **Sim — SQL mig** |
| 11 | P3-CHAT-LAST-MESSAGE-SPOOF | RLS `chats` | UPDATE `last_message` só server/trigger | **Sim — SQL mig** |
| 12 | P3-PAIRING-ANON-EXECUTE | Grants pairing | Remover EXECUTE anon (manter soft-deny insuficiente) | **Sim — SQL grants** |
| 13 | P2-GOTRUE-RECOVER-ENUM | GoTrue / SMTP (não SQL app) | Uniformizar 200 ou documentar WONTFIX (Edge já mascara) | **Ops Auth** (não mig app) |
| 14 | P1-NOTIF-ORDER-PAID-MISSING | Settle / notif emit | Emitir `order_paid_*` no settle/webhook | **Edge e/ou SQL** trigger notif |

Itens **só app Flutter** (sem mig PROD obrigatória): P0-GRAVADO-BACK-LAUNCHER, P0-CHECKOUT-STOCK-SILENT-UI, P1-NOTIF-DEEPLINK/COPY, P1-MKT-*, P1-PICKUP-SUBMIT (pode ser app), P2 dual UI/seek/a11y/Diretos copy, Hub version/embed/manifest (deploy Hub estático).

---

## Já CORRIGIDO / PASS em 243 (não repetir como aberto)

| Tema | Prova | Auditores |
|---|---|---|
| Hand begin `dpd_service=null` + compra mão 13,25 € / 71,53 € | BD+Stripe+UI Encomendas Pago | C3, C10 |
| Bundle underpay INSERT / catalog coerce | fail-closed | C3, C6, C7 |
| Carrier Stripe E2E + refund + webhook replay | B04/B05/B08 | C3 |
| RLS/IDOR money, Connect/payout buyer, DPD label buyer, reconcile anon, withdrawal, auth-recover redirect | probes | C3, C6 |
| Zombie holds expired = 0; pickup ≠ 0 € silencioso; tip settle JWT block; seal service_only | probes | C7, C8 |
| Cron verify aliases install-green | E01 | C3 (eficácia fila = P0 separado) |
| Perfil Encomendas+Favoritos (regressão 234) | UI | C10 |

---

## Síntese NO-GO (1 linha)

Bloqueiam GO: **(1)** portes DPD a 0 via modality hand, **(2)** conjuntos confirm-quote sem cents, **(3)** fila expire não drenada, **(4)** UX P0 Back GRAVADO + checkout stock silencioso — mais P1 notifs/nav João e pickup quote morto.

---

*Draft para revisão director → promover a `MATRIZ_CONSOLIDADA.md` após dedupe final / canon IDs estáveis.*
