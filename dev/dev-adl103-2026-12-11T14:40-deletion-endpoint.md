---
hash: adl103
type: dev
created: 2026-12-11T14:40:00-07:00
title: Deletion endpoint, Auth0 Management client, media purge
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
workstream: _devx/workstreams/account-deletion
phase: 3
status: in-progress
owner: claude-session-01Dd56uAEBAfMcGZFscYUMmG
branch: feat/account-deletion
blocked_by: [adl102]
---

## Goal

`DELETE /v1/users/me` with `{"confirmation":"DELETE"}`: refuses admins (403), wrong confirmation (400) and missing M2M credentials (503); erases, deletes the Auth0 identity, commits only if both succeed; purges S3 media after commit.

## Acceptance criteria

- [ ] E-2, E-3, E-8: `tests/test_account_deletion_endpoint.py` passes (incl. the real Auth0 client against `httpx.MockTransport`).
- [ ] No terraform change; settings `AUTH0_MGMT_DOMAIN|CLIENT_ID|CLIENT_SECRET` default empty → endpoint ships dark (503).
- [ ] `npx nx run api:test` green at 100%.

## Technical notes

- PRD `_devx/workstreams/account-deletion/prd/agent.md`, design `_devx/workstreams/account-deletion/design/agent.md`, plan `_devx/workstreams/account-deletion/plan/agent.md` (this phase's section is the file and task list); decisions D-1…D-7 in `_devx/workstreams/account-deletion/decisions/2026-12-11-product-decisions.md`.
- RED artifacts are Gate-4 locked: make the code pass them; a genuinely wrong eval is `devx revise`, not an edit.
- All five phases land as separate commits on `feat/account-deletion` in ONE PR against `main` (the dispatching request requires a single PR, not merged — plan Risks).

## Status log

- 2026-12-11T14:40 — emitted by `/devx-plan` RED stage for workstream 78df0d (plan phase 3). Gate 4: PASS. Claimed by the same session; implemented on `feat/account-deletion`.
