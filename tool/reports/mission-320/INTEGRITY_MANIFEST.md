# INTEGRITY_MANIFEST — Missão 320

**Momento:** pré-publicação (FIXED_CODE)  
**Data (UTC):** 2026-12-11  
**Autor:** C1 cloud `bc-9d1f850e`

## Baseline

| Campo | Valor |
|---|---|
| Missão anterior | 319 E105 six (`dcd4b688` / Hub `319-C1-E01`) |
| Baseline commit | `dcd4b6886eb72f31d8716fe6331b52c476dd2233` (PR #79 tip) |
| Baseline APK / Hub | APK 3190 / Hub `319-C1-E01` |

## Git

| Campo | Valor |
|---|---|
| Branch | `cursor/mission-320-e139-eleven-8260` |
| Commit efectivo | (tip after push) |
| Confirma tip 319? | sim — branched from `dcd4b688` |
| Untracked → tracked | migrations `20261211150000_*` · `20261211151000_*` |

## Builds

| Artefacto | Versão / stamp | Notas |
|---|---|---|
| Hub target | `320-C1-E01` / build `3200` | bake Windows (cloud VM sem Flutter/OVH) |
| APK target | `3200` | install JRK7 + a698 when bake OK |

## Backend

| Item | Valor |
|---|---|
| Migrações (repo) | `c1_320_status_chat_card_by_order_id_batata` · `c1_320_revoke_anon_signup_challenge_batata` |
| Migrações PROD | **PENDING** — Supabase MCP auth lacks `bpmpkzwnrbmuqnhgdscf` (only TEST/other); apply via Windows CredMan / dashboard SQL |
| Edge | `create-payment-intent` + `create-live-tip-checkout` — **PENDING deploy** same path |
| Apex HTML | `deploy/fleaber_pt/stripe-{success,cancel}/` — publish with Hub bake (live apex already G9 HTML) |
| Caddy | example updated to file_server apex (do **not** overwrite live Caddy if already serving apex HTML) |

## Flags

Stripe TEST · DPD OFF · ship_by OFF · NO-GO · FIXED≠C3 PASS

## Pacotes FIXED_CODE

| Pacote | LMs | Fix |
|---|---|---|
| A G9 | 00678 00734 00752 00753 00945 01582 | Edge App→303 apex HTTPS; App Links; marketplace resume→Mensagens; no Hub soft-fall |
| B | 01617 | status chat card prefers order_id-bound chat |
| C | 01615 | BundlePriceDisplay catch FormatException weight (319 _loadMeta kept) |
| D | 01616 | reviewed copy + isolate chat-msg RLS from Avaliar OK |
| E | 01515 01516 | revoke anon EXECUTE on signup challenge RPCs |

## Findings abertos

- PROD mig/edge deploy blocked on this cloud identity
- Hub/APK bake requires Windows bake host (Flutter + OVH SSH + adb)

## Backups recuperáveis

- Prior Hub `319-C1-E01` live · APK 3190 seals in Project store
