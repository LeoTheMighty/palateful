// andbld1 layer 1: imported, not fully qualified. Inside this script's body
// `java` does not resolve to the JDK package, so `java.util.Properties()`
// failed with "Unresolved reference: util". Flutter's template uses this form.
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
    // END: FlutterFire Configuration
    // deps1: no `id("kotlin-android")` here. Flutter 3.50's migrator writes
    // `android.builtInKotlin=false` into gradle.properties (existing projects
    // stay on KGP, not AGP 9's built-in Kotlin), and Flutter's own Gradle
    // plugin then applies KGP 2.4.20 to every module that lacks it — so the
    // app module gets Kotlin from Flutter, the way the 3.50 template does.
    // Applying it here as well earns a will-break-in-future warning.
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Load key.properties for local release signing (file is git-ignored, never commit)
// In CI, signing is injected by Fastlane via android.injected.signing.* Gradle properties
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.palateful.palateful"
    // deps1: 37, not flutter.compileSdkVersion (36 in Flutter 3.50.3).
    // flutter_local_notifications 23 compiles against 37 and AGP's
    // AAR-metadata check refuses an app below a library's compileSdk.
    // Drop back to flutter.compileSdkVersion once Flutter's default is ≥ 37.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // deps1: 11 → 17, the Flutter 3.50 template value and the floor
        // auth0_flutter 3 (Java 17+) and flutter_local_notifications 20+
        // declare. Matches the plugin-wide target in ../build.gradle.kts.
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // andbld1 layer 3: flutter_local_notifications uses java.time APIs
        // below their native API level, and AGP's AAR-metadata check fails
        // the build unless the app enables core library desugaring.
        isCoreLibraryDesugaringEnabled = true
    }

    // cla-8: BuildConfig.DEBUG is consumed by MainActivity to gate the
    // JankStats bridge to release builds only. AGP 8+ makes buildConfig
    // opt-in; enabling it here is cheap and Crashlytics also benefits.
    buildFeatures {
        buildConfig = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.palateful.palateful"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // deps1: 26, not flutter.minSdkVersion (24). auth0_flutter 3.x
        // (Auth0.Android 4) declares minSdk 26 and the manifest merger
        // refuses a lower app floor. Android 8.0+; drops 7.x devices.
        // flutter_launcher_icons already generates for min_sdk_android 26.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // andbld1 layer 4 / andph1: the Auth0.Android SDK's manifest
        // (com.auth0.android:auth0, pulled in by auth0_flutter) registers
        // RedirectActivity with host="${auth0Domain}" scheme="${auth0Scheme}",
        // and the manifest merger fails the build when the app supplies no
        // value. (auth0_flutter's own copy of that filter is pre-filled with
        // its test values, test://test-domain, so it is not the one these
        // reach; the merged manifest carries both.) They must equal Environment.auth0Domain / .auth0Scheme
        // (lib/core/config/environment.dart), the values the Android SDK
        // builds its callback URL from; test/core/config/
        // android_auth0_placeholders_test.dart fails if they drift. Building
        // with --dart-define=AUTH0_DOMAIN=<other> does NOT reach this file.
        manifestPlaceholders["auth0Domain"] = "auth.palateful.app"
        manifestPlaceholders["auth0Scheme"] = "com.palateful.app"
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
            // When key.properties is absent (CI), Fastlane injects signing via
            // android.injected.signing.* Gradle properties — no changes needed here.
        }
    }

    buildTypes {
        release {
            // Use release signing config when key.properties is present (local dev).
            // In CI, Fastlane overrides signing via android.injected.signing.* properties.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }

            // arh-5: upload Dart/Kotlin mapping files + NDK native debug
            // symbols so release-mode crashes (Flutter engine asserts,
            // Firebase SDK natives) arrive in Firebase Crashlytics with
            // method names + line numbers instead of raw addresses.
            // FIREBASE_SERVICE_ACCOUNT_JSON env var must be present in
            // CI for the actual upload step (wired by ach-3 in
            // epic-android-ci-hardening).
            configure<com.google.firebase.crashlytics.buildtools.gradle.CrashlyticsExtension> {
                mappingFileUploadEnabled = true
                nativeSymbolUploadEnabled = true
            }
        }
    }
}

// deps1: KGP 2.x's `compilerOptions` DSL for the JVM target, replacing the
// deprecated `android.kotlinOptions { jvmTarget }` block (the 3.50 template
// shape; also what AGP 9 built-in Kotlin accepts if that flag ever flips).
kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // cla-8: AndroidX JankStats for OS-level frame-timing (hitches) —
    // caught on a `Window` and rolled up per-minute by the bridge.
    // Stable 1.0.0 (April 2024); upgrade on Google Maven notifications.
    implementation("androidx.metrics:metrics-performance:1.0.0")

    // andbld1 layer 3: the library that desugaring (above) links in.
    // deps1: 2.1.5 is current (dl.google.com maven-metadata, 2026-12-17);
    // flutter_local_notifications 23 builds its example with 2.1.4.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
