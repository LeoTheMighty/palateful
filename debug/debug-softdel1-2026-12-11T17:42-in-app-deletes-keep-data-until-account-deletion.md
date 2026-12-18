---
hash: softdel1
type: debug
created: 2026-12-11T17:42:00-07:00
title: Deleting something in the app keeps it in the database until the account is deleted
from: dev/dev-pvpol1-2026-12-11T13:00-privacy-policy-v1-1.md
status: ready
owner: unassigned
branch: unassigned
---

## Goal

When someone deletes a conversation with the assistant, a recipe or a list
in the app, they get what Palateful says happens. Today that is a soft
delete with no purge. Privacy policy v1.1 (PR #158, §3 and §4) now
discloses this. This item decides whether that stays the behaviour or
changes, and keeps the policy in step.

## What the code does (read 2026-12-11 on `origin/main`)

These endpoints set `archived_at` and nothing else:
`chat/delete_thread.py:25`, `recipe/delete_recipe.py:51`,
`recipe/delete_recipe_note.py`, `shopping_list/delete_shopping_list.py`,
`shopping_list/delete_item.py`, `calendar/delete_calendar.py`,
`meal_event/delete_meal_event.py`, `pantry/delete_ingredient.py` and
`timer/delete_timer.py`. Nothing deletes archived rows later: a grep for
`archived_at <`, `archived_at IS NOT NULL` and `purge_archived` finds only
indexes and list filters. The rows go only when the account is deleted
(`erase_user`, CASCADE).

Hard deletes are `recipe_book/delete_recipe_book.py:64`, which cascades to
its recipes, and `friends/remove_friend.py`.

v1.0 and the first v1.1 draft said "until you delete them or your account".
No code path supports that, so v1.1 now says they are kept until the
account is deleted.

## Acceptance criteria

- [ ] Leo decides: keep soft delete, as disclosed, or purge archived rows
      after a set period (which tables, and how long). Record it in
      `MANUAL.md` or `INTERVIEW.md`.
- [ ] If purging: a scheduled task with a test that an archived row older
      than the period is gone and a newer one stays. Mind the restore and
      undo paths that read `archived_at`.
- [ ] `app/web/privacy.html` §3 and §4, `ANDROID.md` Block 6 and
      `docs/PRIVACY_POLICY_CLAIMS.md` rows 3.12, 4.1 and 4.2 say what the
      code then does.

## Status log

- 2026-12-11T17:42 — filed by pvpol1 while checking the account-deletion session's corrections. Policy v1.1 already discloses it, so nothing is hidden. The open question is whether this is the behaviour Leo wants.
