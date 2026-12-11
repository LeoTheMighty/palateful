---
hash: adl105
type: dev
created: 2026-12-11T14:40:00-07:00
title: Privacy policy and operator docs
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
workstream: _devx/workstreams/account-deletion
phase: 5
status: in-progress
owner: claude-session-01Dd56uAEBAfMcGZFscYUMmG
branch: feat/account-deletion
blocked_by: [adl103]
---

## Goal

`app/web/privacy.html` states what deletion removes, hands over and keeps; `MANUAL.md` tells Leo exactly what to provision; the ops-script gaps are filed.

## Acceptance criteria

- [ ] E-7: `bash _devx/workstreams/run-eval.sh` with `account-deletion/evals/E-7_privacy_claims.sh` (from `_devx/workstreams`) exits 0.
- [ ] Retention numbers in the policy match the code (30-day purges, 7-day backups, 90-day Crashlytics).
- [ ] `MANUAL.md` row for the Auth0 M2M app, secret keys, task-definition lines, Apple-revocation check, S3 noncurrent expiry; `DEBUG.md` rows for `delete_user.py`'s shared-space gaps and the sync-provisioning defect.

## Technical notes

- PRD `_devx/workstreams/account-deletion/prd/agent.md`, design `_devx/workstreams/account-deletion/design/agent.md`, plan `_devx/workstreams/account-deletion/plan/agent.md` (this phase's section is the file and task list); decisions D-1…D-7 in `_devx/workstreams/account-deletion/decisions/2026-12-11-product-decisions.md`.
- RED artifacts are Gate-4 locked: make the code pass them; a genuinely wrong eval is `devx revise`, not an edit.
- All five phases land as separate commits on `feat/account-deletion` in ONE PR against `main` (the dispatching request requires a single PR, not merged — plan Risks).

## Status log

- 2026-12-11T14:40 — emitted by `/devx-plan` RED stage for workstream 78df0d (plan phase 5). Gate 4: PASS. Claimed by the same session; implemented on `feat/account-deletion`.
