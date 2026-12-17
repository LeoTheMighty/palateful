import Flutter
import UIKit

// uiscn1: the scene-lifecycle half of what AppDelegate used to do. UIKit
// creates one of these per window scene (Info.plist:
// UIApplicationSceneManifest → UISceneDelegateClassName =
// $(PRODUCT_MODULE_NAME).SceneDelegate). `FlutterSceneDelegate` forwards
// every scene event to Flutter and to plugins that registered for them,
// and falls back to app-delegate-only plugins (firebase_messaging,
// flutter_local_notifications) for URLs, user activities and foreground
// transitions — so every override here MUST call `super`, or Flutter and
// the plugins stop hearing about the scene.
class SceneDelegate: FlutterSceneDelegate {
  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    // The APNs self-heal. `applicationDidBecomeActive(_:)` is never called
    // under UIScene; this is its replacement.
    (UIApplication.shared.delegate as? AppDelegate)?.sceneDidBecomeActive()
  }
}
