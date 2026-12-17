import Flutter
import UIKit
import FirebaseMessaging
import UserNotifications

// uiscn1: UIScene lifecycle. UIKit no longer calls the UI-state methods of
// this class (`applicationDidBecomeActive` and friends); `SceneDelegate`
// receives those. Plugins and app-level channels are wired in
// `didInitializeImplicitFlutterEngine(_:)`, the first moment an engine
// exists — NOT in `didFinishLaunchingWithOptions`, where `window` is nil
// under UIScene and a `window?.rootViewController` lookup silently skips
// everything it guards. The hook-to-action mapping lives in
// `LifecycleWiring.swift` so it can be driven on the host with fakes;
// this file is the Flutter-typed adapter.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  let wiring = LifecycleWiring()
  private var apnsRegistrationTimer: Timer?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Nothing that needs a window or an engine belongs here. Firebase is
    // configured by the firebase_core plugin at plugin registration (see
    // `didInitializeImplicitFlutterEngine`); firebase_messaging owns
    // Messaging.delegate and UNUserNotificationCenter.delegate — we must
    // NOT take those over or the plugin can't forward events to Dart.
    wiring.didFinishLaunching()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // MARK: - FlutterImplicitEngineDelegate

  /// Called once, when the storyboard's FlutterViewController has created
  /// the implicit engine. Registers plugins and both app-level channels
  /// from the bridge's messenger.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    wiring.engineDidInitialize(FlutterWiringPlatform(engineBridge: engineBridge, appDelegate: self))
  }

  // MARK: - Scene lifecycle (called by SceneDelegate)

  /// `SceneDelegate.sceneDidBecomeActive(_:)` lands here: the APNs
  /// self-heal that used to run from `applicationDidBecomeActive(_:)`.
  func sceneDidBecomeActive() {
    wiring.sceneDidBecomeActive(FlutterWiringPlatform(engineBridge: nil, appDelegate: self))
  }

  // MARK: - APNs (process-level callbacks: still delivered to the AppDelegate)

  // Forward the APNs device token into Firebase so FCM can pair the APNs
  // route with the FCM token. The firebase_messaging plugin also handles
  // this via its application-lifecycle forwarder; setting it here is a
  // defensive belt-and-braces against plugin regression. Idempotent.
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    Messaging.messaging().apnsToken = deviceToken
    let tokenString = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
    print("APNs device token received: \(tokenString.prefix(12))…")
    cancelAPNsTimeoutTimer()
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    let nsError = error as NSError
    print("APNs register failed: \(nsError.domain)#\(nsError.code): \(nsError.localizedDescription)")
    cancelAPNsTimeoutTimer()
    let delivered = wiring.apnsRegistrationFailed(
      domain: nsError.domain, code: nsError.code, description: nsError.localizedDescription
    )
    if !delivered {
      // Loud, not silent: the channel is created at engine init, so this
      // means APNs failed before the engine existed.
      print("palateful/push: apnsRegistrationFailed dropped — channel not yet created")
    }
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  // Belt-and-braces: if the firebase_messaging plugin ever regresses and
  // stops auto-calling registerForRemoteNotifications() post-grant, this
  // catches up on the next foreground. Gated on authorization status so
  // a first-launch where the user kills the app mid-onboarding does NOT
  // trigger registration before permission is granted.
  func ensureAPNsRegistered() {
    UNUserNotificationCenter.current().getNotificationSettings { settings in
      let authorized = settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional
      DispatchQueue.main.async {
        let registered = UIApplication.shared.isRegisteredForRemoteNotifications
        // uiscn1: one Console line per foreground, so the device checklist
        // (docs/UISCENE_DEVICE_CHECKLIST.md (d)) can see the self-heal run
        // from the scene lifecycle rather than infer it.
        print("APNs self-heal: authorized=\(authorized) registered=\(registered) → "
              + (authorized && !registered ? "registering" : "no-op"))
        guard authorized, !registered else { return }
        UIApplication.shared.registerForRemoteNotifications()
        self.startAPNsTimeoutTimer()
      }
    }
  }

  // Start a 10s watchdog after registerForRemoteNotifications. If neither
  // didRegister nor didFailToRegister fires within 10s we report a silent
  // hang via the Flutter MethodChannel so Crashlytics captures the case
  // where APNs is unreachable. Timer is invalidated on either callback.
  private func startAPNsTimeoutTimer() {
    cancelAPNsTimeoutTimer()
    apnsRegistrationTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: false) { [weak self] _ in
      DispatchQueue.main.async {
        self?.wiring.apnsRegistrationTimedOut()
      }
    }
  }

  private func cancelAPNsTimeoutTimer() {
    apnsRegistrationTimer?.invalidate()
    apnsRegistrationTimer = nil
  }
}

extension FlutterMethodChannel: PushMethodChannel {}

/// The real platform behind `LifecycleWiring`: one engine bridge, one
/// AppDelegate. Built fresh per hook; it holds no state of its own.
final class FlutterWiringPlatform: LifecycleWiringPlatform {
  private let engineBridge: FlutterImplicitEngineBridge?
  private unowned let appDelegate: AppDelegate

  init(engineBridge: FlutterImplicitEngineBridge?, appDelegate: AppDelegate) {
    self.engineBridge = engineBridge
    self.appDelegate = appDelegate
  }

  private var bridge: FlutterImplicitEngineBridge {
    guard let engineBridge else {
      preconditionFailure("LifecycleWiring asked for the engine bridge outside engine init")
    }
    return engineBridge
  }

  func registerPlugins() {
    GeneratedPluginRegistrant.register(with: bridge.pluginRegistry)
  }

  func makePushChannel() -> PushMethodChannel {
    FlutterMethodChannel(
      name: LifecycleWiring.pushChannelName,
      binaryMessenger: bridge.applicationRegistrar.messenger()
    )
  }

  func makeMetricKitBridge() -> AnyObject? {
    // cla-7: MetricKit bridge. MetricKit only delivers meaningful payloads
    // from release builds (TestFlight / App Store installs), so we gate at
    // compile time — no cost and no dev-mode noise.
    #if !DEBUG
    let receiver = MetricKitReceiver()
    let channel = FlutterEventChannel(
      name: MetricKitReceiver.channelName,
      binaryMessenger: bridge.applicationRegistrar.messenger()
    )
    channel.setStreamHandler(receiver)
    return MetricKitBridge(receiver: receiver, channel: channel)
    #else
    return nil
    #endif
  }

  func ensureAPNsRegistered() {
    appDelegate.ensureAPNsRegistered()
  }
}

/// Owns the MetricKit receiver and its event channel together so the
/// `MXMetricManagerSubscriber` registration survives past engine init.
final class MetricKitBridge: NSObject {
  let receiver: NSObject
  let channel: FlutterEventChannel

  init(receiver: NSObject, channel: FlutterEventChannel) {
    self.receiver = receiver
    self.channel = channel
  }
}
