#!/usr/bin/env python3
"""uiscn1 — the iOS app is on the UIScene lifecycle, in every place it has to be.

Xcode 27 builds of a Flutter app that has not adopted UIScene do not launch
(docs.flutter.dev/release/breaking-changes/uiscenedelegate), and from April
2027 App Store Connect only accepts iOS 27 SDK builds. The migration has two
failure modes that are silent — the app builds and opens — and this check
pins the shape that avoids both:

  1. Channels wired at the wrong hook. Under UIScene, `window` is nil during
     `application(_:didFinishLaunchingWithOptions:)`, so anything behind
     `window?.rootViewController` is skipped: the `palateful/push` channel
     (APNs failures to Dart) and the MetricKit channel die with no error.
     They must be created in `didInitializeImplicitFlutterEngine(_:)` from
     the engine bridge's messenger.
  2. App-level UI callbacks that no longer fire. `applicationDidBecomeActive`
     is never called under UIScene; the APNs self-heal must run from the
     scene delegate's `sceneDidBecomeActive`, which must call `super` so
     Flutter and the plugins keep receiving scene events.

What is read:
  - app/ios/Runner/Info.plist               UIApplicationSceneManifest (not
                                            underscore-prefixed), delegate class
                                            `$(PRODUCT_MODULE_NAME).SceneDelegate`,
                                            storyboard `Main`
  - app/ios/Runner/AppDelegate.swift        conforms to FlutterImplicitEngineDelegate;
                                            `didInitializeImplicitFlutterEngine` present;
                                            channels + plugin registration off
                                            `applicationRegistrar.messenger()` /
                                            `pluginRegistry`; nothing reads
                                            `rootViewController`; the launch hook body
                                            creates no channel and registers no plugin;
                                            no `applicationDidBecomeActive` override
  - app/ios/Runner/SceneDelegate.swift      subclasses FlutterSceneDelegate; every
                                            overridden scene method calls `super`;
                                            `sceneDidBecomeActive` runs the self-heal
  - app/ios/Runner.xcodeproj/project.pbxproj SceneDelegate.swift and LifecycleWiring.swift
                                            are compiled into the Runner target (a class
                                            UIKit cannot find gives a black screen, not
                                            an error)

Exit 0: every rule holds (each printed).  Exit 1: a rule is broken (which,
and where).  Exit 2: a source could not be read — a check that cannot find
its input must not pass.

`--self-test` copies the four files to a scratch root and drives this check
into every verdict: a control with the untouched copies, the pre-uiscn1
AppDelegate + Info.plist (the exact files on `main` before this landed,
embedded below), and one broken rule at a time. A check that cannot fail is
not one. CI runs the self-test before the check (`.github/workflows/ci.yml`).

Usage: python3 tools/ios-uiscene-check.py [--root DIR] [--self-test]
"""
from __future__ import annotations

import argparse
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

PLIST = Path("app/ios/Runner/Info.plist")
APP_DELEGATE = Path("app/ios/Runner/AppDelegate.swift")
SCENE_DELEGATE = Path("app/ios/Runner/SceneDelegate.swift")
PBXPROJ = Path("app/ios/Runner.xcodeproj/project.pbxproj")
FILES = (PLIST, APP_DELEGATE, SCENE_DELEGATE, PBXPROJ)

SCENE_DELEGATE_CLASS = "$(PRODUCT_MODULE_NAME).SceneDelegate"
COMPILED_SOURCES = ("SceneDelegate.swift", "LifecycleWiring.swift")


class Unreadable(Exception):
    pass


def _read(root: Path, rel: Path) -> str:
    path = root / rel
    if not path.is_file():
        raise Unreadable(f"{rel}: not found")
    return path.read_text(encoding="utf-8")


def _strip_comments(swift: str) -> str:
    """Drop // and /* */ comments so a rule cannot be satisfied by prose."""
    swift = re.sub(r"/\*.*?\*/", "", swift, flags=re.S)
    return re.sub(r"//[^\n]*", "", swift)


