/// Shared fakes for the aicns2 widget tests.
///
/// The screens under test resolve `ApiClient` and `AuthService` from GetIt
/// (the pattern every add_recipe screen test already follows), so each test
/// registers these fakes in `setUp` and drops them in `tearDown`.
library;

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:get_it/get_it.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:palateful/core/ai_consent/ai_consent.dart';
import 'package:palateful/core/privacy_policy/privacy_policy.dart';
import 'package:palateful/core/services/api_client.dart';
import 'package:palateful/core/services/auth_service.dart';
import 'package:palateful/features/ai_consent/ai_consent_screen.dart';
import 'package:palateful/features/recipe_books/services/recipe_book_service.dart';
import 'package:palateful/features/recipes/add_recipe/batch_parser_service.dart';

Response<dynamic> fakeResponse(dynamic data, {int status = 200}) => Response(
      data: data,
      requestOptions: RequestOptions(path: ''),
      statusCode: status,
    );

/// The API's failure envelope for an `APIException`, as `main.py` renders
/// it: integer `error_code`, `error_message`, `data`, `retryable`.
DioException apiFailure(
  int status, {
  required Object errorCode,
  String message = 'refused',
  Map<String, dynamic> data = const {},
  bool? retryable,
}) {
  final req = RequestOptions(path: '/v1/test');
  return DioException(
    requestOptions: req,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: req,
      statusCode: status,
      data: {
        'error_code': errorCode,
        'error_message': message,
        'data': data,
        if (retryable != null) 'retryable': retryable,
      },
    ),
  );
}

/// 403 `AI_CONSENT_REQUIRED` exactly as `require_ai_consent` raises it.
DioException consentRequired({bool needsPrompt = false}) => apiFailure(
      403,
      errorCode: kAiConsentRequiredCode,
      message: 'This feature sends your content to an AI service, and AI '
          'features are turned off for your account. You can turn them on '
          'in Settings.',
      data: {'needs_prompt': needsPrompt},
      retryable: false,
    );

/// The `ai_consent` block of `/v1/users/me` for a given status.
Map<String, dynamic> aiConsentJson({
  required String status,
  String? version,
  String currentVersion = kAiConsentDisclosureVersion,
}) {
  final active = status == 'granted' && version == currentVersion;
  final needsPrompt =
      status == 'not_asked' || (status == 'granted' && !active);
  return {
    'status': status,
    'active': active,
    'version': version,
    'decided_at': status == 'not_asked' ? null : '2026-12-11T20:00:00Z',
    'current_version': currentVersion,
    'needs_prompt': needsPrompt,
  };
}

AiConsentState aiState(String status, {String? version}) =>
    AiConsentState.fromJson(aiConsentJson(status: status, version: version));

/// The `privacy_policy` block of `/v1/users/me`, computed the way the server
/// does (`privacy_policy_needs_notice`): never told, or told about an older
/// version, is due a notice.
Map<String, dynamic> privacyPolicyJson({
  required String? notified,
  String current = kPrivacyPolicyVersion,
}) {
  List<int>? key(String? v) {
    if (v == null) return null;
    final parts = v.split('.');
    if (parts.any((p) => p.isEmpty || int.tryParse(p) == null)) return null;
    return parts.map(int.parse).toList();
  }

  bool older(List<int> a, List<int> b) {
    for (var i = 0; i < a.length && i < b.length; i++) {
      if (a[i] != b[i]) return a[i] < b[i];
    }
    return a.length < b.length;
  }

  final notifiedKey = key(notified);
  final needsNotice = notifiedKey == null || older(notifiedKey, key(current)!);
  return {
    'current_version': current,
    'notified_version': notified,
    'notified_at': notified == null ? null : '2026-12-11T20:00:00Z',
    'needs_notice': needsNotice,
  };
}

final AiConsentState declinedState = aiState('declined');
final AiConsentState grantedState =
    aiState('granted', version: kAiConsentDisclosureVersion);
final AiConsentState notAskedState = aiState('not_asked');

/// `AuthService` with the Auth0 plumbing left alone (its constructor is a
/// value holder until a method is called) and the two session facts the
/// router reads pinned.
class StubAuthService extends AuthService {
  StubAuthService({
    this.authenticated = true,
    this.onboarded = true,
    AiConsentState? aiConsent,
  }) {
    if (aiConsent != null) updateAiConsentState(aiConsent);
  }

  bool authenticated;
  bool onboarded;

  @override
  bool get isAuthenticated => authenticated;

  @override
  bool get hasCompletedOnboarding => onboarded;

  @override
  String? get accessToken => 'test-token';
}

/// What the server holds for the user. `setConsent` applies the same
/// transition rules as `SetAiConsent.execute`.
class FakeConsentServer {
  FakeConsentServer({this.status = 'not_asked', this.version});

  String status;
  String? version;

  /// When false, a PUT is acknowledged but the record is not kept — the
  /// "lost write" the exactly-once test uses as its negative control.
  bool persist = true;

