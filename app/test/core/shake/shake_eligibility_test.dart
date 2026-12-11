// E-5 (P1): shake exists only where it can work. expectations.md E-5;
// PRD FR-1, FR-2 (plus FR-4's mute and FR-6's suppression, which decide
// when an eligible host stays quiet).
//
// Two halves. The rule itself, `shakeEligible`, for every platform. Then the
// real `ShakeHost` and the real `MotionSource` over a faked sensors_plus
// channel, counting subscriptions: the platform, lifecycle, sign-in and ring
// each turn the subscription on or off, and a sensor that errors turns it
// off for the session with one breadcrumb and no error report.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/core/services/auth_service.dart';
import 'package:palateful/core/services/error_reporter.dart';
import 'package:palateful/core/services/perf_flags_service.dart';
import 'package:palateful/core/shake/modal_route_tracker.dart';
import 'package:palateful/core/shake/motion_source.dart';
import 'package:palateful/core/shake/shake_host.dart';
import 'package:palateful/core/shake/shake_recognizer.dart';
import 'package:palateful/core/shake/shake_settings.dart';

bool _eligible({
  TargetPlatform platform = TargetPlatform.android,
  bool isWeb = false,
  bool isE2E = false,
  bool signedIn = true,
  bool onboarded = true,
  ShakeRing ring = ShakeRing.everyone,
  bool isAdmin = false,
  bool switchedOn = true,
  bool muted = false,
  bool motionAvailable = true,
  bool resumed = true,
}) =>
    shakeEligible(
      platform: platform,
      isWeb: isWeb,
      isE2E: isE2E,
      signedIn: signedIn,
      onboarded: onboarded,
      ring: ring,
      isAdmin: isAdmin,
      switchedOn: switchedOn,
      muted: muted,
      motionAvailable: motionAvailable,
      resumed: resumed,
    );

// ---------------------------------------------------------------------------
// sensors_plus's user-accelerometer channel, faked.
// ---------------------------------------------------------------------------

const _userAccel = EventChannel('dev.fluttercommunity.plus/sensors/user_accel');
const _sensorMethod = MethodChannel('dev.fluttercommunity.plus/sensors/method');
const _g = 9.80665;

class _Motion {
  MockStreamHandlerEventSink? _sink;
  int listens = 0;
  int cancels = 0;
  int _tUs = DateTime.utc(2026, 12, 11).microsecondsSinceEpoch;

  bool get subscribed => _sink != null;

