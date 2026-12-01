# SUBAGENTE D — Android / Hub UX — C3-243 (auditoria cega)

**Quando:** 2026-11-12  
**Device:** TCL `JRK7AINR9DIJEQ8P` (6102D)  
**Package:** `pt.fleaber.app`  
**Conta Android (Perfil):** `geral+c3a199220437`  
**Hub:** https://fleaber.pt/fleahub/  
**Provas:** `PROVAS/` (png + xml + json)  
**Regra:** sem leitura de ZIPs 239–242; sem republish; sem secrets.

## Veredicto executivo

| Claim / item | Resultado |
|---|---|
| APK versionCode ≥ 2047 | **PASS** — instalado `2047` / `1.0.0` |
| Hub stamp ≥ 237 | **PASS** — `237-mission-hub-basehref-fix-20261112` |
| Smoke mensagens / marketplace / diretos·gravados / nav | **PASS COM AVISO** |
| Encomenda mão **13,25 €** Pago em Encomendas | **PASS** (Android) · **N/A nesta sessão Hub** |
| Seek gravados | **PASS COM AVISO** |
| Notif → conversa | **PARTIAL** |
| A5 jornada compra + Stripe TEST | **PARTIAL** — aguarda João |

## 1) versionCode APK

- `dumpsys package pt.fleaber.app`: `versionCode=2047`, `versionName=1.0.0`, `lastUpdateTime=2026-11-12 10:42:37`
- `pubspec.yaml` repo: `1.0.0+2047`
- Prova: `PROVAS/01-versionCode.json`

## 2) Hub stamp

- HTML servido: `<meta name="fleaber-build" content="237-mission-hub-basehref-fix-20261112" />`
- Bootstrap: `flutter_bootstrap.js?v=237`
- `Last-Modified`: Thu, 12 Nov 2026 10:51:45 GMT
- Nota: `version.json` web ainda reporta `build_number=2045` (distinto do APK 2047); **stamp 237** é o claim deste item.
- Provas: `PROVAS/02-hub-stamp.json`, `PROVAS/02-hub-index.html` / `hub-index.html`

## 3) Smoke Android

### Mensagens
- Lista de conversas (Ana Marques / Mariana Soares) abre a partir da bottom nav.
- Conversa Ana Marques mostra bolha sistema: **«Comprado! / Paga através do Seguro Fleaber · 13,25 €»**.
- Provas: `32-mensagens.*`, `36s4-comprado.*`

### Marketplace / Diretos / Gravados
- Home com tabs **Diretos** / **Marketplace**; cards **GRAVADO** visíveis (agostinhomarina334, Ana Marques).
- Hub (sessão browser): feed «Ainda não há diretos nem artigos» no ecrã Diretos — **conta/sessão Hub ≠ Android**; marketplace Android tem conteúdo.
- Provas: `31-home.*`, `51–53-*`, screenshot Hub home (browser)

### Navegação
- Bottom nav Início / Mensagens / Perfil / Criar responde.
- **Perfil → Encomendas e Compras → Comprado** OK após fix de taps (só dígitos em bounds; excluir «Cancelar encomenda»).
- Falhas intermédias documentadas (tap dialer / launcher / match «Cancelar encomenda») — corrigidas no reteste.

## 4) Encomenda 13,25 € Pago

### Android — PASS
Após Perfil → **Encomendas e Compras** → tab **Comprado**:

- `TESTE-C3-239-C sku-qty1 / 13,25 € / Pago`
- Também visível no chat Ana Marques (mensagem «Comprado! … 13,25 €»).

Provas: `42-encomendas.*`, `43-comprado.*`, `43-encomendas-1325.json` (`found_in_encomendas_list: true`).

Coord. BD: order `d896fe22-…` buyer `223e7d82-…` (≠ H1132). A conta no TCL (`geral+c3a199220437`) **é** a que vê a encomenda paga — alinhada com o buyer da compra, não com H1132.

### Hub — sessão diferente
- Em `perfil?secao=encomendas` → **Comprado**: lista de cancelados `TESTE-C3-243-C` (5,50 € / 6,00 €); **sem 13,25 €**.
- Provas: `hub-encomendas-comprado.png` + `.json`
- Não invalida o PASS Android; indica que o browser Hub não está na mesma conta do TCL.

## 5) Seek gravados

- Player GRAVADO abre (timeline `00:02 / 04:59`, barra progresso).
- Tap na barra (~70%) feito; **não há prova XML clara de salto de timestamp** nesta ronda → **PASS COM AVISO** (player + scrubber presentes; seek exacto a confirmar).
- Provas: `36s0-comprado.*` (player), `54-gravado.*` / `55-seek.*` (quando gerados)

## 6) Notificações → conversa

- Tab **Notificações** lista itens («Ana Marques gostou… Tens uma encomenda pendente. Abre Encomendas e Compras…»).
- Tap na notif nesta ronda abriu **detalhe de artigo** (não conversa) → **PARTIAL**.
- Provas: `49-notificacoes.*`, `50-notif-destino.*`, `58-notif.*`, `59-notif-open.*`

## 7) A5 — jornada compra (Stripe TEST)

Não concluída de ponta a ponta nesta auditoria (sem pagamento novo no telemóvel).

Estado: **PARTIAL** — ver pedido humano abaixo (e ficheiro coordenador).

---

## PEDIDO_HUMANO (João)

Alinhado com `tool/reports/243-C3-auditoria-independente/PEDIDO_HUMANO_JOAO.md`, **actualizado** pelo achado D:

### Já resolvido por D (não precisa João)
1. No TCL APK **2047**, conta `geral+c3a199220437`: **Perfil → Encomendas e Compras → Comprado** mostra **TESTE-C3-239-C sku-qty1 · 13,25 € · Pago**. Provas `43-comprado.*`.

### Ainda precisa João (A5 / opcional Hub)
1. **A5 Stripe TEST no telemóvel** (se quiseres fechar compra nova nesta ronda):
   - Conta compradora no TCL (a mesma ou a que o director indicar).
   - Fluxo: artigo → checkout → ecrã **Confirmar compra / Pagar** → Stripe TEST.
   - Cartão teste Stripe: `4242 4242 4242 4242`, data futura qualquer, CVC qualquer, morada PT se pedir.
   - Diz-nos quando estiveres **no ecrã Stripe** (ou «Confirmar compra») e fazemos captura/fecho.
2. **Opcional Hub:** login no browser com a **mesma** conta do TCL e confirma 13,25 € em Encomendas → Comprado (a sessão actual do Hub é outra conta: só cancelados C3-243).

Até colaboração A5 → item fica **PARTIAL**, não BLOCKED.

---

## Limitações / ambiente

- Supabase project Fleaber (`xmtzkvtnxnbxodjtxcbn`) MCP: **INACTIVE** — sem SQL directo nesta ronda; UI + dumpsys + HTML Hub.
- Taps PowerShell iniciais corromperam PNG (`>`); capturas válidas via `cmd` / Python binário.
- Sem lives activas deixadas a correr; só abertura de GRAVADO.
