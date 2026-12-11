import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/di/injection.dart';
import 'services/profile_service.dart';
import 'services/session_end.dart';

/// The public deletion page (Play's required web URL, owned by story
/// pvpol1). Used only when in-app deletion is unavailable, so no copy here
/// names a mailbox that might not receive mail.
const String kAccountDeletionWebUrl = 'palateful.app/delete-account';

/// `ErrorCode.ACCOUNT_DELETION_UNAVAILABLE` — the server has no Auth0
/// Management credentials, so self-service deletion is off.
const int _deletionUnavailableCode = 46;

const String _confirmWord = 'DELETE';

/// Profile → Delete account (`/profile/delete-account`).
///
/// Apple 5.1.1(v) / Play require in-app deletion. The confirmation is the
/// accident guard (there is no undo — decision D-1): the destructive button
/// stays disabled until the exact word is typed and while a request is in
/// flight, so one confirmation sends exactly one request. The copy says
/// what goes, what stays with other people and what is kept briefly — the
/// same facts as the privacy policy, because they are the same promise.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  bool get _armed => _controller.text == _confirmWord && !_busy;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (!_armed) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // Captured up front: ending the session makes the router leave this
    // screen, so `context` is gone by the time the snackbar is shown.
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    try {
      await getIt<ProfileService>().deleteAccount();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _failureMessage(e);
      });
      return;
    }
    await endSession(ref, unregisterPushToken: false);
    router.go('/login');
    messenger.showSnackBar(
      const SnackBar(content: Text('Your account has been deleted.')),
    );
  }

  String _failureMessage(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map && data['error_code'] == _deletionUnavailableCode) {
        return "Account deletion isn't available in the app right now. "
            'Nothing was deleted. You can request deletion at '
            '$kAccountDeletionWebUrl.';
      }
    }
    return "Couldn't delete your account. Nothing was deleted — please try again.";
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    Widget section(String title, List<String> lines) => Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              for (final line in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('•  '),
                      Expanded(child: Text(line, style: textTheme.bodyMedium)),
                    ],
                  ),
                ),
            ],
          ),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Delete account')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      "This permanently deletes your Palateful account. It can't be undone.",
                      style: textTheme.titleMedium?.copyWith(color: colorScheme.error),
                    ),
                    section('Deleted now', const [
                      'Your profile and sign-in.',
                      'Recipe books, pantries, shopping lists and calendars that only you use — and everything in them, including photos.',
                      'Your AI assistant chats, imports, favorites, cooking history, friends and invitations.',
                    ]),
                    section('Stays with other people', const [
                      'Books, lists, pantries and calendars you share stay with the other members, and one of them becomes the owner.',
                      'The recipes, items and meal plans you added to them stay too.',
                    ]),
                    section('Kept for a short time', const [
                      'Error and performance logs, disconnected from your account, are deleted within 30 days.',
                      'Crash reports held by Firebase are deleted within 90 days.',
                      'Database backups age out within 30 days.',
                    ]),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        // A direct URL (web) leaves nothing to pop.
                        onPressed: _busy
                            ? null
                            : () => context.canPop() ? context.pop() : context.go('/profile'),
                        child: const Text('Want a copy? Go back and use Export Collection first'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // The confirmation stays on screen whatever the text size, so
            // the one destructive control is never below the fold.
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: _controller,
                    enabled: !_busy,
                    autocorrect: false,
                    enableSuggestions: false,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Type DELETE to confirm',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: textTheme.bodyMedium?.copyWith(color: colorScheme.error)),
                  ],
                  const SizedBox(height: 12),
                  if (_busy) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: 8),
                  ],
                  FilledButton(
                    onPressed: _armed ? _delete : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: colorScheme.error,
                      foregroundColor: colorScheme.onError,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('Delete my account'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