  /// pvnote1: the policy version the server has recorded this user as told
  /// about (null = never, as for every pre-pvnote1 account), and the version
  /// it calls current. Defaults to "told", like a new account.
  String? privacyNotifiedVersion = kPrivacyPolicyVersion;
  String privacyCurrentVersion = kPrivacyPolicyVersion;

  /// When false, the notice PUT is acknowledged but not kept (negative
  /// control for the once-only notice).
  bool privacyPersist = true;

  /// When false, `/me` carries no `privacy_policy` block, as a server that
  /// predates pvnote1 would send.
  bool servesPrivacyPolicy = true;

  Map<String, dynamic> me() => {
        'id': 'user-1',
        'name': 'Test User',
        'email': 'test@example.com',
        'has_completed_onboarding': true,
        'is_admin': false,
        'ai_consent': aiConsentJson(status: status, version: version),
        if (servesPrivacyPolicy)
          'privacy_policy': privacyPolicyJson(
            notified: privacyNotifiedVersion,
            current: privacyCurrentVersion,
          ),
      };

  /// `PUT /v1/users/me/privacy-policy-notice`, with the server's rules: the
  /// version must be the current one (409 otherwise), a repeat is a no-op.
  Map<String, dynamic> acknowledgePrivacyPolicy(String version) {
    if (version != privacyCurrentVersion) {
      throw apiFailure(
        409,
        errorCode: kPrivacyPolicyVersionMismatchCode,
        message: 'This app describes a different version of the privacy '
            'policy than the current one.',
        data: {'current_version': privacyCurrentVersion},
        retryable: false,
      );
    }
    if (privacyPersist) privacyNotifiedVersion = version;
    return privacyPolicyJson(notified: version, current: privacyCurrentVersion);
  }

  Map<String, dynamic> setConsent({
    required bool granted,
    required String disclosureVersion,
  }) {
    if (granted && disclosureVersion != kAiConsentDisclosureVersion) {
      throw apiFailure(
        409,
        errorCode: kAiConsentVersionMismatchCode,
        message: 'The AI disclosure you were shown is out of date.',
        data: {'current_version': kAiConsentDisclosureVersion},
        retryable: false,
      );
    }
    final String next;
    if (granted) {
      next = 'granted';
    } else if (status == 'granted' || status == 'withdrawn') {
      next = 'withdrawn';
    } else {
      next = 'declined';
    }
    if (persist) {
      status = next;
      version = disclosureVersion;
      return aiConsentJson(status: status, version: version);
    }
    return aiConsentJson(status: next, version: disclosureVersion);
  }
}

/// Records every consent call; everything else is a stub a screen can boot
/// against. [server] drives `getMe` and `setAiConsent`; [setConsentError],
/// when set, makes the PUT throw instead.
class RecordingApiClient extends ApiClient {
  RecordingApiClient({
    FakeConsentServer? server,
    this.setConsentError,
    this.setConsentDelay,
    this.acknowledgePrivacyError,
    this.recipeBooks = const [
      {'id': 'book-1', 'name': 'Dinners', 'is_owner': true, 'role': 'owner'},
    ],
    this.startImportError,
    this.startImportResponse = const {'id': 'job-1', 'status': 'pending'},
    this.importJobStatus = 'pending',
    this.importItems = const [],
    this.searchHits = const [],
  }) : server = server ?? FakeConsentServer();

  final FakeConsentServer server;
  final Object? setConsentError;
  final Duration? setConsentDelay;

  /// When set, the privacy-notice PUT throws this instead of answering.
  final Object? acknowledgePrivacyError;
  final List<Map<String, dynamic>> recipeBooks;
  final Object? startImportError;
  final Map<String, dynamic> startImportResponse;
  final String importJobStatus;
  final List<Map<String, dynamic>> importItems;
  final List<Map<String, dynamic>> searchHits;

  final List<Map<String, dynamic>> consentCalls = [];

  /// Every `acknowledgePrivacyPolicy` call's `version` (pvnote1).
  final List<String> privacyNoticeCalls = [];
  int getMeCalls = 0;
  int startImportCalls = 0;
  int searchCalls = 0;
  int retryCalls = 0;

  @override
  Future<Response> getMe() async {
    getMeCalls++;
    return fakeResponse(server.me());
  }

  @override
  Future<Response> setAiConsent({
    required bool granted,
    required String disclosureVersion,
  }) async {
    consentCalls.add({
      'granted': granted,
      'disclosure_version': disclosureVersion,
    });
    final delay = setConsentDelay;
    if (delay != null) await Future<void>.delayed(delay);
    final err = setConsentError;
    if (err != null) throw err;
    return fakeResponse(
      server.setConsent(granted: granted, disclosureVersion: disclosureVersion),
    );
  }

