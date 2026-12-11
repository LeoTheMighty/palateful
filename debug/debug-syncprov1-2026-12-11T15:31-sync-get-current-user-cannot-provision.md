---
hash: syncprov1
type: debug
created: 2026-12-11T15:31:00-07:00
title: Sync get_current_user cannot provision a brand-new user
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
status: ready
owner: unassigned
branch: unassigned
---

## Goal

The sync `get_current_user` (`services/api/src/dependencies.py`) provisions a
first-time user the same way the async twin does.

## Acceptance criteria

- [ ] Repro on a real schema: a verified token for a `sub` with no `users`
  row through the sync dependency raises `sqlalchemy.exc.InvalidRequestError:
  Can't operate on closed transaction inside context manager` after the user
  row is already committed.
- [ ] Root cause documented: `_ensure_default_calendar` and
  `_ensure_system_trying_out` call `Database.create` — which commits — inside
  `database.db.begin_nested()`.
- [ ] Fix + regression test.

## Technical notes

Observed during account-deletion's RED run (E-1, sync path): the user row was
re-created and then the call raised. Mocked unit tests never see it. Reach:
the sync path serves `get_optional_user` (client-latency ingest, which fails
open to anonymous on any exception) and `require_admin` (admins already
exist), so production impact is small; the async path is unaffected.
`tests/test_account_deletion_reprovision.py::test_signin_after_the_cutoff_gets_a_fresh_account`
excludes the sync path for this reason.

## Status log

- 2026-12-11T15:31 — filed by the account-deletion workstream (78df0d).
