// E-9 (P2): a user can turn shake off, and can find out it exists.
// expectations.md E-9; PRD FR-11, FR-12.
//
// Threshold: off → 0 subscriptions within one frame and after a restart;
// on → 1. The hint is present for an eligible non-admin, and absent for an
// admin, on web, with the switch off, and with ring `off`.
//
// The real `ProfileScreen` under the real `ShakeHost`, which takes the
// device switch from `getIt` the way the app does, with the real
// `MotionSource` over a faked sensors_plus channel, so subscriptions are
// counted where the platform would see them. A restart is a new
// `ShakeSettings` loaded after SharedPreferences' cached instance is
// dropped, so it reads what reached the platform store, not a cache.
import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:palateful/core/services/api_client.dart';
import 'package:palateful/core/services/auth_service.dart';
import 'package:palateful/core/services/error_reporter.dart';
import 'package:palateful/core/services/perf_flags_service.dart';
import 'package:palateful/core/shake/shake_host.dart';
import 'package:palateful/core/shake/shake_settings.dart';
import 'package:palateful/features/profile/profile_screen.dart';
import 'package:palateful/features/profile/services/profile_service.dart';
import 'package:palateful/providers/theme_mode_provider.dart'
    show
        FontStyle,
        FontStyleNotifier,
        ThemeModeNotifier,
        fontStyleProvider,
        themeModeProvider;
import 'package:shared_preferences/shared_preferences.dart';

// FR-11 and FR-12 copy, written out rather than imported: a test that reads
// the subject's own constant agrees with it whatever it says.
const _switchLabel = 'Shake to report';
const _plainSubtitle = 'Tell us what to build or fix';
const _hint = 'Tell us what to build or fix — or shake your phone on any screen';
const _prefsKey = 'shake_report_enabled';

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

// ---------------------------------------------------------------------------
// Profile under the host.
// ---------------------------------------------------------------------------

class _FakeApiClient extends ApiClient {
  @override
  Future<Response> getMe() async => Response(
        requestOptions: RequestOptions(path: ''),
        statusCode: 200,
        data: {
          'id': 'user-1',
          'email': 'test@example.com',
          'name': 'Test User',
          'username': 'testuser',
          'picture': null,
          'has_completed_onboarding': true,
          'default_recipe_book_id': null,
          'created_at': '2026-01-01T00:00:00Z', // age-independent — Profile renders it only as an absolute "Member since <Month Year>"
          'username_changed_at': null,
          'pending_invitation_count': 0,
        },
      );
}

class _Rig {
  _Rig(this.tester, this.motion, this.ring);
  final WidgetTester tester;
  final _Motion motion;
  final ValueNotifier<ShakeRing> ring;
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  final navigatorKey = GlobalKey<NavigatorState>();

  ShakeSettings get settings => GetIt.instance<ShakeSettings>();

  bool shows(String text) => find.text(text).evaluate().isNotEmpty;
  int get prompts => find.text(ShakeHost.promptText).evaluate().length;
  Finder get switchRow => find.widgetWithText(SwitchListTile, _switchLabel);
  bool get switchShowsOn => tester.widget<SwitchListTile>(switchRow).value;

  /// Taps the row, then exactly one frame.
  Future<void> tapSwitch() async {
    await tester.ensureVisible(switchRow);
    await tester.tap(switchRow);
    await tester.pump();
  }

  Future<void> shake() async {
    await motion.shake(tester);
    await tester.pump(const Duration(milliseconds: 500));
  }
}

/// Registers a fresh switch in `getIt`, read from the device the way `main`
/// does before the first frame.
Future<ShakeSettings> _loadSwitch() async {
  final settings = ShakeSettings();
  await settings.load();
  final gi = GetIt.instance;
  if (gi.isRegistered<ShakeSettings>()) gi.unregister<ShakeSettings>();
  gi.registerSingleton<ShakeSettings>(settings);
  return settings;
}

