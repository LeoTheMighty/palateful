# UIScene lifecycle — on-device checklist (uiscn1)

**Why this page exists.** The UIScene migration has two failure modes that a
green build and a launching app hide completely: the `palateful/push` and
MetricKit channels can be dead, and the APNs self-heal can never run. The
code-level proof (below, "What is already proved") covers the wiring; only a
phone proves the whole chain. This is the list Leo runs on the TestFlight
build, in roughly ten minutes. Each item names the observable behaviour that
proves the thing works, and what failure looks like.

Record the outcome in the spec's status log:
`dev/dev-uiscn1-2026-12-11T15:00-uiscene-lifecycle-migration.md`.

## Before you start

- A TestFlight (release) build of a commit that contains this migration, built
  with **Xcode 27** — the configuration that would not have launched before.
  Note the build number from TestFlight.
- The phone connected to a Mac with Console.app open, filtered on process
  `Runner`, so the `print` lines from `AppDelegate.swift` are visible. (Or
  Xcode → Window → Devices and Simulators → Open Console.)
- Notifications for Palateful allowed in Settings, or be ready to allow them.

## The checklist

| # | Step | Proves | Pass looks like | Fail looks like |
|---|------|--------|-----------------|-----------------|
| (a) | Force-quit, cold launch from the Home Screen. | The scene manifest and `Runner.SceneDelegate` resolve; Xcode 27 build launches. | Splash → app within a few seconds. | Black screen or instant return to Home Screen. UIKit cannot find the scene delegate class: check `UISceneDelegateClassName` and that `SceneDelegate.swift` is in the Runner target. |
| (b) | Sign in. If prompted, allow notifications. Watch Console. | APNs token reaches `Messaging.apnsToken` (process-level callbacks still land on the AppDelegate). | Console line `APNs device token received: …` within seconds of permission being granted. | No such line within 10 s. If `apnsRegistrationTimeout` is reported to Crashlytics instead, the channel works but APNs did not answer (network/entitlement), which is a different problem. |
| (c) | Force an APNs failure on a **fresh install**, in this order: delete the app; **reinstall from TestFlight** (needs the network); **then** enable **Airplane Mode**; **then** first launch, sign in (cached web session) or skip to a screen that asks for notifications, **allow** them. Watch Console. | `palateful/push` exists and carries the failure to Dart. **Double duty:** the non-fatal this records is also the Crashlytics check for the deps1 Flutter/Firebase upgrade, so finish the step in the Firebase console. | Console shows `APNs register failed: …` (or, after 10 s, nothing further and later an `apns.registrationTimeout`) **and does not show** `palateful/push: apnsRegistrationFailed dropped — channel not yet created`. Turn Airplane Mode off; within ~15 min **Firebase console → Crashlytics → non-fatals** shows `apns.registrationFailed` (or `apns.registrationTimeout`) with `platform: ios` from this build — that line also proves the upgraded Crashlytics SDK reports. | The `… dropped — channel not yet created` line in Console, or no Crashlytics non-fatal 15 min after network returns. Channel dead: `didInitializeImplicitFlutterEngine` did not create it (or, after deps1, Crashlytics itself is not reporting — tell them apart by whether the Console line appeared). |
| (d) | With notifications allowed and network on: background the app (Home), wait 5 s, foreground it. Repeat twice. Watch Console. | `sceneDidBecomeActive` → `ensureAPNsRegistered()`, every activation. | One `APNs self-heal: authorized=true registered=true → no-op` line per foreground (or `… registered=false → registering` followed by `APNs device token received`). | No `APNs self-heal:` line on foreground. Self-heal dead: `SceneDelegate.sceneDidBecomeActive` is not reaching the AppDelegate (check `UISceneDelegateClassName`). |
| (e) | Release (TestFlight) build only: cold launch, watch Console for ~5 s. | The MetricKit `FlutterEventChannel` had its stream handler attached at engine init and Dart subscribed. | `MetricKit: Dart subscribed to com.palateful.metrickit; draining N buffered payload(s)` shortly after launch. Within 24–48 h, **Admin → Client latency** shows a `metrickit_daily` row for this device. | No `MetricKit: Dart subscribed` line (channel never created, or Dart never subscribed — check `metrickit_bridge.dart` is started in `main.dart`). |
| (f) | **Share extension:** from Safari, share a recipe URL → "Save to Palateful" → Save. Then open Palateful. **Deep link:** sign out, sign in (Auth0 callback returns to the app). | Scene `openURLContexts` / user-activity forwarding and the extension's app-group hand-off are unaffected. | The shared item appears in Imports; sign-in completes back inside the app. | Share sheet saves but the import never appears (extension path broken — unrelated to scenes, the extension never opens the app). Sign-in opens Safari and never returns (Auth0 callback lost: check `CFBundleURLTypes` still lists `com.palateful.app`). |
| (g) | Start a cook timer on a recipe step, lock the phone, wait for it to fire, tap the notification's action. | Notification actions still route (UNUserNotificationCenter delegate is process-level and owned by firebase_messaging / flutter_local_notifications; unaffected by scenes, but the app comes to the foreground via the scene). | The app opens on the cooking screen with the timer state handled. | The app opens on Home and the action is ignored. |

Then, per the spec, repeat (a), (b), (d) and (f) with an **Xcode 26** build
while both toolchains are in use.

## What is already proved without a device

- `tools/ios-uiscene-check.py` (CI `lint` job, every PR): the shape of the
  migration in `Info.plist`, `AppDelegate.swift`, `SceneDelegate.swift` and
  `project.pbxproj` — 15 rules. Its `--self-test` shows the pre-uiscn1
  AppDelegate failing 10 of them.
- `tools/ios-lifecycle-wiring-tests.sh` (Xcode Cloud `ci_post_clone.sh`, and
  locally): `LifecycleWiring` creates both channels and registers plugins at
  engine init (once), delivers `apnsRegistrationFailed` / `apnsRegistrationTimeout`
  with Dart's exact method names and arguments, runs the self-heal on every
  scene activation, and touches nothing at launch. Its negative control runs
  the old shape under scene-lifecycle facts and shows both channels dead and
  the self-heal never running.
- `flutter build ios --release --no-codesign` with Flutter 3.41.7 / Xcode 26.3:
  builds, no UIScene warning, `Runner.SceneDelegate` resolved in the bundle's
  `Info.plist`, `_TtC6Runner13SceneDelegate` in the binary's class list,
  `PalatefulShare.appex` embedded.

What none of that proves, and (a)–(g) do: that UIKit on a real iOS 26/27
device instantiates our `SceneDelegate`, that Flutter calls
`didInitializeImplicitFlutterEngine` on our AppDelegate, and that the
plugins' app-delegate fallbacks fire for URLs and foreground transitions.
