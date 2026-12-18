---
hash: fxtt1
type: debug
created: 2026-12-18T09:30:00-07:00
title: "`fixture time-travel` nightly red on every run since 2026-11-25 for a reason unrelated to time — the staged copy cannot see the repo"
from: dev/dev-fxfuse-2026-09-20T10:35-drain-the-fixture-date-fuse-baseline.md
spawned: []
status: in-progress
owner: fxtt1 session
branch: feat/dev-fxtt1
---

## Goal

The nightly `fixture time-travel` workflow (`.github/workflows/fixture-time-travel.yml`)
goes green on `main`, and still goes red when a real time-dependent failure
is introduced — proven in both directions, in CI, on the PR.

## Evidence

`gh run list --workflow fixture-time-travel.yml`, read 2026-12-18:

- 63 runs green from 2026-09-23 (the first nightly) to 2026-11-24
  (run 45477347936, head `190b1dcf`).
- 23 runs red from 2026-11-25 (run 45682691267, head `bff0ea2b`) to
  2026-12-18 15:43Z (run 50329646156, head `a33a8433`). Every one failed in
  the **"Time-travel the suite"** step; the **negative control** passed
  every time ("the check still bites").

The first red run had 3 failures, the latest has 6. All six are in tests
that are not time-dependent:

| test | why it fails under `/tmp/fxfuse-timetravel.XXXX/` |
|---|---|
| `test/features/activity/watcher_budget_parity_test.dart` ×2 | `File('../libraries/utils/utils/tasks/import_tasks/watch_parser_batch_task.py')` — `..` is `/tmp` |
| `test/features/admin/admin_dev_request_new_screen_test.dart` | `File('../libraries/utils/utils/models/dev_request.py')` — same |
| `test/core/ai_consent/ai_consent_test.dart` ×2 | `File('../libraries/utils/utils/models/user.py')`, `…/classes/error_code.py` — same |
| `test/features/ai_consent/ai_consent_screen_test.dart` | asserts the literal `'2026-12-11'` — a **version label** shaped like a date; the shift rewrote it to `2025-10-31` while `kAiConsentDisclosureVersion` in `lib/` stayed put |

The five file reads are cross-repo constant-parity tests (client constant ==
server constant). `flutter test` runs with cwd = the package root, so a
`../libraries/…` path resolves from wherever the suite is staged — in the
checkout that is the repo root, in the harness it was a bare temp dir.

The commits that landed the first three: #85 (impstat1,
`watcher_budget_parity_test.dart`) and #131 (admin-request integration,
`admin_dev_request_new_screen_test.dart`), both merged 2026-11-25, the day
the nightly turned. `MANUAL.md` still carried "verify the first nightly
run — it has never run in CI"; nobody read it after it went red.

**Why this matters:** with six standing reds in the only step that can
detect a fuse, a seventh red line from a real fixture ageing out is
indistinguishable from the noise. The guard was green-on-paper (its
control still bit) and blind in practice.

## Fix (what, and why this shape)

1. **`app/tool/time_travel_check.sh` stages the copy where `app/` really
   sits.** The copy goes to `$WORK/app`, and every other top-level entry of
   the repo (`libraries/`, `services/`, `tools/`, `docs/`, `.github/`, …;
   not `app/`, not `.git`) is **symlinked** beside it. Any `../<x>` a test
   reads then resolves to the real file. The repo root is
   `git rev-parse --show-toplevel`, or `$FXFUSE_REPO_ROOT` when the app
   being staged is not inside a checkout (the workflow's negative control
   stages from a scratch dir and now sets it). No root is **exit 2**, with
   a message naming the cause — never a quiet run against `/tmp`.

   Chosen over the two alternatives the orchestrator listed:
   - *an env var the parity tests prefer over a relative path* — four tests
     (and every future one) would each have to know about the harness, and
     a test that forgets reproduces this bug on the day it lands;
   - *excluding non-time-dependent tests from the pass* — an exclusion list
     is a second thing that can rot, and it takes tests out of the only run
     that could catch a fuse in them. Nothing is excluded here.

   Links rather than copies so the script needs no list of what tests read.

2. **One `// no-time-travel` tag** on the `'2026-12-11'` literal in
   `ai_consent_screen_test.dart`, with the reason in a comment. It is the
   class the script's header already documents (an assertion on an absolute
   value, not an age); the tag is the designed remedy. Held-back count goes
   15 → 16 in the script's own report.

3. **The negative control can no longer fail for the wrong reason.** It
   used to accept any non-zero exit as "the check still bites"; the
   script's exit 2 (no repo root, bad flag) and 3 (nothing shifted) are
   also non-zero. It now requires **exit 1** (`flutter test`'s own red)
   **and** an empty-finder failure in the output (`Found 0 widgets`, the
   imptab1 signature), and prints a distinct `::error::` for each wrong
   reason. The script's exit codes are documented in its header.

## Acceptance criteria

- [ ] `tool/time_travel_check.sh --days 406` on the branch, full suite, with
      the 3.50.3 SDK: **0 failures, exit 0** (numbers in the status log).
- [ ] The workflow, dispatched on the branch (`gh workflow run … --ref`):
      both steps green.
- [ ] The workflow, dispatched on a throwaway branch carrying one
      fixture that fails once `DateTime.now()` passes a date inside the
      travel window: **"Time-travel the suite" red**, negative control
      still green. The throwaway test passes at the real clock.
- [ ] `tool/time_travel_check.sh` run from a non-git copy without
      `FXFUSE_REPO_ROOT`: exit 2 with the named cause (not a test failure).
- [ ] `MANUAL.md`'s "verify the first nightly run" item updated with what
      the runs actually showed.

## Status log

- 2026-12-18 — filed from the orchestrator's observation (red again at
  15:43Z). Diagnosis verified against run 50329646156's log: 6 failures,
  all of the two harness classes above; the negative control passed.
- 2026-12-18 — fixed on `feat/dev-fxtt1` (worktree
  `palateful-worktree-feat-dev-fxtt1`), PR #174, commits `09d2fd61` (harness)
  and `41c11324` (docs). Local, Flutter 3.50.3: full suite under `--days 406`
  → 1940 passed / 0 failed / exit 0 (was 1934 / 6); 55 repo entries linked
  beside the copy; held-back count 15 → 16. Control replica: no root → exit
  2; with root → exit 1, 19 passed / 5 failed, five `Found 0 widgets`.
  CI, `workflow_dispatch`: green direction on the branch — run 50337542015,
  **success**, both steps (`1940 tests passed`); red direction on throwaway
  `feat/dev-fxtt1-redcheck` (= branch + one today-dated fixture vs a 30-day
  window) — run 50337629428, **"Time-travel the suite" failure** with exactly
  that one test (`1940 passed, 1 failed`, "aged out … 406 days"), negative
  control still success. Throwaway branch deleted after the run; the run
  log is the record. Not merged — the orchestrator merges.
