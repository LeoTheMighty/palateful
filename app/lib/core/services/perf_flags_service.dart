import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'error_reporter.dart';
import 'request_dedup_interceptor.dart';

/// Who the server lets shake to report (PRD FR-10). A product rollout ring
/// carried on the perf flags endpoint; see [PerfFlagsService.shakeRing].
enum ShakeRing {
  off('off'),
  admins('admins'),
  everyone('everyone');

  const ShakeRing(this.wire);

  /// The value `GET /v1/flags/perf` sends and SharedPreferences stores.
  final String wire;

  /// `null` for anything that is not exactly one of the three values.
  static ShakeRing? parse(Object? value) {
    for (final ring in values) {
      if (ring.wire == value) return ring;
    }
    return null;
  }

  /// Whether this ring lets a user with this role shake.
  bool admits({required bool isAdmin}) => switch (this) {
        ShakeRing.off => false,
        ShakeRing.admins => isAdmin,
        ShakeRing.everyone => true,
      };
}

/// Client-latency kill-switch reader (cla-1c).
///
/// Hits `GET /v1/flags/perf` on boot, caches the answer in memory for
/// 5 minutes, and re-fetches periodically so operator flips on ECS env
/// vars propagate without a client rebuild.
///
/// **Fail-open by design.** If the initial fetch errors or exceeds
/// [fetchTimeout] (default 500 ms), we treat the pipeline as on at
/// sampling 1.0 — the backend is the final authority on rate-limit
/// and shedding, so the client must not silence itself just because a
/// boot-time request was slow. Every telemetry emitter (`cla-3`'s
/// `ClientLatencyIngest.enqueue`, the Dio `perf_timing` interceptor,
/// the `PerfNavigatorObserver`) calls [ingestEnabled] immediately
/// before enqueueing.
///
/// **Except the shake ring, which fails closed.** The same endpoint also
/// carries `shake_report`, a product rollout ring rather than a perf flag
/// (PRD FR-10, design § Rollout ring and switch). A product rollout must
/// not widen itself because a fetch failed, so [shakeRing] keeps the last
/// valid value it received, on the device, and before it has ever received
/// one it is [ShakeRing.admins].
class PerfFlagsService {
  PerfFlagsService(
    ApiClient apiClient, {
    Duration fetchTimeout = const Duration(milliseconds: 500),
    Duration refreshInterval = const Duration(minutes: 5),
  }) : this.withDio(
          apiClient.dio,
          fetchTimeout: fetchTimeout,
          refreshInterval: refreshInterval,
        );

  @visibleForTesting
  PerfFlagsService.withDio(
    this._dio, {
    Duration fetchTimeout = const Duration(milliseconds: 500),
    Duration refreshInterval = const Duration(minutes: 5),
    Future<SharedPreferences> Function()? preferences,
  })  : _fetchTimeout = fetchTimeout,
        _refreshInterval = refreshInterval,
        _preferences = preferences ?? SharedPreferences.getInstance;

  /// SharedPreferences key holding the last valid `shake_report` value.
  static const shakeRingPrefsKey = 'shake_report_ring';

  final Dio _dio;
  final Duration _fetchTimeout;
  final Duration _refreshInterval;
  final Future<SharedPreferences> Function() _preferences;

  bool _ingestEnabled = true;
  double _samplingRate = 1.0;
  Timer? _refreshTimer;

  final ValueNotifier<ShakeRing> _shakeRing = ValueNotifier(ShakeRing.admins);

  /// Set once a fetch has answered with a valid `shake_report`, so a stored
  /// value read later can never overwrite a fresh one.
  bool _shakeRingReceived = false;
  bool _storedShakeRingRead = false;

  /// What the device holds, as far as this session knows.
  ShakeRing? _storedShakeRing;

  /// Whether the ingest pipeline is live. Defaults to `true` until the
  /// first successful fetch completes — fail-open contract.
  bool get ingestEnabled => _ingestEnabled;

