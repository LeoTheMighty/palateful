import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/core/config/environment.dart';

/// andbld1 / andph1 drift guard.
///
/// The Auth0.Android SDK's manifest (`com.auth0.android:auth0`, pulled in by
/// auth0_flutter) registers `RedirectActivity` with `host="${auth0Domain}"`
/// and `scheme="${auth0Scheme}"`. The app supplies
/// those through `manifestPlaceholders` in `android/app/build.gradle.kts`,
/// a Gradle file that cannot read Dart constants. If the two drift, the
/// Android build still succeeds but the Auth0 callback URL the SDK builds
/// from [Environment] no longer matches `RedirectActivity`'s intent filter,
/// so login never returns to the SDK. Nothing else would notice: no test
/// runs the native redirect.
void main() {
  late String gradle;

  setUpAll(() {
    // `flutter test` runs with the package root (app/) as cwd.
    gradle = File('android/app/build.gradle.kts').readAsStringSync();
  });

  String placeholder(String key) {
    final match = RegExp(
      'manifestPlaceholders\\["$key"\\]\\s*=\\s*"([^"]*)"',
    ).firstMatch(gradle);
    expect(match, isNotNull,
        reason: 'android/app/build.gradle.kts no longer sets '
            'manifestPlaceholders["$key"]; the manifest merger fails without it');
    return match!.group(1)!;
  }

  test('auth0Domain placeholder equals Environment.auth0Domain', () {
    expect(placeholder('auth0Domain'), Environment.auth0Domain);
  });

  test('auth0Scheme placeholder equals Environment.auth0Scheme', () {
    expect(placeholder('auth0Scheme'), Environment.auth0Scheme);
  });
}
