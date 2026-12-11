import 'package:dio/dio.dart';

/// AI consent (aicns2, Apple 5.1.2(i)) — the app's view of the record that
/// `aicns1` keeps on the server.
///
/// One consent covers every feature that sends user content to a
/// third-party AI provider (OpenAI, Anthropic): chat, AI-backed imports,
/// recipe vibes and embeddings, and the semantic tier of search. The server
/// is the only source of truth for whether the user has been asked:
/// `GET /v1/users/me` → `ai_consent.needs_prompt` drives the one-time
/// prompt, and the app keeps no "have we asked?" state of its own on the
/// device. See `docs/AI_CONSENT.md`.

/// The disclosure version the consent screen shows. Must equal
/// `AI_CONSENT_VERSION` in `libraries/utils/utils/models/user.py`; a grant
/// of any other version is refused with
/// [kAiConsentVersionMismatchCode] (the app is showing outdated text).
/// Bump both together when the disclosure copy changes materially.
const String kAiConsentDisclosureVersion = '2026-12-11';

/// `ErrorCode.AI_CONSENT_REQUIRED` — HTTP 403 from a gated endpoint.
const int kAiConsentRequiredCode = 320;

/// `ErrorCode.AI_CONSENT_VERSION_MISMATCH` — HTTP 409 from
/// `PUT /v1/users/me/ai-consent` when `disclosure_version` is stale.
const int kAiConsentVersionMismatchCode = 321;

/// The string form of [kAiConsentRequiredCode], carried by import items
/// (`error_code`) and chat SSE `error` events (`code`).
const String kAiConsentRequiredStringCode = 'AI_CONSENT_REQUIRED';

/// Where the user changes the choice later. Rendered in every refusal.
const String kAiConsentSettingsPath = '/profile';

enum AiConsentStatus {
  notAsked,
  granted,
  declined,
  withdrawn;

  static AiConsentStatus fromWire(Object? raw) {
    switch (raw) {
      case 'granted':
        return AiConsentStatus.granted;
      case 'declined':
        return AiConsentStatus.declined;
      case 'withdrawn':
        return AiConsentStatus.withdrawn;
      default:
        return AiConsentStatus.notAsked;
    }
  }
}

/// `ai_consent` as `GET /v1/users/me` and `PUT /v1/users/me/ai-consent`
/// return it.
class AiConsentState {
  const AiConsentState({
    required this.status,
    required this.active,
    required this.needsPrompt,
    required this.currentVersion,
    this.version,
    this.decidedAt,
  });

  final AiConsentStatus status;

  /// What the server enforces: true only for a grant of [currentVersion].
  final bool active;

  /// Show the consent screen: never answered, or granted an older
  /// disclosure. A decline or withdrawal is an answer and is not re-asked.
  final bool needsPrompt;

  /// The disclosure version the server currently requires for a grant.
  final String currentVersion;

  /// The disclosure version the user answered, if they have.
  final String? version;
  final DateTime? decidedAt;

  factory AiConsentState.fromJson(Map<String, dynamic> json) {
    final decidedAtRaw = json['decided_at'];
    return AiConsentState(
      status: AiConsentStatus.fromWire(json['status']),
      active: json['active'] == true,
      needsPrompt: json['needs_prompt'] == true,
      currentVersion:
          json['current_version']?.toString() ?? kAiConsentDisclosureVersion,
      version: json['version']?.toString(),
      decidedAt:
          decidedAtRaw is String ? DateTime.tryParse(decidedAtRaw) : null,
    );
  }

  /// The `ai_consent` block of a `/v1/users/me` body, or null when the
  /// server predates `aicns1` and sent none.
  static AiConsentState? fromMe(Object? me) {
    if (me is! Map) return null;
    final block = me['ai_consent'];
    if (block is! Map) return null;
    return AiConsentState.fromJson(Map<String, dynamic>.from(block));
  }

  @override
  String toString() =>
      'AiConsentState(status: ${status.name}, active: $active, '
      'needsPrompt: $needsPrompt, version: $version, '
      'currentVersion: $currentVersion)';
}

/// A typed AI-consent refusal, decoded from an API error.
sealed class AiConsentError {
  const AiConsentError(this.message);

  /// The server's `error_message`, when it sent one.
  final String? message;
}

/// 403 `AI_CONSENT_REQUIRED`: the user has not granted (unanswered,
/// declined, withdrawn, or granted an older disclosure).
class AiConsentRequiredError extends AiConsentError {
  const AiConsentRequiredError({required this.needsPrompt, String? message})
      : super(message);

  /// `data.needs_prompt`: true means "show the consent screen", false means
  /// "the user said no — point at Settings".
  final bool needsPrompt;
}

/// 409 `AI_CONSENT_VERSION_MISMATCH`: this build's disclosure text is older
/// than what the server requires. Only an app update fixes it.
class AiConsentVersionMismatchError extends AiConsentError {
  const AiConsentVersionMismatchError({this.currentVersion, String? message})
      : super(message);

  final String? currentVersion;
}

/// Decode [error] into a typed consent refusal, or null when it is
/// anything else. Reads the API's failure envelope
/// (`{error_code, error_message, data}`); `error_code` is the integer
/// `ErrorCode` value, and the string form is accepted defensively.
AiConsentError? aiConsentErrorFrom(Object? error) {
  if (error is! DioException) return null;
  final body = _asMap(error.response?.data);
  if (body == null) return null;
  final code = body['error_code'];
  final data = _asMap(body['data']) ?? const <String, dynamic>{};
  final message = body['error_message'] is String
      ? body['error_message'] as String
      : null;
  if (code == kAiConsentRequiredCode ||
      code == kAiConsentRequiredStringCode ||
      code == '$kAiConsentRequiredCode') {
    return AiConsentRequiredError(
      // A missing flag means an older server; the safe reading is "they
      // have not been asked", which opens the screen rather than a
      // dead-end dialog.
      needsPrompt: data['needs_prompt'] != false,
      message: message,
    );
  }
  if (code == kAiConsentVersionMismatchCode ||
      code == 'AI_CONSENT_VERSION_MISMATCH' ||
      code == '$kAiConsentVersionMismatchCode') {
    return AiConsentVersionMismatchError(
      currentVersion: data['current_version']?.toString(),
      message: message,
    );
  }
  return null;
}

/// True when [error] is the 403 `AI_CONSENT_REQUIRED` refusal.
bool isAiConsentRequired(Object? error) =>
    aiConsentErrorFrom(error) is AiConsentRequiredError;

Map<String, dynamic>? _asMap(Object? data) {
  if (data is Map<String, dynamic>) return data;
  if (data is Map) return Map<String, dynamic>.from(data);
  return null;
}
