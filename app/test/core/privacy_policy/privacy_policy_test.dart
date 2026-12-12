import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/core/privacy_policy/privacy_policy.dart';

/// pvnote1 — the app's reading of the server's privacy-policy notice record,
/// the pure "show it now?" rule, and the version contract with the page.
void main() {
  group('PrivacyPolicyState.fromMe', () {
    test('parses the privacy_policy block of /v1/users/me', () {
      final state = PrivacyPolicyState.fromMe({
        'id': 'u',
        'privacy_policy': {
          'current_version': '1.1',
          'notified_version': '1.0',
          'notified_at': '2026-12-11T20:00:00Z',
          'needs_notice': true,
        },
      });
      expect(state, isNotNull);
      expect(state!.currentVersion, '1.1');
      expect(state.notifiedVersion, '1.0');
      expect(state.notifiedAt, DateTime.utc(2026, 12, 11, 20));
      expect(state.needsNotice, isTrue);
    });

    test('is null on a server that predates pvnote1 (no block)', () {
      expect(PrivacyPolicyState.fromMe({'id': 'u'}), isNull);
      expect(PrivacyPolicyState.fromMe(null), isNull);
      expect(PrivacyPolicyState.fromMe('nonsense'), isNull);
      expect(PrivacyPolicyState.fromWire(42), isNull);
    });

    test('an absent needs_notice is false, never true', () {
      final state = PrivacyPolicyState.fromJson({'current_version': '1.1'});
      expect(state.needsNotice, isFalse);
      expect(state.notifiedVersion, isNull);
      expect(state.notifiedAt, isNull);
    });
  });

  group('shouldShowPrivacyPolicyNotice', () {
    PrivacyPolicyState state({
      String current = kPrivacyPolicyVersion,
      bool needsNotice = true,
    }) =>
        PrivacyPolicyState(currentVersion: current, needsNotice: needsNotice);

    test('due: never told, versions match, no consent prompt pending', () {
      expect(
        shouldShowPrivacyPolicyNotice(
          state: state(),
          aiConsentNeedsPrompt: false,
        ),
        isTrue,
      );
    });

    test('unknown state (no /me yet, or an older server) is not due', () {
      expect(
        shouldShowPrivacyPolicyNotice(state: null, aiConsentNeedsPrompt: false),
        isFalse,
      );
    });

    test('the server saying "told" wins', () {
      expect(
        shouldShowPrivacyPolicyNotice(
          state: state(needsNotice: false),
          aiConsentNeedsPrompt: false,
        ),
        isFalse,
      );
    });

    test('consent goes first: a pending AI-consent prompt suppresses it', () {
      expect(
        shouldShowPrivacyPolicyNotice(
          state: state(),
          aiConsentNeedsPrompt: true,
        ),
        isFalse,
      );
    });

    test('a build describing a different version than the live page says '
        'nothing — its "what changed" copy would be about the wrong page', () {
      expect(
        shouldShowPrivacyPolicyNotice(
          state: state(current: '1.2'),
          aiConsentNeedsPrompt: false,
        ),
        isFalse,
      );
      // The same rule, read from the other side: this build is the one that
      // describes 1.2, so it is the one that tells them.
      expect(
        shouldShowPrivacyPolicyNotice(
          state: state(current: '1.2'),
          aiConsentNeedsPrompt: false,
          appVersion: '1.2',
        ),
        isTrue,
      );
    });
  });

  group('version contract', () {
    // `flutter test` runs with cwd = app/. The page is in app/web/ and the
    // server pin one level up. tools/privacy-policy-version-check.py is the
    // CI guard with its own negative control; this is the same rule where a
    // local `flutter test` run sees it. Each fails loudly if a file moves
    // rather than passing vacuously.
    test('kPrivacyPolicyVersion is the Version X.Y on app/web/privacy.html',
        () {
      final file = File('web/privacy.html');
      expect(file.existsSync(), isTrue, reason: 'privacy page moved');
      final html = file.readAsStringSync();
      final header = RegExp(r'·\s*Version\s+(\d+\.\d+)\s*<').firstMatch(html);
      expect(header, isNotNull, reason: 'no "· Version X.Y" header line');
      expect(kPrivacyPolicyVersion, header!.group(1));
      final footer = RegExp(r'Privacy Policy v(\d+\.\d+)').firstMatch(html);
      expect(footer, isNotNull, reason: 'no "Privacy Policy vX.Y" footer');
      expect(kPrivacyPolicyVersion, footer!.group(1));
    });

    test('kPrivacyPolicyVersion equals the server PRIVACY_POLICY_VERSION', () {
      final file = File('../libraries/utils/utils/models/user.py');
      expect(file.existsSync(), isTrue, reason: 'server model moved');
      final match = RegExp(r'^PRIVACY_POLICY_VERSION\s*=\s*"([^"]+)"',
              multiLine: true)
          .firstMatch(file.readAsStringSync());
      expect(match, isNotNull, reason: 'PRIVACY_POLICY_VERSION pin not found');
      expect(kPrivacyPolicyVersion, match!.group(1));
    });

    test('the mismatch code matches the ErrorCode enum', () {
      final src =
          File('../libraries/utils/utils/classes/error_code.py').readAsStringSync();
      expect(
        src,
        contains(
            'PRIVACY_POLICY_VERSION_MISMATCH = $kPrivacyPolicyVersionMismatchCode'),
      );
    });

    test('the link target is the public policy page', () {
      expect(kPrivacyPolicyUrl, 'https://palateful.app/privacy');
    });

    test('the "what changed" copy is one or two non-empty lines', () {
      expect(kPrivacyPolicyWhatChanged.length, inInclusiveRange(1, 2));
      for (final line in kPrivacyPolicyWhatChanged) {
        expect(line.trim(), isNotEmpty);
      }
    });
  });
}
