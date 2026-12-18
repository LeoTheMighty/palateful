import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:palateful/core/ai_consent/ai_consent.dart';
import 'package:palateful/core/privacy_policy/privacy_policy.dart';
import 'package:palateful/core/router/app_router.dart';
import 'package:palateful/features/ai_consent/ai_consent_screen.dart';
import 'package:palateful/features/privacy_policy/privacy_policy_notice.dart';

import '../ai_consent/ai_consent_test_support.dart';

/// pvnote1 — an existing user is told about a policy change exactly once.
///
/// Driven end to end through the pieces the app uses: `main.dart`'s `/me`
/// read into `AuthService`, the real `resolveAuthRedirect` (so the AI-consent
/// rule is the real one), the real `/ai-consent` route and screen, the real
/// `PrivacyPolicyNoticeHost`, and a fake server that applies the server's
/// transitions for both records. A "cold start" is a fresh `AuthService` +
/// router booted from what the server holds, which is what the device does:
/// nothing survives locally.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeConsentServer server;
  late RecordingApiClient api;
  late StubAuthService auth;
  late List<Uri> opened;

  setUp(() {
    resetRouter();
    server = FakeConsentServer()
      ..status = 'declined' // consent answered, so only the notice is in play
      ..version = kAiConsentDisclosureVersion
      ..privacyNotifiedVersion = null; // never told: a pre-pvnote1 account
    api = RecordingApiClient(server: server);
    auth = StubAuthService();
    opened = [];
    registerFakes(api: api, auth: auth);
  });
  tearDown(() {
    unregisterFakes();
    resetRouter();
  });

  /// What `main.dart` does on boot: read `/me`, store both records.
  Future<void> bootAuth() async {
    final me = await api.getMe();
    auth.updateAiConsentState(AiConsentState.fromMe(me.data));
    auth.updatePrivacyPolicyState(PrivacyPolicyState.fromMe(me.data));
  }

  /// Home as the shell mounts it: the notice host around the content.
  Widget home() => PrivacyPolicyNoticeHost(
        authService: auth,
        apiClient: api,
        openPolicy: (uri) async => opened.add(uri),
        child: stubPage('HOME'),
      );

  /// The app's router shape: `refreshListenable` is AuthService and the
  /// redirect is `resolveAuthRedirect` fed from it.
  GoRouter router({String initialLocation = '/'}) => GoRouter(
        initialLocation: initialLocation,
        refreshListenable: auth,
        redirect: (context, state) => resolveAuthRedirect(
          location: state.matchedLocation,
          fullUri: state.uri.toString(),
          isAuthenticated: auth.isAuthenticated,
          hasCompletedOnboarding: auth.hasCompletedOnboarding,
          isAdmin: false,
          aiConsentNeedsPrompt: auth.aiConsentNeedsPrompt,
        ),
        routes: [
          GoRoute(path: '/', builder: (_, _) => home()),
          GoRoute(
            path: '/search',
            builder: (_, _) => PrivacyPolicyNoticeHost(
              authService: auth,
              apiClient: api,
              openPolicy: (uri) async => opened.add(uri),
              child: stubPage('SEARCH'),
            ),
          ),
          GoRoute(
            path: '/ai-consent',
            builder: (_, state) => aiConsentScreenFromRouteState(state),
          ),
        ],
      );

  Future<GoRouter> coldStart(WidgetTester tester,
      {String initialLocation = '/', bool readMe = true}) async {
    resetRouter();
    auth = StubAuthService();
    registerFakes(api: api, auth: auth);
    if (readMe) await bootAuth();
    final r = router(initialLocation: initialLocation);
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: r)),
    );
    await settle(tester);
    return r;
  }

  final notice = find.byKey(const Key('privacy-policy-notice'));
  final dismiss = find.byKey(const Key('privacy-notice-dismiss'));
  final read = find.byKey(const Key('privacy-notice-read'));
  final consent = find.byType(AiConsentScreen);

  testWidgets('the notice says what the policy promises it says',
      (tester) async {
    await coldStart(tester);
    expect(notice, findsOneWidget);
    expect(find.text(kPrivacyPolicyNoticeTitle), findsOneWidget);
    for (final line in kPrivacyPolicyWhatChanged) {
      expect(find.textContaining(line), findsOneWidget);
    }
    expect(find.text(kPrivacyPolicyNoticeDismissLabel), findsOneWidget);
    expect(find.text(kPrivacyPolicyNoticeReadLabel), findsOneWidget);
    // Non-blocking: Home is there underneath it.
    expect(find.text('HOME'), findsOneWidget);
  });

  for (final action in ['Got it', 'Read the policy']) {
    testWidgets('$action: told once at launch, never again after',
        (tester) async {
      // Launch 1: the server has never told them → the notice, over Home.
      final r1 = await coldStart(tester);
      expect(notice, findsOneWidget);
      expect(find.text('HOME'), findsOneWidget);

      await tester.tap(action == 'Got it' ? dismiss : read);
      await settle(tester);
      expect(notice, findsNothing);
      expect(api.privacyNoticeCalls, [kPrivacyPolicyVersion]);
      expect(opened, action == 'Got it' ? isEmpty : [Uri.parse(kPrivacyPolicyUrl)],
          reason: 'only the link action opens the page');
      expect(server.privacyNotifiedVersion, kPrivacyPolicyVersion);
      expect(auth.privacyPolicy?.needsNotice, isFalse,
          reason: "the server's answer replaced the record");

      // Same session: moving around does not bring it back.
      r1.go('/search');
      await settle(tester);
      expect(find.text('SEARCH'), findsOneWidget);
      expect(notice, findsNothing);
      r1.go('/');
      await settle(tester);
      expect(find.text('HOME'), findsOneWidget);
      expect(notice, findsNothing);

      // Launches 2 and 3: a fresh boot from the server's record.
      for (var launch = 2; launch <= 3; launch++) {
        await coldStart(tester);
        expect(notice, findsNothing,
            reason: 'launch $launch after "$action" showed the notice again');
        expect(find.text('HOME'), findsOneWidget);
      }
      expect(api.privacyNoticeCalls.length, 1, reason: 'told once, recorded once');
    });
  }

  testWidgets('a new account, stamped at creation, never sees it',
      (tester) async {
    server.privacyNotifiedVersion = kPrivacyPolicyVersion;
    await coldStart(tester);
    expect(notice, findsNothing);
    expect(find.text('HOME'), findsOneWidget);
    expect(api.privacyNoticeCalls, isEmpty);
  });

  testWidgets('told about an older version is told again, once — the version '
      'bump is what makes everyone due', (tester) async {
    server.privacyNotifiedVersion = '1.0';
    await coldStart(tester);
    expect(notice, findsOneWidget);
    await tester.tap(dismiss);
    await settle(tester);
    expect(server.privacyNotifiedVersion, kPrivacyPolicyVersion);

    await coldStart(tester);
    expect(notice, findsNothing);
    expect(api.privacyNoticeCalls.length, 1);
  });

  testWidgets('a build whose version is not the live page says nothing',
      (tester) async {
    // The server has moved to a policy this build has no copy for. The
    // notice must wait for the build that describes it, and must not record
    // notice of a change it never showed.
    server.privacyCurrentVersion = '9.9';
    await coldStart(tester);
    expect(notice, findsNothing);
    expect(find.text('HOME'), findsOneWidget);
    expect(api.privacyNoticeCalls, isEmpty);
  });

  testWidgets('does not stack with the AI-consent prompt: consent first, '
      'then the notice', (tester) async {
    server
      ..status = 'not_asked'
      ..version = null;
    await coldStart(tester);
    // Both are due. The consent screen is a full-screen route; the notice is
    // nowhere on it.
    expect(consent, findsOneWidget);
    expect(notice, findsNothing);
    expect(find.text('HOME'), findsNothing);

    await tapVisible(tester, find.byKey(const Key('ai-consent-decline')));
    await settle(tester);
    // Consent answered → Home, and now the notice.
    expect(consent, findsNothing);
    expect(find.text('HOME'), findsOneWidget);
    expect(notice, findsOneWidget);
    expect(api.privacyNoticeCalls, isEmpty,
        reason: 'nothing was recorded while the consent screen was up');

    await tester.tap(dismiss);
    await settle(tester);
    expect(notice, findsNothing);

    await coldStart(tester);
    expect(consent, findsNothing);
    expect(notice, findsNothing);
    expect(api.consentCalls.length, 1);
    expect(api.privacyNoticeCalls.length, 1);
  });

  testWidgets('negative control: a record the server did not keep is shown '
      'again — the once-only guarantee is the server record, not the device',
      (tester) async {
    server.privacyPersist = false;
    await coldStart(tester);
    expect(notice, findsOneWidget);
    await tester.tap(dismiss);
    await settle(tester);
    expect(notice, findsNothing,
        reason: 'the PUT was acknowledged, so this session moves on');
    expect(api.privacyNoticeCalls.length, 1);

    await coldStart(tester);
    expect(notice, findsOneWidget,
        reason: 'nothing on the device may suppress a notice the server '
            'still wants; if this passes with findsNothing, a local flag '
            'has crept in');
  });

  testWidgets('a failed PUT hides the notice for this session only',
      (tester) async {
    api = RecordingApiClient(
      server: server,
      acknowledgePrivacyError: apiFailure(500, errorCode: 1, message: 'down'),
    );
    await coldStart(tester);
    expect(notice, findsOneWidget);
    await tester.tap(dismiss);
    await settle(tester);
    expect(notice, findsNothing, reason: 'they read it; do not nag now');
    expect(tester.takeException(), isNull,
        reason: 'the failure is reported through ErrorReporter, not thrown');
    expect(server.privacyNotifiedVersion, isNull);

    await coldStart(tester);
    expect(notice, findsOneWidget, reason: 'not recorded → told again');
  });

  testWidgets('a launcher that throws still records the notice', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrivacyPolicyNoticeHost(
            authService: auth..updatePrivacyPolicyState(
                PrivacyPolicyState.fromMe(server.me())),
            apiClient: api,
            openPolicy: (_) async => throw StateError('no browser'),
            child: stubPage('HOME'),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(notice, findsOneWidget);
    await tester.tap(read);
    await settle(tester);
    expect(tester.takeException(), isNull,
        reason: 'reported through ErrorReporter, not thrown from a button');
    expect(notice, findsNothing);
    expect(api.privacyNoticeCalls, [kPrivacyPolicyVersion],
        reason: 'they asked for the page; that is notice given');
  });

  testWidgets('steps aside while the keyboard is up, and comes back',
      (tester) async {
    auth.updatePrivacyPolicyState(PrivacyPolicyState.fromMe(server.me()));
    // The host sits in a Scaffold body, as in the shell: the Scaffold strips
    // the bottom inset from the body's MediaQuery, so the host must read the
    // view's own insets — which is what `tester.view.viewInsets` sets.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrivacyPolicyNoticeHost(
            authService: auth,
            apiClient: api,
            child: stubPage('HOME'),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(notice, findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await settle(tester);
    expect(notice, findsNothing, reason: 'the field needs the space');

    tester.view.viewInsets = FakeViewPadding.zero;
    await settle(tester);
    expect(notice, findsOneWidget, reason: 'not dismissed, only stepped aside');
    expect(api.privacyNoticeCalls, isEmpty);
  });

  testWidgets('a boot that could not read /me does not nag with stale state',
      (tester) async {
    await coldStart(tester, readMe: false);
    expect(notice, findsNothing);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('a server that predates pvnote1 (no block) shows nothing',
      (tester) async {
    server.servesPrivacyPolicy = false;
    await coldStart(tester);
    expect(auth.privacyPolicy, isNull);
    expect(notice, findsNothing);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('the notice keeps the deep link the user opened', (tester) async {
    await coldStart(tester, initialLocation: '/search');
    expect(find.text('SEARCH'), findsOneWidget,
        reason: 'the notice is a banner, not a redirect');
    expect(notice, findsOneWidget);
  });
}
