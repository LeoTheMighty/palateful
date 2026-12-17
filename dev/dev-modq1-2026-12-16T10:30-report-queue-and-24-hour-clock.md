---
hash: modq1
type: dev
created: 2026-12-16T10:30:00-07:00
title: A report queue with recorded decisions, and a server-side 24-hour clock
from: docs/admin-request-pipeline.md (Part II §16.5, §16.6, §19)
status: ready
owner: null
branch: feat/dev-modq1
---

## Goal

Make Terms §5's "We review every report within 24 hours" true and checkable.
PR #147 publishes that sentence (`SW:app/web/terms.html:188-189` on
`feat/dev-stweb1`). Today it is unsupported:

- reports sit in the feedback inbox (`list_feedback.py:31`);
- "read" is the only state, and reading is not a decision;
- nothing tracks time;
- reports that arrive by email never reach a table.

This story records a decision for every report. A server-side clock, owned
by no agent, escalates reports that have no decision and records breaches.

## Acceptance criteria

- [ ] **The table.** A migration adds `report_reviews` and its model with
  the columns in design §16.5:
  - `report_id` cascades with the report;
  - `due_at` is stored;
  - `decision` is a CHECK-constrained enum;
  - `breached_at` is set once.

  `alembic heads` shows exactly one head.
- [ ] **Review rows.** `store_feedback`
  (`services/api/src/api/v1/user/create_user_feedback.py:90-127`) creates
  the review row in the same transaction when `category = 'report'`, and
  creates none for other categories. A test covers both.
- [ ] **The list.** `GET /v1/admin/reports?state=open|decided|all` returns
  reports grouped by target, open ones first ordered by `due_at`.
  - Each group carries the evidence pack from design §16.2: counts, enums,
    the block relation, account ages and the reporter's record.
  - The pack is computed without selecting `body`, `details` or
    `target_label`. A test asserts this on the SQL.
  - The report text comes back only in a separate `report` field, for the
    human.
- [ ] **Decisions.** `POST /v1/admin/reports/{id}/decision` takes
  `{decision, apply_to_target}`.
  - It writes one decision and one `decide_report` row in `admin_actions`
    (`modaud1`) per report it closes.
  - It refuses `action_taken` without an `action_id`. Until `modtool1`
    ships, the panel does not offer `action_taken`.
- [ ] **Emailed reports.** `POST /v1/admin/reports/emailed` takes
  `{target_type, target_id, reason, received_at, note}`.
  - `received_at` must not be in the future and not more than 30 days old.
  - The admin is the reporter of record.
  - The clock counts from `received_at`.
- [ ] **The clock.** A Celery beat task runs every 5 minutes, beside the
  existing entries in `libraries/utils/utils/services/celery.py:41-76`.
  - It escalates at 12 h, 20 h and 24 h without a decision, as in design
    §16.6.
  - It is idempotent: `escalation_level` only rises, and a rerun at the same
    level sends nothing.
  - At 24 h it sets `breached_at`.
  - The push carries only an enum, a count and an id8. A test checks this,
    and its negative control is a payload built with a canary string, which
    must fail.
- [ ] **Metrics.** `GET /v1/admin/reports/metrics` returns the open count,
  the age of the oldest open report, and, over 30 days, how many reports
  were decided within 24 h and how many late.
- [ ] **Panel.**
  - A Reports tile, a list screen and a detail screen, built after
    `admin_feedback_screen.dart`.
  - Decisions on the detail screen: No violation, Duplicate, Cannot act.
  - Log an emailed report.
  - The feedback inbox stops listing reports.
  - Widget tests cover each screen.
- [ ] **Release.** This changes `app/lib/`, so the PR says which release
  carries the version bump (CLAUDE.md). This story makes no bump of its own
  unless it is that release.
- [ ] **Privacy.** `app/web/privacy.html` and
  `docs/PRIVACY_POLICY_CLAIMS.md` describe review decisions and the
  emailed-report record.
- [ ] **No report text** in any push, log line, event record or spec. The
  test fixtures use a canary string, and a check confirms it appears nowhere
  in the captured logs or pushes.

## Technical notes

- **The clock lives on the server on purpose** (design §16.6). The laptop
  sleeps, and the orchestrator's `palateful_bridge` is off (design §14,
  row 14).
- **A later bridge mirror** may read a text-free `reports_read.py metrics`.
  It is a separate item, filed only after `modtool1`.
- **Reporter deletion.** When a reporter deletes their account, the report
  and its review row go too (`user_feedback.py:35-39`, `CASCADE`), as
  privacy policy v1.1 promises. A decision already recorded in
  `admin_actions` survives by id.

## Blocked-by

modaud1.

## Status log

- 2026-12-16T10:30 — filed by modtool1 (design: `docs/admin-request-pipeline.md` Part II).
