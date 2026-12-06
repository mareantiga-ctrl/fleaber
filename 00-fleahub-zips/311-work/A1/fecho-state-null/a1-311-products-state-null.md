---
cursor:
  subagentId: "bc-72792ac5-e2e9-519c-b887-632c558bf167"
---

# A1 — products.state NULL remediation (Mission 311 fecho)

**Status:** DONE on PROD `bpmpkzwnrbmuqnhgdscf`  
**Branch:** `cursor/a1-311-products-state-null-f167`  
**Worktree:** `C:\Users\Casa\Desktop\Fleaber\fleaber-wt-a1-311-state-null`  
**Migration:** `20261206120000_a1_311_products_state_null_commercial_backfill_batata.sql` (after A2 truncate `20261206103000`)

## Result

| | Before | After |
|--|--------|-------|
| `state IS NULL` | 170 | **51** |
| listed NULL | 54 | **0** |
| sold NULL | 6 | **0** |
| filled | — | **119** via per-seller modal condition |

## Residual 51 (justified)

- 37 pure drafts (form allows NULL)
- 12 unpublished C3_AUDIT no seller mode
- 1 live-only no seller mode
- 1 owner_guard price=0 blocked (no price mutate)

## Proof paths (repo)

- `tool/reports/mission-311/A1/provas/A1_311_STATE_NULL_PROOF.md`
- `tool/reports/mission-311/A1/provas/A1_311_STATE_NULL_BEFORE.json`
- `tool/reports/mission-311/A1/provas/A1_311_STATE_NULL_AFTER.json`

## Notes for A4 / C1

- FIXED_IN_PROD ≠ C3 PASS
- Include proof in `311-C1-E01` ZIP
- Did not touch TEST `fxdknzrqjenzqcvnwqqq`
- Did not rewrite commercial flags (`is_draft`/`is_sold`/`list_on_marketplace`)
