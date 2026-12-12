---
hash: adl101
type: dev
created: 2026-12-11T14:40:00-07:00
title: Tombstone and re-provisioning guard
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
workstream: _devx/workstreams/account-deletion
phase: 1
status: in-review
owner: claude-session-01Dd56uAEBAfMcGZFscYUMmG
branch: feat/account-deletion
blocked_by: []
---

## Goal

Add the `deleted_identities` table and a guard on all three user-creating auth paths (`get_current_user`, `get_current_user_async`, MCP `_authenticate`) that refuses a token for a deleted identity issued before its cutoff with 401 `ACCOUNT_DELETED` and writes nothing. First, so no later phase can open the re-provisioning hole.

## Acceptance criteria

- [x] E-1: `python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_reprovision.py` from `services/api` exits 0 (3 paths × committed / interleaved-at-lookup / no-iat refusals; controls).
- [x] E-9: re-signup after the cutoff gets a fresh account (async + MCP paths; the sync path's pre-existing provisioning defect is filed as debug-syncprov1).
- [x] Migration `deletedids01` (down `devrequests01`) creates exactly the table; `ErrorCode` 45–49 added.
- [x] `npx nx run api:test` green at 100%; `npx nx run api:lint` clean.

## Technical notes

- PRD `_devx/workstreams/account-deletion/prd/agent.md`, design `_devx/workstreams/account-deletion/design/agent.md`, plan `_devx/workstreams/account-deletion/plan/agent.md` (this phase's section is the file and task list); decisions D-1…D-7 in `_devx/workstreams/account-deletion/decisions/2026-12-11-product-decisions.md`.
- RED artifacts are Gate-4 locked: make the code pass them; a genuinely wrong eval is `devx revise`, not an edit.
- All five phases land as separate commits on `feat/account-deletion` in ONE PR against `main` (the dispatching request requires a single PR, not merged — plan Risks).

## Status log

- 2026-12-11T14:40 — emitted by `/devx-plan` RED stage for workstream 78df0d (plan phase 1). Gate 4: PASS. Claimed by the same session; implemented on `feat/account-deletion`.
- 2026-12-11T16:10 — phase 2: spec ACs direct (v2 native); 4 ACs; workstream=account-deletion; red-artifacts=services/api/tests/test_account_deletion_reprovision.py (re-run RED before code: 11 failed for `recreated*` / `no-tombstone-table`).
- 2026-12-11T16:10 — phase 3: guard via a new keyword-only `before_create` hook on `find_or_create_by` (design revised from lookup→guard→create to keep mocked auth tests valid and add no query on the common path; Gates 2–4 replayed). Commit `802c99cd` (rebased from `3f238138`).
- 2026-12-11T16:10 — phase 4: 1-agent single-pass adversarial review (no subagent tool for the 3-agent shape); 3 findings (0 HIGH, 2 MED, 1 LOW); ALL fixed in-place — the frozen sync-Database API test needed its snapshot updated (made the hook keyword-only so no caller can pass it by position); guard branches unreachable from the real-DB evals (non-numeric `iat`, no tombstone) got unit tests; utils test import order. Proof the eval bites: throwaway mutation moving the async guard before the lookup failed exactly `test_deletion_committing_at_the_user_lookup_still_refuses[async]`; restored, worktree clean. re-review clean.
- 2026-12-11T17:20 — phase 5: local gates green on the rebased tree (api 2942 passed at 100.00% coverage; utils 923; api lint; flutter 1814 + 46; analyze 0 errors; CI grep guards).
- 2026-12-11T17:20 — phase 7: PR https://github.com/LeoTheMighty/palateful/pull/152 against `main` (all five phases, one PR). CI green at `3f187098` (devx-ci + CI & Deploy: success); merged `origin/main` (#148, DEBUG.md conflict) → re-running. **Not merged by an agent** — it deletes user data; Leo merges after provisioning (MANUAL.md).
