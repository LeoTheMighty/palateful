---
hash: uiscn1
type: dev
created: 2026-12-11T15:00:00-07:00
title: Migrate iOS to the UIScene lifecycle before the April 2027 iOS 27 SDK floor
from: _bmad-output/planning-artifacts/epic-app-store-ios-release.md
status: in-progress
owner: claude-session-01Dd56u9ThUR7CERxkFhTcJ6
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

- [x] `AppDelegate` conforms to `FlutterImplicitEngineDelegate`. Plugin
      registration and **both** channels move to
      `didInitializeImplicitFlutterEngine(_:)`, using
      `engineBridge.applicationRegistrar.messenger()`. No code reads
      `window?.rootViewController` at launch.
- [x] A `SceneDelegate` subclassing `FlutterSceneDelegate`, always calling
      `super`, takes over the active-state work. `ensureAPNsRegistered()`
      runs on `sceneDidBecomeActive`. `UIApplicationSceneManifest` is added
      to `app/ios/Runner/Info.plist` per the guide, with
      `UISceneDelegateClassName = $(PRODUCT_MODULE_NAME).SceneDelegate`.
- [x] `flutter build ios` no longer prints the UIScene warning, and the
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
- [x] `MANUAL.md` (f) and `docs/DEPLOYMENT.md` no longer tell Leo to pin
      Xcode Cloud to 26.x: Leo decided on 2026-12-16 not to pin, v1 builds
      with Xcode 27, and this story is what makes that safe. Both now say
      the app builds and launches on the latest Xcode once uiscn1 is on
      `main`, and point at the device checklist.
- [x] No `app/pubspec.yaml` bump in this PR. It ships with the next release
      (`iship1` if it lands before v1, otherwise v1.1), and that release's
      smoke repeats (a), (b) and (f).

## Sizing

Two to three days including device testing, not an hour. It can run in
parallel with the v1 stories but **must land, ship and be device-verified
before April 2027**. Plan to finish by the end of March, because any day in
April is possible.

## Technical notes

- **Critical path (2026-12-16).** Leo chose not to pin Xcode Cloud to 26.x,
  so the first TestFlight build is an Xcode 27 build and cannot happen until
  this lands. `deps1` (Flutter 3.41.7 → latest stable, every direct
  dependency) lands first; this branch rebases onto it. The scene APIs used
  here are byte-identical between the 3.41.7 and 3.50.3 engine headers
  (`FlutterSceneDelegate.h`, `FlutterSceneLifeCycle.h`; the
  `FlutterImplicitEngineDelegate` section of `FlutterEngine.h`), so the
  rebase is expected to be mechanical. The device checklist for Leo is
  `docs/UISCENE_DEVICE_CHECKLIST.md`.
- **Share extension (`PalatefulShare.appex`): unaffected.** It never opens
  the app — it uploads from the extension process and hands state across the
  app group (`SharedState.swift`, `ShareViewModel.swift`); the only
  `com.palateful.app` URL consumer among our plugins (`live_activities`)
  already registers a scene delegate. The release build embeds the appex as
  before (`PlugIns/PalatefulShare.appex` in `build/ios/iphoneos/Runner.app`).
