import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/core/services/crashlytics_smoke.dart';
import 'package:palateful/core/services/error_reporter.dart';

/// deps1: the admin dashboard's "Crashlytics test event" is the TestFlight
/// proof that Crashlytics initialised. Pin what it records, so the console
/// search instructions in the PR checklist stay true.
void main() {
  late List<Map<String, Object?>> captured;
  late List<String?> mirrored;

  setUp(() {
    captured = [];
    mirrored = [];
    ErrorReporter.testReportHook =
        (error, stack, {area, operation, extras, fatal = false}) {
      captured.add({
        'error': error,
        'stack': stack,
        'area': area,
        'operation': operation,
        'extras': extras,
        'fatal': fatal,
      });
    };
    ErrorReporter.testMirrorHook = (area, operation) => mirrored.add(operation);
  });

  tearDown(() {
    ErrorReporter.testReportHook = null;
    ErrorReporter.testMirrorHook = null;
  });

  test('records one non-fatal CrashlyticsSmokeTestEvent with a UTC marker '
      'under area diag / operation crashlyticsSmokeTest, and mirrors it', () {
    final now = DateTime.utc(2026, 12, 17, 15, 4, 5);

    final marker = recordCrashlyticsSmokeTest(now: now);

    expect(marker, 'crashlytics_smoke_2026-12-17T15:04:05.000Z');
    expect(captured, hasLength(1));
    final c = captured.single;
    expect(c['error'], isA<CrashlyticsSmokeTestEvent>());
    expect((c['error'] as CrashlyticsSmokeTestEvent).marker, marker);
    expect(c['error'].toString(), 'CrashlyticsSmokeTestEvent($marker)');
    expect(c['stack'], isNotNull);
    expect(c['area'], 'diag');
    expect(c['operation'], 'crashlyticsSmokeTest');
    expect((c['extras'] as Map)['marker'], marker);
    expect(c['fatal'], isFalse, reason: 'a smoke test must never be fatal');
    expect(mirrored, ['crashlyticsSmokeTest'],
        reason: 'the error_logs mirror is the second place to look');
  });

  test('a local time is normalised to UTC in the marker', () {
    final local = DateTime(2026, 12, 17, 8, 0, 0);
    final marker = recordCrashlyticsSmokeTest(now: local);
    expect(marker, 'crashlytics_smoke_${local.toUtc().toIso8601String()}');
    expect(marker, endsWith('Z'));
  });

  test('crashlyticsActive is false under flutter test (debug), so the tile '
      'tells the tester the console will stay empty', () {
    expect(ErrorReporter.crashlyticsActive, isFalse);
  });
}
