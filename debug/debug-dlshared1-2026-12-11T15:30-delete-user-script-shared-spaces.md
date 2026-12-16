---
hash: dlshared1
type: debug
created: 2026-12-11T15:30:00-07:00
title: delete_user.py destroys shared lists and calendars and orphans solo books
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
status: ready
owner: unassigned
branch: unassigned
---

## Goal

`services/api/scripts/delete_user.py` deletes a user without harming anyone
else's data and without leaving the user's own content behind.

## Acceptance criteria

- [ ] Repro: a test that runs the script's `perform_delete` against a real
  schema with a user who owns a calendar shared with a member who has an
  event on it, and a shopping list shared with a member — today the delete
  either fails on `meal_events.calendar_id RESTRICT` or cascades the shared
  list away (`shopping_lists.owner_id ON DELETE CASCADE`).
- [ ] Repro: a user with a solo recipe book — today the book and every
  recipe in it survive, ownerless (books have no owner FK).
- [ ] Fix: the script calls the self-service erasure
  (`services/api/src/account_deletion/erasure.py`, through a sync wrapper or
  an async entry point) instead of its own `perform_delete`, keeping its
  guards (two identifiers, admin refusal, `--auth0-disabled`, dry-run).

## Technical notes

Found while designing self-service deletion (workstream account-deletion,
design/research.md RQ2). Not changed in that PR: the script is Leo's ops
tool and its behaviour change deserves its own review. Its dry-run counts
are still right about *rows*; they are wrong about *which spaces* go.

## Status log

- 2026-12-11T15:30 — filed by the account-deletion workstream (78df0d).