- **App-delegate-only plugins keep working.** The engine's
  `FlutterPluginSceneLifeCycleDelegate` falls back to plugins that only
  registered `addApplicationDelegate` (firebase_messaging,
  flutter_local_notifications) for `openURLContexts`, `continueUserActivity`
  and the foreground transitions (`FlutterSceneLifeCycle.mm`,
  `sceneFallbackOpenURLContexts` / `sceneDidBecomeActiveFallback`; present at
  3.41.7 and 3.50.3). Our own AppDelegate is not a plugin, which is why its
  `applicationDidBecomeActive` had to move.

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
- 2026-12-16T12:30 — phase 1: claimed in-branch (feat/dev-uiscn1 off main b6cafc5b; the claim rides in the PR). Assignment from the orchestrator; Leo's same-day decision: no Xcode 26 pin, v1 builds with Xcode 27, so this is on the critical path for the first TestFlight build; deps1 lands first and this rebases onto it.
- 2026-12-16T13:00 — phase 2: spec ACs direct (v2 native); 9 ACs; workstream=none; red-artifacts=none. Design: a Foundation-only `LifecycleWiring` core (which hook does what) driven by thin Flutter-typed adapters — `AppDelegate: FlutterImplicitEngineDelegate` (plugins + `palateful/push` + MetricKit channel in `didInitializeImplicitFlutterEngine` off `engineBridge.applicationRegistrar.messenger()` / `pluginRegistry`; nothing off `rootViewController`; `applicationDidBecomeActive` removed) and `SceneDelegate: FlutterSceneDelegate` (`super` then the APNs self-heal on `sceneDidBecomeActive`). Scene manifest in Info.plist, `$(PRODUCT_MODULE_NAME).SceneDelegate`, storyboard Main, UIMainStoryboardFile kept (the tool's own auto-migration keeps it). Two files added to the Runner target in project.pbxproj.
- 2026-12-16T14:00 — phase 3: implemented. Proof without a device, each with its negative control: (1) `tools/ios-uiscene-check.py` — 15 rules over Info.plist / AppDelegate.swift / SceneDelegate.swift / project.pbxproj; `--self-test` 13/13, including the pre-uiscn1 AppDelegate + Info.plist (10 rules broken) and one broken rule at a time; run against origin/main b6cafc5b's actual files: exit 1, 10 broken (output in the PR). Wired as two lint-job steps. (2) `tools/ios-lifecycle-wiring-tests.sh` (swiftc, host) — 7 tests / 29 checks: channels + plugins at engine init once, Dart's method names and arguments for `apnsRegistrationFailed` / `apnsRegistrationTimeout`, self-heal on every activation, nothing at launch; the control runs the old shape under scene facts: both channels dead, self-heal never runs. Mutations (scratch copies): self-heal dropped → 28/29; push channel not retained → 19/29; plugins not registered → 28/29. Wired into ci_post_clone.sh (Xcode Cloud). (3) `flutter build ios --release --no-codesign` (Flutter 3.41.7, Xcode 26.3): built in 74.9 s, no UIScene warning in the log, bundle Info.plist resolves `UISceneDelegateClassName` to `Runner.SceneDelegate`, class `_TtC6Runner13SceneDelegate` in the binary, channel strings present, `PalatefulShare.appex` embedded; `git status` after the build: Podfile.lock unchanged. Docs: `docs/UISCENE_DEVICE_CHECKLIST.md` (a)–(g) for Leo; MANUAL.md (f) and DEPLOYMENT.md rewritten (no pin). No Dart change; no pubspec change; app/android untouched.
- 2026-12-16T14:30 — phase 4: single-pass adversarial review of the full diff (16 files); 4 findings (0 HIGH, 2 MED, 2 LOW); ALL fixed in-place — MED: the device checklist's (c) and (d) inferred the channel and the self-heal from the absence of events, which proves nothing; both now rest on Console lines the app prints (`APNs self-heal: authorized=… registered=… → …` on every foreground; `palateful/push: … dropped — channel not yet created` only when the channel is dead) and (e) on `MetricKit: Dart subscribed …` at launch instead of a 24–48 h wait; MED: the scene path builds the platform without an engine bridge and would trap if it ever asked for one — host test now asserts scene activation makes no channel or plugin calls; LOW: `didFailToRegister` used to drop silently when the channel was nil, now prints; LOW: `ensureAPNsRegistered` restructured to one guard. Re-ran after the fixes: guard 15/15 + self-test 13/13, host tests 30/30 checks, release and debug device builds green, Podfile.lock unchanged.
- 2026-12-16T16:00 — phase 5–7: local gates green (uiscene check 15/15 + self-test 13/13; wiring tests 30/30; release + debug device builds; stale-pointer 0; copy-grep OK). Pushed feat/dev-uiscn1 (ff130e5a); PR https://github.com/LeoTheMighty/palateful/pull/169 against main, hold in the body (Leo merges; rides the next TestFlight build; rebases onto deps1 when it lands). CI at ff130e5a: devx-ci success (50112577754); CI & Deploy success (50112577697) — every job green incl. both uiscn1 lint steps; the lint log shows the self-test's pre-uiscn1 control failing 10 rules before the live check passes. Remaining ACs are the device ones: docs/UISCENE_DEVICE_CHECKLIST.md (a)–(g) on the first TestFlight (Xcode 27) build, then (a), (b), (d), (f) on an Xcode 26 build — Leo, recorded here. Phase 8: not merged by instruction.
