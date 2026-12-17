import Foundation

/// Host-run tests for `LifecycleWiring` (uiscn1).
///
/// These do NOT run under XCTest: the simulator is not available on every
/// machine that builds this repo, and a device cannot run XCTest from CI.
/// `app/ios/Runner/LifecycleWiring.swift` imports only Foundation, so it
/// compiles for the host with plain `swiftc` and this file drives it.
/// `tools/ios-lifecycle-wiring-tests.sh` builds and runs it; Xcode Cloud
/// invokes that script from `app/ios/ci_scripts/ci_post_clone.sh`.
///
/// What is proved, with a fake platform that records every call:
///   (1) at engine init, plugins are registered and BOTH channels are
///       created from the platform (the engine bridge's messenger) — once;
///   (2) an APNs failure or timeout after engine init reaches the push
///       channel with the method name and arguments Dart dispatches on
///       (`push_notification_service.dart`);
///   (3) `sceneDidBecomeActive` runs the APNs self-heal, every activation;
///   (4) `didFinishLaunching` touches nothing — no channel, no plugin, no
///       self-heal — because under UIScene there is no window or engine yet.
///
/// Negative control: `LegacyShape` reproduces the pre-uiscn1 AppDelegate
/// (channels off `window?.rootViewController` in didFinishLaunching, the
/// self-heal in `applicationDidBecomeActive`). Under a scene-lifecycle
/// platform — no root view controller at launch, no app-level
/// did-become-active — the SAME scenario leaves both channels dead and the
/// self-heal never runs. The control asserts that outcome, so the tests
/// above are known to be able to fail.

// MARK: - Fake platform

final class RecordingChannel: PushMethodChannel {
  struct Call { let method: String; let arguments: Any? }
  private(set) var calls: [Call] = []
  func invokeMethod(_ method: String, arguments: Any?) {
    calls.append(Call(method: method, arguments: arguments))
  }
}

final class FakeMetricKitBridge: NSObject {}

final class RecordingPlatform: LifecycleWiringPlatform {
  private(set) var registerPluginsCalls = 0
  private(set) var pushChannelsMade: [RecordingChannel] = []
  private(set) var metricKitBridgesMade = 0
  private(set) var ensureAPNsCalls = 0
  /// Release builds attach MetricKit; Debug builds return nil. The wiring
  /// must hold whatever the platform returns.
  var releaseBuild = true

  func registerPlugins() { registerPluginsCalls += 1 }
  func makePushChannel() -> PushMethodChannel {
    let c = RecordingChannel()
    pushChannelsMade.append(c)
    return c
  }
  func makeMetricKitBridge() -> AnyObject? {
    metricKitBridgesMade += 1
    return releaseBuild ? FakeMetricKitBridge() : nil
  }
  func ensureAPNsRegistered() { ensureAPNsCalls += 1 }
}

// MARK: - Negative control: the pre-uiscn1 shape

/// What `AppDelegate.swift` did before uiscn1, reduced to the same
/// vocabulary. The scene-lifecycle facts it runs against: there is no
/// `window.rootViewController` during didFinishLaunching, and UIKit never
/// calls `applicationDidBecomeActive`.
final class LegacyShape {
  private(set) var pushChannel: PushMethodChannel?
  private(set) var metricKitBridge: AnyObject?

  /// `GeneratedPluginRegistrant.register(with: self)` then
  /// `if let controller = window?.rootViewController as? FlutterViewController { … }`.
  func didFinishLaunching(_ platform: RecordingPlatform, rootViewControllerAtLaunch: Bool) {
    platform.registerPlugins()
    if rootViewControllerAtLaunch {
      pushChannel = platform.makePushChannel()
      metricKitBridge = platform.makeMetricKitBridge()
    }
  }

  /// `override func applicationDidBecomeActive` — UIKit does not call it
  /// under UIScene, so a scene activation never reaches it.
  func applicationDidBecomeActive(_ platform: RecordingPlatform) {
    platform.ensureAPNsRegistered()
  }
}

// MARK: - Harness

var failures = 0
var checks = 0

func expect(_ condition: Bool, _ message: String, file: String = #file, line: Int = #line) {
  checks += 1
  if !condition {
    failures += 1
    print("  FAIL \(message)  (\(URL(fileURLWithPath: file).lastPathComponent):\(line))")
  }
}

func test(_ name: String, _ body: () -> Void) {
  let before = failures
  body()
  print("[\(failures == before ? "ok" : "FAIL")] \(name)")
}

// MARK: - Entry point (swiftc allows top-level statements only in main.swift)

