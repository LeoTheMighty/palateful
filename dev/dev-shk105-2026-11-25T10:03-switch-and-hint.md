---
hash: shk105
type: dev
created: 2026-11-25T10:03:01-07:00
title: Device switch and discoverability hint
from: plan/plan-f89791-2026-11-25T09:02-shake-to-report.md
workstream: _devx/workstreams/shake-to-report
phase: 5
status: in-progress
owner: /devx-01Dd56uB
branch: feat/dev-shk105
blocked_by: [shk104]
---

## Goal

`Shake to report` in Profile's settings, remembered on the device, and the Send Feedback subtitle hint for eligible non-admins.

## Acceptance criteria

- [ ] E-9: `flutter test test/features/profile/shake_settings_test.dart` passes (off → 0 subscriptions now and after a restart; hint present only for an eligible non-admin).
- [ ] CI's Flutter job green, including E-1…E-3.

## Technical notes

- PRD: `_devx/workstreams/shake-to-report/prd/agent.md`; design: `_devx/workstreams/shake-to-report/design/agent.md`; plan: `_devx/workstreams/shake-to-report/plan/agent.md` (this phase's section is the full task and file list).
- P0 evals are locked by Gate 4 (`gate_status.red_eval_shas` in the plan spec); each wrapper also pins its Dart test, the runner and the harness, so an edited eval exits 3 (EVAL-TAMPERED). Make the code pass them; a genuinely wrong eval is `devx revise`, not an edit. `devx gate evals f89791 --verify` must stay PASS.
- Do not touch `admin-request-intake`'s files (its plan's Files lists, arq103's screen).
- SharedPreferences pattern of `app/lib/providers/theme_mode_provider.dart`; key `shake_report_enabled`, default on.

## Status log

- 2026-11-25T10:03 — emitted by `/devx-plan` RED stage for workstream f89791 (plan phase 5). Gate 4: PASS.
- 2026-12-11 — claimed by `/devx` on `feat/dev-shk105` (worktree pre-created), based on `feat/shake-report-workstream` at `f8925eee`, which carries shk101 (#134), shk103 (#135), shk102 (#138) and shk104 (#144), all MERGED into the workstream branch per `gh pr view`: `blocked_by` satisfied, checked with `git merge-base --is-ancestor`. Claim recorded on this branch, not through `devx devx-helper claim`, which commits and pushes to `origin/main`; this workstream reaches `main` only as one integration PR.
- 2026-12-11 — phase 2: spec ACs direct (v2 native); 2 ACs; workstream=shake-to-report; red-artifacts=none (tests-after phase; E-9 is written here). Guard evals E-1…E-3 must stay green and E-4 must stay RED for exactly its three phase-6 markers. Workstream `todo.md` not updated: it lives in the main checkout, which this session must not touch, and phases 1–4 left it untouched too (`devx todo sync f89791` trues nothing — known drift). Baseline measured on `f8925eee` in a throwaway worktree: `flutter test` 1837 passed, 0 failed; `flutter analyze` 165 issues.
- 2026-12-11 — phase 3: `core/shake/shake_settings.dart` (new: `ShakeSettings`, a `ValueListenable<bool>` in `getIt`, key `shake_report_enabled`, default on; `load()` before the first frame from `main`, `setEnabled()` notifies before it writes; unreadable preferences → off for the session, reported pre-auth, never throws into `main`). `shake_host.dart`: `shakePlatformSupported` (FR-1's platform rule, extracted from `shakeEligible`), `switchedOn` as an eligibility input, the host listens to the switch (off cancels in the same call), and publishes a `ShakeStatus` through an `InheritedWidget` (`ShakeHost.maybeOf`): `supported` and `offersFeedback` (eligible in the foreground and not an admin) — so Profile reads the host's decision instead of re-deriving it. `profile_screen.dart`: the FR-12 subtitle and the switch row after Send Feedback, shown where `supported` (13 lines). `widgets/shake_switch_tile.dart` (new): the row, styled like the notification-preferences switch rows. `injection.dart`, `main.dart`: register and load. Deviation: `getIt` + `ValueListenable` rather than a Riverpod provider — the host takes every other input that way, the default wiring is then what tests exercise (E-9 omits `settings:`), and the locked eval harness, which overrides exactly three providers, needs no change. The SharedPreferences pattern of `theme_mode_provider.dart` (read before the first frame, write on change) is kept. FR-11 followed literally: the row shows on every iOS/Android device, whatever the ring.
- 2026-12-11 — phase 4: 1-agent single-pass adversarial review (diff ~750 lines, ~470 of them tests; this session has no subagent tool, so not the 3-agent shape), then a stricter re-pass; 3 findings (0 HIGH, 1 MED, 2 LOW); ALL fixed in-place — MED (stricter re-pass): the hint condition included the app lifecycle, so on iOS Notification Center (`inactive`) over Profile would flip the subtitle and back; it now reads eligibility as if resumed (same rule, `_eligibleWhen(resumed: true)`), with a test that fails on the pre-fix host (hint false while inactive) and passes on the fix. LOW (caught by the local suite, not by review): the new test's `/me` fixture had a literal `created_at`, which `fixture_date_guard_test` rejects; marked `// age-independent` — Profile renders it only as absolute "Member since <Month Year>", as `export_collection_test.dart` already does. LOW: a `var` that should be `final`. Checked and clean: every `AuthService` mutation is in an async handler or pre-`runApp`, so the host's new `setState` cannot run during a build; both `PalatefulApp` boot sites in tests call `setupDependencies()`; no integration test reads Profile's tile text. Mutation check in a throwaway worktree: unmutated control green, then 15 one-line breakages (host ignores / never listens to the switch, rule drops it, load ignores the store, no persist, default off, unreadable prefs fail open, notify after write, hint ignores role / eligibility / the foreground rule / never rebuilds, web counted as supported, row shown off-platform, hint copy dropped) each fail named tests, re-run on the final tip. Re-review clean.
- 2026-12-11 — phase 5: local gates on the final tip (`ci.yml` triggers only on PRs into `main`, so this PR gets no checks: local is the gate). From `_devx/workstreams`, `bash run-eval.sh`: E-1 exit 0 (6/6), E-2 exit 0 (5/5), E-3 exit 0 (9/9), E-4 exit 1 for exactly `E-4:x1-route-missing`, `E-4:admin:prompt-copy`, `E-4:flipped:no-admin-prompt` (unchanged set). `devx gate evals f89791 --verify` PASS. `flutter test` 1860 passed, 0 failed (base 1837; +23 E-9 in `shake_settings_test.dart`; E-5's switch case is an added expectation in a renamed rule test, so its count is unchanged and every base test passes on head under its old or new name). An earlier full run on the pre-fix commit failed two: the fixture-date guard (fixed, phase 4) and `switching grid ↔ table on 200 recipes stays under 200ms`, a wall-clock threshold (292 ms) that fails on base too when run alone (2 of 3 runs) at load average 64–72 from other sessions, and touches nothing this phase changed; it passed in the final run at load ~39. `flutter analyze` 165 issues, the same set as base. `flutter build web --release` built. `no-silent-catch-check` and `stale-pointer-check` exit 0. `app/pubspec.yaml` unchanged (`1.0.64+92`); nothing under `app/android` or `app/ios`. Not run: CI's Flutter job (structural); no device build (no native change).
- 2026-12-11 — phase 7: PR #149 into `feat/shake-report-workstream` at `84a625db`. Remote CI: `await-remote-ci --once` → `empty`, and `actions/runs?head_sha=` → 0 runs, 0 checks on the PR. Structural, not a misconfigured filter: `ci.yml` runs on pushes to and PRs into `main` only (read from the file), so local gates are authoritative (no INTERVIEW filed). Review tour skipped: the installed `devx` has no `tour` command (fail-soft). Phase 8: `check-hold 149` → no hold; `devx merge-gate shk105` → `{"merge":true}`.