def _body_after(swift: str, needle: re.Pattern[str]) -> str | None:
    """The brace-matched body of the first declaration matching `needle`."""
    m = needle.search(swift)
    if not m:
        return None
    i = swift.find("{", m.end())
    if i < 0:
        return None
    depth = 0
    for j in range(i, len(swift)):
        if swift[j] == "{":
            depth += 1
        elif swift[j] == "}":
            depth -= 1
            if depth == 0:
                return swift[i + 1 : j]
    return None


def rules(root: Path) -> list[tuple[str, bool, str]]:
    """(rule, holds, detail) for every rule. Raises Unreadable."""
    out: list[tuple[str, bool, str]] = []

    # --- Info.plist -------------------------------------------------------
    plist_text = _read(root, PLIST)
    try:
        plist = plistlib.loads(plist_text.encode("utf-8"))
    except Exception as exc:  # noqa: BLE001 — any parse failure is exit 2
        raise Unreadable(f"{PLIST}: not a plist ({exc})") from exc
    manifest = plist.get("UIApplicationSceneManifest")
    out.append((
        f"{PLIST}: UIApplicationSceneManifest present",
        isinstance(manifest, dict),
        "present" if isinstance(manifest, dict) else "missing",
    ))
    underscored = [k for k in plist if k.startswith("_") and "SceneManifest" in k]
    out.append((
        f"{PLIST}: manifest key not underscore-prefixed (the guide's 'disabled' form)",
        not underscored,
        "ok" if not underscored else f"found {', '.join(underscored)}",
    ))
    delegate_names: list[str] = []
    storyboards: list[str] = []
    if isinstance(manifest, dict):
        for configs in (manifest.get("UISceneConfigurations") or {}).values():
            for cfg in configs or []:
                if isinstance(cfg, dict):
                    delegate_names.append(str(cfg.get("UISceneDelegateClassName", "")))
                    storyboards.append(str(cfg.get("UISceneStoryboardFile", "")))
    out.append((
        f"{PLIST}: UISceneDelegateClassName is {SCENE_DELEGATE_CLASS}",
        delegate_names == [SCENE_DELEGATE_CLASS],
        ", ".join(delegate_names) or "none",
    ))
    out.append((
        f"{PLIST}: UISceneStoryboardFile is Main",
        storyboards == ["Main"],
        ", ".join(storyboards) or "none",
    ))

    # --- AppDelegate.swift ------------------------------------------------
    app = _strip_comments(_read(root, APP_DELEGATE))
    class_decl = re.search(r"class\s+AppDelegate\s*:\s*([^{]+)\{", app)
    conforms = bool(class_decl and "FlutterImplicitEngineDelegate" in class_decl.group(1))
    out.append((
        f"{APP_DELEGATE}: AppDelegate conforms to FlutterImplicitEngineDelegate",
        conforms,
        class_decl.group(1).strip() if class_decl else "class not found",
    ))
    init_body = _body_after(app, re.compile(r"func\s+didInitializeImplicitFlutterEngine\s*\("))
    out.append((
        f"{APP_DELEGATE}: didInitializeImplicitFlutterEngine(_:) defined",
        init_body is not None,
        "defined" if init_body is not None else "missing",
    ))
    uses_bridge = "applicationRegistrar.messenger()" in app and ".pluginRegistry" in app
    out.append((
        f"{APP_DELEGATE}: channels and plugins come from the engine bridge",
        uses_bridge,
        "applicationRegistrar.messenger() + pluginRegistry" if uses_bridge else "bridge accessors not used",
    ))
    out.append((
        f"{APP_DELEGATE}: nothing reads rootViewController",
        "rootViewController" not in app,
        "clean" if "rootViewController" not in app else "rootViewController referenced",
    ))
    launch_body = _body_after(app, re.compile(r"didFinishLaunchingWithOptions\s+launchOptions"))
    forbidden_at_launch = ("FlutterMethodChannel(", "FlutterEventChannel(", "GeneratedPluginRegistrant", "setStreamHandler")
    at_launch = [f for f in forbidden_at_launch if launch_body is not None and f in launch_body]
    out.append((
        f"{APP_DELEGATE}: the launch hook creates no channel and registers no plugin",
        launch_body is not None and not at_launch,
        "clean" if launch_body is not None and not at_launch else (", ".join(at_launch) or "launch hook not found"),
    ))
    out.append((
        f"{APP_DELEGATE}: no applicationDidBecomeActive override (never called under UIScene)",
        "applicationDidBecomeActive" not in app,
        "absent" if "applicationDidBecomeActive" not in app else "present — dead code hiding the self-heal",
    ))

    # --- SceneDelegate.swift ----------------------------------------------
    scene = _strip_comments(_read(root, SCENE_DELEGATE))
    scene_decl = re.search(r"class\s+SceneDelegate\s*:\s*([^{]+)\{", scene)
    subclasses = bool(scene_decl and "FlutterSceneDelegate" in scene_decl.group(1))
    out.append((
        f"{SCENE_DELEGATE}: SceneDelegate subclasses FlutterSceneDelegate",
        subclasses,
        scene_decl.group(1).strip() if scene_decl else "class not found",
    ))
    missing_super: list[str] = []
    overridden: list[str] = []
    for m in re.finditer(r"override\s+func\s+(scene\w*|windowScene\w*)\s*\(", scene):
        name = m.group(1)
        overridden.append(name)
        body = _body_after(scene[m.start():], re.compile(r"override\s+func\s+" + re.escape(name) + r"\s*\("))
        if body is None or f"super.{name}(" not in body:
            missing_super.append(name)
    out.append((
        f"{SCENE_DELEGATE}: every overridden scene method calls super",
        bool(overridden) and not missing_super,
        ("all of " + ", ".join(overridden)) if overridden and not missing_super
        else ("no overrides" if not overridden else "missing super in " + ", ".join(missing_super)),
    ))
    active_body = _body_after(scene, re.compile(r"override\s+func\s+sceneDidBecomeActive\s*\("))
    heals = active_body is not None and "sceneDidBecomeActive()" in active_body
    out.append((
        f"{SCENE_DELEGATE}: sceneDidBecomeActive runs the AppDelegate's APNs self-heal",
        heals,
        "AppDelegate.sceneDidBecomeActive() called" if heals else "self-heal not reached",
    ))
    heal_defined = re.search(r"func\s+sceneDidBecomeActive\s*\(\s*\)", app) is not None and "ensureAPNsRegistered" in app
    out.append((
        f"{APP_DELEGATE}: sceneDidBecomeActive() exists and the self-heal (ensureAPNsRegistered) survives",
        heal_defined,
        "defined" if heal_defined else "missing",
    ))

    # --- project.pbxproj --------------------------------------------------
    pbx = _read(root, PBXPROJ)
    not_compiled = [s for s in COMPILED_SOURCES if f"{s} in Sources" not in pbx]
    out.append((
        f"{PBXPROJ}: {' and '.join(COMPILED_SOURCES)} compiled into the Runner target",
        not not_compiled,
        "both in Sources" if not not_compiled else "not in Sources: " + ", ".join(not_compiled),
    ))
    return out


