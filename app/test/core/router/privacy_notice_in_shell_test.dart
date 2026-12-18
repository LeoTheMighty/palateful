import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:palateful/core/ai_consent/ai_consent.dart';
import 'package:palateful/core/di/injection.dart';
import 'package:palateful/core/privacy_policy/privacy_policy.dart';
import 'package:palateful/core/router/app_router.dart';
import 'package:palateful/core/services/auth_service.dart';
import 'package:palateful/features/ai_consent/ai_consent_screen.dart';

/// pvnote1 — the notice is mounted where the app actually shows it.
///
/// `privacy_policy_notice_once_test.dart` proves the host's behaviour with a
/// stub Home. This proves the wiring: booting the REAL router into the real
/// bottom-nav shell, with `AuthService` holding a due record, puts the notice
/// on screen; with the AI-consent prompt also due, the consent screen is
/// what shows and the notice is nowhere. Without this, a host that nothing
/// mounts would pass every behaviour test and tell no one anything.
///
/// Home fetches on mount with no backend here; those errors are collected
/// through `FlutterError.onError` and tolerated — a backend 4xx is not what
/// is under test (the pattern `shell_branch_observer_test.dart` uses).
class _AuthedStub extends AuthService {
  @override
  bool get isAuthenticated => true;

  @override
  bool get hasCompletedOnboarding => true;

  @override
  bool get isAdmin => false;
}

PrivacyPolicyState _due() => const PrivacyPolicyState(
      currentVersion: kPrivacyPolicyVersion,
      needsNotice: true,
    );

AiConsentState _consent({required bool needsPrompt}) =>
    AiConsentState.fromJson({
      'status': needsPrompt ? 'not_asked' : 'declined',
      'active': false,
      'needs_prompt': needsPrompt,
      'current_version': kAiConsentDisclosureVersion,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _AuthedStub auth;

  /// Every error Flutter reported while the shell was up. Installed INSIDE
  /// each test body (`boot`), because `testWidgets` installs the binding's
  /// own handler when the body starts, after `setUp` has run — a handler set
  /// in `setUp` is replaced before it sees anything.
  final List<FlutterErrorDetails> reported = [];

  setUp(() {
    reported.clear();
    GetIt.instance.reset();
    setupDependencies();
    GetIt.instance.unregister<AuthService>();
    auth = _AuthedStub();
    GetIt.instance.registerSingleton<AuthService>(auth);
    resetRouter();
    resetPerfNavigatorObserver();
  });

  tearDown(() {
    resetRouter();
    resetPerfNavigatorObserver();
    GetIt.instance.reset();
  });

  final notice = find.byKey(const Key('privacy-policy-notice'));

  Future<void> boot(WidgetTester tester) async {
    // Home fetches on mount with no backend here, and at phone width some of
    // its widgets report layout errors while their data is missing. Those are
    // collected, not forwarded: forwarding would fail the case for a reason
    // that has nothing to do with the notice. What is asserted is that none
    // of them came from the notice itself.
    FlutterError.onError = reported.add;
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: appRouter)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    for (final details in reported) {
      expect('${details.exception}\n${details.stack}',
          isNot(contains('privacy_policy')),
          reason: 'an error reported from the notice itself');
    }
  }

  // The shell has two layouts and the host is mounted in each; the default
  // 800x600 surface is the wide one (NavigationRail), a phone surface the
  // narrow one (NavigationBar). One case per branch, or a wrap dropped from
  // one layout would pass on the other.
  for (final (layout, size) in [
    ('wide (NavigationRail)', null),
    ('phone (NavigationBar)', const Size(390, 844)),
  ]) {
    testWidgets('a due record puts the notice on the real Home shell — $layout',
        (tester) async {
      if (size != null) {
        tester.view.physicalSize = size * tester.view.devicePixelRatio;
        addTearDown(tester.view.resetPhysicalSize);
      }
      auth.updateAiConsentState(_consent(needsPrompt: false));
      auth.updatePrivacyPolicyState(_due());
      await boot(tester);

      expect(appRouter.state.matchedLocation, '/',
          reason: 'if this is /login or /ai-consent the shell never built and '
              'the assertion below proves nothing');
      expect(
        size == null ? find.byType(NavigationRail) : find.byType(NavigationBar),
        findsOneWidget,
        reason: 'the layout under test is the one on screen',
      );
      expect(notice, findsOneWidget);
      expect(find.text(kPrivacyPolicyNoticeTitle), findsOneWidget);
    });
  }

  testWidgets('with no record due, the shell shows no notice', (tester) async {
    auth.updateAiConsentState(_consent(needsPrompt: false));
    auth.updatePrivacyPolicyState(const PrivacyPolicyState(
      currentVersion: kPrivacyPolicyVersion,
      needsNotice: false,
    ));
    await boot(tester);
    expect(appRouter.state.matchedLocation, '/');
    expect(notice, findsNothing);
  });

  testWidgets('consent first: both due → the consent screen, no notice',
      (tester) async {
    auth.updateAiConsentState(_consent(needsPrompt: true));
    auth.updatePrivacyPolicyState(_due());
    await boot(tester);

    expect(appRouter.state.matchedLocation, '/ai-consent');
    expect(find.byType(AiConsentScreen), findsOneWidget);
    expect(notice, findsNothing);
  });
}