  /// Fraction of events to keep before batching. `1.0` = no sampling.
  double get samplingRate => _samplingRate;

  /// The shake-to-report ring (PRD FR-10), and a listenable that notifies
  /// when it changes. Fails closed: the last valid value the server sent,
  /// kept across launches, else [ShakeRing.admins]. An unknown string from
  /// the server is ignored, never widened.
  ValueListenable<ShakeRing> get shakeRing => _shakeRing;

  /// One-shot boot fetch + schedule the 5-minute refresh loop. The
  /// future resolves within [_fetchTimeout] (plus, on the first call, one
  /// SharedPreferences read) even if the endpoint stalls; on
  /// error/timeout we keep the default-on values and
  /// proceed. Safe to call before auth is resolved: the endpoint is
  /// unauthed.
  ///
  /// The first call also reads the stored shake ring, before it fetches,
  /// so a cold start that cannot reach the server uses the last answer.
  Future<void> initialize() async {
    await _readStoredShakeRing();
    await _fetch();
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(_refreshInterval, (_) => _fetch());
  }

  /// Stop the background refresh loop. Tests call this in `tearDown`
  /// so the pumped timer does not leak across cases.
  void dispose() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  Future<void> _fetch() async {
    try {
      // Never coalesced with another flags request. The fetch gives up
      // after [_fetchTimeout] and leaves its request running (up to the
      // client's 30 s receive timeout); deduplicated, the next refresh
      // would join that abandoned request and time out with it, and one
      // made within the micro-cache window would get the previous answer
      // back. A refresh exists to ask the server again.
      final response = await _dio
          .get<Map<String, dynamic>>(
            '/v1/flags/perf',
            options: Options(
                extra: {RequestDedupInterceptor.escapeHatchKey: true}),
          )
          .timeout(_fetchTimeout);
      final data = response.data;
      if (data == null) return;
      final enabled = data['ingest_enabled'];
      final rate = data['sampling_rate'];
      if (enabled is bool) {
        _ingestEnabled = enabled;
      }
      if (rate is num) {
        final parsed = rate.toDouble();
        if (parsed >= 0.0 && parsed <= 1.0) {
          _samplingRate = parsed;
        }
      }
      final ring = ShakeRing.parse(data['shake_report']);
      if (ring != null) {
        _shakeRingReceived = true;
        _shakeRing.value = ring;
        if (ring != _storedShakeRing) await _storeShakeRing(ring);
      }
    } on TimeoutException {
      // Fail-open: keep whatever we had (defaults on first call).
      if (kDebugMode) debugPrint('PerfFlagsService: fetch timed out');
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('PerfFlagsService: fetch failed (${e.type})');
      }
    } catch (e) {
      if (kDebugMode) debugPrint('PerfFlagsService: fetch error: $e');
    }
  }

  Future<void> _readStoredShakeRing() async {
    if (_storedShakeRingRead) return;
    _storedShakeRingRead = true;
    try {
      final stored = (await _preferences()).getString(shakeRingPrefsKey);
      final ring = ShakeRing.parse(stored);
      _storedShakeRing ??= ring;
      // A fetch that answered while the read was in flight wins.
      if (ring != null && !_shakeRingReceived) _shakeRing.value = ring;
    } catch (e, st) {
      // The ring stays at its fail-closed default; reported because a
      // device whose preferences cannot be read loses its rollout state.
      // Pre-auth: this runs at boot, before any session exists.
      ErrorReporter.reportPreAuth(e, st,
          area: 'perf_flags', operation: 'readShakeRing');
    }
  }

  Future<void> _storeShakeRing(ShakeRing ring) async {
    try {
      await (await _preferences()).setString(shakeRingPrefsKey, ring.wire);
      _storedShakeRing = ring;
    } catch (e, st) {
      // In memory the ring is already current; only the next cold start's
      // starting value is lost. Pre-auth: the flags fetch needs no session.
      ErrorReporter.reportPreAuth(e, st,
          area: 'perf_flags', operation: 'storeShakeRing');
    }
  }
}
