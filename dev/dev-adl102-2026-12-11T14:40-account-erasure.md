---
hash: adl102
type: dev
created: 2026-12-11T14:40:00-07:00
title: Account erasure
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
workstream: _devx/workstreams/account-deletion
phase: 2
status: in-review
owner: claude-session-01Dd56uAEBAfMcGZFscYUMmG
branch: feat/account-deletion
blocked_by: [adl101]
---

## Goal

`account_deletion.erasure.erase_user` erases one user inside the caller's transaction: deletes solo spaces with their contents, hands shared ones to the earliest other active member, clears every blocking key, unlinks error logs, deletes the user, upserts the tombstone and writes the audit row.

## Acceptance criteria

- [x] E-4: `tests/test_account_erasure.py` household test passes (solo gone, shared kept with B as owner, B's rows intact, telemetry unlinked, tombstone + audit).
- [x] E-5: schema guard passes on the real metadata and names an injected RESTRICT key (negative control).
- [x] `erase_user` never commits; a missing user returns `None`.

## Technical notes

- PRD `_devx/workstreams/account-deletion/prd/agent.md`, design `_devx/workstreams/account-deletion/design/agent.md`, plan `_devx/workstreams/account-deletion/plan/agent.md` (this phase's section is the file and task list); decisions D-1…D-7 in `_devx/workstreams/account-deletion/decisions/2026-12-11-product-decisions.md`.
- RED artifacts are Gate-4 locked: make the code pass them; a genuinely wrong eval is `devx revise`, not an edit.
- All five phases land as separate commits on `feat/account-deletion` in ONE PR against `main` (the dispatching request requires a single PR, not merged — plan Risks).

## Status log

- 2026-12-11T14:40 — emitted by `/devx-plan` RED stage for workstream 78df0d (plan phase 2). Gate 4: PASS. Claimed by the same session; implemented on `feat/account-deletion`.
- 2026-12-11T16:10 — phase 2: spec ACs direct (v2 native); 3 ACs; workstream=account-deletion; red-artifacts=services/api/tests/test_account_erasure.py (RED: module missing; household seed built cleanly first).
- 2026-12-11T16:10 — phase 3: `erase_user` + `unhandled_blocking_fks` (CASCADE closure from metadata: exactly 6 blocking keys). E-4/E-5 GREEN first run. Commit `a0680b47` (rebased from `f421e863`).
- 2026-12-11T16:10 — phase 4: 1-agent single-pass adversarial review; 3 findings (0 HIGH, 1 MED, 2 LOW); ALL fixed in-place — calendar handover could IndexError when the user owned a calendar by `owner_id` with no other role-owner (now promotes the earliest other member via UPDATE … RETURNING); 4 branches uncovered by E-4 (co-owner present, user only a member of others' book/list/calendar) got `test_account_erasure_edges.py`; the 'delete even if owner_id names its creator' rule documented with why it is safe. ruff fix amended before push. re-review clean.
- 2026-12-11T17:20 — phase 5: local gates green on the rebased tree (api 2942 passed at 100.00% coverage; utils 923; api lint; flutter 1814 + 46; analyze 0 errors; CI grep guards).
- 2026-12-11T17:20 — phase 7: PR https://github.com/LeoTheMighty/palateful/pull/152 against `main` (all five phases, one PR). CI green at `3f187098` (devx-ci + CI & Deploy: success); merged `origin/main` (#148, DEBUG.md conflict) → re-running. **Not merged by an agent** — it deletes user data; Leo merges after provisioning (MANUAL.md).
