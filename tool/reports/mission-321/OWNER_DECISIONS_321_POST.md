# Owner+Master decisions pós-321 (resume HARD IDLE)

**Europe/Lisbon:** 2026-12-14 ~14:50  
**Bake tip (Hub/APK):** `43b19f09` · **docs tip:** (this commit)  
**Flags:** Stripe TEST · **DPD OFF** · **NO-GO** · PROD only · **no auto-C3** · `goal_complete=false`

Source order: Owner+Master message (resume from HARD IDLE).

---

## 1) Stripe TEST cycle — remain OWNER_DEFER (3)

| ID | Decision |
|---|---|
| LM-00683 | **OWNER_DEFER** — retest cancel→expire→resume with **Owner+C3 later** |
| LM-00684 | idem |
| LM-00719 | idem |

No C1 code cycle now.

---

## 2) DPD commercial — OFF / NO-GO (13)

| IDs | Decision |
|---|---|
| LM-00706, 00748, 01056, 01090, 01112, 01119, 01205, 01240, 01332, 01397, 01398, 01404, 01538 | Keep **commercial DPD OFF**. Activation deferred to **launch prep**. **NO-GO** until then. |

---

## 3) Finance orphans — leave TEST/history (8)

| IDs | Decision |
|---|---|
| LM-01221, 01324, 01351, 01361, 01369, 01537, 01541, 01563 | **Leave as-is** (TEST/legacy data). **Purge at pre-launch cleanup**. Do **not** heal history now. |

### Finance *logic* defects — already FIXED_CODE (confirm)

From `IDS_REPARADOS_321_C1_E01.md` (not PASS FIRME):

- Underpay floor / offer amount guards (LM-00918/00913)
- Settle mismatch CPI + webhook ledger (LM-01052/01350/01235/01535/01536)
- Commission liquidate prefers protection_fee (LM-00798)
- Quarantine enforce `batata_order_is_finance_quarantined` (LM-01564)
- Tip secret live-key reject (LM-01234)
- Orphan payment_succeeded probe clean 90d (LM-01556)

**Conclusion:** current finance *logic* is FIXED_CODE; the 8 orphans are **data**, not open logic bugs.

---

## 4) Platform / ops (13) — authorized actions

| ID | Owner decision | C1 action this round |
|---|---|---|
| LM-01162 | Keep **PROD only**; TEST stays suspended | Document ACCEPT |
| LM-01225 / 01228 | Regularize mig history **if C1 can** | Probe + document / align if possible |
| LM-01349 / 01561 | Credential rotation + plaintext secrets | **WAIT pre-launch** — document only |
| LM-01360 | Commercial automations OFF | Keep OFF — document |
| LM-01371 | Investigate Edge/cron timeouts; fix only if real ops compromised | Investigate + document / fix if needed |
| LM-01381 / 01532 / 01544 | Accept anon JWT + Auth public settings if SDK-expected / no sensitive leak | Document ACCEPT |
| LM-01386 | Delete redundant old QA APKs; keep current + needed backups | Execute disk hygiene |
| LM-01396 | Keep using pooler | Document ACCEPT |
| LM-01517 | pg_net ACL: fix if possible OR document exact `supabase_admin` intervention | Probe + fix or document |

---

## 5) Apple / iOS (2)

| ID | Decision |
|---|---|
| LM-01529, LM-01565 | **Defer to iOS launch phase** |

---

## 6) Assist retest (2)

| ID | Decision |
|---|---|
| LM-00656, LM-00894 | Retest with **Owner+C3 later** (PASS FIRME) |

---

## Explicit non-actions

- **No auto-C3**
- No Hub/APK rebake unless code changes this round
- No finance orphan healing
- No DPD activation