@main
struct LifecycleWiringTestsMain {
  static func main() {
  // MARK: - Tests

  test("engine init registers plugins and creates both channels, once") {
    let w = LifecycleWiring()
    let p = RecordingPlatform()
    w.didFinishLaunching()
    expect(w.pushChannel == nil, "no push channel before engine init")
    expect(p.registerPluginsCalls == 0 && p.pushChannelsMade.isEmpty && p.metricKitBridgesMade == 0,
           "didFinishLaunching makes no platform calls")
    w.engineDidInitialize(p)
    expect(w.engineInitCount == 1, "engine init counted once")
    expect(p.registerPluginsCalls == 1, "plugins registered exactly once")
    expect(p.pushChannelsMade.count == 1, "one push channel created")
    expect(w.pushChannel === p.pushChannelsMade.first, "the created push channel is retained")
    expect(p.metricKitBridgesMade == 1, "MetricKit bridge requested once")
    expect(w.metricKitBridge != nil, "MetricKit bridge retained in a release build")
  }

  test("debug build: MetricKit bridge is nil and nothing else changes") {
    let w = LifecycleWiring()
    let p = RecordingPlatform()
    p.releaseBuild = false
    w.engineDidInitialize(p)
    expect(w.metricKitBridge == nil, "no MetricKit bridge in Debug")
    expect(w.pushChannel != nil, "push channel still created in Debug")
  }

  test("APNs failure after engine init reaches the push channel with Dart's contract") {
    let w = LifecycleWiring()
    let p = RecordingPlatform()
    w.engineDidInitialize(p)
    let delivered = w.apnsRegistrationFailed(domain: "NSCocoaErrorDomain", code: 3000, description: "no entitlement")
    expect(delivered, "failure reported as delivered")
    let channel = p.pushChannelsMade[0]
    expect(channel.calls.count == 1, "one invoke")
    expect(channel.calls.first?.method == "apnsRegistrationFailed", "method name matches push_notification_service.dart")
    let args = channel.calls.first?.arguments as? [String: Any]
    expect(args?["domain"] as? String == "NSCocoaErrorDomain", "domain forwarded")
    expect(args?["code"] as? Int == 3000, "code forwarded")
    expect(args?["description"] as? String == "no entitlement", "description forwarded")
  }

  test("APNs timeout after engine init reaches the push channel") {
    let w = LifecycleWiring()
    let p = RecordingPlatform()
    w.engineDidInitialize(p)
    expect(w.apnsRegistrationTimedOut(), "timeout reported as delivered")
    expect(p.pushChannelsMade[0].calls.last?.method == "apnsRegistrationTimeout", "timeout method name")
    expect(p.pushChannelsMade[0].calls.last?.arguments == nil, "timeout carries no arguments")
  }

  test("APNs failure before engine init is reported as dropped, not swallowed") {
    let w = LifecycleWiring()
    expect(!w.apnsRegistrationFailed(domain: "d", code: 1, description: "x"), "no channel → false")
    expect(!w.apnsRegistrationTimedOut(), "no channel → false")
  }

  test("scene activation runs the APNs self-heal every time") {
    let w = LifecycleWiring()
    let p = RecordingPlatform()
    w.engineDidInitialize(p)
    expect(p.ensureAPNsCalls == 0, "engine init alone does not self-heal")
    w.sceneDidBecomeActive(p)
    w.sceneDidBecomeActive(p)
    expect(p.ensureAPNsCalls == 2, "self-heal ran on each activation (got \(p.ensureAPNsCalls))")
    // The scene path must not touch the engine bridge: the real platform is
    // built without one there and would trap if asked.
    expect(p.registerPluginsCalls == 1 && p.pushChannelsMade.count == 1 && p.metricKitBridgesMade == 1,
           "scene activation makes no channel or plugin calls")
  }

  // MARK: - Negative control

  test("[control] the pre-uiscn1 shape under UIScene: both channels dead, self-heal never runs") {
    let legacy = LegacyShape()
    let p = RecordingPlatform()
    // UIScene fact 1: no root view controller during didFinishLaunching.
    legacy.didFinishLaunching(p, rootViewControllerAtLaunch: false)
    expect(p.registerPluginsCalls == 1, "legacy still registers plugins (that part was fine)")
    expect(legacy.pushChannel == nil, "legacy: push channel never created → APNs failures never reach Dart")
    expect(legacy.metricKitBridge == nil, "legacy: MetricKit channel never created")
    expect(p.pushChannelsMade.isEmpty, "legacy: platform never asked for a channel")
    // UIScene fact 2: applicationDidBecomeActive is not called; the scene
    // activates instead, and the legacy shape has no handler for that.
    // (Nothing to call — the absence is the defect.)
    expect(p.ensureAPNsCalls == 0, "legacy: self-heal never ran on scene activation")
    // Sanity: the same shape under the OLD lifecycle did work, which is why
    // nobody noticed.
    let old = LegacyShape(); let q = RecordingPlatform()
    old.didFinishLaunching(q, rootViewControllerAtLaunch: true)
    old.applicationDidBecomeActive(q)
    expect(old.pushChannel != nil && q.ensureAPNsCalls == 1, "legacy shape worked under the legacy lifecycle")
  }

  print("lifecycle-wiring-tests: \(failures == 0 ? "OK" : "FAIL") (\(checks - failures)/\(checks) checks)")
  exit(failures == 0 ? 0 : 1)
  }
}
