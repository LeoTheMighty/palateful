# PRD — Account Deletion

<!-- Stage: PRD. Gate: `devx gate prd 78df0d`. IDs are never renumbered. -->

## Problem

Palateful cannot ship to the Apple App Store or Google Play without in-app
account deletion. Apple guideline 5.1.1(v) requires an app that supports
account creation to let the user initiate deletion of the account from inside
the app; Play requires the same plus a web URL, tied to the Data safety form.
`docs/APP_STORE_RELEASE.md` (PR #140, item B1) names it the single largest
code-side blocker. Verified 2026-12-11 against `origin/main` `2a1c1b9a`: the
only DELETE on `services/api/src/routers/v1/user_router.py` is
`/me/push-tokens` (line 106), no route under `services/api/src/routers/`
deletes a user, and `app/lib/features/profile/profile_screen.dart` offers
only Logout (line 886). The only deletion path is the operator script
`services/api/scripts/delete_user.py`, run by Leo against prod.

Two facts make this harder than a `DELETE FROM users`:

1. **The identity re-provisions itself.** `get_current_user`
   (`services/api/src/dependencies.py:148`), its async twin (`:366`) and the
   MCP authenticator (`services/api/src/mcp_server/auth.py:159`) all call
   `find_or_create_by(User, auth0_id=sub)` on every authenticated request.
   An Auth0 access token is a stateless JWT: deleting or blocking the Auth0
   user does not invalidate one already issued, and Auth0 documents
   refresh-token revocation as asynchronous and eventually consistent. So a
   token that is still valid after the rows are gone recreates the user —
   with a default calendar and a starter book — on its next request.
2. **"Deleted" is not one thing in this schema.** Measured by reading the
   models (`libraries/utils/utils/models/`, FK graph computed from
   `Base.metadata` 2026-12-11): recipe books and pantries have **no owner
   FK** (ownership is a `role='owner'` membership row), so deleting the user
   orphans a solo book with every recipe in it; `shopping_lists.owner_id` and
   `calendars.owner_id` are `ON DELETE CASCADE`, so deleting the user
   destroys lists and calendars **shared with other people**;
   `meal_events.calendar_id` and `meal_recurrence_rules.calendar_id` are
   `RESTRICT`, `meal_recipes.recipe_id` is `RESTRICT`, and
   `cooking_logs.recipe_id` / `cooking_logs.pantry_id` /
   `ingredients.submitted_by_id` declare no `ondelete`, so a naive cascade
   either fails outright or deletes other people's data. Telemetry
   (`client_latencies`, `request_latencies`) survives on `SET NULL`;
   `error_logs.user_id` has no FK at all. Media lives in S3 under
   `recipe-photos/{user_id}/…`, `uploads/{user_id}/…`, `results/{user_id}/…`,
   `manifests/{user_id}/…` and `imports/{user_id}/…`.

The published privacy policy (`app/web/privacy.html`) also contradicts the
code in the places a deletion promise depends on: it says AI chats are not
persisted (they are — `chats`/`threads` tables), that diagnostics are
"aggregate, not per-person" (`client_latencies.user_id` is per-user), and that
deletion is by email only.

## Goals

- **G-1**: 0 users re-created after a self-service deletion — count of
  `users` rows whose `auth0_id` matches a `deleted_identities` tombstone and
  whose `created_at` precedes that tombstone's `refuse_tokens_issued_before`
  is 0, measured 2027-03-01.
- **G-2**: 0 App Store or Play rejections citing account deletion
  (Apple 5.1.1(v), Play account-deletion policy) on the first submission
  that carries this feature, by 2027-02-15.
- **G-3**: ≥ 95% of in-app deletions that pass the confirmation step
  complete (HTTP 200), over the first 60 days after the first release that
  carries the feature, measured 2027-03-31 from `AccountDeletionAudit` vs
  `AccountDeletionFailed` audit rows.

## Non-goals

- A grace period / undo window — deletion is immediate (decision D-1); the
  confirmation step is the accident guard.
- A web page at `/delete-account` for people who uninstalled — Play needs it,
  but it is `APP_STORE_RELEASE.md` item B2, a static page with no API, and
  ships separately.
- Rewriting `delete_user.py` onto the new erasure module — filed as a
  separate debug item (the script has the shared-list / orphaned-book gaps
  described above; changing an ops tool is its own reviewed change).
- Deleting Crashlytics data or provider-side copies (Auth0 logs, OpenAI
  30-day abuse retention) — disclosed in the policy, not erased by us.
- The third-party-AI consent prompt and the "OpenAI processes recipe
  content" policy line (`APP_STORE_RELEASE.md` B5 / B4 row 4) — not about
  deletion.
- Making noncurrent S3 object versions expire — infra, Leo's (see FR-9).

## Users

- **Primary**: a signed-in Palateful user on iOS, Android or web who wants
  their account and data gone.
- **Secondary**: the other members of a household (shared recipe book,
  pantry, shopping list or calendar) whose shared spaces must survive one
  member leaving; Leo as operator, who needs an audit trail and a clear
  failure signal; App Store / Play reviewers.
- **Anti-persona**: an admin account (refused — D-4); an operator deleting
  someone else's account (that is `delete_user.py`).

## Use cases

- **UC-1**: A signed-in user opens Profile → Delete account, reads what will
  be deleted and what stays, types DELETE, confirms, and is signed out with
  their account gone.
- **UC-2**: A deletion that cannot complete (Auth0 unreachable, feature not
  provisioned, database error) tells the user nothing was deleted and leaves
  them signed in to try again.
- **UC-3**: A household member deletes their account; the books, pantries,
  lists and calendars they shared stay with the other members, one of whom
  becomes owner, and the plans they added to a shared calendar stay on it.
- **UC-4**: The deleted user's other device, still holding a valid access
  token, makes a request; it is refused and nothing is recreated.
- **UC-5**: An admin attempts self-service deletion and is refused with an
  explanation.
- **UC-6**: A person who deleted their account signs in again later with the
  same Google or Apple identity and gets a fresh, empty account.
- **UC-7**: Leo audits deletions and failures from `error_logs` without the
  audit trail preserving the deleted person's email or name.

## Capabilities

- **CAP-1**: Delete an Auth0 identity from the backend (Auth0 Management API
  via a machine-to-machine client), gated by configuration.
- **CAP-2**: Refuse re-provisioning of a deleted identity on every
  authentication path, durably and race-free.
- **CAP-3**: Erase one user's data in a single transaction, handing shared
  spaces to remaining members.
- **CAP-4**: An in-app deletion flow that cannot be triggered by accident.
- **CAP-5**: A published privacy policy that states what deletion removes
  and keeps, matching the code.

## Feature requirements

### FR-1: Deletion endpoint

`DELETE /v1/users/me` with JSON body `{"confirmation": "DELETE"}` deletes the
caller's account. Any other confirmation value → 400, nothing changed. On
success → 200 with a summary (`deleted: true`, counts of spaces deleted and
handed over). Errors carry `ErrorCode`s the app can branch on.

### FR-2: Identity first, atomically

The erasure (FR-4/FR-5) and the tombstone (FR-3) are written in one database
transaction. Before that transaction commits, the backend deletes the Auth0
user via the Management API; a 404 from Auth0 counts as already deleted. If
the Auth0 call fails or times out, the transaction rolls back — the user, all
data and the identity are unchanged — and the endpoint answers 503
`ACCOUNT_DELETION_FAILED`. Nothing about the account becomes visible as
deleted to any other request until both have happened.

### FR-3: Re-provisioning guard

Each deletion records a tombstone keyed by the SHA-256 of the Auth0 `sub`
(never the raw id), with `refuse_tokens_issued_before` = commit time + a
guard window (1 hour). On every authentication path that can create a user —
`get_current_user`, `get_current_user_async`, MCP `_authenticate` — a token
whose `sub` matches a tombstone and whose `iat` is before that cutoff (or has
no `iat`) is refused with 401 `ACCOUNT_DELETED` and **no row is written**.
The guard query runs **after** the user lookup, so a lookup that observed the
deletion is always followed by a guard query that observes the tombstone (the
two commit together). Tokens issued after the cutoff are a fresh sign-in and
provision a new, empty account (UC-6).

### FR-4: Erasure rules

In the deletion transaction:

- Spaces the user belongs to with **no other active member** (membership
  `archived_at IS NULL`) are deleted with their contents: recipe books
  (recipes, meals, imports), pantries (ingredients, events, cooking logs),
  shopping lists the user owns, calendars the user owns (their events and
  recurrence rules).
- Rows that would block those deletes are cleared first: `meal_recipes` rows
  pointing at deleted recipes (also in other people's meals), cooking logs
  that point at a deleted recipe, meal or pantry (deleted, not nulled: the
  `ck_cooking_logs_target` CHECK forbids a log with neither),
  `ingredients.submitted_by_id` nulled.
- Then the `users` row is deleted; every other user-owned row (chats,
  threads, imports, parser jobs, favorites, friendships, invitations, invite
  links, notifications, suggestions, feedback, timers, memberships, push
  tokens, profile) goes with it by `CASCADE`.
- `error_logs.user_id` is set to NULL for the user (no FK exists); latency
  rows are unlinked by their `SET NULL` FKs. Existing beat tasks purge both
  after 30 days.

### FR-5: Shared-space handover

For each recipe book, pantry, shopping list and calendar the user **owns**
that has at least one other active member, the earliest-joined other active
member becomes owner (membership role `owner`; `owner_id` too for lists and
calendars) and the user's membership is removed. Every meal event and
recurrence rule the user owns in a surviving calendar is reassigned to that
calendar's owner. Recipes, list items and pantry items carry no author and
stay as they are.

### FR-6: Admin accounts refused

An admin (`users.is_admin`) gets 403 `ADMIN_ACCOUNT_DELETION_REFUSED` and
nothing changes — consistent with `delete_user.py`, which refuses admins with
no override.

### FR-7: Fail closed when not provisioned

When the Auth0 Management credentials are not configured, the endpoint
answers 503 `ACCOUNT_DELETION_UNAVAILABLE` without touching the database or
Auth0. The app says deletion isn't available right now and nothing was
deleted (D-8 cut the email fallback). Deletion never proceeds with the
identity left alive. In prod the credentials exist (Leo, 2026-12-16), so this
is the path for an environment without them, not a launch state (D-9).

### FR-8: Audit

Each completed deletion writes one `error_logs` row with `service='audit'`,
`error_type='AccountDeletionAudit'`, `user_id` NULL, and a JSON message
carrying the deleted user id and counts — never email or name. A deletion
that fails after confirmation writes `AccountDeletionFailed` with the stage.

### FR-9: Media purge

After the transaction commits, objects under the user's S3 prefixes for
deleted content are deleted: `uploads/`, `results/`, `manifests/` and
`imports/` `{user_id}/`, and `recipe-photos/{user_id}/{recipe_id}/` for each
deleted recipe. Photos on recipes that survive in shared books stay. A purge
failure does not undo the deletion; it writes an `AccountDeletionMediaPurge`
audit row naming the prefixes for an operator retry. (The `parser_inputs`
bucket is versioned with no noncurrent-version expiry, so a deleted photo's
old version persists until Leo adds one — disclosed, and listed for Leo.)

### FR-10: In-app flow

Profile → Account shows "Delete account" under Logout. It opens a screen
that states what is deleted, what stays with other members, and what is kept
briefly; links to Export Collection; requires typing `DELETE` before the
destructive button enables; shows progress while the request runs and blocks
a second submit; on success clears the session (as Logout does) and lands on
the login screen with a "Your account has been deleted" message; on failure
shows the reason and leaves the user signed in — saying "nothing was deleted"
only where the server refused before any change or rolled back (a timeout or
500 can follow a commit, so those say it couldn't be confirmed), and naming no
fallback path that does not do what the screen describes (D-8). Every sentence
on the screen is a claim with a code path (`decisions/2026-12-11-screen-copy-claims.md`).

### FR-11: Privacy policy matches the code

`app/web/privacy.html` states the in-app path (and keeps email as a
fallback), what deletion removes, what stays with other members, what is kept
and for how long (unlinked diagnostics ≤ 30 days, Crashlytics ≤ 90 days,
backups), that AI chats are stored until deleted, and that diagnostics are
linked to the account while it exists.

## Evals seed

- Valid pre-deletion token after commit, each auth path → 401, users count 0.
- Deletion commits between a guard-before-lookup and the lookup → defect
  shape recreates the user; guard-after-lookup refuses.
- Auth0 failure → zero rows changed across every table.
- Seeded household → solo spaces gone, shared spaces kept with a new owner,
  blocking FKs cleared, other users' rows untouched.
- New blocking FK into an erased table → schema guard test fails.
- Widget: button disabled until DELETE typed; one API call; success → login.
- Privacy page grep: no "do not persist AI chat", has the in-app path.

## Open questions

- Does Auth0 revoke Sign in with Apple tokens when the user is deleted? Auth0
  community answers say yes if the Apple connection stores refresh tokens;
  unverified — owner: Leo (Auth0 dashboard), tracked as a blocker.
- Is celery beat running in prod, so the 30-day purges actually run? Code
  schedules them (`libraries/utils/utils/services/celery.py:41`); not
  verified against the deployment — owner: research (Leo can confirm).

## Reference links

- Spec: `plan/plan-78df0d-2026-12-11T12:39-account-deletion.md`
- `docs/APP_STORE_RELEASE.md` (PR #140) §3.2, §3.3, items B1, B4, L6, L8
- `services/api/scripts/delete_user.py` and its CLAUDE.md section
- Decisions: `_devx/workstreams/account-deletion/decisions/2026-12-11-product-decisions.md`
