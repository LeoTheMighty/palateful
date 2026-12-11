---
hash: adl101
type: dev
created: 2026-12-11T14:40:00-07:00
title: Tombstone and re-provisioning guard
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
workstream: _devx/workstreams/account-deletion
phase: 1
status: in-progress
owner: claude-session-01Dd56uAEBAfMcGZFscYUMmG
branch: feat/account-deletion
blocked_by: []
---

## Goal

Add the `deleted_identities` table and a guard on all three user-creating auth paths (`get_current_user`, `get_current_user_async`, MCP `_authenticate`) that refuses a token for a deleted identity issued before its cutoff with 401 `ACCOUNT_DELETED` and writes nothing. First, so no later phase can open the re-provisioning hole.

## Acceptance criteria

- [ ] E-1: `python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_reprovision.py` from `services/api` exits 0 (3 paths × committed / interleaved-at-lookup / no-iat refusals; controls).
- [ ] E-9: re-signup after the cutoff gets a fresh account (async + MCP paths; the sync path's pre-existing provisioning defect is filed as debug-syncprov1).
- [ ] Migration `deletedids01` (down `devrequests01`) creates exactly the table; `ErrorCode` 45–49 added.
- [ ] `npx nx run api:test` green at 100%; `npx nx run api:lint` clean.

## Technical notes

- PRD `_devx/workstreams/account-deletion/prd/agent.md`, design `_devx/workstreams/account-deletion/design/agent.md`, plan `_devx/workstreams/account-deletion/plan/agent.md` (this phase's section is the file and task list); decisions D-1…D-7 in `_devx/workstreams/account-deletion/decisions/2026-12-11-product-decisions.md`.
- RED artifacts are Gate-4 locked: make the code pass them; a genuinely wrong eval is `devx revise`, not an edit.
- All five phases land as separate commits on `feat/account-deletion` in ONE PR against `main` (the dispatching request requires a single PR, not merged — plan Risks).

## Status log

- 2026-12-11T14:40 — emitted by `/devx-plan` RED stage for workstream 78df0d (plan phase 1). Gate 4: PASS. Claimed by the same session; implemented on `feat/account-deletion`.