  void install(WidgetTester tester) {
    final m = tester.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(_sensorMethod, (call) async => null);
    m.setMockStreamHandler(
      _userAccel,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          listens++;
          _sink = sink;
        },
        onCancel: (_) {
          cancels++;
          _sink = null;
        },
      ),
    );
  }

  void error() => _sink?.error(code: 'NO_SENSOR', message: 'no accelerometer');


  /// One sample per 20 ms of test time, as the plugin's game interval does.
  Future<void> play(WidgetTester tester, List<double> xs) async {
    for (final x in xs) {
      _tUs += 20000;
      _sink?.success(<double>[x, 0, 0, _tUs.toDouble()]);
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// Six alternating 2.5 g peaks, 160 ms apart: E-1's deliberate shake.
  Future<void> shake(WidgetTester tester) => play(tester, [
        for (var ms = 0; ms < 960; ms += 20) 2.5 * _g * math.sin(math.pi * ms / 160),
      ]);

  Future<void> still(WidgetTester tester, Duration d) =>
      play(tester, List.filled(d.inMilliseconds ~/ 20, 0.0));
}

class _EndingMotionSource extends MotionSource {
  int listens = 0;

  @override
  Stream<MotionSample> samples() {
    listens++;
    return const Stream<MotionSample>.empty();
  }
}

// ---------------------------------------------------------------------------
// The host in a minimal app.
// ---------------------------------------------------------------------------

class _Rig {
  _Rig(this.tester, this.motion, this.auth, this.ring);
  final WidgetTester tester;
  final _Motion motion;
  final AuthService auth;
  final ValueNotifier<ShakeRing> ring;
  final opened = <String>[];

  /// What `openFeedback` returns; completes when the "sheet" closes.
  Completer<void> sheet = Completer<void>()..complete();
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  final navigatorKey = GlobalKey<NavigatorState>();
  final tracker = ModalRouteTracker();

  int get prompts => find.text(ShakeHost.promptText).evaluate().length;

  /// A shake, then time for the prompt to animate in.
  Future<void> shake() async {
    await motion.shake(tester);
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Past the recognizer's 3 s cooldown, still samples flowing.
  Future<void> cooldown() => motion.still(tester, const Duration(milliseconds: 3500));

  Future<void> lifecycle(AppLifecycleState s) async {
    tester.binding.handleAppLifecycleStateChanged(s);
    await tester.pump();
  }
}

Future<_Rig> _pumpHost(
  WidgetTester tester, {
  bool isWeb = false,
  bool isE2E = false,
  ShakeRing ring = ShakeRing.everyone,
  bool isAdmin = false,
  MotionSource? motionSource,
}) async {
  final motion = _Motion()..install(tester);
  final auth = AuthService()
    ..setAccessToken('test-token')
    ..updateOnboardingState(hasCompletedOnboarding: true)
    ..updateAdminState(isAdmin);
  final rig = _Rig(tester, motion, auth, ValueNotifier(ring));
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpWidget(MaterialApp(
    scaffoldMessengerKey: rig.messengerKey,
    navigatorKey: rig.navigatorKey,
    navigatorObservers: [rig.tracker.observer()],
    builder: (context, child) => ShakeHost(
      messengerKey: rig.messengerKey,
      navigatorKey: rig.navigatorKey,
      location: () => '/here',
      modalOnTop: () => rig.tracker.modalOnTop,
      auth: auth,
      ring: rig.ring,
      settings: ShakeSettings(),
      motion: motionSource ?? MotionSource(),
      openFeedback: (context, route) {
        rig.opened.add(route);
        return rig.sheet.future;
      },
      isWeb: isWeb,
      isE2E: isE2E,
      child: child!,
    ),
    home: const Scaffold(body: Center(child: Text('home'))),
  ));
  await tester.pump();
  return rig;
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the rule (FR-8)', () {
    test('iOS and Android are eligible', () {
      expect(_eligible(platform: TargetPlatform.iOS), isTrue);
      expect(_eligible(platform: TargetPlatform.android), isTrue);
    });

    test('web never is, whatever OS the browser reports', () {
      for (final p in TargetPlatform.values) {
        expect(_eligible(isWeb: true, platform: p), isFalse, reason: '$p');
      }
    });

    test('an E2E build never is', () {
      expect(_eligible(isE2E: true, platform: TargetPlatform.iOS), isFalse);
      expect(_eligible(isE2E: true, platform: TargetPlatform.android), isFalse);
    });

    test('desktop and fuchsia never are', () {
      for (final p in [
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.fuchsia,
      ]) {
        expect(_eligible(platform: p), isFalse, reason: '$p');
      }
    });

    test(
        'signed out, not onboarded, switched off, muted, no motion or not '
        'resumed is not', () {
      expect(_eligible(signedIn: false), isFalse);
      expect(_eligible(onboarded: false), isFalse);
      expect(_eligible(switchedOn: false), isFalse);
      expect(_eligible(muted: true), isFalse);
      expect(_eligible(motionAvailable: false), isFalse);
      expect(_eligible(resumed: false), isFalse);
    });

    test('the ring decides who: off nobody, admins admins, everyone all', () {
      for (final admin in [true, false]) {
        expect(_eligible(ring: ShakeRing.off, isAdmin: admin), isFalse);
        expect(_eligible(ring: ShakeRing.everyone, isAdmin: admin), isTrue);
        expect(_eligible(ring: ShakeRing.admins, isAdmin: admin), admin);
      }
    });
  });

  group('the host subscribes only where shake can work (FR-1, FR-2)', () {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets('$platform: one subscription, and a shake prompts',
          (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          final rig = await _pumpHost(tester);
          expect(rig.motion.listens, 1);
          await rig.shake();
          expect(rig.prompts, 1);
          await _unmount(tester);
          expect(rig.motion.cancels, 1, reason: 'unmounting cancels');
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }

    testWidgets('web: no subscription, even where the browser reads as Android',
        (tester) async {
      final rig = await _pumpHost(tester, isWeb: true);
      await tester.pump(const Duration(seconds: 1));
      expect(rig.motion.listens, 0);
      await _unmount(tester);
    });

    testWidgets('an E2E build: no subscription', (tester) async {
      final rig = await _pumpHost(tester, isE2E: true);
      await tester.pump(const Duration(seconds: 1));
      expect(rig.motion.listens, 0);
      await _unmount(tester);
    });

    testWidgets('macOS: no subscription', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        final rig = await _pumpHost(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(rig.motion.listens, 0);
        await _unmount(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets(
        'a sensor that errors on its first event: cancelled, silent for the '
        'session, one breadcrumb, no error report', (tester) async {
      final logs = <String>[];
      final reports = <Object>[];
      ErrorReporter.testLogHook = logs.add;
      ErrorReporter.testReportHook =
          (e, st, {area, operation, extras, fatal = false}) => reports.add(e);
      try {
        final rig = await _pumpHost(tester);
        expect(rig.motion.listens, 1);

        rig.motion.error();
        await tester.pump();
        expect(rig.motion.subscribed, isFalse, reason: 'the error cancels');
        expect(rig.motion.cancels, 1);

        // Every input that would resubscribe a healthy sensor.
        await rig.lifecycle(AppLifecycleState.paused);
        await rig.lifecycle(AppLifecycleState.resumed);
        rig.ring.value = ShakeRing.off;
        rig.ring.value = ShakeRing.everyone;
        rig.auth.updateAdminState(true);
        await tester.pump(const Duration(seconds: 1));
        expect(rig.motion.listens, 1, reason: 'motion stays off for the session');
        expect(rig.prompts, 0);

        expect(logs.where((l) => l.startsWith('shake.motion_unavailable')),
            hasLength(1));
        expect(reports, isEmpty);
        await _unmount(tester);
      } finally {
        ErrorReporter.testLogHook = null;
        ErrorReporter.testReportHook = null;
      }
    });

    testWidgets('a stream that ends on its own is not asked for again',
        (tester) async {
      // A source whose stream just ends, sensor still "available": the
      // platform closing the stream without an error. (Driven without the
      // faked channel: its endOfStream leaves flutter_test's teardown hung.)
      final source = _EndingMotionSource();
      await _pumpHost(tester, motionSource: source);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(source.listens, 1, reason: 'no resubscribe loop');
      await _unmount(tester);
    });

    testWidgets('pause cancels; resume subscribes again', (tester) async {
      final rig = await _pumpHost(tester);
      expect(rig.motion.listens, 1);
      await rig.lifecycle(AppLifecycleState.inactive);
      await rig.lifecycle(AppLifecycleState.hidden);
      await rig.lifecycle(AppLifecycleState.paused);
      expect(rig.motion.cancels, 1);
      expect(rig.motion.subscribed, isFalse);
      await rig.lifecycle(AppLifecycleState.hidden);
      await rig.lifecycle(AppLifecycleState.inactive);
      await rig.lifecycle(AppLifecycleState.resumed);
      expect(rig.motion.listens, 2);
      await rig.shake();
      expect(rig.prompts, 1, reason: 'the new subscription recognizes');
      await _unmount(tester);
    });

    testWidgets('sign-out cancels; signing back in subscribes', (tester) async {
      final rig = await _pumpHost(tester);
      rig.auth.setAccessToken('');
      await tester.pump();
      expect(rig.motion.cancels, 1);
      rig.auth.setAccessToken('test-token');
      await tester.pump();
      expect(rig.motion.listens, 2);
      await _unmount(tester);
    });

    testWidgets('the ring turns the subscription off and on', (tester) async {
      final rig = await _pumpHost(tester, ring: ShakeRing.admins);
      expect(rig.motion.listens, 0, reason: 'ring admins, not an admin');
      rig.ring.value = ShakeRing.everyone;
      await tester.pump();
      expect(rig.motion.listens, 1);
      rig.ring.value = ShakeRing.off;
      await tester.pump();
      expect(rig.motion.cancels, 1);
      rig.auth.updateAdminState(true);
      rig.ring.value = ShakeRing.admins;
      await tester.pump();
      expect(rig.motion.listens, 2, reason: 'ring admins, now an admin');
      await _unmount(tester);
    });
  });

  group('when an eligible host stays quiet', () {
    testWidgets('two ignored prompts in a row mute shake for the session (FR-4)',
        (tester) async {
      final rig = await _pumpHost(tester);
      for (var i = 0; i < 2; i++) {
        await rig.shake();
        expect(rig.prompts, 1, reason: 'prompt ${i + 1}');
        await rig.motion.still(tester, const Duration(seconds: 5));
        expect(rig.prompts, 0, reason: 'prompt ${i + 1} faded');
      }
      expect(rig.motion.cancels, 1, reason: 'muted: the subscription ends');
      await rig.lifecycle(AppLifecycleState.paused);
      await rig.lifecycle(AppLifecycleState.resumed);
      await tester.pump();
      expect(rig.motion.listens, 1, reason: 'muted until the next cold start');
      await _unmount(tester);
    });

    testWidgets('a tapped prompt resets the count', (tester) async {
      final rig = await _pumpHost(tester);
      await rig.shake();
      await rig.motion.still(tester, const Duration(seconds: 5)); // ignored
      await rig.shake();
      await tester.tap(find.text(ShakeHost.promptAction));
      await tester.pump(const Duration(milliseconds: 600));
      expect(rig.opened, ['/here'], reason: 'Report opens feedback for this route');
      await rig.cooldown();
      await rig.shake();
      await rig.motion.still(tester, const Duration(seconds: 5)); // ignored
      expect(rig.motion.subscribed, isTrue, reason: 'one ignored since the tap');
      await rig.shake();
      expect(rig.prompts, 1);
      await _unmount(tester);
    });

    testWidgets('while the sheet is opening or open, a shake adds nothing',
        (tester) async {
      final rig = await _pumpHost(tester);
      rig.sheet = Completer<void>(); // the sheet stays open
      await rig.shake();
      await tester.tap(find.text(ShakeHost.promptAction));
      await tester.pump(const Duration(milliseconds: 600));
      expect(rig.opened, hasLength(1));
      await rig.cooldown();
      await rig.shake();
      expect(rig.prompts, 0);
      rig.sheet.complete();
      await tester.pump();
      await rig.cooldown();
      await rig.shake();
      expect(rig.prompts, 1, reason: 'closed: shake prompts again');
      await _unmount(tester);
    });

    testWidgets('a swiped-away prompt counts as ignored', (tester) async {
      final rig = await _pumpHost(tester);
      for (var i = 0; i < 2; i++) {
        await rig.shake();
        expect(rig.prompts, 1);
        await tester.fling(find.byType(SnackBar), const Offset(0, 300), 1000);
        await tester.pump(const Duration(seconds: 1));
        expect(rig.prompts, 0);
        await rig.cooldown();
      }
      expect(rig.motion.subscribed, isFalse, reason: 'muted');
      await _unmount(tester);
    });

    testWidgets("a prompt replaced by another snackbar is not the user's answer",
        (tester) async {
      final rig = await _pumpHost(tester);
      for (var i = 0; i < 2; i++) {
        await rig.shake();
        expect(rig.prompts, 1);
        rig.messengerKey.currentState!.removeCurrentSnackBar();
        await tester.pump(const Duration(milliseconds: 300));
        await rig.cooldown();
      }
      expect(rig.motion.subscribed, isTrue, reason: 'removed is not ignored');
      await _unmount(tester);
    });

    testWidgets('another snackbar on screen: the shake shows nothing, later '
        'neither', (tester) async {
      final rig = await _pumpHost(tester);
      rig.messengerKey.currentState!.showSnackBar(
          const SnackBar(content: Text('Recipe saved'), duration: Duration(seconds: 4)));
      await tester.pump(const Duration(milliseconds: 300));
      await rig.shake();
      expect(rig.prompts, 0);
      await rig.motion.still(tester, const Duration(seconds: 5));
      expect(find.text('Recipe saved'), findsNothing);
      expect(rig.prompts, 0, reason: 'the shake was dropped, not queued');
      await rig.shake();
      expect(rig.prompts, 1, reason: 'with the snackbar gone, a shake prompts');
      await _unmount(tester);
    });

    testWidgets('a dialog on top: nothing; once closed, a shake prompts',
        (tester) async {
      final rig = await _pumpHost(tester);
      unawaited(showDialog<void>(
          context: rig.navigatorKey.currentContext!,
          builder: (_) => const AlertDialog(content: Text('Sure?'))));
      await tester.pump(const Duration(milliseconds: 400));
      await rig.shake();
      expect(rig.prompts, 0);
      rig.navigatorKey.currentState!.pop();
      await tester.pump(const Duration(milliseconds: 400));
      await rig.cooldown();
      await rig.shake();
      expect(rig.prompts, 1);
      await _unmount(tester);
    });

    testWidgets('the prompt keeps up while accessible navigation is on (FR-5)',
        (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      try {
        final rig = await _pumpHost(tester);
        await rig.shake();
        expect(rig.prompts, 1);
        await rig.motion.still(tester, const Duration(seconds: 6));
        expect(rig.prompts, 1, reason: 'a screen-reader user dismisses it');
        await _unmount(tester);
      } finally {
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      }
    });
  });
}
