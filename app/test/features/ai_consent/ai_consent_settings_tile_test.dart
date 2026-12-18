import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:palateful/core/ai_consent/ai_consent.dart';
import 'package:palateful/features/ai_consent/ai_consent_screen.dart';
import 'package:palateful/features/ai_consent/ai_consent_settings_tile.dart';

import 'ai_consent_test_support.dart';

/// aicns2 — Profile → Settings → AI features.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecordingApiClient api;
  late StubAuthService auth;

  setUp(() {
    api = RecordingApiClient(
      server: FakeConsentServer(
        status: 'granted',
        version: kAiConsentDisclosureVersion,
      ),
    );
    auth = StubAuthService(aiConsent: grantedState);
    registerFakes(api: api, auth: auth);
  });
  tearDown(unregisterFakes);

  Future<GoRouter> pumpTile(WidgetTester tester) async {
    final router = consentTestRouter(
      initialLocation: '/profile',
      extraRoutes: [
        GoRoute(
          path: '/profile-with-tile',
          builder: (_, _) => const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: AiConsentSettingsTile(),
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pump();
    router.go('/profile-with-tile');
    await settle(tester);
    return router;
  }

  Switch theSwitch(WidgetTester tester) =>
      tester.widget<Switch>(find.byKey(const Key('ai-consent-switch')));

  testWidgets('shows On for an active grant', (tester) async {
    await pumpTile(tester);
    expect(find.text('AI features'), findsOneWidget);
    expect(theSwitch(tester).value, isTrue);
    expect(find.textContaining('On —'), findsOneWidget);
    expect(find.textContaining('OpenAI'), findsOneWidget);
    expect(find.textContaining('Anthropic'), findsOneWidget);
  });

  testWidgets('turning off withdraws immediately and redraws Off',
      (tester) async {
    await pumpTile(tester);
    await tester.tap(find.byKey(const Key('ai-consent-switch')));
    await settle(tester);

    expect(api.consentCalls, [
      {'granted': false, 'disclosure_version': kAiConsentDisclosureVersion},
    ]);
    expect(auth.aiConsent?.status, AiConsentStatus.withdrawn);
    expect(auth.aiConsentActive, isFalse);
    expect(theSwitch(tester).value, isFalse);
    expect(find.textContaining('Off —'), findsOneWidget);
    expect(find.textContaining('Past chats and recipes stay'), findsOneWidget);
    expect(find.textContaining('AI features turned off'), findsOneWidget);
  });

  testWidgets('shows Off for a decline; turning on opens the consent screen '
      'and Allow there flips the switch', (tester) async {
    api = RecordingApiClient(server: FakeConsentServer(status: 'declined'));
    auth = StubAuthService(aiConsent: declinedState);
    registerFakes(api: api, auth: auth);
    await pumpTile(tester);
    expect(theSwitch(tester).value, isFalse);
    expect(find.textContaining('Off —'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ai-consent-switch')));
    await settle(tester);
    // Not a blind flip: the disclosure is shown again first.
    expect(find.byType(AiConsentScreen), findsOneWidget);
    expect(api.consentCalls, isEmpty);

    await tapVisible(tester, find.byKey(const Key('ai-consent-allow')));
    await settle(tester);
    expect(api.consentCalls.single['granted'], isTrue);
    expect(find.byType(AiConsentScreen), findsNothing);
    expect(theSwitch(tester).value, isTrue);
    expect(find.textContaining('On —'), findsOneWidget);
  });

  testWidgets('Not now on the screen leaves it off', (tester) async {
    api = RecordingApiClient(server: FakeConsentServer(status: 'declined'));
    auth = StubAuthService(aiConsent: declinedState);
    registerFakes(api: api, auth: auth);
    await pumpTile(tester);

    await tester.tap(find.byKey(const Key('ai-consent-switch')));
    await settle(tester);
    await tapVisible(tester, find.byKey(const Key('ai-consent-decline')));
    await settle(tester);
    expect(find.byType(AiConsentScreen), findsNothing);
    expect(theSwitch(tester).value, isFalse);
  });

  testWidgets('is disabled while the record is unknown', (tester) async {
    auth = StubAuthService();
    registerFakes(api: api, auth: auth);
    await pumpTile(tester);
    expect(theSwitch(tester).onChanged, isNull);
    expect(find.text('Checking…'), findsOneWidget);

    // The record arriving (the boot `/me`) enables it in place.
    auth.updateAiConsentState(grantedState);
    await settle(tester);
    expect(theSwitch(tester).onChanged, isNotNull);
    expect(theSwitch(tester).value, isTrue);
  });

  testWidgets('a failed withdrawal says so and keeps the switch on',
      (tester) async {
    api = RecordingApiClient(
      setConsentError: apiFailure(503, errorCode: 1, message: 'down'),
    );
    registerFakes(api: api, auth: auth);
    await pumpTile(tester);

    await tester.tap(find.byKey(const Key('ai-consent-switch')));
    await settle(tester);

    expect(api.consentCalls.length, 1);
    expect(auth.aiConsentActive, isTrue);
    expect(theSwitch(tester).value, isTrue);
    expect(find.textContaining("Couldn't turn off AI features"), findsOneWidget);
  });
}
