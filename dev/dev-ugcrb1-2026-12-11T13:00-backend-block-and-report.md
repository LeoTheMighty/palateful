---
hash: ugcrb1
type: dev
created: 2026-12-11T13:00:00-07:00
title: Backend — block a user and report a user or content
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: done
owner: /devx (orchestrator-dispatched tab, worktree palateful-worktree-feat-dev-ugcrb1)
branch: feat/dev-ugcrb1
---

## Goal

Apple 1.2 requires apps with user-generated content to offer a way to report
offensive content, block abusive users, and publish contact information.
Palateful lets users search other users (`GET /v1/users/search`,
`user_router.py:198`), send friend requests (`friends_router.py:76`), invite
people to recipe books (`recipe_book_router.py:158`) and calendars, and
share content. Today there is unfriend (`friends_router.py:66`) and decline,
but **no block and no report**. Leo chose to build a minimal version
(2026-12-11).

## Acceptance criteria

- [ ] **Block:** `POST` / `DELETE /v1/users/{id}/block`, plus a list of the
      caller's blocks. A block is one-directional to create and symmetric in
      effect:
      - neither user can send the other a friend request, recipe-book
        invitation or calendar invitation;
      - the blocker no longer sees the blocked user in user search;
      - an existing friendship between them is removed.
      Shared books both already belong to are **not** silently changed.
      Record the decision on that in the PR.
- [ ] **Report:** `POST /v1/reports` with a target (user, recipe, recipe
      book) and a reason. Reuse the existing feedback storage
      (`libraries/utils/utils/models/user_feedback.py`, `POST /me/feedback`)
      with a report category **if it fits**. If it doesn't, explain why in
      the PR. Reports must reach Leo: name the channel they surface in and
      show it working (e.g. `services/api/scripts/fetch_feedback.py` lists them).
- [ ] Blocking and reporting yourself are rejected. Rate limits match the
      friend-request endpoint's.
- [ ] Each existing send path (friend request, book invite, calendar invite,
      invite link join) has a test proving a block stops it.
- [ ] Api coverage pin holds.

## Technical notes

- Wrap, don't duplicate: put the block check in one predicate used by every
  send path, not copied into each endpoint.
- Interaction with account deletion (`feat/account-deletion`): blocks
  referencing a deleted user should cascade. Coordinate the FK behaviour.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` §7 #5 after Leo
  chose "build minimal report + block".
- 2026-12-11T13:14 — (written at this time; the claim itself was earlier in the session)
  claimed by an orchestrator-dispatched /devx session in
  worktree `palateful-worktree-feat-dev-ugcrb1`. `devx devx-helper claim`
  NOT run: it pushes a claim commit to `main`, which this run may not do,
  and the spec was not on `main` yet (PR #142 open). Claim recorded here
  instead; branch rebased onto `main` once #142 merged.
- phase 2: spec ACs direct (v2 native); 5 ACs; workstream=none;
  red-artifacts=none.
- phase 3: `user_blocks` table + migration `userblocks01` (FKs cascade, so
  account deletion removes blocks); one predicate
  `api/v1/user_blocks/guard.py` called by 10 send paths and 2 search
  endpoints (5 query sites); block severs friendship, declines pending
  friend requests, revokes pending invitations (incl. by email), leaves
  shared spaces unchanged (decision in `docs/BLOCK_AND_REPORT.md`);
  `POST /v1/reports` writes a `category='report'` feedback row via the
  feedback endpoint's writer (`store_feedback`, extracted, not copied);
  `fetch_feedback.py --category`. Surfaces the spec did not name: unified
  search (users + 3 public-recipe tiers), invitation accept, friend-request
  accept, invite-link preview, shopping-list invite + share-code join,
  meal-event invite, pantry/shopping-list/meal-event invitations. Also
  fixed: `recipe_book_router` pushed "book shared" even when the add
  failed — across a block that would have notified the blocker.
- phase 4: single-pass adversarial review (no subagent tool in this
  session, so not the 3-agent shape the threshold rule asks for on a
  >500-line diff — say so rather than imply it); 8 findings (2 HIGH,
  3 MED, 3 LOW), ALL fixed in-place — HIGH: `api/v1/reports/` was
  silently gitignored (`.gitignore: reports/`), so the committed router
  imported a package that was not in the commit → renamed `api/v1/report/`;
  HIGH: the add-member router pushed on failed adds (above). MED: race-path
  rollback would expire `target` before the response read it; NULL
  `owner_id` would have dropped ownerless public books from search under
  NOT IN; same-prefix migration filename with aicns1. LOW: `responded_at`
  set on revoke (RevokeInvitation does not); eager UUID coercion in the
  search filter broke non-UUID mock ids; type hint claimed str support.
  Negative controls: 7 mutations (guard removed from join_via_link,
  find_block → None, fuzzy-SQL filter removed, router fix removed, owner
  filter no-op'd, sever skips invitations, user-search filter removed)
  each turned the named Postgres-backed test RED; restored clean.
- phase 5 (first run): full api suite 2937 passed, coverage **99.63% —
  pin FAILED**. Every missed line was in this story's files and was one
  the Postgres suite executes, after its first real `await
  session.execute`: coverage did not follow SQLAlchemy's greenlets (same
  44 tests, `guard.py` 73% plain vs 100% with
  `concurrency = greenlet,thread`). Fixed in `services/api/pyproject.toml`
  — a ninth review finding, missed by phase 4 because the targeted runner
  runs `--no-cov`. Two genuine gaps also closed: explicit `details: null`
  untested; the add-member router's `if target_user and book` false leg is
  dead after the early return (`# pragma: no branch`, reason inline).
