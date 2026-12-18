import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:palateful/core/ai_consent/ai_consent.dart';
import 'package:palateful/core/router/app_router.dart';
import 'package:palateful/features/ai_consent/ai_consent_screen.dart';

import 'ai_consent_test_support.dart';

/// aicns2 — an existing user is prompted exactly once.
///
/// "Exactly once" is the assertion that catches the bug where the prompt
/// reappears on every cold start. It is driven end to end through the
/// pieces the app uses: `main.dart`'s `/me` read into `AuthService`, the
/// real `resolveAuthRedirect`, the real `/ai-consent` route builder and
/// screen, and a fake server that applies `SetAiConsent`'s transitions.
/// A "cold start" here is a fresh `AuthService` + router booted from what
/// the server holds, which is what the device does: nothing survives
/// locally.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeConsentServer server;
  late RecordingApiClient api;
  late StubAuthService auth;

  setUp(() {
    resetRouter();
    server = FakeConsentServer(); // never asked
    api = RecordingApiClient(server: server);
    auth = StubAuthService();
    registerFakes(api: api, auth: auth);
  });
  tearDown(() {
    unregisterFakes();
    resetRouter();
  });

  /// What `main.dart` does on boot: read `/me`, store `ai_consent`.
  Future<void> bootAuth() async {
    final me = await api.getMe();
    auth.updateAiConsentState(AiConsentState.fromMe(me.data));
  }

  /// The app's router shape: `refreshListenable` is AuthService and the
  /// redirect is `resolveAuthRedirect` fed from it.
  GoRouter router({String initialLocation = '/'}) => consentTestRouter(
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
      );

  Future<GoRouter> coldStart(WidgetTester tester,
      {String initialLocation = '/'}) async {
    resetRouter();
    auth = StubAuthService();
    registerFakes(api: api, auth: auth);
    await bootAuth();
    final r = router(initialLocation: initialLocation);
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: r)),
    );
    await settle(tester);
    return r;
  }

  final prompt = find.byType(AiConsentScreen);

  for (final answer in ['Not now', 'Allow']) {
    testWidgets('$answer: prompted once at launch, never again after',
        (tester) async {
      // Launch 1: the server has never asked → the prompt, nothing else.
      final r1 = await coldStart(tester);
      expect(prompt, findsOneWidget);
      expect(find.text('HOME'), findsNothing);

      await tapVisible(tester, find.byKey(Key(
          answer == 'Allow' ? 'ai-consent-allow' : 'ai-consent-decline')));
      await settle(tester);
      expect(api.consentCalls.length, 1);
      expect(prompt, findsNothing);
      expect(find.text('HOME'), findsOneWidget);

      // Same session: moving around does not bring it back.
      r1.go('/search');
      await settle(tester);
      expect(find.text('SEARCH'), findsOneWidget);
      expect(prompt, findsNothing);
      r1.go('/');
      await settle(tester);
      expect(find.text('HOME'), findsOneWidget);
      expect(prompt, findsNothing);

      // Launch 2 (and 3): a fresh boot from the server's record.
      for (var launch = 2; launch <= 3; launch++) {
        await coldStart(tester);
        expect(prompt, findsNothing,
            reason: 'launch $launch after "$answer" showed the prompt again');
        expect(find.text('HOME'), findsOneWidget);
      }
      expect(api.consentCalls.length, 1,
          reason: 'one answer, recorded once');
      expect(auth.aiConsentActive, answer == 'Allow');
      expect(server.status, answer == 'Allow' ? 'granted' : 'declined');
    });
  }

  testWidgets('a user who already answered is never prompted', (tester) async {
    for (final status in ['declined', 'withdrawn']) {
      server.status = status;
      server.version = kAiConsentDisclosureVersion;
      await coldStart(tester);
      expect(prompt, findsNothing, reason: status);
      expect(find.text('HOME'), findsOneWidget);
    }
    server.status = 'granted';
    server.version = kAiConsentDisclosureVersion;
    await coldStart(tester);
    expect(prompt, findsNothing);
    expect(auth.aiConsentActive, isTrue);
  });

  testWidgets('a grant of an older disclosure is asked again, once',
      (tester) async {
    server.status = 'granted';
    server.version = '2025-01-01';
    await coldStart(tester);
    expect(prompt, findsOneWidget,
        reason: 'the server says needs_prompt for a stale grant');
    expect(auth.aiConsentActive, isFalse);

    await tapVisible(tester, find.byKey(const Key('ai-consent-allow')));
    await settle(tester);
    expect(find.text('HOME'), findsOneWidget);
    expect(server.version, kAiConsentDisclosureVersion);

    await coldStart(tester);
    expect(prompt, findsNothing);
    expect(auth.aiConsentActive, isTrue);
  });

  testWidgets('the prompt keeps the deep link the user opened', (tester) async {
    await coldStart(tester, initialLocation: '/search');
    expect(prompt, findsOneWidget);
    expect(find.text('SEARCH'), findsNothing);

    await tapVisible(tester, find.byKey(const Key('ai-consent-decline')));
    await settle(tester);
    expect(find.text('SEARCH'), findsOneWidget,
        reason: 'answering must not dump them on Home');
  });

  testWidgets('negative control: an answer the server did not keep is asked '
      'again — the once-only guarantee is the server record, not the device',
      (tester) async {
    server.persist = false;
    await coldStart(tester);
    expect(prompt, findsOneWidget);
    await tapVisible(tester, find.byKey(const Key('ai-consent-decline')));
    await settle(tester);
    expect(find.text('HOME'), findsOneWidget,
        reason: 'the PUT was acknowledged, so this session moves on');

    await coldStart(tester);
    expect(prompt, findsOneWidget,
        reason: 'nothing on the device may suppress a prompt the server '
            'still wants; if this passes with findsNothing, a local flag '
            'has crept in');
  });

  testWidgets('a boot that could not read /me does not nag with stale state',
      (tester) async {
    // No `/me` → AuthService holds no record → needsPrompt false.
    resetRouter();
    auth = StubAuthService();
    registerFakes(api: api, auth: auth);
    final r = router();
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: r)),
    );
    await settle(tester);
    expect(prompt, findsNothing);
    expect(find.text('HOME'), findsOneWidget);
    expect(auth.aiConsentBlocked, isFalse,
        reason: 'unknown is not a refusal; the server decides');
  });
}
