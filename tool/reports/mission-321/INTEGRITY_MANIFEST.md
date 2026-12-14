# INTEGRITY MANIFEST — Mission 321-C1-E01.1 (checkout FK / hygiene / host)

| Campo | Valor |
|---|---|
| Branch tip | d44ad9d47bfe6129c6140cb2450f0a4b622ca05a |
| Hub tip | `bae10cbf` (Hub UX 01260 in tree — **rebake pending** for live Hub) |
| Hub fleaber_build | `3210-c1-e01-post-e373-20261214_110259` |
| APK 3210 SHA256 | `A0CF7054…` (a11y/password/title need **rebake** for phones) |
| ZIP | `00-fleahub-zips/321-C1-E01.1-checkout-hygiene-*` |
| Apex | Caddy `@sensitiveProbe` 404 live · `/version` JSON Content-Type |
| PROD mig | `20261214130000_c1_321_checkout_attempt_fk_quote_bind_batata.sql` applied |
| Edges redeployed | CPI + ops-stripe-ro-probe + ops-refund-quarantine-test + CORS consumers |
| refund-order | **not** redeployed — 308.2 drift PROD ahead of repo |
| Flags | Stripe TEST · DPD OFF · PROD · NO-GO |
| Honest remainder | open_c1 **56** · owner_defer **22** · claimed **70** — `provas/honest_remainder_sweep_321.json` |
| PASS FIRME | Owner/C3 only |
| C3 handoff | **blocked** — open_c1 not exhausted |
