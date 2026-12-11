---
hash: shk104
type: dev
created: 2026-11-25T10:03:01-07:00
title: Shake host — prompt, suppression, feedback for every admitted user
from: plan/plan-f89791-2026-11-25T09:02-shake-to-report.md
workstream: _devx/workstreams/shake-to-report
phase: 4
status: in-review
owner: /devx-8f5bf916
branch: feat/dev-shk104
blocked_by: [shk102, shk103]
---

## Goal

The host above the router, the modal-route observer on every navigator, the client ring, and the prompt; every admitted user (admins too) routes to feedback. Ring stays `admins`: the dogfood build. Turns E-1, E-2, E-3 green and adds them to CI's Flutter job.

## Acceptance criteria

- [ ] `bash run-eval.sh shake-to-report/evals/E-1_user_path.sh` (from `_devx/workstreams`) exits 0 (EVAL-GREEN); likewise `E-2_everyday_motion.sh` and `E-3_no_interruption.sh`.
- [ ] E-5: `flutter test test/core/shake/shake_eligibility_test.dart` passes; the whole `flutter test` suite passes.
- [ ] CI's Flutter job runs the three evals after `flutter test` and is green.
- [ ] `E-4_role_and_ring.sh` still exits 1, now only for `x1-route-missing` and the admin-copy markers.

## Technical notes

- PRD: `_devx/workstreams/shake-to-report/prd/agent.md`; design: `_devx/workstreams/shake-to-report/design/agent.md`; plan: `_devx/workstreams/shake-to-report/plan/agent.md` (this phase's section is the full task and file list).
- P0 evals are locked by Gate 4 (`gate_status.red_eval_shas` in the plan spec); each wrapper also pins its Dart test, the runner and the harness, so an edited eval exits 3 (EVAL-TAMPERED). Make the code pass them; a genuinely wrong eval is `devx revise`, not an edit. `devx gate evals f89791 --verify` must stay PASS.
- Do not touch `admin-request-intake`'s files (its plan's Files lists, arq103's screen).
- The prompt needs an explicit `persist: MediaQuery.accessibleNavigationOf(context)`: in Flutter 3.41 a snackbar with an action never times out otherwise (design § Host, RQ10).
- The evals boot the real `PalatefulApp`, feed sensors_plus's `user_accel` channel and expect lifecycle `resumed`; prompt copy is fixed by FR-5.
- Use `defaultTargetPlatform`, never `dart:io` `Platform`.

## Status log

- 2026-11-25T10:03 — emitted by `/devx-plan` RED stage for workstream f89791 (plan phase 4). Gate 4: PASS.
- 2026-12-11 — claimed by `/devx` on `feat/dev-shk104` (worktree pre-created), based on `feat/shake-report-workstream` at `c8091e46`, which carries shk101 (#134), shk103 (#135) and shk102 (#138): `blocked_by` satisfied, checked with `git merge-base --is-ancestor`. Claim recorded on this branch, not through `devx devx-helper claim`, which commits and pushes to `origin/main`; this workstream reaches `main` only as one integration PR.
- 2026-12-11 — phase 2: spec ACs direct (v2 native); 4 ACs; workstream=shake-to-report; red-artifacts=E-1, E-2, E-3 (E-4 partial). Re-ran before writing code: E-1 exit 1 (`E-1:no-prompt` ×2), E-2 exit 1 (`E-2:positive-control-no-prompt`), E-3 exit 1 (5 markers), all controls passing — the RED-report's markers.
- 2026-12-11 — phase 3: `core/shake/shake_host.dart` (new: `shakeEligible`, subscription lifecycle, suppression, prompt, routing to `FeedbackLauncher` with trigger `shake`, mute), `core/shake/modal_route_tracker.dart` (new: one `didChangeTop` observer per navigator), `perf_flags_service.dart` (`ShakeRing`, `shakeRing` listenable, stored under `shake_report_ring`, fails closed to `admins`), `app_router.dart` (tracker on the root list and all five branches; line numbers 248/731/765/783/820/842 still matched), `main.dart` (`scaffoldMessengerKey`; `ShakeHost` outside `PerfOverlay`), `ci.yml` (E-1…E-3 after `flutter test`). Interpretations: the sheet opens from the action's `onPressed`, not after `closed` (the eval taps then pumps 600 ms; the exit animation alone is 250 ms); the route is read when the prompt appears (the screen shaken on); another snackbar on screen suppresses (shown then, the prompt would queue — FR-6); `dismiss` counts as ignored like `swipe`; FR-6's dev-request-location check waits for phase 6 (the route is not on this tree, and its path must be imported, not copied). Product fix found by E-4: the flags fetch now opts out of `RequestDedupInterceptor`; deduplicated, a refresh joined an abandoned stalled request or got the 300 ms micro-cached previous answer, so the ring never widened.
- 2026-12-11 — phase 4: 1-agent single-pass adversarial review (the >500-line threshold calls for the 3-agent shape; this session has no subagent tool); 9 findings (1 HIGH, 3 MED, 5 LOW); ALL fixed in-place — HIGH: five test fakes `implements PerfFlagsService` stopped compiling on the new getter, so five whole test files silently left the suite (fakes updated; analyzer issue set back to base's 165, identical). MED: the deduplicated flags refresh (above); the sheet opening only after the prompt's exit animation; a prompt that would queue behind another snackbar. LOW: a stream ending without an error resubscribing every frame; preferences errors mirrored to an authed endpoint before sign-in (now `reportPreAuth`); a stale timing doc; two self-inflicted test defects (a deadlocking ring test; a stream-end test whose faked `endOfStream` hangs flutter_test teardown, now driven by a source whose stream ends). Mutation check: 18 single-line breakages (dedup, `persist` false and omitted, modal/snackbar/focus/sheet-open checks, mute, streak reset, swipe counting, lifecycle, web, stream end, ring fail-open, stored-over-fresh, tracker `ModalRoute`, tracker on a gone navigator) each fail a named test. Re-review clean.
- 2026-12-11 — phase 5: local gates (`ci.yml` triggers only on PRs into `main`, so this PR gets no checks: local is the gate). `bash run-eval.sh` from `_devx/workstreams`: E-1 exit 0 (6/6), E-2 exit 0 (5/5), E-3 exit 0 (9/9), E-4 exit 1 for exactly `E-4:x1-route-missing`, `E-4:admin:prompt-copy`, `E-4:flipped:no-admin-prompt`. `devx gate evals f89791 --verify` PASS. `flutter test` 1837 passed, 0 failed; base `c8091e46` ran 1802 (one real-time flake there, `refresh loop re-fetches every refreshInterval`, passed on head); every base test name passes on head, +35 new. `flutter analyze` 165 issues, the same set as base. `flutter build web --release` built. `no-silent-catch-check`, its self-test and `stale-pointer-check` exit 0. Not run: CI's Flutter job (structural, see above); no iOS/Android build (this phase adds no native dependency; Phase 3 carried it).
- 2026-12-11 — phase 7: PR #144 into `feat/shake-report-workstream` at `2dfe4f9f`. Remote CI: `await-remote-ci --once` → `empty`, and `actions/runs?head_sha=` → 0 runs. Structural, not a misconfigured filter: `ci.yml` runs on pushes to and PRs into `main` only, so local gates are authoritative (no INTERVIEW filed). Review tour skipped: the installed `devx` has no `tour` command (fail-soft).

