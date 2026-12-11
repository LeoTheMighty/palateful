import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/core/router/app_router.dart';

/// aicns2 — the launch-prompt rule in `resolveAuthRedirect`.
///
/// The server's `needs_prompt` is the only "have we asked?" state, so the
/// rule has to be a pure function of it: true routes an onboarded user to
/// the one consent screen; false (any answer) never does.
void main() {
  setUp(resetRouter);

  String? redirect({
    required String location,
    String? fullUri,
    bool authed = true,
    bool onboarded = true,
    bool admin = false,
    bool needsPrompt = false,
  }) =>
      resolveAuthRedirect(
        location: location,
        fullUri: fullUri ?? location,
        isAuthenticated: authed,
        hasCompletedOnboarding: onboarded,
        isAdmin: admin,
        aiConsentNeedsPrompt: needsPrompt,
      );

  group('an onboarded user the server has not asked', () {
    test('is sent to /ai-consent from Home', () {
      expect(redirect(location: '/', needsPrompt: true), '/ai-consent');
    });

    test('keeps where they were going in the query', () {
      expect(
        redirect(location: '/pantry', needsPrompt: true),
        '/ai-consent?return=%2Fpantry',
      );
      expect(
        redirect(
          location: '/activity',
          fullUri: '/activity?tab=imports',
          needsPrompt: true,
        ),
        '/ai-consent?return=${Uri.encodeQueryComponent('/activity?tab=imports')}',
      );
    });

    test('is not redirected again once on the consent screen (no loop)', () {
      expect(redirect(location: '/ai-consent', needsPrompt: true), isNull);
      expect(
        redirect(
          location: '/ai-consent',
          fullUri: '/ai-consent?return=%2Fpantry',
          needsPrompt: true,
        ),
        isNull,
      );
    });

    test('public share pages stay public', () {
      expect(
        redirect(location: '/recipe-public/abc', needsPrompt: true),
        isNull,
      );
      expect(
        redirect(location: '/meal-public/abc', needsPrompt: true),
        isNull,
      );
    });
  });

  group('the rule is a function of needs_prompt alone', () {
    test('false (any answer) never redirects', () {
      expect(redirect(location: '/', needsPrompt: false), isNull);
      expect(redirect(location: '/pantry', needsPrompt: false), isNull);
    });

    test('a new user goes through onboarding, where the step lives', () {
      expect(
        redirect(location: '/', onboarded: false, needsPrompt: true),
        '/onboarding/welcome',
      );
      // Already inside onboarding: the flow carries them to the step.
      expect(
        redirect(
          location: '/onboarding/ai-consent',
          onboarded: false,
          needsPrompt: true,
        ),
        isNull,
      );
    });

    test('an unauthenticated user still goes to login first', () {
      expect(
        redirect(location: '/pantry', authed: false, needsPrompt: true),
        '/login',
      );
    });

    test('the admin gate still applies before the consent rule', () {
      expect(
        redirect(location: '/admin', admin: false, needsPrompt: true),
        '/',
      );
    });
  });

  group('aiConsentLaunchPath', () {
    test('Home and empty return paths are bare', () {
      expect(aiConsentLaunchPath(), '/ai-consent');
      expect(aiConsentLaunchPath(returnTo: '/'), '/ai-consent');
      expect(aiConsentLaunchPath(returnTo: ''), '/ai-consent');
    });

    test('anything else is encoded into the query', () {
      expect(
        aiConsentLaunchPath(returnTo: '/recipes/abc?x=1&y=2'),
        '/ai-consent?return=${Uri.encodeQueryComponent('/recipes/abc?x=1&y=2')}',
      );
      final decoded = Uri.parse(aiConsentLaunchPath(returnTo: '/a?b=c&d=e'))
          .queryParameters['return'];
      expect(decoded, '/a?b=c&d=e');
    });
  });
}
