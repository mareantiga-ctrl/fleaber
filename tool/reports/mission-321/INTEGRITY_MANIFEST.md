# INTEGRITY MANIFEST — Mission 321-C1-E01.1 (Dinheiro settle/refund tip)

| Campo | Valor |
|---|---|
| Branch tip | (post-commit this round) |
| Hub tip | `bae10cbf` (unchanged) |
| Hub fleaber_build | `3210-c1-e01-post-e373-20261214_110259` |
| APK 3210 SHA256 | `A0CF7054AA96DCCC7094AD36A9787F0E93ADC42B15D1D7D30432DCDFE167B5FE` |
| ZIP | (this round — see `00-fleahub-zips/321-C1-E01.1-dinheiro-settle-*`) |
| Devices | TCL + Redmi · freed (prior install) |
| Flags | Stripe TEST · DPD OFF · PROD · NO-GO |
| Edge deploy | `create-live-tip-checkout` + `create-payment-intent` **redeployed PROD** via `tool/deploy_edge_functions_safe.ps1` + CredMan (2026-12-14 ~12:25 Europe/Lisbon) |
| BD | `batata_record_fleaber_commission_on_liquidate` prefers `protection_fee_cents` — applied PROD |
| PASS FIRME | Owner/C3 only |
| C3 handoff | **blocked** — POR_REPARAR not exhausted (auth EXECUTE / CORS / UX remain) |
| Honest remainder | `E373_REMAINING_AFTER_321.md` |
