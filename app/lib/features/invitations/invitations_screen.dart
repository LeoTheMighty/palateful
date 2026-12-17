import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/di/injection.dart';
import '../../core/services/api_client.dart';
import '../../core/services/error_reporter.dart';
import '../../core/state/mutation_bus.dart';
import '../safety/services/user_safety_service.dart';
import '../safety/widgets/user_safety_actions.dart';
import '../calendar/providers/active_calendar_provider.dart';
import '../../shared/widgets/error_banner.dart';

class InvitationsScreen extends ConsumerStatefulWidget {
  const InvitationsScreen({super.key});

  @override
  ConsumerState<InvitationsScreen> createState() => _InvitationsScreenState();
}

class _InvitationsScreenState extends ConsumerState<InvitationsScreen>
    with SingleTickerProviderStateMixin {
  final _apiClient = getIt<ApiClient>();
  late final TabController _tabController;

  List<dynamic> _received = [];
  List<dynamic> _sent = [];
  bool _isLoading = true;
  String? _error;
  String? _errorDetail;

  /// ugcrb2: a block revokes pending invitations in both directions
  /// (ugcrb1), so the person's invitations leave both tabs at once.
  StreamSubscription<MutationEvent>? _blockSub;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _blockSub = mutationBusStream().listen(_onMutation);
    _loadInvitations();
  }

  @override
  void dispose() {
    _blockSub?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  void _onMutation(MutationEvent event) {
    if (event is! UserBlocked || !mounted) return;
    bool involves(dynamic inv, String key) =>
        (inv as Map)[key] is Map && inv[key]['id']?.toString() == event.userId;
    setState(() {
      _received = _received.where((i) => !involves(i, 'from_user')).toList();
      _sent = _sent
          .where((i) =>
              !involves(i, 'to_user') &&
              (i as Map)['to_user_id']?.toString() != event.userId)
          .toList();
    });
    // An email invitation to the blocked person's address is revoked too,
    // and only the server knows that address: re-read without a spinner.
    _loadInvitations(quiet: true);
  }

  Future<void> _loadInvitations({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        _apiClient.listReceivedInvitations(),
        _apiClient.listSentInvitations(),
      ]);
      if (mounted) {
        setState(() {
          _received = (results[0].data as List<dynamic>?) ?? [];
          _sent = (results[1].data as List<dynamic>?) ?? [];
          _isLoading = false;
        });
      }
    } catch (e) {
      // A quiet re-read keeps what is on screen; the next visit retries.
      if (mounted && !quiet) {
        setState(() {
          _error = 'Could not load invitations. Please try again.';
          _errorDetail = ErrorReporter.detail(e);
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _accept(Map<String, dynamic> inv) async {
    final id = inv['id'] as String? ?? '';
    final resourceType = inv['resource_type'] as String? ?? '';
    final resourceId = inv['resource_id'] as String? ?? '';
    final resourceName = inv['resource_name'] as String?;
    try {
      await _apiClient.acceptInvitation(id);
      // Calendar invites: explicitly switch the active calendar to the
      // newly-joined one and invalidate the calendars list so the
      // switcher renders it under "Shared with Me" on next open.
      if (resourceType == 'calendar' && resourceId.isNotEmpty) {
        await ref
            .read(activeCalendarProvider.notifier)
            .setActive(resourceId);
        ref.invalidate(calendarsListProvider);
      }
      if (mounted) {
        final acceptedLabel = resourceType == 'calendar' && resourceName != null
            ? "You joined $resourceName"
            : 'Invitation accepted';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(acceptedLabel)),
        );
        _loadInvitations();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not accept invitation. Please try again.')),
        );
      }
    }
  }

  Future<void> _decline(String id) async {
    try {
      await _apiClient.declineInvitation(id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invitation declined')),
        );
        _loadInvitations();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not decline invitation. Please try again.')),
        );
      }
    }
  }

  Future<void> _revoke(String id) async {
    try {
      await _apiClient.revokeInvitation(id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invitation revoked')),
        );
        _loadInvitations();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not revoke invitation. Please try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Invitations'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: 'Received (${_received.length})'),
            Tab(text: 'Sent (${_sent.length})'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: _loadInvitations,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildReceivedTab(colorScheme),
                    _buildSentTab(colorScheme),
                  ],
                ),
    );
  }

  Widget _buildReceivedTab(ColorScheme colorScheme) {
    if (_received.isEmpty) {
      return const Center(
        child: Text('No pending invitations'),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadInvitations,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: _received.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final inv = _received[index] as Map<String, dynamic>;
          final id = inv['id'] as String? ?? '';
          final resourceType = inv['resource_type'] as String? ?? '';
          final resourceName = inv['resource_name'] as String? ?? 'a book';
          final role = inv['role_offered'] as String? ?? 'viewer';
          final fromUser = inv['from_user'] as Map<String, dynamic>?;
          final senderDisplay = fromUser?['username'] != null
              ? '@${fromUser!['username']}'
              : fromUser?['name'] as String? ?? 'Someone';
          final senderId = fromUser?['id']?.toString() ?? '';
          final subtitle = resourceType == 'calendar'
              ? "Join calendar '$resourceName' as $role"
              : 'Join "$resourceName" as $role';

          return ListTile(
            leading: CircleAvatar(
              backgroundColor: colorScheme.secondaryContainer,
              child: Icon(
                resourceType == 'calendar'
                    ? Icons.calendar_today_outlined
                    : Icons.mail_outline,
                color: colorScheme.onSecondaryContainer,
              ),
            ),
            title: Text('$senderDisplay invited you'),
            // ugcrb2: Accept/Decline move under the text so the row has
            // room for the Report/Block menu.
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(subtitle),
                const SizedBox(height: 4),
                // Wrap, not Row: at 320pt the two buttons do not fit
                // beside each other once the menu takes its column.
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => _decline(id),
                      child: const Text('Decline'),
                    ),
                    ElevatedButton(
                      onPressed: () => _accept(inv),
                      child: const Text('Accept'),
                    ),
                  ],
                ),
              ],
            ),
            trailing: UserSafetyMenu(
              userId: senderId,
              displayName: userDisplayName(
                username: fromUser?['username'] as String?,
                name: fromUser?['name'] as String?,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSentTab(ColorScheme colorScheme) {
    if (_sent.isEmpty) {
      return const Center(
        child: Text('No sent invitations'),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadInvitations,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: _sent.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final inv = _sent[index] as Map<String, dynamic>;
          final id = inv['id'] as String? ?? '';
          final resourceName = inv['resource_name'] as String? ?? 'a book';
          final role = inv['role_offered'] as String? ?? 'viewer';
          final toUsername = inv['to_username'] as String?;
          final toEmail = inv['to_email'] as String?;
          final toUserId = inv['to_user_id'] as String?;
          final recipientDisplay = toUsername != null ? '@$toUsername' : toEmail ?? toUserId ?? 'unknown';

          return ListTile(
            leading: CircleAvatar(
              backgroundColor: colorScheme.tertiaryContainer,
              child: Icon(Icons.send, color: colorScheme.onTertiaryContainer),
            ),
            title: Text('Invited $recipientDisplay'),
            subtitle: Text('"$resourceName" as $role'),
            trailing: TextButton(
              onPressed: () => _revoke(id),
              child: Text(
                'Revoke',
                style: TextStyle(color: colorScheme.error),
              ),
            ),
          );
        },
      ),
    );
  }
}
