---
hash: iosrel
type: dev
created: 2026-12-11T13:00:00-07:00
title: App Store release runbook and a released-version guard
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: done
owner: /devx (orchestrator-dispatched session)
branch: feat/dev-iosrel
---

## Goal

Two gaps in the iOS release mechanics (`docs/APP_STORE_RELEASE.md` §6.1):

1. **Nothing documents the App Store step.** `docs/DEPLOYMENT.md` § iOS stops
   at TestFlight. Submitting for review, choosing manual or phased release,
   and rolling back are all undocumented.
2. **The repo's bump habit breaks after the first release.** The repo bumps
   only the build number (`1.0.64+89` … `+92`). Once a version is live, App
   Store Connect closes that version train and rejects new builds that reuse
   the version name. Nothing in the repo knows which versions have shipped.

## Acceptance criteria

- [ ] `docs/DEPLOYMENT.md` gains an "App Store (public) release" section. It
      covers: from a TestFlight build to submission; manual vs. automatic
      release (manual for v1, so the backend can be watched); phased release
      for updates; what to do on rejection; how to pull a release; and the
      version-train rule.
- [ ] A committed record of released App Store versions (for example
      `app/ios/RELEASED_VERSIONS`, one version name per line, written by
      Leo's release step) plus a CI check. The check fails a PR to `main`
      that changes `app/pubspec.yaml` while its version name is already
      released.
- [ ] The check ships with its negative control as a CI step (memory: "Prove
      the check still bites"): a fixture where the version name *is*
      released must fail.
- [ ] `docs/DEPLOYMENT.md`'s stale lines are fixed in the same PR:
      `deploy.yml` (`:14-16`) does not exist, and "approve in GitHub when
      prompted" (`:23`) has no prompt behind it (`docs/APP_STORE_RELEASE.md`
      §8.2). Keep it to what is true; the decision on adding a real gate is
      `dgate1`.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` §6.1 + §6.4.
- 2026-12-11 — claimed by /devx in worktree `palateful-worktree-feat-dev-iosrel`.
  The claim helper was not run: it pushes a claim commit to `origin/main`,
  and every push to `main` is an unattended production deploy (no
  protection rules on `production`). This frontmatter flip and the DEV.md
  `[/]` ride in the PR, so `main` reads `ready` until it merges.
- 2026-12-11 — phase 2: spec ACs direct (v2 native); 4 ACs;
  workstream=none; red-artifacts=none.
- 2026-12-11 — phase 3: implemented. Record `app/ios/RELEASED_VERSIONS`
  (empty, comment header only). Guard `tools/ios-version-train-check.py`
  refuses train-closed / below-released / bad-version-name /
  record-shrank / record-malformed, and exits 2 on a missing record.
  "Changed" means any edit to `app/pubspec.yaml`, which is Xcode Cloud's
  start condition. Self-test `tools/ios-version-train-check-self-test.py`
  has known-answer cases in both directions; the negative control uses
  the real pubspec with its version name read by grep+awk. New `ci.yml`
  job `ios-version-train`: self-test, then the negative-control step, then
  the guard. It is not a deploy prerequisite. DEPLOYMENT.md: stale
  `deploy.yml` / "approve when prompted" replaced with what is true (no
  gate; `dgate1` owns the decision), Xcode Cloud silence and the Xcode
  26.x pin called out, new "App Store (public) release" section. MANUAL.md:
  a sub-bullet naming the record and when to write it.
- 2026-12-11 — phase 4: single-pass adversarial review. The 3-agent
  parallel shape was not available: this session has no subagent tool.
  The diff is over 500 lines, so the compensation was a 10-mutant sweep of
  the guard instead. 7 findings (2 HIGH, 1 MED, 4 LOW), ALL fixed in place.
  HIGH: the self-test used the live record as its "empty" fixture, so the
  day Leo wrote the first name, 3 cases would have gone red on every PR.
  Fixed by building the empty fixture from the comment header only, and
  proven green against three future record states. HIGH: the CI control
  appended with `echo`, so a record without a trailing newline glued the
  name onto the last line and every PR would have failed with a false
  "vacuous" error. Fixed with a leading-newline `printf`, and proven
  against such a record. MED: a BOM-prefixed record read as malformed
  (utf-8-sig now). LOW: a hard-coded case count in the docs; an
  unverified "never has" claim; E741; message wording. Mutation sweep, run
  in a scratch mirror and never in the worktree: never-bites, always-bites,
  record-beside-guard, string compare, grow-only removed, crash-as-exit-1,
  missing-as-empty, BOM, inline comments, unknown-base waved through —
  10/10 killed by the self-test. The CI negative-control step went red
  against a never-bites guard. Re-review clean.
- 2026-12-11 — phase 5: local gates, all on macOS. Touched projects: `app`,
  via the plain-text `app/ios/RELEASED_VERSIONS` only; plus `tools/`,
  `docs/` and `.github/`, which are not devx projects. Results:
  `flutter test` 1809 passed, exit 0. Guard self-test 25/25. Guard on
  this repo: PASS. Negative control on a fixture: exit 1, train-closed.
  `stale-pointer-check` exit 0. ruff clean. actionlint reports only the
  findings already on `origin/main` (L269, L1141). Merge with #147's head
  (`git merge-tree`) is clean.
- 2026-12-11 — merged to `main` as `cd6d8787` via PR #156. Status flipped here by the orchestrator, not the owning session: `devx devx-helper claim`'s done-step pushes to `origin/main`, which is a production deploy, so every session correctly refused to run it.