def check(root: Path) -> int:
    try:
        results = rules(root)
    except Unreadable as exc:
        print(f"ios-uiscene-check: ERROR — {exc}", file=sys.stderr)
        return 2
    broken = 0
    for rule, holds, detail in results:
        print(f"  [{'ok' if holds else 'FAIL'}] {rule} — {detail}")
        broken += 0 if holds else 1
    if broken:
        print(
            f"ios-uiscene-check: FAIL — {broken} rule(s) broken. An Xcode 27 build of this tree "
            "may not launch, or may launch with the push/MetricKit channels and the APNs "
            "self-heal silently dead. See dev/dev-uiscn1-2026-12-11T15:00-uiscene-lifecycle-migration.md."
        )
        return 1
    print(f"ios-uiscene-check: OK — {len(results)} rules hold; the app is on the UIScene lifecycle")
    return 0


# --- self-test --------------------------------------------------------------

# The exact AppDelegate.swift and Info.plist from `main` before uiscn1 landed
# (fe6d53d0 lineage), trimmed to the parts the rules read. Frozen history:
# this is the shape the check exists to refuse.
LEGACY_APP_DELEGATE = '''import Flutter
import UIKit
import FirebaseMessaging
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var pushChannel: FlutterMethodChannel?
  private var apnsRegistrationTimer: Timer?
  private var metricKitReceiver: NSObject?
  private var metricKitChannel: FlutterEventChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      pushChannel = FlutterMethodChannel(
        name: "palateful/push",
        binaryMessenger: controller.binaryMessenger
      )
      #if !DEBUG
      if #available(iOS 13.0, *) {
        let receiver = MetricKitReceiver()
        let channel = FlutterEventChannel(
          name: MetricKitReceiver.channelName,
          binaryMessenger: controller.binaryMessenger
        )
        channel.setStreamHandler(receiver)
        metricKitReceiver = receiver
        metricKitChannel = channel
      }
      #endif
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    super.applicationDidBecomeActive(application)
    ensureAPNsRegistered()
  }

  private func ensureAPNsRegistered() {
    UNUserNotificationCenter.current().getNotificationSettings { settings in
      guard settings.authorizationStatus == .authorized else { return }
      DispatchQueue.main.async {
        if !UIApplication.shared.isRegisteredForRemoteNotifications {
          UIApplication.shared.registerForRemoteNotifications()
        }
      }
    }
  }
}
'''

