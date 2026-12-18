// E-6 — the in-app delete-account entry point cannot be hit by accident.
//
// Workstream account-deletion (plan 78df0d), phase 4. Store reviewers look
// for this exact path: Profile → Delete account → confirm. So these tests
// drive the app's real `appRouter` from `/profile` and talk to the real
// `ApiClient`, intercepting HTTP at its Dio. Nothing here names the screen
// class: what is under test is that a signed-in user can reach the flow
// from Profile, and what the flow does — not how it is built.
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:palateful/core/di/injection.dart';
import 'package:palateful/core/router/app_router.dart';
import 'package:palateful/core/services/api_client.dart';
import 'package:palateful/core/services/auth_service.dart';
import 'package:palateful/features/profile/services/profile_service.dart';
import 'package:palateful/providers/theme_mode_provider.dart'
    show FontStyle, FontStyleNotifier, ThemeModeNotifier, fontStyleProvider, themeModeProvider;
import 'package:shared_preferences/shared_preferences.dart';

class _SignedInAuthService extends AuthService {
  bool signedIn = true;
  int logoutCalls = 0;

  @override
  bool get isAuthenticated => signedIn;

  @override
  bool get hasCompletedOnboarding => true;

  @override
  bool get isAdmin => false;

  @override
  Future<void> logout() async {
    logoutCalls++;
    signedIn = false;
    notifyListeners();
  }
}

/// What the fake backend answers to `DELETE /v1/users/me`.
enum _Answer { ok, unavailable, failed, serverError, alreadyDeleted, networkError, slowOk }

class _Backend {
  _Backend(this.answer);
  _Answer answer;
  final List<RequestOptions> deletes = [];

  void attach(ApiClient client) {
    client.dio.interceptors.insert(
      0,
      InterceptorsWrapper(onRequest: (options, handler) async {
        if (options.method == 'GET' && options.path == '/v1/users/me') {
          return handler.resolve(_ok(options, {
            'id': 'user-1',
            'email': 'ana@example.test',
            'name': 'Ana',
            'username': 'ana',
            'created_at': DateTime.now().toUtc().toIso8601String(),
          }));
        }
        if (options.method == 'DELETE' && options.path == '/v1/users/me') {
          deletes.add(options);
          switch (answer) {
            case _Answer.ok:
              return handler.resolve(_ok(options, {'deleted': true, 'already_deleted': false}));
            case _Answer.slowOk:
              await Future<void>.delayed(const Duration(milliseconds: 300));
              return handler.resolve(_ok(options, {'deleted': true, 'already_deleted': false}));
            case _Answer.unavailable:
              return handler.reject(_error(options, 503, 46));
            case _Answer.failed:
              return handler.reject(_error(options, 503, 47));
            case _Answer.serverError:
              return handler.reject(_error(options, 500, 0));
            case _Answer.alreadyDeleted:
              // A retry after a lost response: the deletion had committed,
              // so the tombstone guard refuses the still-valid token.
              return handler.reject(_error(options, 401, 45));
            case _Answer.networkError:
              return handler.reject(DioException(
                requestOptions: options,
                type: DioExceptionType.connectionError,
              ));
          }
        }
        // Everything else the shell might fetch: an empty success.
        return handler.resolve(_ok(options, <String, dynamic>{}));
      }),
    );
  }

  static Response<dynamic> _ok(RequestOptions o, Object data) =>
      Response(requestOptions: o, statusCode: 200, data: data);

  static DioException _error(RequestOptions o, int status, int code) => DioException(
        requestOptions: o,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: o,
          statusCode: status,
          data: {'error_code': code, 'error_message': 'error', 'data': {}},
        ),
      );
}

late _SignedInAuthService _auth;
late _Backend _backend;

Future<void> _openDeleteAccount(WidgetTester tester) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      themeModeProvider.overrideWith(() => ThemeModeNotifier(ThemeMode.system)),
      fontStyleProvider.overrideWith(() => FontStyleNotifier(FontStyle.classic)),
    ],
    child: MaterialApp.router(routerConfig: appRouter),
  ));
  appRouter.go('/profile');
  await tester.pumpAndSettle();

  // Harness check, not the eval: if Profile itself did not render, the
  // missing entry below would be a false RED.
  if (find.text('Logout').evaluate().isEmpty) {
    throw StateError('harness: /profile did not render the profile screen');
  }
  final entry = find.text('Delete account');
  if (entry.evaluate().isEmpty) {
    fail('RED[E-6:no-entry] Profile shows no "Delete account" entry');
  }
  await tester.ensureVisible(entry.first);
  await tester.tap(entry.first);
  await tester.pumpAndSettle();
  if (find.byType(TextField).evaluate().isEmpty) {
    fail('RED[E-6:no-confirmation-field] Delete account opened no text field');
  }
}

Finder get _deleteButton => find.widgetWithText(FilledButton, 'Delete my account');

bool _enabled(WidgetTester tester) =>
    tester.widget<FilledButton>(_deleteButton).onPressed != null;

/// Any sentence telling the user their data is untouched.
final _saysNothingDeleted =
    find.textContaining(RegExp(r"nothing was deleted|hasn't been deleted", caseSensitive: false));

