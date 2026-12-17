//
//  LifecycleWiring.swift
//  Runner
//
//  uiscn1: the part of the app's launch wiring that can be reasoned about
//  without UIKit or Flutter — which hook does what — so it can be compiled
//  and driven on the host (`tools/ios-lifecycle-wiring-tests.sh`) with
//  fakes, where a dead channel is a failing assertion instead of a quiet
//  release.
//
//  Why this exists. Under the UIScene lifecycle (Xcode 27 builds require
//  it; Flutter's guide: docs.flutter.dev/release/breaking-changes/uiscenedelegate)
//  two things in the old AppDelegate stopped working without any error:
//
//    1. `window?.rootViewController` is nil during
//       `application(_:didFinishLaunchingWithOptions:)` — there is no window
//       yet — so an `if let controller = window?.rootViewController` around
//       the `palateful/push` and MetricKit channels silently skips both.
//       APNs failures and MetricKit payloads then never reach Dart.
//    2. `applicationDidBecomeActive(_:)` is never called; the scene's
//       `sceneDidBecomeActive(_:)` replaces it. The APNs self-heal that
//       lived there silently never ran.
//
//  Both failures are silent: the app builds and launches. This type pins
//  the correct shape — channels are created when the implicit engine
//  initialises, from the engine bridge's messenger; the self-heal runs on
//  scene activation — and the host tests prove it against a fake platform,
//  with the legacy shape as the negative control.
//
//  Only Foundation here, on purpose: `AppDelegate.swift` and
//  `SceneDelegate.swift` are the thin, Flutter-typed adapters.
//

import Foundation

/// A method channel the wiring can invoke on. `FlutterMethodChannel`
/// conforms in `AppDelegate.swift`; the host tests use a recorder.
protocol PushMethodChannel: AnyObject {
  func invokeMethod(_ method: String, arguments: Any?)
}

/// Everything the wiring needs from the platform, named by intent. The real
/// implementation (`FlutterWiringPlatform` in `AppDelegate.swift`) is built
/// around one `FlutterImplicitEngineBridge`; the host tests record calls.
protocol LifecycleWiringPlatform: AnyObject {
  /// `GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)`.
  func registerPlugins()
  /// `FlutterMethodChannel(name: LifecycleWiring.pushChannelName,
  /// binaryMessenger: engineBridge.applicationRegistrar.messenger())`.
  func makePushChannel() -> PushMethodChannel
  /// The MetricKit `FlutterEventChannel` with its stream handler attached,
  /// returned as one object that owns both so they outlive this call.
  /// `nil` in Debug builds (MetricKit delivers nothing there) — the
  /// decision is the platform's, so the wiring is the same in every build.
  func makeMetricKitBridge() -> AnyObject?
  /// `AppDelegate.ensureAPNsRegistered()`: registers for remote
  /// notifications if permission is already granted and the app is not yet
  /// registered.
  func ensureAPNsRegistered()
}

/// Which hook does what. One instance per process, owned by the AppDelegate.
final class LifecycleWiring {
  static let pushChannelName = "palateful/push"
  static let apnsRegistrationFailedMethod = "apnsRegistrationFailed"
  static let apnsRegistrationTimeoutMethod = "apnsRegistrationTimeout"

  /// Held for the life of the process so the APNs callbacks, which arrive
  /// long after engine init, have something to invoke on.
  private(set) var pushChannel: PushMethodChannel?
  /// Held so the MetricKit `MXMetricManagerSubscriber` registration survives
  /// past the hook that created it (cla-7). Opaque here: nil in Debug.
  private(set) var metricKitBridge: AnyObject?
  /// How many times the implicit engine reported initialisation. One is
  /// the expected value; the host tests assert it.
  private(set) var engineInitCount = 0

  /// `application(_:didFinishLaunchingWithOptions:)`. Deliberately empty:
  /// under UIScene there is no window and no engine yet, so nothing that
  /// needs either may happen here. Kept as a named hook so the tests can
  /// assert it touches nothing.
  func didFinishLaunching() {}

  /// `FlutterImplicitEngineDelegate.didInitializeImplicitFlutterEngine(_:)`.
  /// The one place plugins and app-level channels are wired.
  func engineDidInitialize(_ platform: LifecycleWiringPlatform) {
    engineInitCount += 1
    platform.registerPlugins()
    pushChannel = platform.makePushChannel()
    metricKitBridge = platform.makeMetricKitBridge()
  }

  /// `UISceneDelegate.sceneDidBecomeActive(_:)` — the scene-lifecycle home
  /// of what `applicationDidBecomeActive(_:)` used to do.
  func sceneDidBecomeActive(_ platform: LifecycleWiringPlatform) {
    platform.ensureAPNsRegistered()
  }

  /// `application(_:didFailToRegisterForRemoteNotificationsWithError:)`.
  /// Returns whether a channel existed to carry it, so the adapter can log
  /// the otherwise-silent drop.
  @discardableResult
  func apnsRegistrationFailed(domain: String, code: Int, description: String) -> Bool {
    guard let channel = pushChannel else { return false }
    channel.invokeMethod(
      LifecycleWiring.apnsRegistrationFailedMethod,
      arguments: ["domain": domain, "code": code, "description": description]
    )
    return true
  }

  /// The 10 s watchdog after `registerForRemoteNotifications()` fired with
  /// neither callback.
  @discardableResult
  func apnsRegistrationTimedOut() -> Bool {
    guard let channel = pushChannel else { return false }
    channel.invokeMethod(LifecycleWiring.apnsRegistrationTimeoutMethod, arguments: nil)
    return true
  }
}
