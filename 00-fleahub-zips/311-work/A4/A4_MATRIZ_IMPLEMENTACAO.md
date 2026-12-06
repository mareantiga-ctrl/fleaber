# C1 — Matriz de implementação Missão 311

**Maintainer:** A4 · **Atualizado:** 2026-12-06 Europe/Lisbon · Fecho · **A2 #38 FIXED_IN_PROD**  
**Master tip:** `dfc32fb` (#37) · A2 [#38](https://github.com/mareantiga-ctrl/fleaber/pull/38) `e701df47`  
**Runtime:** APK **3111** · Hub **311-C1**  
**Missão:** **NÃO ENCERRADA** · fecho **IN_PROGRESS** · **≠ C3 PASS**  
**Política:** NO-GO comercial · C3 matriz **927 intacta** · **FIXED_IN_PROD ≠ C3 PASS** · Stripe TEST · DPD OFF  
**Rule:** cumulative `311-C1-E0x.zip` · archive prior · SHA in chat

### Pack (this seal)

| Campo | Valor |
|---|---|
| ZIP | `C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\311-C1-E01.zip` |
| SHA-256 | `0E962FF09DE969B301BF3E4C1F5569D31F9AF663931785A450C3E242239E7395` |
| Bytes | `138776335` |
| Sidecar | `.zip.sha256` |
| Folded | A2 TRUNCATE proofs + mig `20261206103000_…` + PR #38 |
| Prior | `_archive_311/` |

---

## Fecho definitivo — queue

| Track | Owner | Estado | Acção |
|---|---|---|---|
| **TRUNCATE anon `user_blocks`** | A2 | **FIXED_IN_PROD** · ≠ C3 PASS | [#38](https://github.com/mareantiga-ctrl/fleaber/pull/38) · 42501 |
| **TRUNCATE anon `user_reports`** | A2 | **FIXED_IN_PROD** · ≠ C3 PASS | same mig |
| **`products.state IS NULL` (170)** | A1 | **IN_PROGRESS** | Legitimate commercial mapping |
| **AD-311-03 + phones** | A3 | **IN_PROGRESS** | Free phones · parity |
| **Regression spot** | A3 | **IN_PROGRESS** | Prior 311 only |
| **A4 E01 pack** | A4 | **SEALED** (A2 folded) | reseal when A1/A3 land |
| **C1 revisão** | C1 | **WAITING** | After A1/A3 |

## Already closed (prior · ≠ C3 PASS)

AD-311-01/02/04 · F-309-001…007 · RT-297 · stock · REG · bake/Hub — **PASS**  
AD-311-03 prior — **N/A** (0)

## Placar C3 (só leitura)

927 · 810+4 · 51/45/16/1 · **0** fechadas por 311 · **NO-GO**

## Changelog (A4)

| Quando | O quê |
|---|---|
| **2026-12-06 E01+A2#38** | Fold TRUNCATE **FIXED_IN_PROD** + PR **#38** into E01 · SHA `0E962FF0…` · **≠ C3 PASS** · 927 intacta |
| **2026-12-06 fecho queue** | Owner GO · tip `dfc32fb` |
| **2026-12-06 REG+stock** | prior PASS · old packs archived |