LEGACY_INFO_PLIST = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>CFBundleName</key>
\t<string>palateful</string>
\t<key>UILaunchStoryboardName</key>
\t<string>LaunchScreen</string>
\t<key>UIMainStoryboardFile</key>
\t<string>Main</string>
\t<key>UIBackgroundModes</key>
\t<array>
\t\t<string>remote-notification</string>
\t</array>
</dict>
</plist>
'''


def _scratch_copy() -> Path:
    scratch = Path(tempfile.mkdtemp(prefix="uiscn1-check-"))
    for rel in FILES:
        dest = scratch / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(ROOT / rel, dest)
    return scratch


def _edit(root: Path, rel: Path, fn) -> None:
    path = root / rel
    path.write_text(fn(path.read_text(encoding="utf-8")), encoding="utf-8")


def _run(root: Path) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, "-I", str(Path(__file__).resolve()), "--root", str(root)],
        capture_output=True, text=True, check=False,
    )


def self_test() -> int:
    if check(ROOT) != 0:
        print("self-test: the live tree already fails (above); fix it before trusting the self-test")
        return 1

    def legacy_app(_: str) -> str:
        return LEGACY_APP_DELEGATE

    def legacy_plist(_: str) -> str:
        return LEGACY_INFO_PLIST

    def underscore_manifest(t: str) -> str:
        return t.replace("<key>UIApplicationSceneManifest</key>", "<key>_UIApplicationSceneManifest</key>")

    def flutter_scene_delegate_class(t: str) -> str:
        return t.replace(f"<string>{SCENE_DELEGATE_CLASS}</string>", "<string>FlutterSceneDelegate</string>")

    def drop_conformance(t: str) -> str:
        return t.replace("FlutterAppDelegate, FlutterImplicitEngineDelegate", "FlutterAppDelegate")

    def channel_back_at_launch(t: str) -> str:
        return t.replace(
            "    wiring.didFinishLaunching()\n",
            "    wiring.didFinishLaunching()\n"
            "    if let controller = window?.rootViewController as? FlutterViewController {\n"
            "      _ = FlutterMethodChannel(name: \"palateful/push\", binaryMessenger: controller.binaryMessenger)\n"
            "    }\n",
        )

    def did_become_active_back(t: str) -> str:
        return t.replace(
            "  func sceneDidBecomeActive() {",
            "  override func applicationDidBecomeActive(_ application: UIApplication) {\n"
            "    super.applicationDidBecomeActive(application)\n"
            "  }\n\n  func sceneDidBecomeActive() {",
        )

    def scene_without_super(t: str) -> str:
        return t.replace("    super.sceneDidBecomeActive(scene)\n", "")

    def scene_without_heal(t: str) -> str:
        return re.sub(r"\n\s*\(UIApplication\.shared\.delegate as\? AppDelegate\)\?\.sceneDidBecomeActive\(\)\n", "\n", t)

    def scene_not_flutter(t: str) -> str:
        return t.replace("class SceneDelegate: FlutterSceneDelegate", "class SceneDelegate: UIResponder, UIWindowSceneDelegate")

    def pbx_without_scene_delegate(t: str) -> str:
        return "\n".join(l for l in t.splitlines() if "SceneDelegate.swift in Sources" not in l) + "\n"

    def plist_garbage(_: str) -> str:
        return "not a plist"

    cases = [
        # (name, expected exit, edits as (rel, fn) or ("rm", rel), must_say)
        ("control: untouched copies hold", 0, [], "OK"),
        ("the pre-uiscn1 AppDelegate and Info.plist (main before this landed)", 1,
         [(APP_DELEGATE, legacy_app), (PLIST, legacy_plist)], "FAIL"),
        ("manifest key underscore-prefixed (guide's 'temporarily disabled')", 1, [(PLIST, underscore_manifest)], "underscore"),
        ("manifest points at FlutterSceneDelegate, not ours (self-heal would never run)", 1,
         [(PLIST, flutter_scene_delegate_class)], "UISceneDelegateClassName"),
        ("AppDelegate drops FlutterImplicitEngineDelegate", 1, [(APP_DELEGATE, drop_conformance)], "conforms"),
        ("a channel sneaks back into the launch hook off rootViewController", 1,
         [(APP_DELEGATE, channel_back_at_launch)], "rootViewController"),
        ("applicationDidBecomeActive override returns", 1, [(APP_DELEGATE, did_become_active_back)], "applicationDidBecomeActive"),
        ("SceneDelegate override forgets super", 1, [(SCENE_DELEGATE, scene_without_super)], "super"),
        ("SceneDelegate no longer runs the self-heal", 1, [(SCENE_DELEGATE, scene_without_heal)], "self-heal"),
        ("SceneDelegate not a FlutterSceneDelegate", 1, [(SCENE_DELEGATE, scene_not_flutter)], "subclasses"),
        ("SceneDelegate.swift not compiled into Runner", 1, [(PBXPROJ, pbx_without_scene_delegate)], "not in Sources"),
        ("SceneDelegate.swift missing", 2, [("rm", SCENE_DELEGATE)], "ERROR"),
        ("Info.plist unparseable", 2, [(PLIST, plist_garbage)], "ERROR"),
    ]

    failed = 0
    for name, expected, edits, must_say in cases:
        scratch = _scratch_copy()
        try:
            for edit in edits:
                if edit[0] == "rm":
                    (scratch / edit[1]).unlink()
                else:
                    _edit(scratch, edit[0], edit[1])
            result = _run(scratch)
        finally:
            shutil.rmtree(scratch, ignore_errors=True)
        output = result.stdout + result.stderr
        ok = result.returncode == expected and must_say in output
        failed += 0 if ok else 1
        print(f"[{'ok' if ok else 'FAIL'}] {name}: exit {result.returncode} (expected {expected}, saying {must_say!r})")
        if name.startswith("the pre-uiscn1") or not ok:
            # The negative control's output is printed on every run: this is
            # what the check says about the AppDelegate that shipped until
            # now, seen before it is needed.
            for line in output.rstrip().splitlines():
                print(f"       | {line}")
    print("self-test:", "FAIL" if failed else "OK", f"({len(cases) - failed}/{len(cases)} cases behaved)")
    return 1 if failed else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--root", type=Path, default=ROOT, help="repo root (default: this checkout)")
    ap.add_argument("--self-test", action="store_true", help="drive the check into every verdict")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    return check(args.root.resolve())


if __name__ == "__main__":
    sys.exit(main())
