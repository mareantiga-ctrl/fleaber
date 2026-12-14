# Checkpoint — 321 C1 E01.3 L1–L10 + confirm-email 404

**Europe/Lisbon:** 2026-12-14 ~15:34  
**Branch:** `cursor/nif-billing-seller-types-8900`  
**Git:** `32e8787415026c142caf4111707cbcfe773d6dbc`  
**ZIP:** `C:\Users\Casa\Desktop\Fleaber\fleaber\00-fleahub-zips\321-C1-E01.3-l1-l10-confirm-email-20261214_153431.zip`  
**SHA256:** `6A1B45E30A14D6610CC758357A7546F8A70BE0B2BDAD10CD57A6926AEA4D27C7`

## Confirm-email 404

| | |
|---|---|
| **Cause** | Hub bake omitted `website/auth-callback/`; Caddy rewrites `/auth-callback/*` → missing `index.html` → **404**. Web `/fleahub/index.html` → HubNotFound («Esta página não existe»). |
| **Fix** | Restore + publish apex bridges; bake keeps them; `emailConfirmRedirectTo` web → `/fleahub/auth-callback`; bridge auto-forwards; `verifyOTP` uses `type` from URL (signup≠recovery). |
| **Prove** | `https://fleaber.pt/auth-callback` → 200; `/fleahub/auth-callback` → 200; Hub stamp `3210-c1-e01-post-e373-20261214_152910`. |

## L1–L10

Locked in `DECISIONS_MASTER_NIF_SELLER_321.md` + `L1_L10_PT.md`. Migration applied PROD: all `seller_kind=undeclared` (12), `can_sell` true count 0, IVA 23% config, `real_emit_allowed=false`. APK 3210 on TCL+Redmi.

## Flags

Stripe TEST · DPD OFF · NO real money/fiscal emit · NO-GO · `goal_complete=false` · C2/C3 standby · Manual Conta/gate after SIM unlock.
