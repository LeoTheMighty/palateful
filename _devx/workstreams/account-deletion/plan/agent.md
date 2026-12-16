# Plan — Account Deletion

<!-- Stage: Plan. Gate: `devx gate coverage 78df0d` (plan mode). -->

## Current state

- No deletion route: `services/api/src/routers/v1/user_router.py` has one DELETE (`/me/push-tokens`, line 106).
- Three auth paths re-provision a missing user (`services/api/src/dependencies.py:148,366`, `services/api/src/mcp_server/auth.py:159`).
- No Auth0 Management client; no tombstone table.
- Profile → Account offers Logout only (`app/lib/features/profile/profile_screen.dart:880-895`).
- `app/web/privacy.html` says deletion is by email (§7), chats are not persisted, diagnostics are not per-person.

## Desired state

- `DELETE /v1/users/me` erases the account in one transaction, deletes the Auth0 identity before commit, writes a tombstone and audit row, purges media after commit; refuses admins; answers 503 until Leo provisions the M2M secret.
- All three auth paths refuse a pre-cutoff token for a deleted identity and never write a row for it.
- Profile → Account → Delete account opens a typed-confirmation screen; success signs the user out.
- The privacy policy states what deletion removes, hands over and keeps.

## What we're NOT doing

- `/delete-account` web page, AI-consent prompt, OpenAI recipe-content policy line (APP_STORE_RELEASE B2/B5/B4).
- `app/web/privacy.html` — owned by story **pvpol1** (privacy rewrite + `/delete-account` page; coordinated across sessions 2026-12-11). This workstream hands it the facts (design/research.md RQ5–RQ6, the screen copy) and E-7 as its acceptance check; E-7 stays RED here until pvpol1 lands.
- Terraform beyond the three `AUTH0_MGMT_*` task-definition lines (added once Leo's keys existed, D-9): the secret keys and the S3 noncurrent expiry (#160) are Leo's, listed in `MANUAL.md`.
- Changing `services/api/scripts/delete_user.py` — its gaps are filed as a debug item.
- `app/pubspec.yaml` version bump (owned by the release that carries this), anything under `app/android/` or `app/ios/`.

## Risks

| Risk | Phase | Blast radius | Rollback |
|---|---|---|---|
| The guard adds a query to every authed request on three paths; a bug there locks everyone out | 1 | high | Revert-safe before any tombstone exists: the table is empty until phase 3 is live, so a guard bug shows as a query error in tests, not refusals; revert the phase. |
| The new code rolls before its migration: `terraform-prod`'s apply starts the API rollout and `run-migrator` runs after it | 1 | low now, high at store launch | Only the guard (a `before_create` hook: first sign-in or re-provision) and the `erase_user` tombstone INSERT touch `deleted_identities`, so existing users are unaffected; in the window those two 500 with nothing changed. Filed as `debug-deployord1`, which blocks `iship1`. Downgrade drops the table. |
| Erasure SQL deletes rows another member still needs | 2 | high | Not revert-safe once run in prod — data is gone. Mitigation is E-4 on a real schema before the endpoint can be called. The endpoint is live from the merge's deploy (D-9), so E-4 and the merge review are the gate. |
| Auth0 Management behaviour differs from the documented 204/404 | 3 | med | Endpoint fails closed (rollback, 503); fix forward. |
| Real-DB tests need Postgres locally; CI has it | 2, 3 | low | They error (not skip) without Postgres; CI's `test` job has one. Run locally against a pgvector container. |
| Shared files with shake-to-report (`profile_screen.dart`, `app_router.dart`) | 4 | low | Hunks kept to the Account section and one `GoRoute`; resolve trivially on rebase. |
| One PR for five phases (the dispatching request requires a single PR against `main`) instead of one PR per phase (D-12) | all | med | Phases land as separate commits on one branch; review commit by commit. |

## Expectation coverage

| E-id | Priority | Verified in phase | Validation type | Eval artifact | Coverage |
|---|---|---|---|---|---|
| E-1 | P0 | 1 | tests-first | `services/api/tests/test_account_deletion_reprovision.py` | full |
| E-9 | P2 | 1 | tests-first | `services/api/tests/test_account_deletion_reprovision.py` | full |
| E-4 | P0 | 2 | tests-first | `services/api/tests/test_account_erasure.py` | full |
| E-5 | P1 | 2 | tests-first | `services/api/tests/test_account_erasure.py` | full |
| E-2 | P0 | 3 | tests-first | `services/api/tests/test_account_deletion_endpoint.py` | full |
| E-3 | P0 | 3 | tests-first | `services/api/tests/test_account_deletion_endpoint.py` | full |
| E-8 | P1 | 3 | tests-first | `services/api/tests/test_account_deletion_endpoint.py` | full |
| E-6 | P0 | 4 | tests-first | `app/test/features/profile/delete_account_screen_test.dart` | full |
| E-7 | P1 | 5 | tests-first | `_devx/workstreams/account-deletion/evals/E-7_privacy_claims.sh` | full |

## Phase checklist

- [ ] Phase 1: Tombstone and re-provisioning guard (dev spec: adl101)
- [ ] Phase 2: Account erasure (dev spec: adl102)
- [ ] Phase 3: Deletion endpoint, Auth0 Management client, media purge (dev spec: adl103)
- [ ] Phase 4: In-app delete-account flow (dev spec: adl104)
- [ ] Phase 5: Privacy policy and operator docs (dev spec: adl105)

## Execution graph

```yaml
phases:
  - { id: 1, depends_on: [] }
  - { id: 2, depends_on: [1] }
  - { id: 3, depends_on: [2] }
  - { id: 4, depends_on: [3] }
  - { id: 5, depends_on: [3] }
waivers: []
```

## Phases

### 1. Phase: Tombstone and re-provisioning guard

**Overview**: lands the table and the guard first, so that by the time anything can delete a user, no token can bring one back.

**Files**:
- `libraries/utils/utils/models/deleted_identity.py` — new `DeletedIdentity` model.
- `libraries/utils/utils/models/__init__.py` — export it (if the package lists models).
- `services/migrator/migrations/versions/20261211000000_add_deleted_identities.py` — revision `deletedids01`, down `userblocks01` (chain `devrequests01` → `aiconsent01` → `userblocks01` → `deletedids01`).
- `libraries/utils/utils/classes/error_code.py` — codes 45–49.
- `services/api/src/account_deletion/__init__.py`, `services/api/src/account_deletion/guard.py` — digest + sync/async `refuse_if_deleted`.
- `libraries/utils/utils/services/database.py`, `libraries/utils/utils/services/async_database.py` — `find_or_create_by(..., before_create=)` hook, run inside the lock after the lookup misses.
- `libraries/utils/test/` — unit tests for the hook (utils suite).
- `services/api/src/dependencies.py` — pass the guard as `before_create` in both `get_current_user*`.
- `services/api/src/mcp_server/auth.py` — same in `_authenticate`.
- `services/api/tests/account_deletion_harness.py` — throwaway real-DB fixture (pattern: `services/api/tests/devreq_harness.py:201`).
- `services/api/tests/test_account_deletion_reprovision.py` — E-1, E-9.

**Context**: design § The guard. READ COMMITTED ordering argument; e2e bypass untouched.

**Verification plan**:
- Type: tests-first
- Success criteria:
  - each of the three paths returns 401 `ACCOUNT_DELETED` for a pre-cutoff token and leaves 0 `users` rows;
  - with the deletion committed between guard and lookup (injected), the guard-after-lookup order still refuses;
  - a post-cutoff token provisions a fresh user (E-9); a token for an unrelated identity is unaffected.

**Tasks**:
- [ ] T1.1 model + migration + error codes — files: `deleted_identity.py`, migration, `error_code.py`
- [ ] T1.2 guard module — files: `account_deletion/guard.py`
- [ ] T1.3 `before_create` hook + wire three auth paths — files: `database.py`, `async_database.py`, `dependencies.py`, `mcp_server/auth.py`
- [ ] T1.4 harness + E-1/E-9 tests

### 2. Phase: Account erasure

**Overview**: the transaction body — plan, clear blocking FKs, delete solo spaces, hand over shared ones, delete the user, tombstone, audit — with no HTTP surface yet.

**Files**:
- `services/api/src/account_deletion/erasure.py` — `erase_user`, `ErasureResult`, `HANDLED_BLOCKING_FKS`.
- `services/api/tests/test_account_erasure.py` — E-4, E-5 (+ negative control).

**Context**: design § Erasure steps 1–8; FK list in design/research.md RQ2.

**Verification plan**:
- Type: tests-first
- Success criteria:
  - seeded household: solo spaces and contents gone; shared book/list/calendar kept with the second member as owner; the user's events on the shared calendar owned by the new owner; the second member's own rows unchanged; telemetry/error rows unlinked; tombstone + audit row written; nothing committed by `erase_user` itself;
  - schema guard fails on an injected unhandled blocking FK.

**Tasks**:
- [ ] T2.1 planning queries + handover
- [ ] T2.2 blocking-FK clearing + deletes + tombstone + audit
- [ ] T2.3 E-4/E-5 tests

### 3. Phase: Deletion endpoint, Auth0 Management client, media purge

**Overview**: the HTTP surface and the identity deletion that makes the erasure safe to expose; 503 wherever the credentials are unset (prod has them, D-9).

**Files**:
- `services/api/src/account_deletion/auth0_management.py` — client + factory.
- `services/api/src/account_deletion/media.py` — `purge_user_media`.
- `services/api/src/api/v1/user/delete_account.py`, `services/api/src/api/v1/user/__init__.py` — `DeleteAccount` endpoint.
- `services/api/src/routers/v1/user_router.py` — `DELETE /me`.
- `services/api/src/config.py` — `auth0_mgmt_*` settings.
- `services/api/tests/test_account_deletion_endpoint.py` — E-2, E-3, E-8; client unit tests.

**Context**: design § Auth0 Management client, § Media purge, § Failure handling.

**Verification plan**:
- Type: tests-first
- Success criteria: per E-2, E-3, E-8 thresholds, against a real schema with Auth0 and S3 faked at the HTTP/boto boundary.

**Tasks**:
- [ ] T3.1 Auth0 client (+ unit tests for token caching, 204/404/5xx/timeout)
- [ ] T3.2 endpoint + router + settings
- [ ] T3.3 media purge + background task
- [ ] T3.4 E-2/E-3/E-8 tests

### 4. Phase: In-app delete-account flow

**Overview**: the store-facing entry point.

**Files**:
- `app/lib/core/services/api_client.dart` — `deleteAccount()`.
- `app/lib/features/profile/services/profile_service.dart` — `deleteAccount()`.
- `app/lib/features/profile/services/session_end.dart` — shared sign-out sequence.
- `app/lib/features/profile/delete_account_screen.dart` — the screen.
- `app/lib/features/profile/profile_screen.dart` — Account section button; `_logout` uses `endSession`.
- `app/lib/core/router/app_router.dart` — `/profile/delete-account`.
- `app/test/features/profile/delete_account_screen_test.dart` — E-6.

**Context**: design § The screen; test pattern `app/test/features/profile/export_collection_test.dart` (fake `ApiClient`/`AuthService` in GetIt).

**Verification plan**:
- Type: tests-first
- Success criteria: per E-6 threshold; `flutter analyze` clean of errors; `flutter test` green.

**Tasks**:
- [ ] T4.1 API + service methods
- [ ] T4.2 screen + route + profile entry + endSession
- [ ] T4.3 E-6 widget tests

### 5. Phase: Privacy policy and operator docs

**Overview**: tell Leo exactly what to provision, file what was found, and hand the policy facts to pvpol1 (which owns `privacy.html`; E-7 is its acceptance check).

**Files**:
- `MANUAL.md` — Leo's provisioning steps.
- `CLAUDE.md` — note beside `delete_user.py`: self-service path exists, the script differs.
- `DEBUG.md`, `debug/debug-<hash>-…-delete-user-script-shared-spaces.md` — the ops script's gaps.

**Verification plan**:
- Type: tests-first
- Success criteria: E-7 is RED only for the policy text pvpol1 owns (3 phrases missing, 2 contradictions), never for an eval error; `MANUAL.md` names every provisioning step; the in-app copy's retention numbers equal the code's (30-day purges, 7-day backups ≤ 30, 90-day Crashlytics).

**Tasks**:
- [ ] T5.1 hand policy facts + E-7 to pvpol1 (report)
- [ ] T5.2 MANUAL/CLAUDE/DEBUG entries
