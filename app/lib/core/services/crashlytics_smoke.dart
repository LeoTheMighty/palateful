import 'error_reporter.dart';

/// The non-fatal the admin dashboard's "Crashlytics test event" tile
/// records, so a TestFlight build can prove Crashlytics initialised.
///
/// deps1 (2026-12-17): after the firebase_* majors the only evidence that
/// Crashlytics came up was a version line in the device console. A crash
/// is not something to ask a tester for, and nothing else in the app
/// records a non-fatal on demand. This does, with a type name and a
/// `marker` custom key that are easy to find in the Firebase console
/// (Crashlytics → Non-fatals, grouped under `CrashlyticsSmokeTestEvent`,
/// reason `crashlyticsSmokeTest`) and in `error_logs` (service=client,
/// error_type=CrashlyticsSmokeTestEvent) via the mirror.
///
/// Only the admin dashboard calls it, and the dashboard is behind
/// `isAdmin`, so ordinary users never see the tile.
class CrashlyticsSmokeTestEvent implements Exception {
  const CrashlyticsSmokeTestEvent(this.marker);

  /// `crashlytics_smoke_<utc ISO-8601>`; shown to the tester so they can
  /// match the console entry to the tap.
  final String marker;

  @override
  String toString() => 'CrashlyticsSmokeTestEvent($marker)';
}

/// Record one [CrashlyticsSmokeTestEvent] and return its marker.
///
/// Goes through [ErrorReporter.report] like every other non-fatal, so it
/// exercises the same path (custom keys, `recordError`, backend mirror)
/// a real error would.
String recordCrashlyticsSmokeTest({DateTime? now}) {
  final stamp = (now ?? DateTime.now()).toUtc().toIso8601String();
  final marker = 'crashlytics_smoke_$stamp';
  ErrorReporter.report(
    CrashlyticsSmokeTestEvent(marker),
    StackTrace.current,
    area: 'diag',
    operation: 'crashlyticsSmokeTest',
    extras: {'marker': marker},
  );
  return marker;
}
