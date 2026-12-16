import '../../../core/di/injection.dart';
import '../../../core/services/api_client.dart';
import '../../../core/state/mutation_bus.dart';

/// What a report is about. [wire] is the server's `target_type`
/// (`services/api/src/api/v1/report/create_report.py`).
enum ReportTargetType {
  user('user'),
  recipe('recipe');

  const ReportTargetType(this.wire);

  final String wire;
}

/// The fixed reasons the server accepts, in display order. [wire] is the
/// server's `reason` literal; renaming a case must not change it.
enum ReportReason {
  spam('spam', 'Spam'),
  harassment('harassment', 'Harassment or bullying'),
  inappropriate('inappropriate', 'Inappropriate content'),
  impersonation('impersonation', 'Pretending to be someone'),
  other('other', 'Something else');

  const ReportReason(this.wire, this.label);

  final String wire;
  final String label;
}

/// One row of `GET /v1/users/me/blocks`.
class BlockedUser {
  const BlockedUser({
    required this.id,
    this.username,
    this.name,
    this.picture,
    this.blockedAt,
  });

  factory BlockedUser.fromJson(Map<String, dynamic> json) {
    final user = Map<String, dynamic>.from(json['user'] as Map);
    final blockedAt = json['blocked_at'] as String?;
    return BlockedUser(
      id: user['id'].toString(),
      username: user['username'] as String?,
      name: user['name'] as String?,
      picture: user['picture'] as String?,
      blockedAt: blockedAt != null ? DateTime.tryParse(blockedAt) : null,
    );
  }

  final String id;
  final String? username;
  final String? name;
  final String? picture;
  final DateTime? blockedAt;

  String get displayName => userDisplayName(username: username, name: name);
}

/// `@username`, else the name, else a neutral fallback. Every block and
/// report surface names the person the same way.
String userDisplayName({String? username, String? name}) {
  if (username != null && username.isNotEmpty) return '@$username';
  if (name != null && name.isNotEmpty) return name;
  return 'this person';
}

/// Block, unblock and report (Apple guideline 1.2; backend `ugcrb1`,
/// `docs/BLOCK_AND_REPORT.md`).
///
/// Emits [UserBlocked] / [UserUnblocked] on the success branch only
/// (MutationBus Locked Decision #1). Errors propagate: the UI handler
/// shows `showMutationFailureSnackbar`. Nothing here queues offline — a
/// report that cannot be sent must say so, not claim it was saved.
class UserSafetyService {
  UserSafetyService(this._api);

  final ApiClient _api;

  /// The registered instance, or one over the registered [ApiClient]
  /// (widget tests register only a fake client).
  static UserSafetyService resolve() => getIt.isRegistered<UserSafetyService>()
      ? getIt<UserSafetyService>()
      : UserSafetyService(getIt<ApiClient>());

  Future<void> blockUser(String userId) async {
    await _api.blockUser(userId);
    emitMutation(UserBlocked(userId: userId));
  }

  Future<void> unblockUser(String userId) async {
    await _api.unblockUser(userId);
    emitMutation(UserUnblocked(userId: userId));
  }

  Future<List<BlockedUser>> listBlockedUsers() async {
    final response = await _api.listBlockedUsers();
    final data = Map<String, dynamic>.from(response.data as Map);
    final blocks = (data['blocks'] as List?) ?? const [];
    return [
      for (final row in blocks)
        BlockedUser.fromJson(Map<String, dynamic>.from(row as Map)),
    ];
  }

  Future<void> report({
    required ReportTargetType targetType,
    required String targetId,
    required ReportReason reason,
    String? details,
  }) async {
    // [details] arrives trimmed and blank-as-null from `ReportSheet`; the
    // server strips it again (`CreateReport.Params`).
    await _api.createReport(
      targetType: targetType.wire,
      targetId: targetId,
      reason: reason.wire,
      details: details,
    );
  }
}
