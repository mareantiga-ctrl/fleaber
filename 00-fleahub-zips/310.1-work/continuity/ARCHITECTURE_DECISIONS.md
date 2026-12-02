# ARCHITECTURE_DECISIONS — still-valid seed

**Updated:** 2026-12-02 Europe/Lisbon · A1 Mission 310.1 · no secrets  
Source priority: owner + Master Control + 300.1 docs + 303 agendas + 310/310.1 env gate. Not a full ADR corpus.

| Decision | Status |
|----------|--------|
| **Authorized Supabase for delivery = PROD only** `bpmpkzwnrbmuqnhgdscf` | **In force** (310 / 310.1) — TEST `fxdkn…` forbidden for App/Hub/EF delivery |
| Stripe TEST / DPD QA **inside** PROD Supabase until GO | **In force** — never confuse with Supabase TEST |
| Silent TEST fallback in product/release builds | **Forbidden** — `supabase.dart` fail-closed + delivery gate |
| Pending reservation does not soft-hold / block stock; 45min TTL | **In force** (300.1) |
| No €1 minimum / no 40% proposal floor | **In force** |
| Financial money fields immutable (client cannot null CS / patch money) | **In force** — cancel via secure RPC |
| Marketplace guest browse/pay paths must work without inventing RLS holes | **In force** — 304 GRANT on `batata_is_admin` is narrow fix; retest |
| DPD comercial OFF until approved; QA mode for proofs | **In force** |
| Stripe TEST until GO | **In force** |
| ship_by commercial OFF per brief | **In force** |
| Facebook «Ver reservas» destination | **Open** — needs Master (`AGENDA_C1_MASTER_FB_RESERVAS.md`) |
| Order cycle should expose intermediate carrier phases before feedback | **Owner insisted 303** — not restored in 304 |
| Tips/rifas belong in live (not a defect outside live) | Owner #50/#60 |
| Encomendas live on landing, not inside player | Owner+C3: not a defect |
| Create sheet / primary CTAs / elevation tokens | Repo `.cursorrules` — FleaberCreateSheet, FleaberPrimaryButton, FleaberElevation |

Implemented code that contradicts an approved decision is a defect, not a new decision.
