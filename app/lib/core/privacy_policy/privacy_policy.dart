/// Privacy-policy update notice (pvnote1, policy §9) — the app's view of the
/// record the server keeps on the user.
///
/// Policy §9 promises: "When we make a material change … the app tells you
/// the next time you open it, with a link to this page." The server is the
/// only source of truth for whether this user has been told:
/// `GET /v1/users/me` → `privacy_policy.needs_notice` drives the one-time
/// notice, `PUT /v1/users/me/privacy-policy-notice` records that it was
/// shown, and the app keeps no "have we told them?" state of its own on the
/// device. See `docs/PRIVACY_POLICY_NOTICE.md`.
library;

/// The policy version this build describes. Must equal the `Version X.Y` on
/// `app/web/privacy.html` and `PRIVACY_POLICY_VERSION` in
/// `libraries/utils/utils/models/user.py`;
/// `tools/privacy-policy-version-check.py` fails CI when the three disagree.
/// Bump all three, and [kPrivacyPolicyWhatChanged], in the PR that changes
/// the policy materially.
const String kPrivacyPolicyVersion = '1.1';

/// Where the policy lives. The notice and the AI-consent screen link it.
const String kPrivacyPolicyUrl = 'https://palateful.app/privacy';

/// The notice's headline.
const String kPrivacyPolicyNoticeTitle = 'We updated our Privacy Policy';

/// "What changed in [kPrivacyPolicyVersion]", in two lines: a summary of the
/// page's own "What changed" box, not a substitute for it — the link is the
/// point of the notice.
const List<String> kPrivacyPolicyWhatChanged = <String>[
  'AI assistant conversations and performance, error and crash reports are '
      'stored with your account (version 1.0 called them anonymous).',
  'AI features send what you import to OpenAI only after you agree, and you '
      'can delete your account in the app.',
];

/// `ErrorCode.PRIVACY_POLICY_VERSION_MISMATCH` — HTTP 409 from
/// `PUT /v1/users/me/privacy-policy-notice` when this build's
/// [kPrivacyPolicyVersion] is not the version the server calls current.
const int kPrivacyPolicyVersionMismatchCode = 322;

/// `privacy_policy` as `GET /v1/users/me` and
/// `PUT /v1/users/me/privacy-policy-notice` return it.
class PrivacyPolicyState {
  const PrivacyPolicyState({
    required this.currentVersion,
    required this.needsNotice,
    this.notifiedVersion,
    this.notifiedAt,
  });

  /// The `Version X.Y` the server says is live on the page right now.
  final String currentVersion;

  /// Show the notice: this user was never told, or was told about an older
  /// version. Server-computed; the app does not re-derive it.
  final bool needsNotice;

  /// The version this user was last told about, if any.
  final String? notifiedVersion;
  final DateTime? notifiedAt;

  factory PrivacyPolicyState.fromJson(Map<String, dynamic> json) {
    final notifiedAtRaw = json['notified_at'];
    return PrivacyPolicyState(
      currentVersion: json['current_version']?.toString() ?? '',
      // Absent reads as false: a missing flag must never show a notice.
      needsNotice: json['needs_notice'] == true,
      notifiedVersion: json['notified_version']?.toString(),
      notifiedAt:
          notifiedAtRaw is String ? DateTime.tryParse(notifiedAtRaw) : null,
    );
  }

  /// The `privacy_policy` block of a `/v1/users/me` body, or null when the
  /// server predates pvnote1 and sent none.
  static PrivacyPolicyState? fromMe(Object? me) {
    if (me is! Map) return null;
    return fromWire(me['privacy_policy']);
  }

  /// A bare `privacy_policy` object (the PUT's response body), or null when
  /// [data] is not one.
  static PrivacyPolicyState? fromWire(Object? data) {
    if (data is! Map) return null;
    return PrivacyPolicyState.fromJson(Map<String, dynamic>.from(data));
  }

  @override
  String toString() =>
      'PrivacyPolicyState(currentVersion: $currentVersion, '
      'needsNotice: $needsNotice, notifiedVersion: $notifiedVersion)';
}

/// Whether to show the notice now. A pure function, so the rule is
/// unit-testable without a widget tree:
///
///  - the server says this user has not been told about the current
///    version ([PrivacyPolicyState.needsNotice]);
///  - the version the server calls current is the one this build describes
///    ([appVersion], normally [kPrivacyPolicyVersion]) — otherwise the
///    "what changed" copy would be about a different page, and the build
///    that carries the right copy is the one that should tell them;
///  - the AI-consent prompt is not due: if both are, consent goes first
///    (aicns2's `resolveAuthRedirect` sends them to the consent screen) and
///    the notice shows after it, once `needs_prompt` has flipped.
///
/// Unknown state — no `/me` read yet, or a server that predates pvnote1 —
/// is false: a cold start that could not reach `/me` must not nag.
bool shouldShowPrivacyPolicyNotice({
  required PrivacyPolicyState? state,
  required bool aiConsentNeedsPrompt,
  String appVersion = kPrivacyPolicyVersion,
}) {
  if (state == null) return false;
  if (aiConsentNeedsPrompt) return false;
  if (state.currentVersion != appVersion) return false;
  return state.needsNotice;
}
