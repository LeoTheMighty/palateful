---
hash: andbld1
type: debug
created: 2026-11-25T11:15:00-07:00
title: flutter build apk --debug fails on main before manifest merge — a Gradle script error, then AGP 8.7.3 too old for the resolved AndroidX
from: shk103
spawned: []
status: in-review
owner: claude
branch: fix/andbld1-android-build
---

## Goal

`flutter build apk --debug` in `app/` succeeds on `main`. Nothing builds
Android at PR time, and `mobile-builds.yml`, the tag-triggered release
build, has **never run** (`gh api …/actions/workflows/249072022/runs` →
`total_count: 0` on 2026-11-25). So the first `v*.*.*` tag would be the first
Android build anyone has run in CI, and as of today it would fail.

## Who is waiting on it

- **shake-to-report's merge to `main`.** shk103 (phase 3, PR #135) had a
  local `flutter build apk --debug` as its exit criterion. #135 merged into
  `feat/shake-report-workstream` as `d2afd5f2` with that criterion unmet and
  documented. The criterion moved: the build must pass before the workstream
  branch merges to `main`, not before a phase enters the branch. Leo's
  choice, relayed by the orchestrator. It reaches no user either way, since
  Android ships only on a `v*.*.*` tag and there are none.
- **andph1**: its AC "`flutter build apk --debug` in `app/` is run and its
  result recorded here" cannot be answered while the build stops before the
  manifest merger. Its placeholder failure, if real, is next in line behind
  this item.

## Evidence

All of the evidence was measured on the untouched shake-to-report base,
`b677da27`. Its `app/android`, `app/ios`, `app/pubspec.yaml` and
`app/pubspec.lock` are byte-identical to `origin/main` `588445f5`
(`git diff b677da27 origin/main -- …` → 0 lines). Flutter 3.41.7, the CI pin.

**Layer 1: the Kotlin build script does not compile.** This happens under
both Homebrew JDK 22 and Android Studio's JBR 21.0.5 (the Gradle daemon was
confirmed to be the JBR). CI's `mobile-builds.yml` uses Temurin 17, which was
not tried locally.

```
e: file:///…/app/android/app/build.gradle.kts:15:31: Unresolved reference: util
e: file:///…/app/android/app/build.gradle.kts:17:34: Unresolved reference: io
  Line 15: val keystoreProperties = java.util.Properties()
  Line 17:     keystoreProperties.load(java.io.FileInputStream(keystorePropertiesFile))
BUILD FAILED
```

Inside this script `java` resolves to something other than the JDK package,
so the fully qualified names fail. The form Flutter's template uses, with
`import java.io.FileInputStream` / `import java.util.Properties` at the top
and bare `Properties()` / `FileInputStream(…)` below, gets past it. That was
measured in a throwaway worktree and is not committed anywhere.

**Layer 2: with layer 1 patched, `:app:checkDebugAarMetadata` fails.**

```
4 issues were found when checking AAR metadata:
  1. Dependency 'androidx.browser:browser:1.9.0' requires Android Gradle plugin 8.9.1 or higher.
     This build currently uses Android Gradle plugin 8.7.3.
  2. Dependency ':flutter_local_notifications' requires core library desugaring to be enabled for :app.
  3. Dependency 'androidx.core:core-ktx:1.17.0' requires Android Gradle plugin 8.9.1 or higher.
  4. Dependency 'androidx.core:core:1.17.0' requires Android Gradle plugin 8.9.1 or higher.
BUILD FAILED in 9m 30s
```

The toolchain today:
- AGP 8.7.3 and Kotlin 2.1.0 (`app/android/settings.gradle.kts:22`, `:27`)
- Gradle 8.12 (`app/android/gradle/wrapper/gradle-wrapper.properties:5`)
- Java 11 source and target (`app/android/app/build.gradle.kts:26-31`)
- no `isCoreLibraryDesugaringEnabled` anywhere

shk103's branch, which adds sensors_plus 6.1.2, produces the **identical**
four-issue list. `:sensors_plus:assembleDebug` builds under this toolchain,
so shk103 adds nothing here.

