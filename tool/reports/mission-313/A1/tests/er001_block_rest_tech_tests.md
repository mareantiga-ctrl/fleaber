# ER-001 — REST / SQL technical tests (PROD only)

**Project:** `bpmpkzwnrbmuqnhgdscf`  
**Forbidden:** `fxdknzrqjenzqcvnwqqq`  
**CredMan:** `FleaberProdPostgres` (pooler) for SQL; buyer JWT for REST.

## Positive

1. **Grants** — run `er001_user_blocks_block_privs.sql` → `PASS_grants_match_ignore_duplicates_design` (`UPDATE=false`, `INSERT=true`).
2. **First block (REST)** — authenticated buyer JWT:
   ```http
   POST /rest/v1/user_blocks?on_conflict=blocker_id,blocked_id
   Prefer: resolution=ignore-duplicates,return=minimal
   { "blocker_id": "<buyer>", "blocked_id": "<peer>" }
   ```
   Expect **201/200**; row exists for `(blocker_id, blocked_id)`.
3. **Idempotent re-block** — repeat same POST. Expect **success** (no 42501); still one row.
4. **Unblock** — `DELETE /rest/v1/user_blocks?blocker_id=eq.<buyer>&blocked_id=eq.<peer>` → 204; row gone.

## Negative

1. **merge-duplicates (legacy bug)** — same POST with `Prefer: resolution=merge-duplicates` → expect **42501** / permission denied (proves UPDATE still absent — do not “fix” by granting UPDATE).
2. **Self-block** — `blocked_id = blocker_id` → CHECK `23514` or RLS reject.
3. **Guest / anon** — no JWT or anon key INSERT → denied.
4. **Client self-target** — App/Hub helper with `targetUserId == currentUserUid` → silent return (unchanged).
5. **Guest client** — empty uid → SnackBar «Inicia sessão…».

## App / Hub retest (independent · ≠ C3 PASS)

- Peer profile → ⋮ → Bloquear → confirm → snack «Utilizador bloqueado.» (no Postgres snack).
- Repeat Bloquear → still success (idempotent).
- Desbloquear (App) → success.
- Hub ⋮ Bloquear same helper.
