---
hash: adl105
type: dev
created: 2026-12-11T14:40:00-07:00
title: Privacy policy and operator docs
from: plan/plan-78df0d-2026-12-11T12:39-account-deletion.md
workstream: _devx/workstreams/account-deletion
phase: 5
status: in-review
owner: claude-session-01Dd56uAEBAfMcGZFscYUMmG
branch: feat/account-deletion
blocked_by: [adl103]
---

## Goal

`app/web/privacy.html` states what deletion removes, hands over and keeps; `MANUAL.md` tells Leo exactly what to provision; the ops-script gaps are filed.

## Acceptance criteria

- [ ] E-7: `bash _devx/workstreams/run-eval.sh` with `account-deletion/evals/E-7_privacy_claims.sh` (from `_devx/workstreams`) exits 0.
- [x] Retention numbers in the policy match the code (30-day purges, 7-day backups, 90-day Crashlytics).
- [x] `MANUAL.md` row for the Auth0 M2M app, secret keys, task-definition lines, Apple-revocation check, S3 noncurrent expiry; `DEBUG.md` rows for `delete_user.py`'s shared-space gaps and the sync-provisioning defect.

## Technical notes

- PRD `_devx/workstreams/account-deletion/prd/agent.md`, design `_devx/workstreams/account-deletion/design/agent.md`, plan `_devx/workstreams/account-deletion/plan/agent.md` (this phase's section is the file and task list); decisions D-1…D-7 in `_devx/workstreams/account-deletion/decisions/2026-12-11-product-decisions.md`.
- RED artifacts are Gate-4 locked: make the code pass them; a genuinely wrong eval is `devx revise`, not an edit.
- All five phases land as separate commits on `feat/account-deletion` in ONE PR against `main` (the dispatching request requires a single PR, not merged — plan Risks).

## Status log

- 2026-12-11T14:40 — emitted by `/devx-plan` RED stage for workstream 78df0d (plan phase 5). Gate 4: PASS. Claimed by the same session; implemented on `feat/account-deletion`.
- 2026-12-11T16:10 — phase 2: spec ACs direct (v2 native); 3 ACs; workstream=account-deletion; red-artifacts=_devx/workstreams/account-deletion/evals/E-7_privacy_claims.sh (RED: 3 phrases missing, 2 contradictions).
- 2026-12-11T16:10 — phase 3: scope changed mid-phase. The orchestrating session relayed that story `pvpol1` owns `app/web/privacy.html` and `/delete-account`; this session's policy edits (which had turned E-7 GREEN) were reverted. Delivered: MANUAL.md provisioning section, CLAUDE.md note, debug-dlshared1 + debug-syncprov1. AC 1 (E-7) handed to pvpol1 as its acceptance check — not met in this PR, by decision. Commit `32802174`.
- 2026-12-11T16:10 — phase 4: 1-agent single-pass adversarial review; 2 findings (0 HIGH, 1 MED, 1 LOW); ALL fixed — MED: `AUTH0_DOMAIN` is the custom domain `auth.palateful.app`, so MANUAL.md now makes `mgmt_domain` (tenant domain) a required key, not optional; LOW: a MANUAL line still told Leo to sign off on 'privacy.html v1.1', which this PR no longer writes. re-review clean.
- 2026-12-11T17:20 — phase 5: local gates green on the rebased tree (api 2942 passed at 100.00% coverage; utils 923; api lint; flutter 1814 + 46; analyze 0 errors; CI grep guards).
- 2026-12-11T17:20 — phase 7: PR https://github.com/LeoTheMighty/palateful/pull/152 against `main` (all five phases, one PR). CI green at `3f187098` (devx-ci + CI & Deploy: success); merged `origin/main` (#148, DEBUG.md conflict) → re-running. **Not merged by an agent** — it deletes user data; Leo merges after provisioning (MANUAL.md). AC E-7 not met here by decision (handed to pvpol1).
