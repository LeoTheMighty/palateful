---
hash: uiscn1
type: dev
created: 2026-12-11T15:00:00-07:00
title: Migrate iOS to the UIScene lifecycle before the April 2027 iOS 27 SDK floor
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: ready
owner: null
branch: feat/dev-uiscn1
---

## Goal

Apple's news post of 2026-09-09: "Starting April 2027, apps and games
uploaded to App Store Connect need to meet the following minimum
requirements: iOS and iPadOS apps must be built with the iOS 27 & iPadOS 27
SDK or later." **Apple has not published the day in April.** Flutter's
migration guide (`docs.flutter.dev/release/breaking-changes/uiscenedelegate`):
"Flutter apps built with Xcode 27 that do not adopt `UIScene` fail to launch
on startup."

Palateful is on the legacy lifecycle, so from April 2027 every iOS build it
can upload would fail to open. No CI job, TestFlight processing step or
upload check notices that; only launching on a device does.

**This is not v1-blocking.** v1 can ship built with Xcode 26. It is the hard
deadline for v1.1 or any later fix. It is also a **live hazard today**: Xcode
27 is released (App Store Connect accepts Xcode 27.3 RC uploads as of
2026-12-07). A build made with it before this lands will not launch.
`MANUAL.md` asks Leo to pin the Xcode Cloud workflow to 26.x until then.

## Why this is real work, not a manifest key

Flutter 3.41 (our pin) auto-migrates "eligible" apps. It did **not** migrate
Palateful; `flutter build ios` still prints the UIScene warning. The reason
is `app/ios/Runner/AppDelegate.swift`:

1. **Plugins and channels are wired in `didFinishLaunchingWithOptions`** off
   `window?.rootViewController` (`:26-42`). That covers
   `GeneratedPluginRegistrant.register(with: self)`, the `palateful/push`
   `FlutterMethodChannel`, and the MetricKit `FlutterEventChannel` (release
   builds only, `#if !DEBUG`). The guide: "If you try to access the
   `FlutterViewController` in `application:didFinishLaunchingWithOptions:`,
   your app might crash. Use the `FlutterImplicitEngineDelegate` protocol
   instead." With scenes, there is no window yet at that point, so the
   `if let` silently skips both channels. Push-failure reporting
   (`apnsRegistrationFailed`) and MetricKit then stop with no error.
2. **App-level lifecycle callbacks stop firing.** `applicationDidBecomeActive`
   (`ensureAPNsRegistered()`, the APNs self-heal) is replaced by the scene's
   `sceneDidBecomeActive` under the scene lifecycle. Left where it is, it
   silently never runs.

Both failure modes are silent: a green build and a launching app can hide
them. The verification has to prove the channels and the self-heal still work.

## Acceptance criteria

- [ ] `AppDelegate` conforms to `FlutterImplicitEngineDelegate`. Plugin
      registration and **both** channels move to
      `didInitializeImplicitFlutterEngine(_:)`, using
      `engineBridge.applicationRegistrar.messenger()`. No code reads
      `window?.rootViewController` at launch.
- [ ] A `SceneDelegate` subclassing `FlutterSceneDelegate`, always calling
      `super`, takes over the active-state work. `ensureAPNsRegistered()`
      runs on `sceneDidBecomeActive`. `UIApplicationSceneManifest` is added
      to `app/ios/Runner/Info.plist` per the guide, with
      `UISceneDelegateClassName = $(PRODUCT_MODULE_NAME).SceneDelegate`.
- [ ] `flutter build ios` no longer prints the UIScene warning, and the
      `UIApplicationSceneManifest` key is not underscore-prefixed (the guide's
      "temporarily disabled" form).
- [ ] **Device proof, not build proof.** On a real iPhone, with a build made
      by **Xcode 27** (the configuration that would otherwise not launch),
      record in the status log:
      - (a) cold launch;
      - (b) the push permission flow plus an APNs token reaching
        `Messaging.apnsToken` (the `APNs device token received` log line);
      - (c) a forced APNs registration failure reaching Dart through
        `palateful/push`, or a code-level test proving the channel is
        registered;
      - (d) background → foreground triggers `ensureAPNsRegistered()`;
      - (e) a release build registers the MetricKit channel (at least: the
        stream handler is attached);
      - (f) the share extension and deep links (`com.palateful.app://`,
        Auth0 callback) still return into the app;
      - (g) push notification actions (cook timer) still route.
- [ ] Re-run (a)–(g) with an Xcode 26 build, so the change is safe on both
      toolchains while the Xcode Cloud pin is in place.
- [ ] After merge, `MANUAL.md`'s "pin Xcode Cloud to 26.x" line is updated to
      say the pin can be lifted. **Leo lifts it.**
- [ ] No `app/pubspec.yaml` bump in this PR. It ships with the next release
      (`iship1` if it lands before v1, otherwise v1.1), and that release's
      smoke repeats (a), (b) and (f).

## Sizing

Two to three days including device testing, not an hour. It can run in
parallel with the v1 stories but **must land, ship and be device-verified
before April 2027**. Plan to finish by the end of March, because any day in
April is possible.

## Technical notes

- **Rebase warning:** shake-to-report (workstream f89791) is mid-flight in
  `app/lib/main.dart`. This story should not need Dart changes; if it does,
  expect to rebase.
- `ipadf1` and `iospm1` both edit `app/ios/Runner.xcodeproj`. If a
  `SceneDelegate.swift` file is added to the target, this story edits it too.
  The orchestrator serialises pbxproj edits; do not run concurrently with
  them.
- The local iOS simulator build is broken (memory); device builds are the
  substitute, which is what the ACs require anyway.

## Status log
- 2026-12-11T15:00 — filed from `docs/APP_STORE_RELEASE.md` §7 #13
  (PR #140). Deadline verified on Apple's news post k1mtkt1k (2026-09-09);
  lifecycle state read from `origin/main` `AppDelegate.swift` /
  `Info.plist`; the UIScene warning on #141's tree was measured by the
  orchestrator session.
