---
hash: ipadf1
type: dev
created: 2026-12-11T13:00:00-07:00
title: iPhone-only device family for v1
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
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
