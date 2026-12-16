// ugcrb2 — `/profile/blocked-users` exists on the real app router and
// shows the Blocked users screen (the Profile tile pushes this path).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:palateful/core/di/injection.dart';
import 'package:palateful/core/router/app_router.dart';
import 'package:palateful/core/services/api_client.dart';
import 'package:palateful/core/services/auth_service.dart';
import 'package:palateful/core/services/perf_navigator_observer.dart';
import 'package:palateful/features/safety/blocked_users_screen.dart';

import '../../features/safety/safety_harness.dart';

class _AuthedStub extends AuthService {
  @override
  bool get isAuthenticated => true;

  @override
  bool get hasCompletedOnboarding => true;

  @override
  bool get isAdmin => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SafetyFakeApi api;

  setUp(() {
    GetIt.instance.reset();
    setupDependencies();
    api = SafetyFakeApi();
    GetIt.instance.unregister<ApiClient>();
    GetIt.instance.registerSingleton<ApiClient>(api);
    GetIt.instance.unregister<AuthService>();
    GetIt.instance.registerSingleton<AuthService>(_AuthedStub());
    resetRouter();
    resetPerfNavigatorObserver();
  });

  tearDown(() {
    resetRouter();
    resetPerfNavigatorObserver();
    GetIt.instance.reset();
  });

  testWidgets('/profile/blocked-users opens the Blocked users screen',
      (tester) async {
    api.serverBlocks.add({
      'user': userJson('alice', username: 'alice'),
      'blocked_at': '2026-12-15T10:00:00Z',
    });
    await tester.pumpWidget(
      safetyScope(MaterialApp.router(routerConfig: appRouter)),
    );
    await tester.pump(const Duration(milliseconds: 100));

    appRouter.push('/profile/blocked-users');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(appRouter.state.matchedLocation, '/profile/blocked-users',
        reason: 'if this is /login the route was never reached');
    expect(find.byType(BlockedUsersScreen), findsOneWidget);
    expect(find.text('@alice'), findsOneWidget);
  });
}
