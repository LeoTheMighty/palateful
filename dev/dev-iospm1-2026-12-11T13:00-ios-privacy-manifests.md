---
hash: iospm1
type: dev
created: 2026-12-11T13:00:00-07:00
title: iOS privacy manifests for Runner and PalatefulShare
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: done
owner: /devx-iospm1-2026-12-11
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

- [x] `app/ios/PalatefulShare/PrivacyInfo.xcprivacy` declares
      `NSPrivacyAccessedAPICategoryUserDefaults` with reason `1C8F.1`
      (access shared with the app group), `NSPrivacyTracking` = false, and
      no tracking domains. It is in the extension's Copy Bundle Resources.
- [x] `app/ios/Runner/PrivacyInfo.xcprivacy` declares the Runner target's own
      required-reason API use. Search `app/ios/Runner/*.swift` for
      `UserDefaults`, file-timestamp, disk-space, system-boot-time and
      active-keyboard APIs and record what was found, including "none".
      Plugins ship their own manifests; do not duplicate them.
- [x] Both files pass `plutil -lint`.
- [x] Each manifest is present in the built product: `find` inside
      `Runner.app` and `PalatefulShare.appex` from an archive (device build;
      the local simulator is broken).
- [x] No `app/pubspec.yaml` change (ships with `iship1`).

## Technical notes

- Collected-data declarations (`NSPrivacyCollectedDataTypes`) are optional
  in the app manifest. App Store Connect's App Privacy form is authoritative
  (`aslist`). Do not invent a second, divergent list here.
- Leo: after the next upload, check the App Store Connect email for
  ITMS-91053 (`MANUAL.md`).

## Status log
- 2026-12-11T13:00 — filed from `docs/APP_STORE_RELEASE.md` B6.
- 2026-12-11T14:55 — claimed in the PR branch, not via `devx devx-helper claim`:
  the helper pushes a claim commit to `origin/main`, and every push to `main`
  deploys (memory: devx claim is a prod deploy); this run was told not to
  push to `main`. `main`'s DEV.md reads `ready` until the PR merges. Worktree
  `palateful-worktree-feat-dev-iospm1` on `feat/dev-iospm1` at 113f250b.
- 2026-12-11T14:55 — phase 2: spec ACs direct (v2 native); 5 ACs;
  workstream=none; red-artifacts=none. Baseline: `find app/ios -name
  '*.xcprivacy'` → nothing; `grep -c xcprivacy project.pbxproj` → 0.
  Apple's list re-read from the live doc JSON
  (`app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype`):
  file timestamp = creationDate/modificationDate/fileModificationDate/
  contentModificationDateKey/creationDateKey/getattrlist*/stat/fstat/
  fstatat/lstat; `attributesOfItem` is not on it. `1C8F.1` confirmed as the
  App-Group user-defaults reason, `CA92.1` the app-only one.
