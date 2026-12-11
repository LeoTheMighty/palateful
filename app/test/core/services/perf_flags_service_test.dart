import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/core/services/error_reporter.dart';
import 'package:palateful/core/services/perf_flags_service.dart';
import 'package:palateful/core/services/request_dedup_interceptor.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stub HttpClientAdapter that returns whatever JSON the handler supplies,
/// or delays past the test's fetch-timeout to simulate a slow endpoint.
class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions) _handler;
  final List<String> calls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options.path);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Map<String, Object?> payload, {int statusCode = 200}) {
  final bytes = utf8.encode(jsonEncode(payload));
  return ResponseBody.fromBytes(
    bytes,
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

Dio _dioWith(_StubAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'https://test.example'));
  dio.httpClientAdapter = adapter;
  return dio;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('defaults default-on before first fetch completes', () {
    final adapter = _StubAdapter((_) async => _jsonBody({
          'ingest_enabled': false,
          'sampling_rate': 0.1,
        }));
    final service = PerfFlagsService.withDio(_dioWith(adapter));
    expect(service.ingestEnabled, isTrue);
    expect(service.samplingRate, 1.0);
    service.dispose();
  });

  test('initialize populates values from the endpoint', () async {
    final adapter = _StubAdapter((_) async => _jsonBody({
          'ingest_enabled': false,
          'sampling_rate': 0.25,
        }));
    final service = PerfFlagsService.withDio(_dioWith(adapter));
    await service.initialize();

    expect(adapter.calls, ['/v1/flags/perf']);
    expect(service.ingestEnabled, isFalse);
    expect(service.samplingRate, 0.25);
    service.dispose();
  });

  test('initialize swallows 500 errors and keeps default-on state', () async {
    final adapter = _StubAdapter((_) async => _jsonBody(
          {'error': 'boom'},
          statusCode: 500,
        ));
    final service = PerfFlagsService.withDio(_dioWith(adapter));
    await service.initialize();
    expect(service.ingestEnabled, isTrue);
    expect(service.samplingRate, 1.0);
    service.dispose();
  });

  test(
    'initialize times out past fetchTimeout without blocking boot',
    () async {
      final adapter = _StubAdapter((_) async {
        // Simulate an endpoint that never answers within the window.
        await Future<void>.delayed(const Duration(seconds: 5));
        return _jsonBody({'ingest_enabled': false, 'sampling_rate': 0.0});
      });
      final service = PerfFlagsService.withDio(
        _dioWith(adapter),
        fetchTimeout: const Duration(milliseconds: 50),
      );
      final stopwatch = Stopwatch()..start();
      await service.initialize();
      stopwatch.stop();
      expect(stopwatch.elapsed, lessThan(const Duration(milliseconds: 500)));
      expect(service.ingestEnabled, isTrue);
      expect(service.samplingRate, 1.0);
      service.dispose();
    },
  );

  test(
    'refresh loop re-fetches every refreshInterval and dispose stops it',
    () async {
      var hits = 0;
      final adapter = _StubAdapter((_) async {
        hits++;
        return _jsonBody({
          'ingest_enabled': hits.isEven,
          'sampling_rate': 1.0,
        });
      });
      final service = PerfFlagsService.withDio(
        _dioWith(adapter),
        refreshInterval: const Duration(milliseconds: 30),
      );
      await service.initialize();
      expect(hits, 1);

      // Let the periodic timer tick twice — 30ms × 2 = 60ms with slack.
      await Future<void>.delayed(const Duration(milliseconds: 110));
      expect(hits, greaterThanOrEqualTo(3));

      service.dispose();
      final stopped = hits;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(hits, stopped, reason: 'dispose cancels the refresh timer');
    },
  );

  test('malformed sampling_rate (out of range) is ignored', () async {
    final adapter = _StubAdapter((_) async => _jsonBody({
          'ingest_enabled': false,
          'sampling_rate': 2.5, // invalid
        }));
    final service = PerfFlagsService.withDio(_dioWith(adapter));
    await service.initialize();
    expect(service.ingestEnabled, isFalse);
    expect(service.samplingRate, 1.0, reason: 'clamped via ignore');
    service.dispose();
  });

  group('shake ring (shake-to-report FR-10) — fails closed', () {
    ResponseBody ring(Object? value) => _jsonBody({
          'ingest_enabled': true,
          'sampling_rate': 1.0,
          if (value != null) 'shake_report': value,
        });

    test('admins before any answer', () {
      final service =
          PerfFlagsService.withDio(_dioWith(_StubAdapter((_) async => ring(null))));
      expect(service.shakeRing.value, ShakeRing.admins);
      service.dispose();
    });

    test('takes each valid value, notifies on change only, and stores it',
        () async {
      var next = 'everyone';
      final service =
          PerfFlagsService.withDio(_dioWith(_StubAdapter((_) async => ring(next))));
      final seen = <ShakeRing>[];
      service.shakeRing.addListener(() => seen.add(service.shakeRing.value));

      await service.initialize();
      expect(service.shakeRing.value, ShakeRing.everyone);
      await service.initialize(); // same answer: no notification
      next = 'off';
      await service.initialize();
      expect(seen, [ShakeRing.everyone, ShakeRing.off]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PerfFlagsService.shakeRingPrefsKey), 'off');
      service.dispose();
    });

    test('an unknown value, a wrong type or a missing key keeps the last one',
        () async {
      Object? next = 'off';
      final service =
          PerfFlagsService.withDio(_dioWith(_StubAdapter((_) async => ring(next))));
      await service.initialize();
      for (final bad in <Object?>['everybody', 'EVERYONE', '', 1, true, null]) {
        next = bad;
        await service.initialize();
        expect(service.shakeRing.value, ShakeRing.off, reason: '$bad');
      }
      service.dispose();
    });

    test('a failed fetch never widens it', () async {
      final service = PerfFlagsService.withDio(_dioWith(
          _StubAdapter((_) async => _jsonBody({'error': 'boom'}, statusCode: 500))));
      await service.initialize();
      expect(service.shakeRing.value, ShakeRing.admins);
      service.dispose();
    });

    test('a cold start uses the stored value until the server answers',
        () async {
      SharedPreferences.setMockInitialValues(
          {PerfFlagsService.shakeRingPrefsKey: 'everyone'});
      final answer = Completer<ResponseBody>();
      final service = PerfFlagsService.withDio(
        _dioWith(_StubAdapter((_) => answer.future)),
        fetchTimeout: const Duration(seconds: 5),
      );
      final init = service.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(service.shakeRing.value, ShakeRing.everyone, reason: 'stored');
      answer.complete(ring('off'));
      await init;
      expect(service.shakeRing.value, ShakeRing.off, reason: 'the server wins');
      service.dispose();
    });

    test('a stored value never overwrites a fresher answer', () async {
      SharedPreferences.setMockInitialValues(
          {PerfFlagsService.shakeRingPrefsKey: 'everyone'});
      final slowRead = Completer<SharedPreferences>();
      var prefsCalls = 0;
      final service = PerfFlagsService.withDio(
        _dioWith(_StubAdapter((_) async => ring('off'))),
        // Only the first call (the stored-value read) is slow.
        preferences: () => ++prefsCalls == 1
            ? slowRead.future
            : SharedPreferences.getInstance(),
      );
      final first = service.initialize(); // stuck reading preferences
      await service.initialize(); // a concurrent call fetches 'off'
      expect(service.shakeRing.value, ShakeRing.off);
      final seen = <ShakeRing>[];
      service.shakeRing.addListener(() => seen.add(service.shakeRing.value));
      SharedPreferences.setMockInitialValues(
          {PerfFlagsService.shakeRingPrefsKey: 'everyone'});
      slowRead.complete(await SharedPreferences.getInstance());
      await first;
      expect(service.shakeRing.value, ShakeRing.off);
      expect(seen, isEmpty, reason: 'the late read changed nothing');
      service.dispose();
    });

    test('unreadable preferences: reported pre-auth, ring stays admins',
        () async {
      final reports = <String?>[];
      ErrorReporter.testReportHook =
          (e, st, {area, operation, extras, fatal = false}) => reports.add(operation);
      final mirrored = <String?>[];
      ErrorReporter.testMirrorHook = (area, operation) => mirrored.add(operation);
      try {
        final service = PerfFlagsService.withDio(
          _dioWith(_StubAdapter((_) async => _jsonBody({}, statusCode: 500))),
          preferences: () async => throw StateError('no prefs'),
        );
        await service.initialize();
        expect(service.shakeRing.value, ShakeRing.admins);
        expect(reports, ['readShakeRing']);
        expect(mirrored, isEmpty, reason: 'no session yet: Crashlytics only');
        service.dispose();
      } finally {
        ErrorReporter.testReportHook = null;
        ErrorReporter.testMirrorHook = null;
      }
    });

    test('a refresh asks the server again, even with a request still '
        'stalled or just answered (not deduplicated)', () async {
      var calls = 0;
      final stalled = Completer<ResponseBody>();
      final adapter = _StubAdapter((_) {
        calls++;
        if (calls == 1) return stalled.future; // the boot fetch hangs
        return Future.value(ring(calls == 2 ? 'off' : 'everyone'));
      });
      final dio = _dioWith(adapter)..interceptors.add(RequestDedupInterceptor());
      final service = PerfFlagsService.withDio(dio,
          fetchTimeout: const Duration(milliseconds: 50));
      await service.initialize(); // times out; its request keeps running
      expect(service.shakeRing.value, ShakeRing.admins);
      await service.initialize(); // must not join the stalled request
      expect(service.shakeRing.value, ShakeRing.off);
      await service.initialize(); // within the micro-cache window
      expect(service.shakeRing.value, ShakeRing.everyone);
      expect(calls, 3);
      stalled.complete(ring('admins'));
      service.dispose();
    });
  });
}
