---
hash: adl102
type: dev
created: 2026-12-11T14:40:00-07:00
title: Account erasure
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
workstream: _devx/workstreams/account-deletion
phase: 2
status: in-progress
owner: claude-session-01Dd56uAEBAfMcGZFscYUMmG
branch: feat/account-deletion
blocked_by: [adl101]
---

## Goal

`account_deletion.erasure.erase_user` erases one user inside the caller's transaction: deletes solo spaces with their contents, hands shared ones to the earliest other active member, clears every blocking key, unlinks error logs, deletes the user, upserts the tombstone and writes the audit row.

## Acceptance criteria

- [ ] E-4: `tests/test_account_erasure.py` household test passes (solo gone, shared kept with B as owner, B's rows intact, telemetry unlinked, tombstone + audit).
- [ ] E-5: schema guard passes on the real metadata and names an injected RESTRICT key (negative control).
- [ ] `erase_user` never commits; a missing user returns `None`.

## Technical notes

- PRD `_devx/workstreams/account-deletion/prd/agent.md`, design `_devx/workstreams/account-deletion/design/agent.md`, plan `_devx/workstreams/account-deletion/plan/agent.md` (this phase's section is the file and task list); decisions D-1…D-7 in `_devx/workstreams/account-deletion/decisions/2026-12-11-product-decisions.md`.
- RED artifacts are Gate-4 locked: make the code pass them; a genuinely wrong eval is `devx revise`, not an edit.
- All five phases land as separate commits on `feat/account-deletion` in ONE PR against `main` (the dispatching request requires a single PR, not merged — plan Risks).

## Status log

- 2026-12-11T14:40 — emitted by `/devx-plan` RED stage for workstream 78df0d (plan phase 2). Gate 4: PASS. Claimed by the same session; implemented on `feat/account-deletion`.
