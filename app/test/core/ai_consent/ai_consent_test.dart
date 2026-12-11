import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/core/ai_consent/ai_consent.dart';

import '../../features/ai_consent/ai_consent_test_support.dart';

/// aicns2 — the app's reading of aicns1's wire contract.
void main() {
  group('AiConsentState.fromMe', () {
    test('parses the ai_consent block of /v1/users/me', () {
      final state = AiConsentState.fromMe({
        'id': 'u',
        'ai_consent': {
          'status': 'granted',
          'active': true,
          'version': '2026-12-11',
          'decided_at': '2026-12-11T20:00:00Z',
          'current_version': '2026-12-11',
          'needs_prompt': false,
        },
      });
      expect(state, isNotNull);
      expect(state!.status, AiConsentStatus.granted);
      expect(state.active, isTrue);
      expect(state.needsPrompt, isFalse);
      expect(state.version, '2026-12-11');
      expect(state.decidedAt, DateTime.utc(2026, 12, 11, 20));
    });

    test('is null on a server that predates aicns1 (no block)', () {
      expect(AiConsentState.fromMe({'id': 'u'}), isNull);
      expect(AiConsentState.fromMe(null), isNull);
      expect(AiConsentState.fromMe('nonsense'), isNull);
    });

    test('maps every wire status; unknown reads as not asked', () {
      expect(AiConsentStatus.fromWire('granted'), AiConsentStatus.granted);
      expect(AiConsentStatus.fromWire('declined'), AiConsentStatus.declined);
      expect(AiConsentStatus.fromWire('withdrawn'), AiConsentStatus.withdrawn);
      expect(AiConsentStatus.fromWire('not_asked'), AiConsentStatus.notAsked);
      expect(AiConsentStatus.fromWire(null), AiConsentStatus.notAsked);
      expect(AiConsentStatus.fromWire('surprise'), AiConsentStatus.notAsked);
    });

    test('absent flags are false, never true (no accidental consent)', () {
      final state = AiConsentState.fromJson({'status': 'granted'});
      expect(state.active, isFalse);
      expect(state.needsPrompt, isFalse);
    });
  });

  group('aiConsentErrorFrom', () {
    test('403 error_code 320 is AiConsentRequiredError with needs_prompt',
        () {
      final typed = aiConsentErrorFrom(consentRequired(needsPrompt: true));
      expect(typed, isA<AiConsentRequiredError>());
      expect((typed as AiConsentRequiredError).needsPrompt, isTrue);
      expect(typed.message, contains('Settings'));
      expect(isAiConsentRequired(consentRequired()), isTrue);
    });

    test('needs_prompt false is carried through', () {
      final typed = aiConsentErrorFrom(consentRequired(needsPrompt: false))
          as AiConsentRequiredError;
      expect(typed.needsPrompt, isFalse);
    });

    test('a missing needs_prompt reads as true (older server)', () {
      final typed = aiConsentErrorFrom(
        apiFailure(403, errorCode: kAiConsentRequiredCode),
      ) as AiConsentRequiredError;
      expect(typed.needsPrompt, isTrue,
          reason: 'the screen is the safe default, not a dead-end dialog');
    });

    test('the string form of the code is accepted', () {
      expect(
        aiConsentErrorFrom(
            apiFailure(403, errorCode: kAiConsentRequiredStringCode)),
        isA<AiConsentRequiredError>(),
      );
      expect(
        aiConsentErrorFrom(apiFailure(403, errorCode: '320')),
        isA<AiConsentRequiredError>(),
      );
    });

    test('409 error_code 321 is a version mismatch with current_version', () {
      final typed = aiConsentErrorFrom(apiFailure(
        409,
        errorCode: kAiConsentVersionMismatchCode,
        data: {'current_version': '2027-01-01'},
      ));
      expect(typed, isA<AiConsentVersionMismatchError>());
      expect((typed as AiConsentVersionMismatchError).currentVersion,
          '2027-01-01');
      expect(isAiConsentRequired(apiFailure(409, errorCode: 321)), isFalse);
    });

    test('other API errors, bodyless errors and non-Dio errors are null', () {
      expect(aiConsentErrorFrom(apiFailure(403, errorCode: 999)), isNull);
      expect(aiConsentErrorFrom(apiFailure(404, errorCode: 'NOT_FOUND')),
          isNull);
      expect(
        aiConsentErrorFrom(DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionTimeout,
        )),
        isNull,
      );
      expect(aiConsentErrorFrom(StateError('x')), isNull);
      expect(aiConsentErrorFrom(null), isNull);
      expect(isAiConsentRequired(Exception('boom')), isFalse);
    });

    test('a non-map body (HTML gateway page) is not a consent error', () {
      final req = RequestOptions(path: '/x');
      final err = DioException(
        requestOptions: req,
        response: Response(
            requestOptions: req, statusCode: 403, data: '<html>nope</html>'),
      );
      expect(aiConsentErrorFrom(err), isNull);
    });
  });

  group('disclosure version contract', () {
    test('kAiConsentDisclosureVersion equals the server AI_CONSENT_VERSION',
        () {
      // `flutter test` runs with cwd = app/. The server pin lives one level
      // up; a grant of any other version is a 409, so the two must move
      // together. Fails loudly if the file moves rather than passing
      // vacuously.
      final file = File('../libraries/utils/utils/models/user.py');
      expect(file.existsSync(), isTrue,
          reason: 'server model moved; update this path and the doc comment '
              'on kAiConsentDisclosureVersion');
      final match = RegExp(r'^AI_CONSENT_VERSION\s*=\s*"([^"]+)"',
              multiLine: true)
          .firstMatch(file.readAsStringSync());
      expect(match, isNotNull, reason: 'AI_CONSENT_VERSION pin not found');
      expect(kAiConsentDisclosureVersion, match!.group(1));
    });

    test('error code constants match the ErrorCode enum values', () {
      final file = File('../libraries/utils/utils/classes/error_code.py');
      final src = file.readAsStringSync();
      expect(src, contains('AI_CONSENT_REQUIRED = $kAiConsentRequiredCode'));
      expect(
        src,
        contains(
            'AI_CONSENT_VERSION_MISMATCH = $kAiConsentVersionMismatchCode'),
      );
    });
  });
}
