# AC-0003 — post-auth App Home vs Hub (tech tests)

**IDs:** LM-00505 · LM-00507 · RT-D14-0402-HAP-0454 · RT-D14-0403-HAP-0456  
**PROD:** `bpmpkzwnrbmuqnhgdscf` · Stripe TEST · ≠ C3 PASS

## Cause

`HubActions.resolveAuthDestination` / `resolvePendingReturnTo` treated
`AppStateNotifier._redirectLocation` as authoritative even on bare App `/login`
(no `?returnTo=`). Stale `/fleahub` (in-app Hub Entrar cancelled, session
restore, prior Hub visit) hijacked post-auth → FleaHub experience instead of
App Home.

## Fix surface (single picker)

`HubActions.pickPostAuthDestination` — channel-aware:

| Input | Native App | Web Hub |
|---|---|---|
| Explicit `?returnTo=` / captured | honor | honor |
| Memory Hub path, no query | **ignore** (→ App Home) | honor |
| Memory App / Stripe path | honor | honor |

Hygiene: bare login scrub; signOut clears redirect; GoRouter `shouldRedirect`
refuses Hub memory on native.

## + tech tests

1. Unit: `test/hub_post_auth_destination_test.dart` — stale Hub ignored on App;
   explicit Hub returnTo kept; Stripe/App memory kept; web Hub memory OK.
2. Static contract: picker + `discardStaleHubMemoryRedirect` present in
   `lib/hub/hub_actions.dart`; login bare path calls discard.

## − tech tests (must not break)

1. Hub-initiated: `/login?returnTo=/fleahub` → Hub after auth.
2. Stripe `/stripe-success` deep link / memory → not classified as Hub handle.
3. App `requireAuth` memory (`/perfil`, `/homePage`) still returns after login.

## Manual retest (C3 later)

1. Cold App → login → **HomePage** (not FleaHub chrome).
2. App → Explorar FleaHub → Entrar → cancel/back → bare login → **HomePage**.
3. Logout → re-login App → **HomePage**.
4. Hub Chrome Entrar → Hub landing.
5. Stripe success/cancel deep link still resumes.
