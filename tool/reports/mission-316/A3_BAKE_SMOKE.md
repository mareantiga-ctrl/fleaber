# Mission 316 — minimal smoke (repaired surfaces only)

**Tip:** `7f9d43a` · APK **3160** · Hub **316-C1-E01** / `﻿3160-c1-e01-20261209_090551`  
**Phone:** ONE only `a698f0de` (TCL) · FIXED ≠ C3 PASS · NO-GO

| Surface | Expect | Result |
|---|---|---|
| APK install | versionCode=3160 | PASS `versionCode=3160 minSdk=24 targetSdk=36 versionName=1.0.0` |
| Hub stamp | 3160-c1-e01… | PASS `﻿3160-c1-e01-20261209_090551` |
| Stripe bridges | HTTP 200 | PASS `https://fleaber.pt/stripe-success=200, https://fleaber.pt/stripe-cancel=200, https://fleaber.pt/fleahub/stripe-success=200, https://fleaber.pt/fleahub/stripe-cancel=200` |
| PROD ref APK | prod hits / test 0 | PASS (bake gate) |
| Phone freed | force-stop | PASS pid_after=STOPPED |
| G12 guest wall | unrepaired | MASTER_GATE unrepaired |
