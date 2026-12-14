# E373 remaining after Mission 321 C1 (honest)

- Source: `309-C3-E373-MASTER-POS-320C1.zip` → `FAIL_POR_REPARAR_LM.csv` rows: **147**
- OWNs in E373 owns_list: **19**
- OWNs with FIXED_CODE mention in `IDS_REPARADOS_321_C1_E01.md`: **21**
- LMs mentioned in IDS: **7** (IDS is OWN/cluster-oriented — most of 147 LMs still POR_REPARAR until Owner/C3 PASS FIRME or explicit FIXED_CODE+map)

## Gate

- **NO-GO** · Stripe TEST · DPD OFF · PROD
- **Do not hand to C3** until E373 POR_REPARAR code work is exhausted (Owner-deferred exceptions only).
- **PASS FIRME** still Owner/C3 after FIXED_CODE complete.

## OWNs (E373 list)

- `OWN-E86-ANUNCIOS-REFS-COM-ERROS` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-AUTO-FEEDBACK-CRON-MISSING` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-CHAT-CARDS-DUP-ALL` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-CHAT-HEADER-PRICE-LIST-NOT-OFFER` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-CONJUNTO-RESERVAR-BELOW-FOLD` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-COOKIE-BANNER-NOT-MOUNTED` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-DIRETOS-WEB-ROUTE-HOME` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-GRAVADO-RESERVAR-SOLD` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-HAND-CHAT-DUP-CARDS` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-HUB-NOVO-ANUNCIO-FOTO-GALERIA` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-LEGAL-ANON-OPENS-CONTA-SHELL` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-LEGAL-FOOTER-OPENS-HOME` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-MKT-HEART-OPENS-PDP` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-MSG-LIST-SORT-ON-CANCEL` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-NOTIF-ENCOMENDAS-NO-NAV` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-OFFER-ACCEPT-MULTI-CARD` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-OFFER-CHAT-STALE-AFTER-PAY` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-SEARCH-CARD-OPENS-GRAVADO` — FIXED_CODE claimed in IDS (≠ PASS FIRME)
- `OWN-E86-STOCK-HELD-AFTER-CANCELLED-OR-UNPAID` — FIXED_CODE claimed in IDS (≠ PASS FIRME)

## POR_REPARAR LM by modulo (E373 CSV still open)

- Dinheiro · Stripe/carteira/reembolso: 31
- Outros: 27
- Segurança · grants/RLS/RPC: 21
- Checkout · reservas/stock/expire: 12
- Encomendas · logística/DPD: 11
- FleaHub · web/deeplinks/UX: 7
- Contas · auth/perfil: 6
- Mensagens · chat/ofertas/notificações: 4
- 301_novo: 3
- Encomendas: 2
- A2 money: 2
- CIC-08-LEGAL-AJUDA-ADMIN: 2
- Diretos · live/vídeo: 2
- Autenticação e contas: 1
- Mensagens e ofertas: 1
- Checkout e pagamentos: 1
- Checkout guest: 1
- DPD / Feature flags: 1
- Auditoria 297: 1
- Auditoria A4 297: 1
- Stripe e dinheiro: 1
- A3 297.3: 1
- A3 299: 1
- A4 299: 1
- A4 blind: 1
- Checkout: 1
- CIC-01-DIRETO: 1
- Mensagens: 1
- : 1
- Avaliações / reviews: 1

## Classification snapshot

- Rows with FAIL_ATUAL / estado FAIL: **12** (priority code/BD)
- Rows mainly `necessidade_revalidacao=SIM` without FAIL_ATUAL: **6** (often Owner retest after FIXED_CODE clusters)
- Owner-deferred this goal: DPD real labels; PASS FIRME package

## FAIL_ATUAL sample (first 40 ids)

- `None` · Checkout e pagamentos · Expire Stripe session on cancel
- `None` · Encomendas · Resume pending pay
- `None` · Auditoria 297 · RT-SESSION-EXPIRE-RESUME
- `None` · Auditoria A4 297 · DPD legacy 3.49 with rates/home flags OFF
- `None` · A2 money · apex /g/pay 404
- `None` · A4 blind · buyer REST underpay offer
- `None` · 301_novo · stripe-success/cancel → landing/Diretos; /g/pay SPA soft-404
- `None` · 301_novo · apex / 404 (deploy gap)
- `None` · 301_novo · robots/sitemap/legal/health 404
- `None` · Checkout · Cancel deixa CS aberta; pay cobrado sem encomenda
- `None` · CIC-08-LEGAL-AJUDA-ADMIN · Índice legal: privacidade, termos, reembolsos, cookies, eliminação de conta
- `None` · CIC-08-LEGAL-AJUDA-ADMIN · Banner de consentimento de cookies no Hub (preferência guardada)

## Next C1 executable (not Owner-assist)

1. Exhaust OWN/FILA items still missing FIXED_CODE proof
2. Stripe cancel/orphan session LMs (00683 cluster) if code gaps remain
3. Security residual LMs not covered by LM-01179 batches
4. Small UX FILA (notif, search, gravado sold) verify code+shot
5. Keep ZIP/IDS honest — never claim PASS FIRME

## FAIL_ATUAL status after this round (FIXED_CODE / live — not PASS FIRME)

| ID | Status |
|---|---|
| F-A4-301-008 robots/sitemap/health | FIXED_CODE+LIVE 200 |
| F-A4-301-007 apex / | LIVE 200 |
| RT-A2-299-004-GPAY-APEX | LIVE 302→200 fleahub/g/pay |
| F-A4-301-009 stripe bridges | LIVE 200 (prior Hub bake) |
| MAN-GAP-LEGAL | FIXED_CODE App login+registo links; Hub legal SPA prior |
| MAN-GAP-COOKIES | FIXED_CODE Hub banner mounted (prior shots) |
| RT-A4-295-002 / F-A2-3011-002 orphan CS | BD clean 30d; Stripe expire cycle still Owner/C3 |
| RT-A2-295-002 / RT-SESSION-EXPIRE-RESUME | Needs Owner cancel→expire→resume cycle |
| RT-A4-299-012 underpay offer | Code binds exist (CPI); Owner/C3 RT retest |
| RT-F-A4-297-010 DPD legacy 3.49 | **Owner-deferred** (DPD OFF / NO-GO) |

## Still open for C1 executable (non-Owner)

- Map remaining ~135 POR_REPARAR LMs (mostly Dinheiro/Segurança/Outros) to FIXED_CODE or explicit Owner-defer
- Security residual beyond LM-01179 batches if any
- Small UX LMs not covered by OWN clusters
