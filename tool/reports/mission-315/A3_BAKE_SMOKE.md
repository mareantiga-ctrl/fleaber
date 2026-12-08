# A3 bake smoke — 315-C1-E01 (not C3)

**Tip:** `54c5a34` · **APK:** 3150 · **Hub:** 315-C1-E01 · **Phone:** JRK7AINR9DIJEQ8P

## Technical checks

| Check | Result |
|---|---|
| Tip contains #58–#61 | PASS |
| APK PROD strings / no TEST URL | PASS (`prod_ref_hits=15`) |
| Install versionCode=3150 | PASS |
| Hub stamp live `3150-c1-e01-20261208_090525` | PASS |
| Stripe bridges 200 | PASS |
| Caddy preserved | PASS |
| Unit live_row_playback_status 4/4 | PASS |
| Repair surface files present on tip | PASS |

## Explicitly NOT done

- C3 functional retest of Owner E87 nine
- Dual-device matrix
- Commercial GO / Stripe live / DPD ON

**Verdict:** bake smoke OK · **FIXED ≠ C3 PASS** · **NO-GO**