**Local-environment note, not part of the defect.** The SDK on the machine
this was measured on has only `platforms/android-33` and build-tools
30.0.3/33.0.2, and has no `cmdline-tools`. The app compiles against 36
(Flutter's default). Layer 2 was reached anyway, so Gradle fetched what it
needed. Whoever picks this up on another machine should not mistake a missing
SDK component for this bug.

## Acceptance criteria

- [x] Layer 1 fixed in `app/android/app/build.gradle.kts`: explicit imports,
      the Flutter-template form.
- [x] Layer 2 decided and fixed. **The decision is Leo's**: raise AGP to
      ≥ 8.9.1, with the Gradle and Kotlin versions that AGP requires, or pin
      the three AndroidX artifacts below their AGP-8.9.1 floor. Record which
      one and why. Enable core library desugaring (`isCoreLibraryDesugaringEnabled
      = true` + a `coreLibraryDesugaring` dependency) for flutter_local_notifications.
- [x] `flutter build apk --debug` in `app/` exits 0 on a JDK matching CI
      (17). Its last lines are recorded in this spec's status log.
- [x] `flutter build appbundle --release` (ANDROID.md:317, the release
      form) is also tried, and its result recorded. Signing may need
      `key.properties`; a signing failure gets recorded as one, not fixed here.
- [x] andph1's placeholder question is answered by the same build, either
      "merge succeeded" or the merger's exact error, on andph1's own status log.
- [x] If AGP moves to ≥ 8.12.1 (with Gradle ≥ 8.13 and Kotlin ≥ 2.2.0), say
      on shake-to-report that sensors_plus 7.x became possible. Its plan pins
      6.1 *because* of the old toolchain (design RQ8). That is a `devx revise`
      over there, not a change made here.

## Technical notes

- Nothing at PR time builds Android. CI's Flutter job runs only analyze,
  test and web. A fix here gets no CI signal unless its PR builds Android
  itself. Consider adding a PR-time `flutter build apk --debug` job in the
  same change, which would also have caught this.
- This is not caused by any one dependency bump. It is what resolution
  produces today from the committed `pubspec.lock`, so it reproduces on
  every machine.

## Status log

- 2026-11-25T11:15 — filed by shk103 (palateful-00). Both layers were
  reproduced on the untouched base `b677da27`, which equals `origin/main`
  `588445f5` for every Android/iOS/pubspec file. Leo chose to fix this
  separately rather than inside PR #135 or by accepting Phase 3 with Android
  unverified. Not started.
- 2026-11-25T11:50 — #135 merged into the workstream branch (`d2afd5f2`).
  shk103's apk criterion now gates shake-to-report's merge to `main`
  rather than #135. "Who is waiting on it" updated to match.
- 2026-12-11 — fixed on `fix/andbld1-android-build`, five layers. The
  commit messages give what failed, why, and the fix for each. Layers 1-4
  are in the first commit; layer 2 raised AGP to 8.11.1 (Gradle 8.14.3,
  Kotlin 2.2.20, the triple Flutter 3.41.7's template generates) rather than
  pinning AndroidX. The task brief treats that choice as settled, but this
  log has no record of Leo choosing it. Layer 5: receive_sharing_intent
  pins no JVM target, so its Java compiled at 1.8 and its Kotlin at the
  Gradle JDK (21 locally). Fixed by pinning every Kotlin plugin module to
  17 in `app/android/build.gradle.kts`.
  Local results on JBR 21.0.5 / Flutter 3.41.7, after `flutter clean`:
  `flutter build apk --debug` exit 0, last lines
  `Running Gradle task 'assembleDebug'... 41.4s` /
  `✓ Built build/app/outputs/flutter-apk/app-debug.apk`.
  `flutter build apk --release` exit 0 (69.5MB). It was **debug-signed**
  (`CN=Android Debug`): with no `key.properties`, `app/build.gradle.kts`
  falls back to the debug signing config instead of failing.
  `flutter build appbundle --release`: Gradle `bundleRelease` succeeded
  and `app-release.aab` (52MB, also debug-signed) was written. Flutter then
  exited 1 with "failed to strip debug symbols", because its verifier needs
  the SDK `cmdline-tools` (apkanalyzer), which this machine lacks, and it
  fails closed. The AAB does contain `libflutter.so.sym` for arm64-v8a,
  armeabi-v7a and x86_64, which is exactly what that verifier checks for. So
  this is a local SDK gap, not a defect.
  Both release builds ran with Crashlytics mapping and symbol upload switched
  off by an uncommitted local edit (since reverted), so nothing reached the
  production Firebase project. andph1 is answered on its own log. AGP 8.11.1
  is below 8.12.1, so sensors_plus 7.x is still not possible and there is
  nothing to say on shake-to-report. Still open: the JDK 17 run is the
  `android-build` job on this branch's PR.
- 2026-12-11 — JDK 17 run: PR #141, `ci.yml` run `48859964085`, job
  `android-build` (`150247891165`) on head `a9dd1788`, Temurin 17.0.21,
  Flutter 3.41.7. The job succeeded with every build step run, none skipped.
  Last lines:
  `Running Gradle task 'assembleDebug'... 401.7s` /
  `✓ Built build/app/outputs/flutter-apk/app-debug.apk`.
  The runner also auto-installed CMake 3.22.1 (Flutter's forceNdkDownload).
  devx-ci (`48859964024`) was green on the same head.
- 2026-12-11 — **Layer 2 was signed off by Leo.** The orchestrator tab
  reports that on 2026-11-25, when it scoped andbld1, it asked Leo
  "raise AGP vs pin AndroidX" as an explicit question, and he chose
  **"Upgrade AGP to 8.9.1+"**. That session has since ended. This session
  did not see the exchange; it is recorded here as relayed. The branch
  carries that option (AGP 8.11.1), so the "no record of Leo choosing it"
  in the entry above is closed. The open Leo decision left in this area is
  andph1 AC4 (the MainActivity catch-all scheme filter).
- 2026-12-11 — The three release-build traps measured above are now in
  `ANDROID.md` Section 10, the step where a releaser runs `flutter build
  appbundle --release`, each with the check that detects it:
  - debug-signing fallback when `key.properties` is missing: `jarsigner
    -verify -certs` / `apksigner verify --print-certs` must not print
    `CN=Android Debug`;
  - the Crashlytics mapping upload to production Firebase on every release
    build;
  - the appbundle verifier failing closed without SDK cmdline-tools.
  The fallback itself is unchanged. A guard that fails a release build when
  neither `key.properties` nor `android.injected.signing.*` is present would
  close it, but that changes the CI signing path, which has never run.
- 2026-12-11 — Whether merging this fires Xcode Cloud is **unknown**. It
  is not "probably a failed duplicate build", as first written. Measured
  with `gh api …/commits/<sha>/status`: every `app/pubspec.yaml` commit
  through `c1d17843` (2026-09-25), and `d40e3869`, `f729751e` and
  `8fdcaf43` before it, carries `success: palateful | Prod Deploy`.
  `bff0ea2b` (2026-11-25), which also touched `app/pubspec.yaml`, has no
  status at all. So the open question is whether Xcode Cloud is still
  alive, and this PR's merge is the test. A merge with no status is
  information, not success.
- 2026-12-11 — **flutter_timezone 5.1.1 compiles for iOS: FIXED, not
  unknown.** Built twice on the `app/` tree `3166a4bf`
  (`6f62172d` = `b1e2bad2`):
  - by the orchestrator tab, relayed: `flutter build ios --no-codesign`,
    `pod install` 4.6s, Xcode 125.5s, exit 0;
  - first-hand by this session at `b1e2bad2`: `pod install` 4.1s, Xcode
    92.5s, `✓ Built build/ios/iphoneos/Runner.app (35.7MB)`, exit 0, no
    codesign.
  That `pod install` rewrote `app/ios/Podfile.lock`: the
  `flutter_timezone` SPEC CHECKSUM changed from `ffb07bda…` to `ac3da59a…`.
  The committed lock still described the 1.0.4 podspec, so every iOS build
  of this branch dirtied the tree. The regenerated lock is committed with
  this entry. Xcode Cloud's `ci_post_clone.sh` runs a plain `pod install`,
  so the stale lock would not have broken it, but `main` would have carried
  a Podfile.lock out of step with pubspec.lock.
  The build also printed Apple's UIScene-lifecycle deprecation
  (flutter.dev/to/uiscene-migration). That is not andbld1's; the
  orchestrator routed it to the App Store release work.
