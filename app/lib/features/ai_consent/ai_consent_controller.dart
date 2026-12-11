import '../../core/ai_consent/ai_consent.dart';
import '../../core/di/injection.dart';
import '../../core/services/api_client.dart';
import '../../core/services/auth_service.dart';

/// Records the user's AI-consent answer (aicns2) and keeps [AuthService] —
/// which the router and every gated entry point read — in step with the
/// server's reply.
///
/// Thin on purpose: the decision lives on the server (`aicns1`), this only
/// sends `PUT /v1/users/me/ai-consent` with the disclosure version this
/// build showed, and stores what comes back. Errors propagate to the
/// caller, which owns the user-facing copy; nothing is swallowed here.
class AiConsentController {
  AiConsentController({ApiClient? apiClient, AuthService? authService})
      : _apiClient = apiClient ?? getIt<ApiClient>(),
        _authService = authService ?? getIt<AuthService>();

  final ApiClient _apiClient;
  final AuthService _authService;

  /// Grant ([granted] true) or decline / withdraw ([granted] false) consent
  /// for the disclosure this build shows, [kAiConsentDisclosureVersion].
  ///
  /// Throws a `DioException` on failure; decode it with
  /// [aiConsentErrorFrom] — a 409 [AiConsentVersionMismatchError] means the
  /// app is out of date, not that the user did anything wrong.
  Future<AiConsentState> setConsent({required bool granted}) async {
    final response = await _apiClient.setAiConsent(
      granted: granted,
      disclosureVersion: kAiConsentDisclosureVersion,
    );
    final body = response.data;
    final state = body is Map
        ? AiConsentState.fromJson(Map<String, dynamic>.from(body))
        : null;
    if (state == null) {
      throw StateError(
        'PUT /v1/users/me/ai-consent returned no consent state '
        '(status ${response.statusCode})',
      );
    }
    _authService.updateAiConsentState(state);
    return state;
  }
}
