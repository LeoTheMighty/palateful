---
hash: modaud1
type: dev
created: 2026-12-16T10:30:00-07:00
title: A durable admin-action trail, and an audited admin grant
from: docs/admin-request-pipeline.md (Part II §16.4, §19)
status: ready
owner: null
branch: feat/dev-modaud1
---

## Goal

Every admin action leaves a record that lasts, and making someone an admin is
never silent. This ships first because every moderation tool (`modq1`,
`modtool1`) writes to this table. It closes the unaudited admin grant
(`services/api/src/api/v1/admin/update_user_admin.py:47-48`) before anything
lands beside it.

There are two reasons not to use `error_logs`:

- `cleanup_error_logs` deletes every row older than 30 days, audit rows
  included (`libraries/utils/utils/tasks/admin_tasks/cleanup_error_logs.py:29-38`).
- Its `error_message` column is free text.

## Acceptance criteria

- [ ] A migration adds the `admin_actions` table and its model, with the
  columns in design §16.4:
  - CHECK constraints on `action`, `target_type` and `reason`;
  - foreign keys `ON DELETE SET NULL`;
  - no FK on `target_id`;
  - **no free-text column**.

  `alembic heads` shows exactly one head after merging `main`.
- [ ] `update_user_admin.py` writes a `grant_admin` or `revoke_admin` row in
  the same transaction as the flag, and only when the value changes. Tests:
  - a change writes exactly one row;
  - a call that changes nothing writes none;
  - a commit that fails leaves neither the flag nor the row.
- [ ] `services/api/scripts/promote_admin.py` writes the same row, keeping
  its existing `error_logs` row.
- [ ] Other admins are told. A new row pushes to every other active admin,
  and only when there is more than one. The push carries only the action, the
  target type and two id8s: the target's and the acting admin's.
  - A test checks that the payload has no field outside that set.
  - Negative control: the same check fails on a payload that carries a
    canary string.
- [ ] A test runs `cleanup_error_logs` and shows that a 31-day-old
  `admin_actions` row survives it.
- [ ] Privacy:
  - `app/web/privacy.html` and `docs/PRIVACY_POLICY_CLAIMS.md` say that
    admin actions are kept and what they contain;
  - Leo states the retention period, or that none is set, in `MANUAL.md`;
  - nothing invents one.
- [ ] Docs:
  - CLAUDE.md's `promote_admin.py` section names the new row;
  - `docs/admin-request-pipeline.md` §11 item 2 and §20 are marked closed.
- [ ] API coverage stays at 100%. Targeted runs use
  `tools/api-pytest-targeted.py`.

## Technical notes

- **Backend only.** `app/lib/` does not change, so no version bump is needed.
- **The push.** It reuses `PushNotificationService.send_to_user` the way
  `notify_admins_new_feedback.py:89-105` does. It runs as a Celery task, so
  the endpoint's response does not wait on FCM.

## Blocked-by

—

## Status log

- 2026-12-16T10:30 — filed by modtool1 (design: `docs/admin-request-pipeline.md` Part II). The 30-day expiry of `error_logs` audit rows is new; the unaudited API grant was already recorded in Part I §11.
