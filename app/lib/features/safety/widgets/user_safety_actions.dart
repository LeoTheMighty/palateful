import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/state/mutation_failure_copy.dart';
import '../../../core/state/mutation_snackbar.dart';
import '../../profile/providers/profile_provider.dart';
import '../services/user_safety_service.dart';
import 'report_sheet.dart';

/// Popup-menu values for the two user actions. String-typed so screens
/// with an existing `PopupMenuButton<String>` (member lists) can append
/// [userSafetyMenuItems] to their own items and route through
/// [handleUserSafetySelection].
const String kReportUserMenuValue = 'safety:report_user';
const String kBlockUserMenuValue = 'safety:block_user';

/// The body of the block confirmation. Every clause is something the
/// backend does (`docs/BLOCK_AND_REPORT.md`, "What a block does"); keep it
/// that way — a promise here that the server does not keep is a bug.
String blockConfirmationBody(String displayName) =>
    "Neither of you will be able to send the other friend requests or "
    "invitations, add the other to a book or list, or join through the "
    "other's invite links, and you won't see each other in search. Any "
    "friendship, friend requests and pending invitations between you are "
    "removed.\n\n"
    "Books, lists and calendars you already share stay shared until one of "
    "you leaves or is removed.\n\n"
    "$displayName isn't notified. You can unblock them in Profile → "
    "Blocked users.";

List<PopupMenuEntry<String>> userSafetyMenuItems(
  BuildContext context,
  String displayName,
) {
  final error = Theme.of(context).colorScheme.error;
  return [
    PopupMenuItem<String>(
      value: kReportUserMenuValue,
      child: Row(
        children: [
          const Icon(Icons.flag_outlined),
          const SizedBox(width: 8),
          Flexible(child: Text('Report $displayName')),
        ],
      ),
    ),
    PopupMenuItem<String>(
      value: kBlockUserMenuValue,
      child: Row(
        children: [
          Icon(Icons.block, color: error),
          const SizedBox(width: 8),
          Flexible(
            child: Text('Block $displayName', style: TextStyle(color: error)),
          ),
        ],
      ),
    ),
  ];
}

/// Runs the action for a [userSafetyMenuItems] value. Returns false for a
/// value that is not one of ours, so a screen's own handler can fall
/// through to its other cases.
bool handleUserSafetySelection(
  BuildContext context,
  String value, {
  required String userId,
  required String displayName,
  VoidCallback? onBlocked,
}) {
  if (value == kReportUserMenuValue) {
    showReportSheet(
      context,
      targetType: ReportTargetType.user,
      targetId: userId,
      title: 'Report $displayName',
    );
    return true;
  }
  if (value == kBlockUserMenuValue) {
    confirmAndBlockUser(context, userId: userId, displayName: displayName)
        .then((blocked) {
      if (blocked) onBlocked?.call();
    });
    return true;
  }
  return false;
}

/// "⋮" menu with Report and Block for another user. Renders nothing for
/// the signed-in user's own id (once the profile has loaded).
class UserSafetyMenu extends ConsumerWidget {
  const UserSafetyMenu({
    super.key,
    required this.userId,
    required this.displayName,
    this.onBlocked,
  });

  final String userId;
  final String displayName;

  /// Called after a block succeeds, for a screen with nothing left to show
  /// (the invite-link preview pops). Lists react to [UserBlocked] instead.
  final VoidCallback? onBlocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(profileProvider).value?['id']?.toString();
    if (userId.isEmpty || me == userId) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      key: Key('user_safety_menu_$userId'),
      tooltip: 'Report or block $displayName',
      icon: const Icon(Icons.more_vert),
      onSelected: (value) => handleUserSafetySelection(
        context,
        value,
        userId: userId,
        displayName: displayName,
        onBlocked: onBlocked,
      ),
      itemBuilder: (context) => userSafetyMenuItems(context, displayName),
    );
  }
}

/// Opens the report sheet for [targetId] and sends what the user enters.
Future<void> showReportSheet(
  BuildContext context, {
  required ReportTargetType targetType,
  required String targetId,
  required String title,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => ReportSheet(
      title: title,
      onSubmit: (draft) => _sendReport(
        context,
        targetType: targetType,
        targetId: targetId,
        draft: draft,
      ),
    ),
  );
}

Future<void> _sendReport(
  BuildContext context, {
  required ReportTargetType targetType,
  required String targetId,
  required ReportDraft draft,
  ScaffoldMessengerState? messenger,
}) async {
  // Captured before the await: the surface that opened the sheet may be
  // gone by the time the request returns, and a Retry runs after that.
  final host = messenger ?? ScaffoldMessenger.maybeOf(context);
  try {
    await UserSafetyService.resolve().report(
      targetType: targetType,
      targetId: targetId,
      reason: draft.reason,
      details: draft.details,
    );
    if (host == null || !host.mounted) return;
    host
      ..removeCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Report sent to the Palateful team.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  } catch (e) {
    // No messenger means no surface to tell; there is nothing to show on.
    if (host == null || !host.mounted) return;
    showMutationFailureSnackbar(
      host.context,
      MutationType.submitReport,
      () => _sendReport(
        context,
        targetType: targetType,
        targetId: targetId,
        draft: draft,
        messenger: host,
      ),
      suffix: _limitSuffix(e),
      messenger: host,
    );
  }
}

/// Asks for confirmation, then blocks. Returns true when the block is in
/// place (including one that already existed).
Future<bool> confirmAndBlockUser(
  BuildContext context, {
  required String userId,
  required String displayName,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final error = Theme.of(dialogContext).colorScheme.error;
      return AlertDialog(
        title: Text('Block $displayName?'),
        content: SingleChildScrollView(
          child: Text(blockConfirmationBody(displayName)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('confirm_block_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Block', style: TextStyle(color: error)),
          ),
        ],
      );
    },
  );
  if (confirmed != true || !context.mounted) return false;
  return _block(context, userId: userId, displayName: displayName);
}

Future<bool> _block(
  BuildContext context, {
  required String userId,
  required String displayName,
  ScaffoldMessengerState? messenger,
}) async {
  // Captured before the await: a list that drops the person on
  // [UserBlocked] unmounts the row whose menu started this, and a Retry
  // runs after that.
  final host = messenger ?? ScaffoldMessenger.maybeOf(context);
  try {
    await UserSafetyService.resolve().blockUser(userId);
    if (host != null && host.mounted) {
      host
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Blocked $displayName'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
    return true;
  } catch (e) {
    if (host == null || !host.mounted) return false;
    showMutationFailureSnackbar(
      host.context,
      MutationType.blockUser,
      () => _block(
        context,
        userId: userId,
        displayName: displayName,
        messenger: host,
      ),
      suffix: _limitSuffix(e),
      messenger: host,
    );
    return false;
  }
}

/// The server allows 20 blocks and 20 reports per rolling 24 hours
/// (`MAX_REQUESTS_PER_DAY`); retrying sooner cannot succeed, so say so.
String? _limitSuffix(Object error) {
  if (error is DioException && error.response?.statusCode == 429) {
    return ' — daily limit reached';
  }
  return null;
}