Future<void> _confirmAndDelete(WidgetTester tester, _Answer answer) async {
  _backend.answer = answer;
  await _openDeleteAccount(tester);
  await tester.enterText(find.byType(TextField), 'DELETE');
  await tester.pump();
  await tester.tap(_deleteButton);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final gi = GetIt.instance;
    await gi.reset();
    setupDependencies();
    _auth = _SignedInAuthService();
    gi.unregister<AuthService>();
    gi.registerSingleton<AuthService>(_auth);
    final api = ApiClient();
    _backend = _Backend(_Answer.ok)..attach(api);
    gi.unregister<ApiClient>();
    gi.registerSingleton<ApiClient>(api);
    if (gi.isRegistered<ProfileService>()) gi.unregister<ProfileService>();
    gi.registerLazySingleton<ProfileService>(() => ProfileService(gi<ApiClient>()));
    resetRouter();
    resetPerfNavigatorObserver();
  });

  tearDown(() async {
    resetRouter();
    resetPerfNavigatorObserver();
    await GetIt.instance.reset();
  });

  testWidgets('Profile → Delete account opens a typed confirmation', (tester) async {
    await _openDeleteAccount(tester);
    expect(_deleteButton, findsOneWidget);
    expect(find.textContaining("can't be undone"), findsOneWidget);
  });

  testWidgets('button stays disabled until DELETE is typed exactly', (tester) async {
    await _openDeleteAccount(tester);
    expect(_enabled(tester), isFalse);

    await tester.enterText(find.byType(TextField), 'delete');
    await tester.pump();
    expect(_enabled(tester), isFalse, reason: 'lower-case must not arm it');

    await tester.enterText(find.byType(TextField), 'DELETE ');
    await tester.pump();
    expect(_enabled(tester), isFalse, reason: 'exact match only');

    await tester.tap(_deleteButton, warnIfMissed: false);
    await tester.pump();
    expect(_backend.deletes, isEmpty);

    await tester.enterText(find.byType(TextField), 'DELETE');
    await tester.pump();
    expect(_enabled(tester), isTrue);
  });

  testWidgets('one confirmation sends one request, then signs out to login',
      (tester) async {
    _backend.answer = _Answer.slowOk;
    await _openDeleteAccount(tester);
    await tester.enterText(find.byType(TextField), 'DELETE');
    await tester.pump();

    await tester.tap(_deleteButton);
    await tester.pump();
    await tester.tap(_deleteButton, warnIfMissed: false);
    await tester.pump();
    await tester.pumpAndSettle(const Duration(milliseconds: 50));

    expect(_backend.deletes, hasLength(1));
    expect(_backend.deletes.single.data, {'confirmation': 'DELETE'});
    expect(_auth.logoutCalls, 1);
    expect(appRouter.state.matchedLocation, '/login');
    expect(find.text('Your account has been deleted.'), findsOneWidget);
  });

  // Failure copy may say "nothing was deleted" only where the server
  // answered with a refusal raised before any change, or after a rollback.
  // A timeout or a 500 can follow a commit (the response was lost, or the
  // commit failed after Auth0 deleted the identity), so there it must not.
  testWidgets('not provisioned (503 / 46): stays signed in, nothing was deleted, no fallback link',
      (tester) async {
    await _confirmAndDelete(tester, _Answer.unavailable);

    expect(_auth.logoutCalls, 0);
    expect(_saysNothingDeleted, findsOneWidget);
    // The only fallback is the operator script, which does not do what this
    // screen describes (debug-dlshared1), so the app points nowhere else.
    expect(find.textContaining('palateful.app/delete-account'), findsNothing);
    expect(appRouter.state.matchedLocation, '/profile/delete-account');
  });

  testWidgets('Auth0 failed (503 / 47): rolled back, says the data is untouched, can retry',
      (tester) async {
    await _confirmAndDelete(tester, _Answer.failed);

    expect(_auth.logoutCalls, 0);
    expect(_saysNothingDeleted, findsOneWidget);
    expect(_enabled(tester), isTrue, reason: 'the user can try again');
  });

  testWidgets('network failure: stays signed in, does not claim nothing was deleted',
      (tester) async {
    await _confirmAndDelete(tester, _Answer.networkError);

    expect(_auth.logoutCalls, 0);
    expect(_saysNothingDeleted, findsNothing);
    expect(find.textContaining("couldn't confirm"), findsOneWidget);
    expect(_enabled(tester), isTrue, reason: 'the user can try again');
  });

  testWidgets('server error (500): does not claim nothing was deleted', (tester) async {
    await _confirmAndDelete(tester, _Answer.serverError);

    expect(_auth.logoutCalls, 0);
    expect(_saysNothingDeleted, findsNothing);
    expect(find.textContaining("couldn't confirm"), findsOneWidget);
  });

  testWidgets('retry after a lost response (401 / 45): treated as deleted, signs out',
      (tester) async {
    await _confirmAndDelete(tester, _Answer.alreadyDeleted);

    expect(_auth.logoutCalls, 1);
    expect(appRouter.state.matchedLocation, '/login');
    expect(find.text('Your account has been deleted.'), findsOneWidget);
  });
}