  @override
  Future<Response> acknowledgePrivacyPolicy({required String version}) async {
    privacyNoticeCalls.add(version);
    final err = acknowledgePrivacyError;
    if (err != null) throw err;
    return fakeResponse(server.acknowledgePrivacyPolicy(version));
  }

  @override
  Future<Response> getRecipeBooks({int limit = 20, int offset = 0}) async =>
      fakeResponse({'items': recipeBooks, 'total': recipeBooks.length});

  @override
  Future<Response> startImport(
    String bookId, {
    required String sourceType,
    String? url,
    List<String>? urls,
    List<String>? ocrTexts,
    String? rawText,
    String? fileBase64,
    String? fileName,
  }) async {
    startImportCalls++;
    final err = startImportError;
    if (err != null) throw err;
    return fakeResponse(startImportResponse);
  }

  @override
  Future<Response> getImportJob(String jobId) async =>
      fakeResponse({'id': jobId, 'status': importJobStatus});

  @override
  Future<Response> listImportItems(
    String jobId, {
    String? status,
    bool includeArchived = false,
  }) async =>
      fakeResponse({'items': importItems, 'total': importItems.length});

  @override
  Future<Response> retryImportItem(String itemId) async {
    retryCalls++;
    throw consentRequired();
  }

  @override
  Future<Response> search(
    String query, {
    int limit = 20,
    String? bookId,
    List<String>? tags,
    int? maxPrepTime,
    int? maxCookTime,
    String? scope,
  }) async {
    searchCalls++;
    return fakeResponse({
      'query': query,
      'my_recipes': searchHits,
      'public_recipes': <Map<String, dynamic>>[],
      'my_meals': <Map<String, dynamic>>[],
      'users': <Map<String, dynamic>>[],
    });
  }

  @override
  Future<Response> getFavorites() async => fakeResponse({'items': []});
}

/// Register the fakes the screens resolve from GetIt.
void registerFakes({
  required RecordingApiClient api,
  required AuthService auth,
}) {
  final gi = GetIt.instance;
  unregisterFakes();
  gi.registerSingleton<ApiClient>(api);
  gi.registerSingleton<AuthService>(auth);
  gi.registerLazySingleton<RecipeBookService>(() => RecipeBookService(api));
  gi.registerLazySingleton<BatchParserService>(() => BatchParserService());
}

void unregisterFakes() {
  final gi = GetIt.instance;
  if (gi.isRegistered<ApiClient>()) gi.unregister<ApiClient>();
  if (gi.isRegistered<AuthService>()) gi.unregister<AuthService>();
  if (gi.isRegistered<RecipeBookService>()) gi.unregister<RecipeBookService>();
  if (gi.isRegistered<BatchParserService>()) {
    gi.unregister<BatchParserService>();
  }
}

/// Stub destination pages, so `go('/profile')` and friends are observable.
Widget stubPage(String label) => Scaffold(body: Center(child: Text(label)));

/// A router with the real `/ai-consent` and `/onboarding/ai-consent` route
/// builders and stub destinations for everywhere they can lead.
GoRouter consentTestRouter({
  String initialLocation = '/',
  String? Function(BuildContext, GoRouterState)? redirect,
  Listenable? refreshListenable,
  List<RouteBase> extraRoutes = const [],
}) {
  return GoRouter(
    initialLocation: initialLocation,
    redirect: redirect,
    refreshListenable: refreshListenable,
    routes: [
      GoRoute(path: '/', builder: (_, _) => stubPage('HOME')),
      GoRoute(path: '/search', builder: (_, _) => stubPage('SEARCH')),
      GoRoute(path: '/pantry', builder: (_, _) => stubPage('PANTRY')),
      GoRoute(path: '/profile', builder: (_, _) => stubPage('PROFILE')),
      GoRoute(path: '/login', builder: (_, _) => stubPage('LOGIN')),
      GoRoute(
        path: '/onboarding/welcome',
        builder: (_, _) => stubPage('WELCOME'),
      ),
      GoRoute(
        path: '/onboarding/start',
        builder: (_, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return stubPage(
            'START name=${extra?['name']} '
            'notif=${extra?['notification_permission_status']}',
          );
        },
      ),
      GoRoute(
        path: '/onboarding/ai-consent',
        builder: (_, state) => aiConsentScreenFromRouteState(
          state,
          mode: AiConsentScreenMode.onboarding,
        ),
      ),
      GoRoute(
        path: '/ai-consent',
        builder: (_, state) => aiConsentScreenFromRouteState(state),
      ),
      GoRoute(
        path: '/recipes/add/text',
        builder: (_, _) => stubPage('TEXT'),
      ),
      ...extraRoutes,
    ],
  );
}

/// Pump a few frames with real-ish time so post-frame callbacks and short
/// futures settle without `pumpAndSettle` (some screens animate forever).
Future<void> settle(WidgetTester tester, {int frames = 6}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Scroll [finder] into the 800x600 test viewport, then tap it. The consent
/// screen's buttons sit below its disclosure copy, off the default surface.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
}
