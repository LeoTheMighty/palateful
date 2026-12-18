pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    // deps1 (2026-12-17): AGP 9.3.1 + Gradle 9.5.0 + Kotlin 2.4.20 is the
    // triple Flutter 3.50.3's own app template generates
    // (flutter_tools/lib/src/android/gradle_utils.dart). Floors that forced
    // the AGP 9 line: flutter_local_notifications 23 (AGP 9.1.1, compileSdk
    // 37), receive_sharing_intent 1.9 (AGP 9.2.1; held at 1.8.1 for other
    // reasons). Flutter warns above AGP 9.4, so do not chase 9.5.x yet.
    // (andbld1 layer 2 history: 8.11.1 was the 3.41.7 template triple.)
    id("com.android.application") version "9.3.1" apply false
    // START: FlutterFire Configuration
    // deps1: google-services 4.6.0 / crashlytics 3.0.8 are the current
    // releases (dl.google.com maven-metadata, 2026-12-17); both support AGP 9.
    id("com.google.gms.google-services") version("4.6.0") apply false
    id("com.google.firebase.crashlytics") version("3.0.8") apply false
    // END: FlutterFire Configuration
    // Declared (apply false) so KGP is on the classpath: Flutter's Gradle
    // plugin applies it to every module without it (gradle.properties has
    // `android.builtInKotlin=false`, written by Flutter 3.50's migrator), and
    // home_widget / receive_sharing_intent still apply it themselves — the
    // two plugins the build warns about.
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

include(":app")
