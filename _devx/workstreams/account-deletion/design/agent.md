# Design — Account Deletion

<!-- Stage: Design. Gate: `devx gate coverage 78df0d` (design mode). -->

## Overview

- **Objective**: a signed-in non-admin user deletes their own account from
  the app; the Auth0 identity, the account row, every space only they use and
  their media go; shared spaces pass to another member; no still-valid token
  can bring the account back; the privacy policy says exactly this.
- **Solution**: one `DELETE /v1/users/me` endpoint that, inside one database
  transaction, erases the user's rows (handing shared spaces over) and writes
  a tombstone, then deletes the Auth0 user, and commits only if that
  succeeded. Every user-creating auth path checks the tombstone after its user
  lookup. Media is purged after commit. The app adds a confirmation screen
  behind Profile → Delete account.

## Constraints

- Coverage is pinned at 100% (branch) for `services/api/src` (`services/api/pyproject.toml` `fail_under = 100`): every new line in `src/` needs a test.
- Routers are async (`get_current_user_async` + `AsyncDatabase`, `services/api/src/routers/v1/user_router.py:1-8`); the MCP path and the sync `get_current_user` (still used by `get_optional_user`, `require_admin`) are sync.
- No Auth0 Management client exists; `utils.services.auth0` only verifies JWTs against JWKS (`libraries/utils/utils/services/auth0.py:282`).
- Secrets reach ECS from the `auth0_secret_arn` JSON secret (`terraform/modules/ecs/main.tf:332-334`). A task definition that names a JSON key the secret lacks fails to start, so this change must not add terraform secret references before Leo adds the keys. Leo added them on 2026-12-16; the three references are now in this change (D-9).
- Postgres default isolation (READ COMMITTED — no `isolation_level` set in `libraries/utils/utils/services/database.py:43,91`).
- Do not touch `app/android/`, `app/ios/`, `app/pubspec.yaml` `version:`; keep `app/lib/main.dart` / `app/lib/core/router/app_router.dart` diffs minimal (shake-to-report shares them).

## Risks

- A valid pre-deletion token re-provisions the user → tombstone guard after lookup on all three paths → proven by E-1.
- The guard runs before the lookup and a deletion commits in between → the guard is placed after the lookup and E-1 injects exactly that interleaving → proven by E-1.
- Auth0 deletes the identity but the DB commit fails → Auth0 call is the last step before commit; DB errors (FK surprises) raise before it; a commit failure leaves rows intact and the account usable for a retry (Auth0 404 counts as success) → proven by E-3 (failure leaves rows) and E-2 (404 path).
- Erasure deletes other people's data or trips a blocking FK or CHECK → explicit handover + pre-clearing of every blocking key found in `Base.metadata` and of cooking logs the `ck_cooking_logs_target` CHECK would reject → proven by E-4; schema drift → E-5 (FK rules only — a new CHECK interaction is not detectable generically; E-4's household is the backstop).
- Transferring a default calendar collides with the new owner's own default (partial unique index on `calendars(owner_id) WHERE is_default AND archived_at IS NULL`, `services/api/src/dependencies.py:162-164`) → handed-over calendars get `is_default = false` → proven by E-4.
- Accidental deletion from the app → typed confirmation, disabled button, single in-flight request, server-side confirmation string → proven by E-6 and E-3.
- Privacy page promises what the code does not do → E-7 greps the promises.

## Trade-offs

- **Tombstone + iat cutoff over blocking (not deleting) the Auth0 user.** Blocking keeps the person's email and name in Auth0, which defeats deletion; deleting frees the identity, and the tombstone covers tokens already issued.
- **Guard on the create branch only, inside `find_or_create_by`'s advisory lock, over a guard on every request.** The hook runs after the lookup misses and before the insert, so it keeps the ordering guarantee and adds no query to the common path (every request of an existing user). Cost: after a same-identity re-signup, a pre-deletion token still unexpired reaches the *new* account of the same person; accepted (it is their account) and bounded by the token lifetime.
- **Raw SQL in one transaction over ORM cascades.** The ORM relationship cascades (`User.recipe_book_memberships` etc., `libraries/utils/utils/models/user.py:128-198`) cover only some tables and would load every row; the DB's `ON DELETE` rules plus a few explicit statements are the source of truth, as in `delete_user.py`.
- **Media purge after commit, best effort, over inside the transaction.** S3 cannot roll back; purging before commit could delete photos of an account that then fails to delete.

