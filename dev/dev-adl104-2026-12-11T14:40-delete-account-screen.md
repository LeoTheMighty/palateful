---
hash: adl104
type: dev
created: 2026-12-11T14:40:00-07:00
title: In-app delete-account flow
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
workstream: _devx/workstreams/account-deletion
phase: 4
status: in-review
owner: claude-session-01Dd56uAEBAfMcGZFscYUMmG
branch: feat/account-deletion
blocked_by: [adl103]
---

## Goal

Profile → Account → Delete account opens `/profile/delete-account`: what is deleted / stays / is kept, typed `DELETE`, single in-flight request, success signs out to login, failures keep the user signed in.

## Acceptance criteria

- [x] E-6: `flutter test test/features/profile/delete_account_screen_test.dart` from `app/` passes.
- [x] `flutter analyze --no-fatal-warnings --no-fatal-infos` has no errors; full `flutter test` green.
- [x] Diff in `profile_screen.dart` and `app_router.dart` limited to the Account section, `_logout`'s body, one import and one `GoRoute` (shared with shake-to-report). No `pubspec.yaml` version bump; nothing under `app/android/` or `app/ios/`.

## Technical notes

- PRD `_devx/workstreams/account-deletion/prd/agent.md`, design `_devx/workstreams/account-deletion/design/agent.md`, plan `_devx/workstreams/account-deletion/plan/agent.md` (this phase's section is the file and task list); decisions D-1…D-7 in `_devx/workstreams/account-deletion/decisions/2026-12-11-product-decisions.md`.
- RED artifacts are Gate-4 locked: make the code pass them; a genuinely wrong eval is `devx revise`, not an edit.
- All five phases land as separate commits on `feat/account-deletion` in ONE PR against `main` (the dispatching request requires a single PR, not merged — plan Risks).

## Status log

- 2026-12-11T14:40 — emitted by `/devx-plan` RED stage for workstream 78df0d (plan phase 4). Gate 4: PASS. Claimed by the same session; implemented on `feat/account-deletion`.
- 2026-12-11T16:10 — phase 2: spec ACs direct (v2 native); 3 ACs; workstream=account-deletion; red-artifacts=app/test/features/profile/delete_account_screen_test.dart (RED: 5× `RED[E-6:no-entry]` through the real `appRouter`).
- 2026-12-11T16:10 — phase 3: `DeleteAccountScreen`, route `/profile/delete-account`, Profile entry under Logout, `endSession` shared with Logout. Commit `927ff95b` (rebased from `4ab29fbc`).
- 2026-12-11T16:10 — phase 4: 1-agent single-pass adversarial review; 5 findings (2 HIGH, 1 MED, 2 LOW); ALL fixed — HIGH: the locked E-6 eval did not await `GetIt.reset()`, racing `setupDependencies` (its RED run had rendered Profile only on a retry after 5 GetIt errors) — corrected eval re-run against the RED commit in a throwaway worktree (5/5 `no-entry`, 0 GetIt errors) and re-stamped via revise; HIGH: the destructive button sat below the fold so taps missed — confirmation now pinned under a scrolling explanation; MED: 'Go back' called `context.pop()`, which throws on a direct web URL — `canPop` fallback; LOW: hardcoded `created_at` tripped `fixture_date_guard_test`; LOW: 503 copy named a mailbox (relay: the public alias has no MX yet) — now points at `palateful.app/delete-account` (pvpol1). re-review clean.
- 2026-12-11T17:20 — phase 5: local gates green on the rebased tree (api 2942 passed at 100.00% coverage; utils 923; api lint; flutter 1814 + 46; analyze 0 errors; CI grep guards).
- 2026-12-11T17:20 — phase 7: PR https://github.com/LeoTheMighty/palateful/pull/152 against `main` (all five phases, one PR). CI green at `3f187098` (devx-ci + CI & Deploy: success); merged `origin/main` (#148, DEBUG.md conflict) → re-running. **Not merged by an agent** — it deletes user data; Leo merges after provisioning (MANUAL.md).
