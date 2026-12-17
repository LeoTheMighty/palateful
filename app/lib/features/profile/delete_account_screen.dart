import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/di/injection.dart';
import 'services/profile_service.dart';
import 'services/session_end.dart';

// `ErrorCode` values (libraries/utils/utils/classes/error_code.py).
/// 401 from the tombstone guard: this account was already deleted. Seen on
/// a retry after a response was lost, so it means success.
const int _accountDeletedCode = 45;

/// The server has no Auth0 Management credentials. Raised before anything
/// is touched.
const int _deletionUnavailableCode = 46;

/// Auth0 refused or timed out. Every row change was rolled back.
const int _deletionFailedCode = 47;

/// Admin accounts are refused before anything is touched.
const int _adminRefusedCode = 48;

/// Wrong confirmation word, refused before anything is touched.
const int _confirmationRequiredCode = 49;

const String _confirmWord = 'DELETE';

/// Profile → Delete account (`/profile/delete-account`).
///
/// Apple 5.1.1(v) / Play require in-app deletion. The confirmation is the
/// accident guard (there is no undo — decision D-1): the destructive button
/// stays disabled until the exact word is typed and while a request is in
/// flight, so one confirmation sends exactly one request.
///
/// The copy says what goes, what stays with other people, and what we keep
/// and for how long. A user decides something irreversible here on our word
/// alone, so every sentence is a claim about code or infrastructure, and a
/// sentence that cannot be made true is cut rather than softened. Each one's
/// code path: `_devx/workstreams/account-deletion/decisions/2026-12-11-screen-copy-claims.md`.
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
      if (_errorCode(e) != _accountDeletedCode) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = _failureMessage(e);
        });
        return;
      }
      // Already deleted: an earlier attempt committed and its response was
      // lost. Finish signing out as on success.
    }
    await endSession(ref, unregisterPushToken: false);
    router.go('/login');
    messenger.showSnackBar(
      const SnackBar(content: Text('Your account has been deleted.')),
    );
  }

  static int? _errorCode(Object error) {
    if (error is! DioException) return null;
    final data = error.response?.data;
    return data is Map && data['error_code'] is int ? data['error_code'] as int : null;
  }

  /// "Nothing was deleted" only where the server refused before touching
  /// anything or rolled back. A timeout or a 500 can follow a commit (a lost
  /// response, or a commit that failed after Auth0 had deleted the
  /// identity), so those say only that we couldn't confirm. No fallback is
  /// offered: the one other path, the operator script, does not do what
  /// this screen describes (debug-dlshared1).
  String _failureMessage(Object error) {
    switch (_errorCode(error)) {
      case _deletionUnavailableCode:
        return "Account deletion isn't available right now, and nothing was "
            'deleted. Please try again later.';
      case _deletionFailedCode:
        return "Couldn't finish deleting your account. Your data hasn't been "
            'deleted — please try again.';
      case _adminRefusedCode:
        return "Admin accounts can't be deleted in the app. Nothing was deleted.";
      case _confirmationRequiredCode:
        return 'Nothing was deleted — please try again.';
      default:
        return "Something went wrong, and we couldn't confirm whether your "
            'account was deleted. Please try again.';
    }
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
                    section('Deleted', const [
                      'Your profile, settings and sign-in.',
                      'Every recipe book, pantry, shopping list and calendar that only you use, and what is in it — apart from the file copies listed under "What we keep".',
                      'Your AI assistant chats, imports, favorites, friends and friend requests, the invitations you sent, the people you blocked, and your notifications, feedback and reports.',
                    ]),
                    section('Stays with other people', const [
                      'Books, lists, pantries and calendars you share stay with the other members. If you own one, another member becomes its owner.',
                      'The recipes, notes, photos, list items and cooking history you added to them stay, no longer linked to your account. Your meal plans on a shared calendar pass to its owner.',
                      'Notifications and activity other members received about what you did keep the name you had then.',
                      'Invitations other people sent you stay with them, including any sent to your email address.',
                      'Shared meal plans lose any recipe that was in a book only you use.',
                    ]),
                    section('What we keep', const [
                      'Your uploaded files and the photos of deleted recipes leave the app with your account, but our file storage keeps copies of them. There is no set date for deleting those copies yet.',
                      'Error records, performance samples and request timings, no longer linked to your account, and a record that an account was deleted (never your email or name). These are deleted about 30 days after they were recorded.',
                      'Server logs, for about 30 days. Database backups, for about 7 days.',
                      'Crash reports already sent to Firebase (Google), which carry your account ID. Firebase keeps them for 90 days.',
                      'Reports other people made about you or your recipes, with your account ID and the name you had then.',
                      "A one-way fingerprint of your sign-in ID, with no email or name, so that an old sign-in can't bring your account back. We keep it.",
                      "Copies held by Auth0, OpenAI and Anthropic under their own terms. Deleting your account here doesn't delete them.",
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
