# E373 remaining after Mission 321 C1 (honest — updated 2026-12-14 ~12:50 Europe/Lisbon)

Source CSV: **147** POR_REPARAR rows (unchanged until C3 remap).

After FIXED_CODE claims + Owner-defer (see `provas/honest_remainder_sweep_321.json`):

| Bucket | Count |
|---|---:|
| FIXED_CODE claimed (LM ids) | ~62 |
| **open_c1** (still executable / triage) | **~66** |
| owner_defer | **20** |
| owner_assist_retest (PASS reval) | **2** |

**NO-GO · not C3-ready · `goal_complete=false`**

## Owner-defer only (this tip rule)

| ID | Why |
|---|---|
| LM-00683 / 00684 / 00719 | Owner Stripe TEST cancel→expire→resume |
| LM-01381 | Platform publishable anon JWT |
| LM-01324 / 01221 | Finance orphan heal Owner-assist |
| LM-01565 | AASA TEAMID — Owner iOS |
| DPD label/carrier cluster (00706, 00748, 01056, 01090, 01112, 01119, 01205, 01240, 01332, 01397, 01398, 01404, 01538, …) | DPD OFF / NO-GO |

## FIXED_CODE this sweep (UX / host)

| ID | Proof |
|---|---|
| LM-01421 | `/version` JSON live (OVH file `version`); `/health` + `/version.json` OK — `apex_version_health_321.json` |
| LM-00899 / 00935 / 00936 / 00933 | Apex `/`, robots, sitemap, health, `/g/pay` live 200 |
| LM-00976 / 00977 | Legal + cookie OWN already FIXED_CODE |
| LM-01241 / 01243 / 01375 | Edge JWT inventory gated (prior) |
| LM-01301 / 01262 | Home a11y: separate Semantics Fleaber vs Notificações (+ identifier) |
| LM-01260 | Hide default title «O meu direto» on public live cards (app + Hub) |
| LM-01355 | Password client min **8** (registo / nova senha / conta) |
| LM-00985 / 01600 | diretos-web bridge + msg-list sort OWN |

## Still open_c1 (honest — sample; full list in JSON)

Checkout/stock: 00954, 01109, 01230, 01232, 01339, 01402, 01552…  
Security/hygiene: 01237, 01248, 01330, 01349, 01382, 01469…  
Money residual: 01351…  
UX/other: 01279, 01355 done, 01517…, 01608, 01618…

Full: `tool/reports/mission-321/provas/honest_remainder_sweep_321.json` → `open_c1`.

## Next C1

1. Continue open_c1 code fixes (checkout bind FK, password server align if needed, JWT hygiene in reports, historical pago signals)
2. Hub rebake when batching UX (01260 Hub already in tree — needs publish for live Hub)
3. APK bake for Home a11y + password + live title
4. **No C3** until open_c1 exhausted or Owner-deferred
