import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/services/error_reporter.dart';
import '../../core/state/mutation_failure_copy.dart';
import '../../core/state/mutation_snackbar.dart';
import '../../shared/widgets/error_banner.dart';
import 'providers/blocked_users_provider.dart';
import 'services/user_safety_service.dart';

/// Profile → Blocked users: everyone the signed-in user has blocked, with
/// Unblock (ugcrb2, Apple guideline 1.2).
class BlockedUsersScreen extends ConsumerWidget {
  const BlockedUsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final blocked = ref.watch(blockedUsersProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Blocked users'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
      ),
      body: blocked.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ErrorBanner(
                  message: 'Could not load blocked users. Please try again.',
                  detail: ErrorReporter.detail(error),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => ref.invalidate(blockedUsersProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (users) => RefreshIndicator(
          onRefresh: () => ref.refresh(blockedUsersProvider.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const _Explainer(),
              if (users.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: Text("You haven't blocked anyone.")),
                )
              else
                for (final user in users) _BlockedUserTile(user: user),
            ],
          ),
        ),
      ),
    );
  }
}

class _Explainer extends StatelessWidget {
  const _Explainer();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        "You and the people you block can't send each other friend requests "
        "or invitations, and you don't see each other in search. Unblocking "
        "doesn't restore a removed friendship or cancelled invitations.",
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _BlockedUserTile extends StatefulWidget {
  const _BlockedUserTile({required this.user});

  final BlockedUser user;

  @override
  State<_BlockedUserTile> createState() => _BlockedUserTileState();
}

class _BlockedUserTileState extends State<_BlockedUserTile> {
  bool _busy = false;

  Future<void> _unblock() async {
    final name = widget.user.displayName;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Unblock $name?'),
        content: Text(
          '$name will be able to find you in search and send you friend '
          'requests and invitations again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('confirm_unblock_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Unblock'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _send();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await UserSafetyService.resolve().unblockUser(widget.user.id);
      messenger
        ?..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Unblocked ${widget.user.displayName}'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMutationFailureSnackbar(context, MutationType.unblockUser, _send);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final user = widget.user;
    final secondary = user.username != null ? user.name : null;
    return ListTile(
      key: Key('blocked_user_${user.id}'),
      leading: CircleAvatar(
        backgroundColor: colorScheme.surfaceContainerHighest,
        backgroundImage:
            user.picture != null ? NetworkImage(user.picture!) : null,
        child: user.picture == null
            ? Icon(Icons.person, color: colorScheme.onSurfaceVariant)
            : null,
      ),
      title: Text(user.displayName),
      subtitle: secondary != null ? Text(secondary) : null,
      trailing: TextButton(
        key: Key('unblock_${user.id}'),
        onPressed: _busy ? null : _unblock,
        child: const Text('Unblock'),
      ),
    );
  }
}
