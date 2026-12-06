# C1 — Matriz de implementação Missão 311

**Maintainer:** A4 · **Atualizado:** 2026-12-06 Europe/Lisbon · Fecho · A2 #38 + **A1 #39**  
**Master tip:** `dfc32fb` (#37) · A2 [#38](https://github.com/mareantiga-ctrl/fleaber/pull/38) · A1 [#39](https://github.com/mareantiga-ctrl/fleaber/pull/39)  
**Runtime:** APK **3111** · Hub **311-C1**  
**Missão:** **NÃO ENCERRADA** · fecho **IN_PROGRESS** · **≠ C3 PASS**  
**Política:** NO-GO · C3 matriz **927 intacta** · **FIXED_IN_PROD ≠ C3 PASS** · Stripe TEST · DPD OFF  
**Rule:** `311-C1-E0x.zip` · archive prior · SHA in chat

### Pack (this seal)

| Campo | Valor |
|---|---|
| ZIP | `C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\311-C1-E01.zip` |
| SHA-256 | `D58011D81660DFD335CC8A59571A24AC2B4EAD86D1A493F6C2C4128728B7FF92` |
| Bytes | `137824613` |
| Folded | A2 TRUNCATE #38 + A1 state NULL #39 (170→51 justified) |
| Prior | `_archive_311/` |

---

## Fecho definitivo — queue

| Track | Owner | Estado | Acção |
|---|---|---|---|
| **TRUNCATE anon `user_blocks`/`user_reports`** | A2 | **FIXED_IN_PROD** · ≠ C3 PASS | [#38](https://github.com/mareantiga-ctrl/fleaber/pull/38) · 42501 |
| **`products.state IS NULL`** | A1 | **FIXED_IN_PROD** · ≠ C3 PASS | [#39](https://github.com/mareantiga-ctrl/fleaber/pull/39) · 170→**51** residual justified · listed/sold NULL **0** |
| **AD-311-03 + phones** | A3 | **IN_PROGRESS** | Free phones · parity |
| **Regression spot** | A3 | **IN_PROGRESS** | Prior 311 only |
| **A4 E01 pack** | A4 | **RESEAL** (A1+A2 folded) | await A3 |
| **C1 revisão** | C1 | **WAITING** | After A3 |

### A1 residual 51 (justified)

37 pure drafts · 12 unpublished no-mode · 1 live-only no-mode · 1 owner_guard price=0 blocked

## Already closed (prior · ≠ C3 PASS)

AD-311-01/02/04 · F-309-* · RT-297 · stock · REG · bake/Hub — **PASS** · AD-311-03 prior **N/A**

## Placar C3 (só leitura)

927 · 810+4 · 51/45/16/1 · **0** fechadas por 311 · **NO-GO**

## Changelog (A4)

| Quando | O quê |
|---|---|
| **2026-12-06 A1 #39** | state NULL **FIXED_IN_PROD** 170→51 · listed/sold 0 · folded E01 · **≠ C3 PASS** |
| **2026-12-06 A2 #38** | TRUNCATE **FIXED_IN_PROD** folded E01 |
| **2026-12-06 fecho** | Owner GO · tip `dfc32fb` · 927 intacta |