- phase 5: local gates on the fresh lock-built venv, local Postgres
  (docker `pgvector:pg16`, CI's `DATABASE_URL`): full api suite **2937
  passed, coverage 100.00%, pytest exit 0** (run 3). Run 2 had 43
  failures/errors, all `TooManyConnectionsError` in real-DB tests on the
  shared local Postgres; those files passed 77/77 in isolation, and run 3
  (sampling `pg_stat_activity` every 15s) peaked at 67/100 connections —
  most likely another session's suite on the same container during run 2,
  NOT VERIFIED (no samples from run 2). `ruff check services/api/src/`
  clean. Migration: upgrade → `alembic check` clean → downgrade → upgrade
  on a throwaway DB; downgrade with a report row refuses (CheckViolation).
- phase 4 addendum (after the orchestrator's bar: delete each check, one
  at a time): 22 deletions in a throwaway worktree, each run against the
  whole Postgres suite (baseline 44 passed) — every guard call in the 10
  send paths, both search filters, the 3 public-recipe tier filters, the 4
  sever statements, the router early return, and both guard orderings.
  21/22 turned RED; the miss: deleting the `order_by` that makes a user's
  *own* block win in a mutual block passed, because Postgres returned the
  right row by insertion order. Test fixed to ask from both sides (an
  unordered lookup returns one physical row to both, so one side must be
  wrong); re-run: RED. 22/22.
- phase 7: PR https://github.com/LeoTheMighty/palateful/pull/154 opened
  against `main`; remote CI at `30cdc4d4` green (CI & Deploy run
  48883008430, devx-ci run 48883008474). Not merged: Leo merges.
- rebase onto `aiconsent01` (2026-12-11): #155 (`e8ae8b37`) landed
  `aiconsent01` on `devrequests01`; rebased onto `main` (`ec7e555f`) and
  re-pointed `userblocks01` to revise `aiconsent01`. DEV.md conflict
  resolved (kept main's aicns rows, ugcrb1 `[/]`). `alembic heads` →
  `userblocks01` only; throwaway DB: `devrequests01 → aiconsent01 →
  userblocks01`, `alembic check` clean, downgrade/upgrade clean. aicns1
  gates semantic search on AI consent, so the semantic-tier block test's
  control went RED (users seeded with no consent); the test now grants
  consent, and deleting that tier's block filter still turns it RED. Full
  api suite: 3004 passed, coverage 100.00%, pytest exit 0. Silent-catch
  guard and ruff clean.
- merged (recorded 2026-12-16, from ugcrb2's PR — no separate push to
  `main`): PR #154 merged as `fe6d53d0`; the deploy run for it succeeded
  (images, `terraform-prod`, `run-migrator`, `deploy-services`).
  Unauthenticated GETs against prod answer 422 on `/v1/users/me/blocks`
  (missing auth header, same as `/v1/users/me`) and 405 on
  `/v1/reports` and `/v1/users/{id}/block`, against 404 for an unknown
  route — the routes are live.
