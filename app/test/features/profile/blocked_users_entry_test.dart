// ugcrb2 — Profile → Settings → "Blocked users" opens the list where a
// block can be undone.

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:palateful/core/services/auth_service.dart';
import 'package:palateful/features/profile/profile_screen.dart';
import 'package:palateful/features/profile/services/profile_service.dart';
import 'package:palateful/features/safety/blocked_users_screen.dart';
import 'package:palateful/providers/theme_mode_provider.dart'
    show
        FontStyle,
        FontStyleNotifier,
        ThemeModeNotifier,
        fontStyleProvider,
        themeModeProvider;

import '../safety/safety_harness.dart';

class _ProfileApi extends SafetyFakeApi {
  @override
  Future<Response> getMe() async => fakeResponse({
        'id': 'me',
        'email': 'me@example.test',
        'name': 'Me',
        'username': 'me',
        'picture': null,
        'has_completed_onboarding': true,
        'default_recipe_book_id': null,
        'created_at': '2026-01-01T00:00:00Z',  // age-independent — rendered as absolute "Member since <Month Year>"
        'username_changed_at': null,
        'pending_invitation_count': 0,
      });
}

class _FakeAuthService extends AuthService {
  @override
  Future<void> logout() async {}
}

void main() {
  late _ProfileApi api;

  setUp(() {
    api = _ProfileApi();
    registerSafetyFakes(api);
    final gi = GetIt.instance;
    gi.unregister<AuthService>();
    gi.registerSingleton<AuthService>(_FakeAuthService());
    if (gi.isRegistered<ProfileService>()) gi.unregister<ProfileService>();
    gi.registerSingleton<ProfileService>(ProfileService(api));
  });

  tearDown(() {
    final gi = GetIt.instance;
    if (gi.isRegistered<ProfileService>()) gi.unregister<ProfileService>();
    unregisterSafetyFakes();
  });

  testWidgets('the Blocked users tile opens the blocked-users list',
      (tester) async {
    useTallView(tester);
    api.knownUsers['alice'] = userJson('alice', username: 'alice');
    api.serverBlocks.add({
      'user': api.knownUsers['alice'],
      'blocked_at': '2026-12-15T10:00:00Z',
    });
    final router = GoRouter(
      initialLocation: '/profile',
      routes: [
        GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen()),
        GoRoute(
          path: '/profile/blocked-users',
          builder: (_, _) => const BlockedUsersScreen(),
        ),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        themeModeProvider.overrideWith(() => ThemeModeNotifier(ThemeMode.system)),
        fontStyleProvider.overrideWith(() => FontStyleNotifier(FontStyle.classic)),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.ensureVisible(find.text('Blocked users'));
    await tester.tap(find.text('Blocked users'));
    await tester.pumpAndSettle();

    expect(find.byType(BlockedUsersScreen), findsOneWidget);
    expect(find.text('@alice'), findsOneWidget);
  });
}