## Out of scope

- `/delete-account` web page (APP_STORE_RELEASE B2), AI consent (B5), "OpenAI processes recipe content" policy line.
- Switching `services/api/scripts/delete_user.py` to this erasure — filed as a debug item; it keeps today's behaviour.
- Terraform: the three secret keys (added 2026-12-16) and the S3 noncurrent-version expiry (#160) are Leo's. The three `AUTH0_MGMT_*` task-definition lines are in this change (D-9).
- Deleting Crashlytics/Firebase, Auth0 log, or OpenAI-retained copies.

## Assumptions

- Auth0 access tokens carry `iat` (standard for Auth0 JWT access tokens); a token without `iat` for a tombstoned `sub` is refused (fail closed).
- Auth0 refresh-token revocation after user deletion completes well inside one hour.
- Auth0 revokes Sign in with Apple tokens on user deletion when the Apple connection stores refresh tokens — unverified; Leo checks (L6b).
- Celery beat runs the 30-day purges in prod (`libraries/utils/utils/services/celery.py:41-65`) — scheduled in code, not verified against the deployment.
- Nothing sets `request.state.user` (grep: only readers in `services/api/src/middleware/error_tracking.py:65`, `latency_capture.py:78`), so no post-response write re-links the deleted id.

## Discarded considerations

- **Grace period** — needs a pending state every auth path honours plus a sweeper; Apple only requires initiation in-app (decision D-1).
- **Auth0 first, then the DB** — a DB failure after a successful Auth0 delete strands rows with no way to log in and retry; DB errors are likelier than commit errors.
- **Reusing `delete_user.py`** — it is a standalone sync script that orphans solo books and cascades shared lists/calendars away; importing it would import those gaps.
- **Deleting latency/error rows outright** — `SET NULL` already unlinks them and both are purged at 30 days; deleting would need unindexed scans in the request transaction.
- **A pageless `Navigator.push` for the screen** — zero router diff, but no route in `app/lib` uses `MaterialPageRoute`; one `GoRoute` matches the codebase.

## Wrap, don't duplicate

- Reuses: `AsyncEndpoint` + `success`/`APIException` (`libraries/utils/utils/api/endpoint.py:370`); the DB `ON DELETE` rules; `delete_user.py`'s known handling (`ingredients.submitted_by_id` nulled, self-references cleared, audit row shape without email/name, `services/api/scripts/delete_user.py:113-121,324-358`); `get_current_user*` provisioning (`find_or_create_by`, `_finalize_auth`, `_ensure_*`) unchanged after the guard; the profile screen's logout sequence (`app/lib/features/profile/profile_screen.dart:615-629`) extracted and shared; `AWSService` bucket settings (`services/api/src/config.py`); `ProfileService` as the app's mutation seam.
- Adds: a `before_create` hook on `find_or_create_by` (both DB wrappers); `deleted_identities` table; `account_deletion` package (guard, erasure, Auth0 Management client, media purge); `DELETE /v1/users/me`; five `ErrorCode`s; `DeleteAccountScreen` + route. (`app/web/privacy.html` is pvpol1's — D-7 superseded.)

## Design

### Architecture

```
app: Profile → /profile/delete-account → ProfileService.deleteAccount()
        → ApiClient.deleteAccount()  DELETE /v1/users/me {"confirmation":"DELETE"}
api: user_router.delete_me → DeleteAccount (AsyncEndpoint)
        ├─ refuse: confirmation ≠ DELETE (400) · admin (403) · no M2M creds (503)
        ├─ erase_user(session, user_id)      ── one transaction, not committed
        │     lock user row → plan spaces → clear blocking FKs → delete solo
        │     spaces → hand over shared spaces → reassign events/rules →
        │     unlink error_logs → delete users row → upsert tombstone → audit row
        ├─ Auth0ManagementClient.delete_user(auth0_id)   204/404 ok, else raise
        ├─ commit  (rollback + AccountDeletionFailed audit on any failure)
        └─ BackgroundTasks: purge_user_media(user_id, deleted_recipe_ids)
auth: get_current_user / get_current_user_async / mcp _authenticate
        find_or_create_by(lock → lookup → [miss] before_create=refuse_if_deleted → insert)
```

Modules (new): `services/api/src/account_deletion/{__init__,guard,erasure,auth0_management,media}.py`, `services/api/src/api/v1/user/delete_account.py`, `libraries/utils/utils/models/deleted_identity.py`, migration `services/migrator/migrations/versions/20261211000000_add_deleted_identities.py` (revision `deletedids01`, down `userblocks01` — third in the chain `devrequests01` → `aiconsent01` → `userblocks01` → `deletedids01`, re-parented as aicns1 and ugcrb1 merged).

#### The guard (`account_deletion/guard.py`)

`sub_digest(sub) = sha256(sub.encode()).hexdigest()`. `refuse_if_deleted(session, claims)` (sync and async twins) selects `refuse_tokens_issued_before` for the digest; if a row exists and the token's `iat` is missing, not a number, or earlier than the cutoff it raises `APIException(401, ACCOUNT_DELETED)`. `Database.find_or_create_by` and `AsyncDatabase.find_or_create_by` (`libraries/utils/utils/services/database.py:169`, `async_database.py:221`) gain an optional `before_create` callable, invoked inside the advisory lock after the lookup misses and before the insert; each auth path passes the guard there. Ordering argument: the tombstone and the user-row delete commit in one transaction; under READ COMMITTED a later statement sees every commit an earlier statement saw, so a lookup that saw the row gone is followed by a guard that sees the tombstone. A guard placed before the lookup has no such guarantee — E-1 tests the injected interleaving. The e2e bypass branch is untouched.

#### Erasure (`account_deletion/erasure.py`)

`erase_user(session, user_id) -> ErasureResult | None` runs, in order, on the caller's transaction:

1. `SELECT id, auth0_id, is_admin FROM users WHERE id = :u FOR UPDATE`; none → `None` (a concurrent deletion won).
2. Plan. A space is the user's when they have an active membership in it, or (lists, calendars) its `owner_id` is them. Per space, the other active participants are the active memberships (`archived_at IS NULL`, `user_id <> :u`) plus, for a list, its `owner_id` when that is someone else (an unshared list's owner has no membership row). No other active participant → **delete**. Otherwise → **keep**: if no other active member holds role `owner`, the earliest-joined other active member (`created_at, user_id`) is promoted — for calendars only after the user's own membership row is removed, because `uq_calendar_users_one_owner_active` allows one active owner per calendar; and if `owner_id` is the user (lists, calendars), it moves to that owner, with `is_default = false` on calendars. Calendars need the `owner_id` move even when the user is no longer the role-owner: the existing transfer (`services/api/src/api/v1/calendar/update_calendar_member.py:131-137`) flips roles only and leaves `owner_id` on the creator, whose deletion would otherwise cascade the calendar away.
3. Clear what would block deleting those spaces: `DELETE meal_recipes WHERE recipe_id IN deleted recipes` (RESTRICT; may sit in other people's meals); `DELETE cooking_logs WHERE recipe_id IN deleted recipes OR meal_id IN deleted meals OR pantry_id IN deleted pantries` — deleted, not nulled, because `ck_cooking_logs_target` requires exactly one of `recipe_id`/`meal_id`, so nulling either (or the `meal_id SET NULL` cascade) violates it; `DELETE meal_events` and `DELETE meal_recurrence_rules WHERE calendar_id IN deleted calendars` (RESTRICT); `UPDATE ingredients SET submitted_by_id = NULL WHERE submitted_by_id = :u` (NO ACTION).
4. Delete the spaces (`recipe_books`, `pantries`, `shopping_lists`, `calendars` by id); their children go by `CASCADE`.
5. Reassign `meal_events.owner_id` and `meal_recurrence_rules.owner_id` from `:u` to the owner of their (surviving) calendar.
6. Clear the user's self-references (`default_*`/`previous_*` book/list ids), `UPDATE error_logs SET user_id = NULL WHERE user_id = :u`, `DELETE FROM users WHERE id = :u`.
7. Upsert `deleted_identities(auth0_sub_sha256, refuse_tokens_issued_before = now() + interval '1 hour')`.
8. Insert the `AccountDeletionAudit` row (`service='audit'`, `user_id` NULL, JSON: deleted user id + counts).

`HANDLED_BLOCKING_FKS` names the blocking keys above (plus `cooking_logs.meal_id`, a `SET NULL` key that the CHECK turns into a blocking one); the schema-guard test (E-5) enumerates every FK into the erased tables (`users`, `recipe_books`, `recipes`, `pantries`, `shopping_lists`, `calendars`, `meals`, `meal_events`) from `Base.metadata` and fails on a blocking one not in that set.

#### Auth0 Management client (`account_deletion/auth0_management.py`)

`Auth0ManagementClient(domain, client_id, client_secret, timeout=10.0)`; `delete_user(auth0_id)`: client-credentials token from `https://{domain}/oauth/token` (audience `https://{domain}/api/v2/`), cached in-process until 60 s before expiry; `DELETE https://{domain}/api/v2/users/{quote(auth0_id, safe="")}`; 204 and 404 return; anything else, a transport error or a timeout raises `Auth0ManagementError`. `get_auth0_management_client()` returns `None` unless `AUTH0_MGMT_CLIENT_ID` and `AUTH0_MGMT_CLIENT_SECRET` are set; domain is `AUTH0_MGMT_DOMAIN` or else `AUTH0_DOMAIN` (the Management API needs the tenant domain if `AUTH0_DOMAIN` is a custom domain). Secret values never appear in logs or exceptions.

#### Media purge (`account_deletion/media.py`)

`purge_user_media(user_id, recipe_ids)` (sync, run by FastAPI `BackgroundTasks` after the response): for each non-empty bucket setting, list-and-delete `uploads/{u}/` (parser inputs), `recipe-photos/{u}/{rid}/` per deleted recipe (parser inputs), `results/{u}/` and `manifests/{u}/` (parser outputs), `imports/{u}/` (imports). The API role already has `s3:ListBucket` + `s3:DeleteObject` on all three (`terraform/modules/iam/main.tf:250-324`). Any exception → one `AccountDeletionMediaPurge` audit row listing the prefixes; never raised.

#### Failure handling

| Class | Disposition |
|---|---|
| confirmation ≠ `DELETE` | 400 `ACCOUNT_DELETION_CONFIRMATION_REQUIRED`, nothing touched |
| admin | 403 `ADMIN_ACCOUNT_DELETION_REFUSED`, nothing touched |
| M2M creds unset | 503 `ACCOUNT_DELETION_UNAVAILABLE`, nothing touched |
| DB error during erasure | rollback, `AccountDeletionFailed{stage: erase}` audit, re-raised → 500 |
| Auth0 error / timeout | rollback, `AccountDeletionFailed{stage: auth0}` audit, 503 `ACCOUNT_DELETION_FAILED` (retryable) |
| Auth0 404 | treated as deleted; continue |
| commit error after Auth0 delete | rows intact, identity gone; the user can retry while a token is valid (404 path); otherwise operator uses `delete_user.py`. Logged by the endpoint's error writer |
| concurrent second request | blocks on the row lock, then `erase_user` returns `None` → 200 `already_deleted`, Auth0 not called |
| media purge error | account stays deleted; `AccountDeletionMediaPurge` audit row |

### Interfaces

- `DELETE /v1/users/me` — body `{"confirmation": "DELETE"}` → 200 `{"deleted": true, "already_deleted": false, "spaces_deleted": {...}, "spaces_handed_over": {...}}`; errors per the table above in the standard failure envelope (`error_code`, `error_message`).
- `ErrorCode`: `ACCOUNT_DELETED = 45`, `ACCOUNT_DELETION_UNAVAILABLE = 46`, `ACCOUNT_DELETION_FAILED = 47`, `ADMIN_ACCOUNT_DELETION_REFUSED = 48`, `ACCOUNT_DELETION_CONFIRMATION_REQUIRED = 49` (auth range 40-49, `libraries/utils/utils/classes/error_code.py:123-128`).
- Settings (`services/api/src/config.py`): `auth0_mgmt_domain`, `auth0_mgmt_client_id`, `auth0_mgmt_client_secret` (env `AUTH0_MGMT_*`), all default empty.
- App: `ApiClient.deleteAccount()`, `ProfileService.deleteAccount()`, route `/profile/delete-account` → `DeleteAccountScreen`, `endSession(ref, {unregisterPushToken})` shared with Logout.

#### The screen

Title "Delete account". Body: "This permanently deletes your Palateful account. It can't be undone." Sections, each sentence a claim with a code path in `decisions/2026-12-11-screen-copy-claims.md` (D-8):
- *Deleted*: profile, settings and sign-in; every space only you use and what is in it, apart from the file copies; AI chats, imports, favorites, friends and requests, sent invitations, notifications, feedback.
- *Stays with other people*: shared spaces, with another member as owner; the recipes, notes, photos, list items and cooking history you added, unlinked; meal plans on a shared calendar pass to its owner; others' notifications and activity keep your name; invitations sent to you, including to your email; shared meal plans lose recipes from your solo books.
- *What we keep*: copies of uploads and deleted recipes' photos in versioned storage, no set deletion date yet (PR #160 pending); unlinked error/perf records and the deletion record, about 30 days; server logs about 30 days, backups about 7; Firebase crash reports with the account ID, 90 days; the sub fingerprint, kept; copies at Auth0/OpenAI/Anthropic under their terms.

A link "Want a copy? Go back and use Export Collection first". A text field "Type DELETE to confirm"; a destructive "Delete my account" button enabled only on an exact `DELETE` and while no request is in flight. Success, or a 401 `ACCOUNT_DELETED` on retry → `endSession(ref, unregisterPushToken: false)`, snackbar "Your account has been deleted.", `go('/login')`. Failures keep the user signed in:
- 46 → isn't available, nothing was deleted, try later. No fallback link: its only path, `delete_user.py`, does not do what the screen describes (`debug-dlshared1`).
- 47 → couldn't finish, your data hasn't been deleted, try again.
- 48 / 49 → nothing was deleted.
- Anything else (500, timeout) → couldn't confirm whether it was deleted, try again.

### Data

- New table `deleted_identities`: `id uuid pk`, `created_at`, `updated_at`, `archived_at` (the `Base` columns), `auth0_sub_sha256 varchar(64) NOT NULL UNIQUE`, `refuse_tokens_issued_before timestamptz NOT NULL`. A row is the SHA-256 of a deleted identity and a cutoff; no email, name or raw id. Rows are kept (tiny); one becomes inert an access-token lifetime after its cutoff.
- No change to existing tables or FKs. Retention unchanged (30-day purges of `error_logs` and latency tables).

## Migration plan

1. Migration `deletedids01` adds the table (additive; old code ignores it). Downgrade drops it.
2. Leo creates the M2M app (scope `delete:users` only) and adds `mgmt_client_id`, `mgmt_client_secret` and `mgmt_domain` to the `auth0` secret. Done 2026-12-16.
3. The merge deploys the guard, the endpoint and the three `AUTH0_MGMT_*` task-definition lines together (`terraform-prod` applies them), so prod has no dark stage (D-9). Anywhere the credentials are unset, the endpoint answers 503 and the app says deletion isn't available and nothing was deleted.
4. Mobile release carrying the screen (version bump owned by that release).

## Decision log

| Date | Decision | Record |
| --- | --- | --- |
| 2026-12-11 | D-1…D-7 (immediate delete, handover, telemetry unlinked, admins refused, fail closed, 1 h hashed tombstone, privacy scope) | [product-decisions](../decisions/2026-12-11-product-decisions.md) |
| 2026-12-11 | D-8 (the screen says what the code does; conservative, not conditional) | [product-decisions](../decisions/2026-12-11-product-decisions.md), [claims](../decisions/2026-12-11-screen-copy-claims.md) |
| 2026-12-16 | D-9 (keys exist, so the task-definition lines ride in this PR; no dark stage in prod) | [product-decisions](../decisions/2026-12-11-product-decisions.md) |

## Unresolved design questions

- Does Auth0 revoke Sign in with Apple tokens on delete in this tenant? — Leo, Auth0 dashboard (Apple connection "fetch refresh token"); does not block a P0.
- Is celery beat running in prod? — configured: the prod worker runs `celery … worker --beat` (Terraform; MANUAL.md).
