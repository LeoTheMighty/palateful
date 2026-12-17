---
hash: modtool1
type: dev
created: 2026-12-16T10:30:00-07:00
title: Disable and enable accounts, remove and restore content — admin tools with a durable trail
from: docs/admin-request-pipeline.md (Part II §16.3, §17, §19)
status: ready
owner: null
branch: feat/dev-modtool1-impl
---

## Goal

Make Terms §5's "we remove content and disable accounts as needed" possible
without raw SQL or the Auth0 dashboard. Each action is a human click in the
admin panel. Each one is recorded in `admin_actions` (`modaud1`) and has a
reverse.

## Acceptance criteria

- [ ] **Migration.** Add `users.disabled_at`, `users.disabled_action_id`,
  `recipes.moderation_action_id` and `recipe_books.moderation_action_id`,
  each FK to `admin_actions` with `SET NULL`. `alembic heads` shows exactly
  one head.
- [ ] **Disabling takes effect on the next request.** The three auth paths
  that create users refuse a disabled user with 403 `ACCOUNT_DISABLED` after
  the lookup: `services/api/src/dependencies.py:148`, `:366` and
  `services/api/src/mcp_server/auth.py:159`. The test for each path uses a
  token issued before the disable.
- [ ] **Two exemptions.** `GET /v1/users/me` and `DELETE /v1/users/me` are
  exempt from that refusal. The app shows "This account is disabled" with
  the delete option.
- [ ] **Leo decides what a disabled user's self-deletion means.** The
  default, per policy v1.1 §7, is that deletion is allowed. The alternative
  is to keep the evidence. Record his answer in `MANUAL.md` before merge.
- [ ] **Disabled users are hidden.** They do not appear in user search, and
  they are refused as the target of a friend request or an invitation.
  Reuse the block guard's call sites (`docs/BLOCK_AND_REPORT.md`).
- [ ] **Disabling and enabling.** `POST /v1/admin/users/{id}/disable` and
  `/enable` take `{reason, report_id?}`.
  - They refuse an admin target, the caller, and an admin over the cap of
    10 destructive actions an hour (a constant).
  - Each writes one `admin_actions` row in the same transaction.
  - Enabling writes `reverses_action_id`.
- [ ] **Removing and restoring.** `POST /v1/admin/content/{type}/{id}/remove`
  and `/restore` work for `recipe` and `recipe_book`.
  - Removing sets `archived_at` and `moderation_action_id`. A book is
    archived, never hard-deleted.
  - While `moderation_action_id` is set, `restore_recipe.py` and
    `restore_recipe_book.py` refuse with 409 `REMOVED_BY_MODERATION`.
  - Tests:
    - the owner's restore is refused;
    - the removed item is hidden from the member list, search, the public
      endpoints (`recipes/{id}/public`, `recipe-books/{id}/public`,
      `recipes/public/{token}`) and its book's recipe list;
    - an admin `restore` brings everything back.
- [ ] **View target.** `GET /v1/admin/moderation/targets/{type}/{id}` gives a
  non-member admin a read-only snapshot, and writes a `view_target` row.
- [ ] **Queue buttons.** The `modq1` detail screen gains Disable account and
  Remove content.
  - A confirm dialog names the effect and the reverse.
  - Choosing one records `action_taken` with the action id.
  - The target's screen gains Restore and Enable.
- [ ] **Release.** This changes `app/lib/`, so the PR says which release
  carries the version bump (CLAUDE.md).
- [ ] **Policy.** `app/web/privacy.html` and
  `docs/PRIVACY_POLICY_CLAIMS.md` say:
  - that an account can be disabled;
  - that admins can view reported content;
  - what `admin_actions` keeps.

  Terms §7 (PR #147) matches what the tools do.
- [ ] **No agent path.** No `services/api/scripts/` script and no
  `dev_requests_write.py` verb performs any of these actions. A test lists
  the scripts' verbs and fails if one appears.

## Technical notes

- **App-side disable, not an Auth0 block** (design §16.3, §14 rows 6–7):
  - it takes effect on the next request, while an Auth0 block leaves issued
    tokens working until they expire;
  - it is reversible in the same database that records it;
  - it needs no `update:users` scope on a credential the API holds.
- **Out of scope:** editing a reported user's profile text or picture. It
  has no reverse that does not store the removed text (design §16.3).
- **Photos.** A removed recipe's photo object stays in S3, like every deleted
  photo today (debug-s3orph1).
- **Branch name.** The design branch already uses `feat/dev-modtool1`, so
  the implementation takes `feat/dev-modtool1-impl`.

## Blocked-by

modaud1 (the trail). The panel buttons need modq1. The endpoints do not.

## Status log

- 2026-12-16T10:30 — filed by modtool1 (design: `docs/admin-request-pipeline.md` Part II). Found while designing: `archived_at` cannot be a removal on its own, because the owner's restore clears it (`recipe/restore_recipe.py:48`, `:55`).
