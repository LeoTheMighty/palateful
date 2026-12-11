---
hash: plgpm1
type: debug
created: 2026-12-11T15:10:00-07:00
title: "Four embedded plugin frameworks use UserDefaults with no privacy manifest in the built product; firebase_messaging's manifest never reaches the bundle under CocoaPods"
from: dev/dev-iospm1-2026-12-11T13:00-ios-privacy-manifests.md
spawned: []
status: ready
owner: null
branch: null
---

## Goal

Every binary inside `Runner.app` that references a required-reason API has a
`PrivacyInfo.xcprivacy` in its own bundle declaring it, so an ITMS-91053
email cannot name any of them.

## Observed (2026-12-11, iospm1, `flutter build ios --no-codesign --release`)

Measured with `nm -u` + `strings` on each `Frameworks/*.framework/<name>`
binary and `find -name PrivacyInfo.xcprivacy` per framework directory.

Dynamic frameworks that reference `NSUserDefaults` and ship **no** manifest:

| framework | version | evidence |
|---|---|---|
| `home_widget` | 0.7.0+1 | `initWithSuiteName:`; `ios/Classes/SwiftHomeWidgetPlugin.swift:77` — this is the App-Group writer the share extension reads |
| `live_activities` | 2.4.7 | `initWithSuiteName:`; `LiveActivitiesPlugin.swift:131` |
| `receive_sharing_intent` | 1.8.1 | `initWithSuiteName:`; `RSIShareViewController.swift:186`, `SwiftReceiveSharingIntentPlugin.swift:115` |
| `FirebasePerformance`, `FirebaseSessions` | (pods) | `standardUserDefaults`; no `PrivacyInfo.xcprivacy` found anywhere in `Runner.app` for either |

Static frameworks linked into the `Runner` executable (their symbols are
attributed to "the Runner file"):

- `firebase_messaging` 15.2.10 — `FLTFirebaseMessagingPlugin.m:181,344`
  `standardUserDefaults`. The pod ships
  `ios/firebase_messaging/Sources/firebase_messaging/Resources/PrivacyInfo.xcprivacy`
  but its podspec `resource_bundles` points at `Resources/PrivacyInfo.xcprivacy`
  relative to `ios/`, which does not exist, so the built
  `firebase_messaging_Privacy.bundle` contains only `Info.plist`.
- `permission_handler_apple` 9.4.7 — `LocationPermissionStrategy.m:51,94`;
  its `permission_handler_apple_privacy.bundle` does reach the app root and
  declares UserDefaults.

iospm1 covered the `Runner` executable itself (CA92.1 in
`app/ios/Runner/PrivacyInfo.xcprivacy`). Apple attributes required-reason
API use per binary, and nothing in its documentation says the app's manifest
covers a framework's binary, so the dynamic frameworks above are the
remaining exposure. Uploads through 2026-09-25 were accepted with exactly
this set, so this is a tightening risk, not a known blocker.

## Acceptance criteria

- [ ] For each of `home_widget`, `live_activities`, `receive_sharing_intent`:
      either a newer release that ships a manifest is adopted, or a Podfile
      `post_install` step injects a `PrivacyInfo.xcprivacy` into the pod's
      framework resources (the standard workaround), with the choice
      recorded per plugin.
- [ ] `firebase_messaging`'s manifest is present in the built
      `firebase_messaging_Privacy.bundle` (upgrade, or report upstream and
      patch the resource path in `post_install`).
- [ ] Proof: the iospm1 scan recipe over the rebuilt `Runner.app` reports
      no `NO-MANIFEST` framework whose binary matches the required-reason
      pattern.
- [ ] Leo: the ITMS-91053 email after the next upload (MANUAL.md Q-A9)
      either names none of these, or names exactly these — record which.

## Status log
- 2026-12-11T15:10 — filed from iospm1 phase 3 (measured in the built product; out of scope for the manifests story).
