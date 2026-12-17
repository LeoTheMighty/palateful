import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/ai_consent/ai_consent.dart';
import '../../core/di/injection.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/error_reporter.dart';
import 'ai_consent_controller.dart';

/// Profile → Settings → "AI features" (aicns2).
///
/// Shows the current state from the server's record and lets the user
/// withdraw or grant. Turning OFF is immediate (`PUT granted: false`).
/// Turning ON opens the consent screen rather than flipping blind: the
/// grant must be of the disclosure the user has actually read, and a user
/// who declined before a disclosure change has only read the old one.
class AiConsentSettingsTile extends StatefulWidget {
  const AiConsentSettingsTile({
    super.key,
    this.authService,
    this.controller,
  });

  /// Test seams. Production leaves both null.
  final AuthService? authService;
  final AiConsentController? controller;

  @override
  State<AiConsentSettingsTile> createState() => _AiConsentSettingsTileState();
}

class _AiConsentSettingsTileState extends State<AiConsentSettingsTile> {
  late final AuthService _auth = widget.authService ?? getIt<AuthService>();
  late final AiConsentController _controller =
      widget.controller ?? AiConsentController();
  bool _busy = false;

  Future<void> _onChanged(bool turnOn) async {
    if (_busy) return;
    if (turnOn) {
      // The screen records the grant and pops back here; the listenable
      // below redraws the switch from the new record.
      await context.push('/ai-consent?from=settings');
      return;
    }
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _controller.setConsent(granted: false);
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'AI features turned off. Nothing more is sent to OpenAI or '
            'Anthropic.',
          ),
        ),
      );
    } catch (e, st) {
      ErrorReporter.report(e, st,
          area: 'ai_consent', operation: 'settingsTile.withdraw');
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: const Text("Couldn't turn off AI features. Try again."),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: _auth,
      builder: (context, _) {
        final state = _auth.aiConsent;
        final active = state?.active ?? false;
        final String value;
        if (state == null) {
          value = 'Checking…';
        } else if (active) {
          value = 'On — imports, the assistant and smart search use OpenAI '
              'and Anthropic';
        } else {
          value = 'Off — AI imports, the assistant and smart search are '
              'disabled';
        }
        return Material(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_outlined,
                    color: colorScheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI features',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Text(value, style: textTheme.bodyLarge),
                      if (state?.status == AiConsentStatus.withdrawn ||
                          state?.status == AiConsentStatus.declined)
                        Text(
                          'Past chats and recipes stay; nothing new is sent.',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                Switch(
                  key: const Key('ai-consent-switch'),
                  value: active,
                  onChanged: (state == null || _busy) ? null : _onChanged,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
