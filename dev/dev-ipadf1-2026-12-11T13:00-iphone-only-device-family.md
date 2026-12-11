---
hash: ipadf1
type: dev
created: 2026-12-11T13:00:00-07:00
title: iPhone-only device family for v1
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: done
owner: session_01Dd56uA38Phg1BWDoedWZYJ
branch: feat/dev-ipadf1
---

## Goal

Ship the first App Store version as an iPhone app, as Leo decided on
2026-12-11. Today the app is universal: `TARGETED_DEVICE_FAMILY = "1,2"` at
`app/ios/Runner.xcodeproj/project.pbxproj:613,744,797`, plus an
`UISupportedInterfaceOrientations~ipad` block in `app/ios/Runner/Info.plist`.
Universal means App Store Connect demands 13" iPad screenshots and App Review
tests on iPad. iPhone-only removes both. iPad can be added in a later version;
removing it after a release is the hard direction, which is why this must
land before the first submission.

## Acceptance criteria

- [ ] Every build configuration of the **Runner** target has
      `TARGETED_DEVICE_FAMILY = 1`.
- [ ] The **PalatefulShare** extension's device family matches its host (an
      extension may not claim a family the app lacks). Record what you set
      and why.
- [ ] `UISupportedInterfaceOrientations~ipad` is removed from
      `app/ios/Runner/Info.plist`, or a one-line comment in the PR says why
      it stays.
- [ ] `xcodebuild -workspace app/ios/Runner.xcworkspace -scheme Runner
      -configuration Release -showBuildSettings | grep TARGETED_DEVICE_FAMILY`
      prints `1` for every target in the archive. This does not need a
      simulator, which is broken locally (memory: "Local iOS simulator build
      broken").
- [ ] No `app/pubspec.yaml` change (the bump belongs to `iship1`).

## Technical notes

- An iPhone-only app still runs on iPads in compatibility mode, and reviewers
  can open it there. The iPhone layout must not crash at iPad sizes; it does
  not have to look native.
- `sie-5` (share extension "cold-start iPad and edge cases") may have assumed
  iPad. Read it before changing the extension's family.
- This PR changes `app/ios/` but not `pubspec.yaml`, so it does not fire
  Xcode Cloud by itself. It ships with `iship1`.

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` §7 #1 after Leo
  chose "iPhone-only for v1" (AskUserQuestion, this session).
- 2026-12-11T14:05 — claimed in the PR branch, not via `devx devx-helper claim`:
  the helper pushes a claim commit to `origin/main`, and every push to `main`
  deploys (memory: devx claim is a prod deploy); this run was told not to
  push to `main`. `main`'s DEV.md reads `ready` until the PR merges.
- 2026-12-11T14:05 — phase 2: spec ACs direct (v2 native); 5 ACs;
  workstream=none; red-artifacts=none. Baseline before any edit:
  `xcodebuild -project Runner.xcodeproj -alltargets -configuration Release
  -showBuildSettings` printed `TARGETED_DEVICE_FAMILY = 1,2` for Runner,
  RunnerTests and PalatefulShare — the check bites.
- 2026-12-11T14:30 — phase 3: `TARGETED_DEVICE_FAMILY = 1` on the three
  project-level configs (Runner and RunnerTests inherit) and the three
  PalatefulShare configs; `UISupportedInterfaceOrientations~ipad` removed
  from `Runner/Info.plist`. PalatefulShare set to 1 to match its host — an
  extension may not claim a family its containing app lacks; `sie-5`'s iPad
  popover sizing (`preferredContentSize` in `ShareViewController.swift`)
  stays, it is harmless on iPhone. `xcodebuild -showBuildSettings` prints
  `1` for Runner, RunnerTests, PalatefulShare in Debug, Release and Profile.
  `flutter build ios --no-codesign --release` succeeded (Xcode 143 s,
  Runner.app 35.7 MB); built `Runner.app` and `PalatefulShare.appex` both
  carry `UIDeviceFamily = [1]`; `Podfile.lock` and the pbxproj were not
  rewritten by the build (git status shows only the intended files).
- 2026-12-11T14:30 — phase 4: single-pass adversarial review; 2 findings
  (1 HIGH, 1 MED); ALL fixed in-place — HIGH: the documented re-runnable
  generator `app/ios/scripts/add_share_extension.rb` still wrote
  `TARGETED_DEVICE_FAMILY = "1,2"` for the extension, so a rerun would have
  silently undone this story (set to "1" with a comment); MED: `SHARE.md`
  §4 test matrix and iPad popover note still assumed iPad (marked not a v1
  target). Not checked: iPad compatibility mode on a device — no iPad on
  this machine and the local simulator is broken (memory).
- 2026-12-11T15:00 — phase 5: `flutter test` 1806 passed / 1 failed
  (`provider_ttl_test.dart`, wall-clock flake, green on isolated re-run; filed
  `debug/ttlflk1`); `tools/stale-pointer-check.py` green. phase 7: PR #148
  https://github.com/LeoTheMighty/palateful/pull/148 against `main`, hold in
  the body (Leo merges). First probe: `pr-conflicting` — `main` had moved
  (#141 appended to DEBUG.md); rebased onto e31f386c keeping both sections,
  force-with-lease pushed. CI (`devx-ci` + `CI & Deploy`) in progress at
  push. phase 7.5: tour unavailable — installed devx 0.1.0+c80d253 has no
  `tour` subcommand; fail-soft, PR body carries the unavailable line.
- 2026-12-11 — merged to `main` as `113f250b` via PR #148. Status flipped here by the orchestrator, not the owning session: `devx devx-helper claim`'s done-step pushes to `origin/main`, which is a production deploy, so every session correctly refused to run it.
