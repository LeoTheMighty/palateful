---
hash: ugcrb1
type: dev
created: 2026-12-11T13:00:00-07:00
title: Backend — block a user and report a user or content
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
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
