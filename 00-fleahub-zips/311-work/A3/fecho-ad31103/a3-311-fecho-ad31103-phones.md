---
cursor:
  subagentId: "bc-6d515f1e-17ca-5bd6-bb5d-6d234d72b6b2"
---

# A3 Mission 311 fecho — AD-311-03 + phones

**When:** 2026-12-06 ~10:35 Europe/Lisbon  
**PROD:** `bpmpkzwnrbmuqnhgdscf` · Stripe TEST · NO-GO · FIXED ≠ C3 PASS

## AD-311-03 verdict: **PASS**

Seeded temporary no-handle commercial subject (QA `qa276-vendedor1`, handle cleared → slug `u838c3a00c5`, no PII), marketplace product `AD31103-NOHANDLE-SEED` / `0321a6e2-…`, then restored handle + unlisted seed.

| Check | Result |
|---|---|
| `profiles.handle` null + `hub_published=false` | OK |
| Public slug `u838c3a00c5` (uid fallback, no full_name) | OK |
| `batata_resolve_handle` found, `hub_published=false` | OK |
| `hub_products_public.seller_handle=u838c3a00c5` (anon REST) | OK |
| Hub Chrome profile `@u838c3a00c5` lists seed | **PASS** (`ad31103_hub_profile.png`) |
| App Redmi Marketplace lists seed 2,50€ | **PASS** (`ad31103_app_marketplace.png`) |
| Path `/fleahub/product/{id}` deep-link | 404 (hash/profile route OK; pre-existing Hub path quirk, not handle regression) |

## Bake / Hub publish: **SKIP**

A1 (state NULL) + A2 (TRUNCATE revoke) are DB-only. Phones already APK **3111**; Hub stamp **311-C1**. No client rebuild required.

## Regression spot (no full suite)

| Item | Spot |
|---|---|
| Tip `b7bfbd77` | `completed` |
| Order F-005 `65a3bde8` | `enviado` |
| Active lives | **0** |
| Anon TRUNCATE `user_blocks`/`user_reports` | still revoked (`anon=m` only) |
| `products.state IS NULL` | **51** remaining after A1 land (was 170) — A1/A4 ownership |

## Phones freed for C3

- TCL `JRK7AINR9DIJEQ8P` + Redmi `a698f0de`: `pt.fleaber.app` + Chrome **force-stop**
- Lives active = **0** · no Mux opened this turn

## Proofs for A4 → ZIP `311-C1-E01`

- `C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\311-work\a3-evidence\A3_311_AD31103_NO_HANDLE.json`
- `C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\311-work\a3-evidence\A3_311_AD31103_HTTP.json`
- `C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\311-work\a3-evidence\ad31103_hub_profile.png`
- `C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\311-work\a3-evidence\ad31103_app_marketplace.png`
- Script: `C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-311\A3\_scripts\a3_311_ad31103_seed_no_handle.py`
- Provas mirror: `C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\mission-311\A3\provas\`

## FSA-53

Ready for coordinator to mark done / hand proofs to A4 packer.
