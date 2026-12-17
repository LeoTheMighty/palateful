---
hash: deps1
type: dev
created: 2026-12-17T12:00:00-07:00
title: Bring the app toolchain up to date — Flutter 3.50.3, every direct Dart dependency, Android AGP 9 / iOS pods
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: in-progress
owner: deps1 session
branch: feat/dev-deps1
---

## Goal

Leo decided (2026-12-17) not to pin Xcode Cloud to Xcode 26.x and instead
"update everything to be up to date", so the first TestFlight build is made
with Xcode 27 on a current toolchain. Before this: Flutter pinned at 3.41.7
(2026-04-15) in four CI pins plus the Xcode Cloud hook; `flutter pub
outdated` showed 18 direct dependencies one or more majors behind
(auth0_flutter 1→3, firebase_* 3/15/4 → 5/17/6, flutter_local_notifications
18→23, file_picker 10→13, share_plus 10→13, google_fonts 6→9, go_router
17→18, home_widget 0.7→0.11, connectivity_plus 6→7, package_info_plus 9→10,
cupertino_icons 1→2, shimmer 3→4, cached_network_image 3→4, sensors_plus
6→7, timezone 0.9→0.11, riverpod_annotation 3→4, freezed 3→4).

## Acceptance criteria

1. Flutter is the current stable (3.50.3) in `ci.yml` (flutter-test,
   android-build, deploy-web), `fixture-time-travel.yml`,
   `mobile-builds.yml` and `app/ios/ci_scripts/ci_post_clone.sh`; nothing
   else pins it.
2. Every direct dependency in `app/pubspec.yaml` is at its latest release,
   each major's migration applied in code, grouped by risk into separate
   commits (auth0 → firebase → local notifications → routing/state →
   everything else) so a breakage bisects.
3. Anything a major cannot be taken without a large rewrite is left at its
   version with the reason in the pubspec and the PR.
4. Native toolchains at what the new versions require; CI `android-build`
   green; local `flutter build ios --no-codesign` with the new SDK green and
   `Podfile.lock` committed deliberately.
5. `flutter analyze` ≤ 165 issues (main's count); `flutter test` count
   reported before/after.
6. CI fully green on the PR (lint, test, flutter-test, android-build).
7. A TestFlight checklist in the PR for what only a phone can prove.
8. The machine's global Flutter (3.41.7, `~/personal/flutter`) is not
   touched; the new SDK lives in its own directory.

## Technical notes

- New SDK: `~/flutter-sdks/3.50.3` (a `--depth 1` clone of the `3.50.3`
  tag with a local `stable` branch, so it reports channel stable). Put
  `~/flutter-sdks/3.50.3/bin` first on PATH per command; never `flutter
  upgrade` the global one while uiscn1/iship1/aslist/deployord1 build with it.
- Flutter 3.47+ moved Material/Cupertino out of the SDK:
  `package:flutter/material.dart` is `@Deprecated` in 3.50 and the current
  majors of go_router, google_fonts, shimmer, cached_network_image and
  cupertino_icons build against `material_ui`. The app migrated with the
  Flutter team's `dart fix --apply --code=migrate_design_widgets` (351
  files). No compatibility bridge needed — verified by scanning the resolved
  packages for legacy imports that render themed widgets in our tree.
- Firebase Performance was **removed**, not upgraded (Leo, 2026-12-17, via
  the orchestrator): it collects IP addresses for geography, which Apple's
  App Privacy label counts as coarse location, undisclosed in privacy policy
  v1.1. Own commit; `docs/PERFORMANCE_OPS.md` records it.
- Held back: `receive_sharing_intent` at 1.8.1 — 1.9.0 is Swift Package
  Manager only (podspec removed), needs the UIScene SceneDelegate and
  rebuilt the Share Extension base class; taking it is an SPM migration.
- firebase_messaging 17 deprecates the FCM-token API for Installation-ID
  "direct send"; the backend sends through FCM tokens, so the app stays on
  `getToken()`/`onTokenRefresh` with an explanatory ignore.
- auth0_flutter 3 raises the Android floor to API 26 → app `minSdk = 26`.
  flutter_local_notifications 23 → `compileSdk = 37`, AGP ≥ 9.1.1.
- TestFlight proof of Crashlytics: the admin dashboard gained a
  "Crashlytics test event" tile (admin-only) that records a
  `CrashlyticsSmokeTestEvent` non-fatal with a UTC marker.

## Status log

- 2026-12-17 12:00 — Filed from the orchestrator's brief (Leo's
  2026-12-17 decision). Branch `feat/dev-deps1` from main `b6cafc5b`.