- 2026-12-11T15:20 — phase 3: `PalatefulShare/PrivacyInfo.xcprivacy`
  (UserDefaults → `1C8F.1`; tracking false; no domains) and
  `Runner/PrivacyInfo.xcprivacy`; both wired as PBXFileReference
  (`text.xml`) + PBXBuildFile + group child + **Resources build phase** for
  their target (pbxproj +8 lines, nothing else). `plutil -lint` OK on both.
  Runner search (`grep -nE` over `Runner/AppDelegate.swift`,
  `Runner/MetricKitReceiver.swift`, `Runner-Bridging-Header.h` for
  UserDefaults/NSUserDefaults, creationDate/modificationDate/
  fileModificationDate/contentModificationDate/attributesOfItem/stat/fstat/
  lstat/fstatat/getattrlist*, systemUptime/mach_absolute_time,
  volumeAvailableCapacity/systemFreeSize/statfs/statvfs, activeInputModes,
  plus FileManager/ProcessInfo/URLResourceValues/sysctl): **none** — the
  files import only Flutter, UIKit, FirebaseMessaging, UserNotifications,
  MetricKit. PalatefulShare search, same pattern over `PalatefulShare/*.swift`:
  `SharedState.swift:51` `UserDefaults(suiteName:)` (declared) and
  `ShareViewModel.swift:294` `FileManager.attributesOfItem(atPath:)` reading
  `.size` only — not on Apple's file-timestamp list (re-read from the live
  doc), so no FileTimestamp entry. Then the built product: `nm -u` +
  `strings` on `Runner.app/Runner` show `_OBJC_CLASS_$_NSUserDefaults` +
  `standardUserDefaults`, traced to the two *static* pods linked into the
  Runner executable — `firebase_messaging` 15.2.10
  (`FLTFirebaseMessagingPlugin.m:181,344`) and `permission_handler_apple`
  9.4.7 (`LocationPermissionStrategy.m:51,94`); firebase_messaging's own
  manifest never reaches its bundle under CocoaPods (podspec
  `resource_bundles` path does not exist; built
  `firebase_messaging_Privacy.bundle` holds only `Info.plist`). Judgment
  call: Runner's manifest declares UserDefaults `CA92.1` for the Runner
  executable (over-declaration is permitted; the Runner binary measurably
  uses it), explained in the file's own comment. `App.framework/App` (Dart):
  none. Four dynamic plugin frameworks lack a manifest and use UserDefaults —
  filed `debug/plgpm1`, out of scope. Proof: `flutter build ios --no-codesign
  --release` (Xcode 98 s, Runner.app 35.7 MB) ×3; `find Runner.app -name
  PrivacyInfo.xcprivacy` lists `Runner.app/PrivacyInfo.xcprivacy` and
  `Runner.app/PlugIns/PalatefulShare.appex/PrivacyInfo.xcprivacy` (plus 31
  plugin/SDK manifests); `plutil -lint` OK and `plutil -p` shows the expected
  dicts in both; final build's bundle copies `cmp` byte-identical to the repo
  files. `Podfile.lock` sha256 d9a74a2c… identical before/after every build;
  `git status` shows only the intended files; `app/pubspec.yaml` untouched.
  Kept the re-runnable generator `app/ios/scripts/add_share_extension.rb` in
  step (adds the manifest to the extension's Resources phase, idempotent) —
  proven on a scratch copy: adds on the pre-edit project (2 occurrences),
  byte-identical on re-run, no duplicates on the hand-edited project.
- 2026-12-11T15:20 — phase 4: single-pass adversarial review; 3 findings
  (0 HIGH, 1 MED, 2 LOW); ALL fixed in-place — MED: the Runner manifest
  as first written declared nothing, yet the Runner *binary* references
  NSUserDefaults via statically linked plugin code with no manifest reaching
  the bundle (the exact ITMS-91053 shape "in the Runner file"); measured
  with nm/strings, declared `CA92.1` with the trace in the file comment and
  the status log. LOW: XML comments ship inside the bundle copy
  (`grep -c '<!--'` = 1 in the built file), so the comment was rewritten to
  read as documentation, not a note to a reviewer. LOW: `plgpm1` stated
  "an app manifest cannot cover a framework binary" as fact; softened to
  what Apple's documentation does and does not say. Noticed, not fixed
  (scope): generator still writes `IPHONEOS_DEPLOYMENT_TARGET = 14.0` for
  PalatefulShare (pbxproj/Podfile floor 15.0) and omits
  `FailureNotifier.swift` — filed `debug/shgen1`. Nothing else wrong seen in
  `project.pbxproj` for `uiscn1`. Re-review clean.
- 2026-12-11T15:20 — phase 5: `flutter test` 1809 passed, exit 0 (the
  `provider_ttl_test` flake from ipadf1 did not recur);
  `tools/stale-pointer-check.py` exit 0 (1514 files, 0 stale); `plutil
  -lint` OK ×2; `plutil -lint project.pbxproj` OK. Coverage gate: YOLO,
  informational. No Dart/API change.
- 2026-12-11T15:30 — phase 6/7: commit 2cd6ac32 pushed to
  `origin/feat/dev-iospm1`; PR #157
  https://github.com/LeoTheMighty/palateful/pull/157 against `main`, hold in
  the body (Leo merges; this run was told not to). `devx pr-body` rendered
  with no unresolved placeholders. First probe at 2cd6ac32: `in-progress` —
  `devx-ci` run 48886815587 and `CI & Deploy` run 48886815534. phase 7.5:
  tour unavailable — installed devx has no `tour` subcommand (same as
  ipadf1); fail-soft, PR body carries the unavailable line. This line is the
  one follow-up commit on the branch; CI re-runs at its sha.
- 2026-12-11 — merged to `main` as `30b33ef8` via PR #157. Status flipped here by the orchestrator, not the owning session: `devx devx-helper claim`'s done-step pushes to `origin/main`, which is a production deploy, so every session correctly refused to run it.
