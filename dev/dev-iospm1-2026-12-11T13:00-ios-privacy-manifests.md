---
hash: iospm1
type: dev
created: 2026-12-11T13:00:00-07:00
title: iOS privacy manifests for Runner and PalatefulShare
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
branch: feat/dev-iospm1
---

## Goal

There is no `PrivacyInfo.xcprivacy` anywhere under `app/ios` (0 references in
`project.pbxproj`). `app/ios/PalatefulShare/SharedState.swift:50-51` uses
`UserDefaults(suiteName:)`, which is a required-reason API. Apple has rejected
uploads with ITMS-91053 for undeclared required-reason APIs since 2024-05-01.
Builds up to 2026-09-25 were accepted, so this is insurance against a
tightening and a review comment, not a known blocker. It is cheap.

## Acceptance criteria

- [ ] `app/ios/PalatefulShare/PrivacyInfo.xcprivacy` declares
      `NSPrivacyAccessedAPICategoryUserDefaults` with reason `1C8F.1`
      (access shared with the app group), `NSPrivacyTracking` = false, and
      no tracking domains. It is in the extension's Copy Bundle Resources.
- [ ] `app/ios/Runner/PrivacyInfo.xcprivacy` declares the Runner target's own
      required-reason API use. Search `app/ios/Runner/*.swift` for
      `UserDefaults`, file-timestamp, disk-space, system-boot-time and
      active-keyboard APIs and record what was found, including "none".
      Plugins ship their own manifests; do not duplicate them.
- [ ] Both files pass `plutil -lint`.
- [ ] Each manifest is present in the built product: `find` inside
      `Runner.app` and `PalatefulShare.appex` from an archive (device build;
      the local simulator is broken).
- [ ] No `app/pubspec.yaml` change (ships with `iship1`).

## Technical notes

- Collected-data declarations (`NSPrivacyCollectedDataTypes`) are optional
  in the app manifest. App Store Connect's App Privacy form is authoritative
  (`aslist`). Do not invent a second, divergent list here.
- Leo: after the next upload, check the App Store Connect email for
  ITMS-91053 (`MANUAL.md`).

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` B6.
