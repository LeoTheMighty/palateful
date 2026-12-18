import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:palateful/core/ai_consent/ai_consent.dart';
import 'package:palateful/features/ai_consent/ai_consent_screen.dart';

import 'ai_consent_test_support.dart';

/// aicns2 — the one AI-consent screen, in each of its three modes.
///
/// Apple 5.1.2(i) is what this satisfies, and this screen is what App
/// Review will tap: the copy has to name the providers and link the
/// policy; the two answers have to be equally prominent, with nothing
/// pre-selected and no way to "continue" that counts as yes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecordingApiClient api;
  late StubAuthService auth;

  setUp(() {
    api = RecordingApiClient();
    auth = StubAuthService(aiConsent: notAskedState);
    registerFakes(api: api, auth: auth);
  });
  tearDown(unregisterFakes);

  Future<GoRouter> pumpAt(
    WidgetTester tester,
    String location, {
    Object? extra,
  }) async {
    final router = consentTestRouter();
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pump();
    if (extra != null) {
      router.push(location, extra: extra);
    } else {
      router.go(location);
    }
    await settle(tester);
    return router;
  }

  const onboardingExtra = {
    'name': 'Leo',
    'notification_permission_status': 'granted',
  };

  group('disclosure copy and controls', () {
    testWidgets('names OpenAI and Anthropic and links the privacy policy',
        (tester) async {
      Uri? opened;
      await tester.pumpWidget(MaterialApp(
        home: AiConsentScreen(
          mode: AiConsentScreenMode.onboarding,
          openPrivacyPolicy: (uri) async => opened = uri,
        ),
      ));
      await tester.pump();

      expect(find.textContaining('OpenAI'), findsWidgets);
      expect(find.textContaining('Anthropic'), findsWidgets);
      // What is shared: imports, chat, search — each named.
      expect(find.textContaining('photos'), findsWidgets);
      expect(find.textContaining('AI assistant'), findsWidgets);
      expect(find.textContaining('smart search'), findsWidgets);
      expect(find.textContaining('Settings'), findsWidgets);

      await tapVisible(tester, find.byKey(const Key('ai-consent-privacy-link')));
      await tester.pump();
      expect(opened, Uri.parse(kPrivacyPolicyUrl));
      expect(opened!.path, '/privacy');
    });

    testWidgets('Allow and Not now are equally prominent; nothing pre-chosen',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: AiConsentScreen(mode: AiConsentScreenMode.onboarding),
      ));
      await tester.pump();

      final allow = find.byKey(const Key('ai-consent-allow'));
      final decline = find.byKey(const Key('ai-consent-decline'));
      expect(allow, findsOneWidget);
      expect(decline, findsOneWidget);
      expect(find.text(kAiConsentAllowLabel), findsOneWidget);
      expect(find.text(kAiConsentDeclineLabel), findsOneWidget);

      // Same footprint: a decline that is smaller, lower-contrast or
      // tucked away is the dark pattern reviewers reject.
      expect(tester.getSize(allow), tester.getSize(decline));
      expect(tester.widget<FilledButton>(allow).enabled, isTrue);
      expect(tester.widget<OutlinedButton>(decline).enabled, isTrue);

      // No pre-checked box, no toggle, no radio: an explicit tap or nothing.
      expect(find.byType(Checkbox), findsNothing);
      expect(find.byType(Switch), findsNothing);
      expect(find.byType(Radio<Object?>), findsNothing);
      // No "Continue" that could read as consent.
      expect(find.text('Continue'), findsNothing);
      expect(api.consentCalls, isEmpty,
          reason: 'nothing is recorded until the user taps');
    });
  });

  group('onboarding step', () {
    testWidgets('Allow records a grant of the shown version, then continues',
        (tester) async {
      await pumpAt(tester, '/onboarding/ai-consent', extra: onboardingExtra);
      expect(find.byType(AiConsentScreen), findsOneWidget);

      await tapVisible(tester, find.byKey(const Key('ai-consent-allow')));
      await settle(tester);

      expect(api.consentCalls, [
        {'granted': true, 'disclosure_version': kAiConsentDisclosureVersion},
      ]);
      // The literal pins the label a reader of this test sees the user
      // consented to; it is a version name, not a fixture date, and never
      // reaches a now-relative comparison. Shifted by the time-travel
      // check it would differ from the unshifted lib constant (fxtt1).
      expect(
        api.consentCalls.single['disclosure_version'],
        '2026-12-11', // no-time-travel
      );
      expect(auth.aiConsentActive, isTrue);
      expect(auth.aiConsentNeedsPrompt, isFalse);
      // Hand-off to the start-method step carries the onboarding extras.
      expect(find.text('START name=Leo notif=granted'), findsOneWidget);
      expect(find.byType(AiConsentScreen), findsNothing);
    });

    testWidgets('Not now records a decline and continues just the same',
        (tester) async {
      await pumpAt(tester, '/onboarding/ai-consent', extra: onboardingExtra);

      await tapVisible(tester, find.byKey(const Key('ai-consent-decline')));
      await settle(tester);

      expect(api.consentCalls, [
        {'granted': false, 'disclosure_version': kAiConsentDisclosureVersion},
      ]);
      expect(auth.aiConsent?.status, AiConsentStatus.declined);
      expect(auth.aiConsentActive, isFalse);
      expect(auth.aiConsentNeedsPrompt, isFalse,
          reason: 'a decline is an answer; the launch prompt must not fire');
      expect(find.text('START name=Leo notif=granted'), findsOneWidget);
    });

    testWidgets('has a back arrow (the step before can be revisited)',
        (tester) async {
      await pumpAt(tester, '/onboarding/ai-consent', extra: onboardingExtra);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
    });
  });

  group('launch prompt (existing user)', () {
    testWidgets('has no back arrow and cannot be popped', (tester) async {
      await pumpAt(tester, '/ai-consent');
      expect(find.byType(AiConsentScreen), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsNothing);
      final popScope = tester.widget<PopScope>(find.byType(PopScope));
      expect(popScope.canPop, isFalse);
    });

    testWidgets('returns to where the user was going after Allow',
        (tester) async {
      await pumpAt(tester, aiConsentLaunchPathFor('/pantry'));
      await tapVisible(tester, find.byKey(const Key('ai-consent-allow')));
      await settle(tester);
      expect(find.text('PANTRY'), findsOneWidget);
      expect(api.consentCalls.single['granted'], isTrue);
    });

    testWidgets('lands on Home without a return path, or with a bad one',
        (tester) async {
      await pumpAt(tester, '/ai-consent');
      await tapVisible(tester, find.byKey(const Key('ai-consent-decline')));
      await settle(tester);
      expect(find.text('HOME'), findsOneWidget);

      for (final bad in ['/ai-consent', '/login', '/onboarding/start',
          'https://evil.example', '//x']) {
        api.consentCalls.clear();
        auth.updateAiConsentState(notAskedState);
        await pumpAt(tester, aiConsentLaunchPathFor(bad));
        expect(find.byType(AiConsentScreen), findsOneWidget,
            reason: 'return=$bad');
        await tapVisible(tester, find.byKey(const Key('ai-consent-decline')));
        await settle(tester);
        expect(find.text('HOME'), findsOneWidget, reason: 'return=$bad');
      }
    });
  });

  group('from Settings', () {
    testWidgets('has a back arrow; Allow records and pops back',
        (tester) async {
      auth.updateAiConsentState(declinedState);
      final router = await pumpAt(tester, '/profile');
      router.push('/ai-consent?from=settings');
      await settle(tester);
      expect(find.byType(AiConsentScreen), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      await tapVisible(tester, find.byKey(const Key('ai-consent-allow')));
      await settle(tester);
      expect(api.consentCalls.single['granted'], isTrue);
      expect(auth.aiConsentActive, isTrue);
      expect(find.text('PROFILE'), findsOneWidget);
      expect(find.byType(AiConsentScreen), findsNothing);
    });
  });

  group('failures', () {
    testWidgets('a network failure keeps the screen, with a retryable error',
        (tester) async {
      api = RecordingApiClient(
        setConsentError: apiFailure(503, errorCode: 1, message: 'down'),
      );
      registerFakes(api: api, auth: auth);
      await pumpAt(tester, '/onboarding/ai-consent', extra: onboardingExtra);

      await tapVisible(tester, find.byKey(const Key('ai-consent-allow')));
      await settle(tester);

      expect(find.byType(AiConsentScreen), findsOneWidget);
      expect(find.textContaining("Couldn't save your choice"), findsOneWidget);
      expect(find.textContaining('Something went wrong'), findsNothing);
      expect(auth.aiConsentActive, isFalse,
          reason: 'nothing is granted locally that the server did not record');
      // Both buttons are live again for a retry.
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('ai-consent-allow')))
            .enabled,
        isTrue,
      );
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('ai-consent-decline')))
            .enabled,
        isTrue,
      );
    });

    testWidgets('a 409 version mismatch says the app is out of date',
        (tester) async {
      api = RecordingApiClient(
        setConsentError: apiFailure(
          409,
          errorCode: kAiConsentVersionMismatchCode,
          data: {'current_version': '2027-01-01'},
        ),
      );
      registerFakes(api: api, auth: auth);
      await pumpAt(tester, '/ai-consent');

      await tapVisible(tester, find.byKey(const Key('ai-consent-allow')));
      await settle(tester);

      expect(find.textContaining('out of date'), findsOneWidget);
      expect(find.byType(AiConsentScreen), findsOneWidget);
    });

    testWidgets('a second tap while the first is in flight is ignored',
        (tester) async {
      api = RecordingApiClient(
          setConsentDelay: const Duration(milliseconds: 300));
      registerFakes(api: api, auth: auth);
      await pumpAt(tester, '/ai-consent');

      await tapVisible(tester, find.byKey(const Key('ai-consent-allow')));
      await tester.pump(const Duration(milliseconds: 20));
      // Disabled while in flight — so a tap is a no-op — and the other
      // answer is disabled too, so the record cannot flip mid-request.
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('ai-consent-decline')))
            .enabled,
        isFalse,
      );
      await tester.tap(find.byKey(const Key('ai-consent-allow')),
          warnIfMissed: false);
      await tester.tap(find.byKey(const Key('ai-consent-decline')),
          warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);

      expect(api.consentCalls.length, 1);
      expect(find.text('HOME'), findsOneWidget);
    });
  });
}

/// `/ai-consent?return=<encoded>` — the shape `resolveAuthRedirect` emits.
String aiConsentLaunchPathFor(String returnTo) =>
    '/ai-consent?return=${Uri.encodeQueryComponent(returnTo)}';