Future<_Rig> _pumpProfile(
  WidgetTester tester, {
  bool isAdmin = false,
  ShakeRing ring = ShakeRing.everyone,
  bool isWeb = false,
}) async {
  final motion = _Motion()..install(tester);
  final auth = GetIt.instance<AuthService>()
    ..setAccessToken('test-token')
    ..updateOnboardingState(hasCompletedOnboarding: true)
    ..updateAdminState(isAdmin);
  final rig = _Rig(tester, motion, ValueNotifier(ring));
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      themeModeProvider.overrideWith(() => ThemeModeNotifier(ThemeMode.light)),
      fontStyleProvider
          .overrideWith(() => FontStyleNotifier(FontStyle.classic)),
    ],
    child: MaterialApp(
      scaffoldMessengerKey: rig.messengerKey,
      navigatorKey: rig.navigatorKey,
      // No `settings:` — the host takes the switch from getIt, as in the app.
      builder: (context, child) => ShakeHost(
        messengerKey: rig.messengerKey,
        navigatorKey: rig.navigatorKey,
        location: () => '/profile',
        modalOnTop: () => false,
        auth: auth,
        ring: rig.ring,
        openFeedback: (context, route) async {},
        isWeb: isWeb,
        child: child!,
      ),
      home: const ProfileScreen(),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  expect(find.text('Send Feedback'), findsOneWidget,
      reason: 'control: Profile loaded past its skeleton');
  return rig;
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

Future<bool?> _stored() async =>
    (await SharedPreferences.getInstance()).getBool(_prefsKey);

/// A cold start's view of the device: SharedPreferences' cached instance is
/// dropped, so the next read comes from the platform store.
void _restart() => SharedPreferences.resetStatic();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final gi = GetIt.instance;
    await gi.reset();
    gi.registerSingleton<AuthService>(AuthService());
    gi.registerSingleton<ApiClient>(_FakeApiClient());
    gi.registerLazySingleton<ProfileService>(
        () => ProfileService(gi<ApiClient>()));
    gi.registerSingleton<ShakeSettings>(ShakeSettings());
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    ErrorReporter.testReportHook = null;
    ErrorReporter.testMirrorHook = null;
    await GetIt.instance.reset();
  });

  group('the switch is kept on the device (FR-11)', () {
    test('nothing stored reads as on', () async {
      final settings = ShakeSettings();
      await settings.load();
      expect(settings.value, isTrue);
    });

    test('off is written under shake_report_enabled and survives a restart',
        () async {
      await ShakeSettings().setEnabled(false);
      _restart();
      expect(await _stored(), isFalse);
      final afterRestart = ShakeSettings();
      await afterRestart.load();
      expect(afterRestart.value, isFalse);

      await afterRestart.setEnabled(true);
      _restart();
      final again = ShakeSettings();
      await again.load();
      expect(again.value, isTrue, reason: 'on again survives a restart too');
    });

    test('listeners hear the change before the write to the device', () async {
      final never = Completer<SharedPreferences>();
      final settings = ShakeSettings(preferences: () => never.future);
      final heard = <bool>[];
      settings.addListener(() => heard.add(settings.value));
      unawaited(settings.setEnabled(false));
      expect(heard, [false], reason: 'synchronous, so the host cancels at once');
      expect(settings.value, isFalse);
    });

    test('unreadable preferences: off for the session, reported pre-auth, '
        'and load returns', () async {
      final reports = <String?>[];
      final mirrored = <String?>[];
      ErrorReporter.testReportHook = (e, st,
              {area, operation, extras, fatal = false}) =>
          reports.add(operation);
      ErrorReporter.testMirrorHook = (area, operation) => mirrored.add(operation);
      final settings = ShakeSettings(
          preferences: () async => throw PlatformException(code: 'io'));
      await settings.load();
      expect(settings.value, isFalse);
      expect(reports, ['loadSwitch']);
      expect(mirrored, isEmpty, reason: 'boot runs before any session');
    });

    test('a failed write keeps the switch where the user put it, reported',
        () async {
      final reports = <String?>[];
      ErrorReporter.testReportHook = (e, st,
              {area, operation, extras, fatal = false}) =>
          reports.add(operation);
      final settings = ShakeSettings(
          preferences: () async => throw PlatformException(code: 'io'));
      await settings.setEnabled(false);
      expect(settings.value, isFalse);
      expect(reports, ['storeSwitch']);
    });
  });

  group('listening follows the switch (FR-8, FR-11)', () {
    testWidgets('on: one subscription. Off in Profile: none within one frame, '
        'stored. On again: one', (tester) async {
      final rig = await _pumpProfile(tester);
      expect(rig.motion.listens, 1);
      expect(rig.switchShowsOn, isTrue, reason: 'on by default');

      await rig.tapSwitch();
      expect(rig.motion.subscribed, isFalse,
          reason: 'off cancels within one frame');
      expect(rig.motion.cancels, 1);
      expect(rig.switchShowsOn, isFalse);
      expect(await _stored(), isFalse);
      await rig.shake();
      expect(rig.prompts, 0, reason: 'off: a shake shows nothing');

      await rig.tapSwitch();
      await tester.pump();
      expect(rig.motion.listens, 2, reason: 'on again subscribes again');
      expect(rig.motion.subscribed, isTrue);
      expect(await _stored(), isTrue);
      await rig.shake();
      expect(rig.prompts, 1, reason: 'control: on, a shake prompts');
      await _unmount(tester);
    });

    testWidgets('off, then a restart: no subscription at all', (tester) async {
      var rig = await _pumpProfile(tester);
      await rig.tapSwitch();
      await _unmount(tester);

      _restart();
      await _loadSwitch();
      rig = await _pumpProfile(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(rig.motion.listens, 0, reason: 'not even for the first frame');
      expect(rig.switchShowsOn, isFalse, reason: 'the row shows it off');
      await rig.shake();
      expect(rig.prompts, 0);
      await _unmount(tester);

      // Control: the same restart with the switch left on listens.
      SharedPreferences.setMockInitialValues({});
      await _loadSwitch();
      rig = await _pumpProfile(tester);
      expect(rig.motion.listens, 1);
      await _unmount(tester);
    });
  });

  group('the row exists only where shake can (FR-1, FR-11)', () {
    testWidgets('iOS and Android show it', (tester) async {
      final rig = await _pumpProfile(tester);
      expect(rig.switchRow, findsOneWidget);
      await _unmount(tester);
    }, variant: const TargetPlatformVariant(
        {TargetPlatform.iOS, TargetPlatform.android}));

    testWidgets('desktop does not', (tester) async {
      final rig = await _pumpProfile(tester);
      expect(rig.switchRow, findsNothing);
      expect(rig.motion.listens, 0);
      await _unmount(tester);
    }, variant: const TargetPlatformVariant(
        {TargetPlatform.macOS, TargetPlatform.windows, TargetPlatform.linux}));

    testWidgets('web does not, whatever OS the browser reports', (tester) async {
      final rig = await _pumpProfile(tester, isWeb: true);
      expect(rig.switchRow, findsNothing);
      await _unmount(tester);
    }, variant: const TargetPlatformVariant(
        {TargetPlatform.iOS, TargetPlatform.android}));

    testWidgets('a Profile with no host above it shows no row and no hint',
        (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          themeModeProvider
              .overrideWith(() => ThemeModeNotifier(ThemeMode.light)),
          fontStyleProvider
              .overrideWith(() => FontStyleNotifier(FontStyle.classic)),
        ],
        child: const MaterialApp(home: ProfileScreen()),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(_plainSubtitle), findsOneWidget);
      expect(find.text(_switchLabel), findsNothing);
      await _unmount(tester);
    });
  });

  group('the Send Feedback hint (FR-12)', () {
    testWidgets('an eligible non-admin sees it', (tester) async {
      final rig = await _pumpProfile(tester);
      expect(rig.shows(_hint), isTrue);
      expect(rig.shows(_plainSubtitle), isFalse);
      await _unmount(tester);
    }, variant: const TargetPlatformVariant(
        {TargetPlatform.iOS, TargetPlatform.android}));

    testWidgets('an admin does not, though shake is eligible for them',
        (tester) async {
      final rig = await _pumpProfile(tester, isAdmin: true);
      expect(rig.motion.listens, 1, reason: 'control: the admin is eligible');
      expect(rig.shows(_hint), isFalse);
      expect(rig.shows(_plainSubtitle), isTrue);
      await _unmount(tester);
    });

    testWidgets('not on web', (tester) async {
      final rig = await _pumpProfile(tester, isWeb: true);
      expect(rig.shows(_hint), isFalse);
      expect(rig.shows(_plainSubtitle), isTrue);
      await _unmount(tester);
    });

    testWidgets('not with the switch off, and it follows the switch',
        (tester) async {
      final rig = await _pumpProfile(tester);
      expect(rig.shows(_hint), isTrue, reason: 'control');
      await rig.tapSwitch();
      expect(rig.shows(_hint), isFalse);
      expect(rig.shows(_plainSubtitle), isTrue);
      await rig.tapSwitch();
      await tester.pump();
      expect(rig.shows(_hint), isTrue);
      await _unmount(tester);
    });

    testWidgets('not with ring off, nor admins for a non-admin; it follows '
        'the ring', (tester) async {
      final rig = await _pumpProfile(tester, ring: ShakeRing.off);
      expect(rig.shows(_hint), isFalse);
      expect(rig.shows(_plainSubtitle), isTrue);
      expect(rig.switchRow, findsOneWidget,
          reason: 'FR-11: the row follows the platform, not the ring');
      rig.ring.value = ShakeRing.admins;
      await tester.pump();
      expect(rig.shows(_hint), isFalse);
      rig.ring.value = ShakeRing.everyone;
      await tester.pump();
      expect(rig.shows(_hint), isTrue);
      await _unmount(tester);
    });

    testWidgets('steady while the app is inactive (Notification Center over '
        'Profile), though listening stops', (tester) async {
      final rig = await _pumpProfile(tester);
      expect(rig.shows(_hint), isTrue, reason: 'control');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(rig.motion.subscribed, isFalse, reason: 'control: not resumed');
      expect(rig.shows(_hint), isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(rig.motion.subscribed, isTrue);
      expect(rig.shows(_hint), isTrue);
      await _unmount(tester);
    });

    testWidgets('not once shake is muted for the session (FR-4)',
        (tester) async {
      final rig = await _pumpProfile(tester);
      for (var i = 0; i < 2; i++) {
        await rig.shake();
        expect(rig.prompts, 1, reason: 'prompt ${i + 1}');
        await rig.motion.still(tester, const Duration(seconds: 5));
      }
      expect(rig.motion.subscribed, isFalse, reason: 'control: muted');
      expect(rig.shows(_hint), isFalse);
      expect(rig.switchShowsOn, isTrue,
          reason: 'the mute is the session, not the switch');
      await _unmount(tester);
    });
  });
}
