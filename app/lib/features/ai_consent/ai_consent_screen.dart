import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/ai_consent/ai_consent.dart';
import '../../core/privacy_policy/privacy_policy.dart';
import '../../core/services/error_reporter.dart';
import '../../shared/widgets/error_banner.dart';
import 'ai_consent_controller.dart';

/// Where the privacy policy lives (`kPrivacyPolicyUrl`, now defined with the
/// policy version in `core/privacy_policy`). The consent copy links it, as
/// Apple 5.1.2(i) expects; re-exported so callers of this file still see it.
export '../../core/privacy_policy/privacy_policy.dart' show kPrivacyPolicyUrl;

/// Button labels, shared with the e2e helpers (`integration_test/helpers.dart`)
/// that tap through this screen.
const String kAiConsentAllowLabel = 'Allow AI features';
const String kAiConsentDeclineLabel = 'Not now';

/// Which flow the one screen is standing in.
enum AiConsentScreenMode {
  /// New user, between the notifications step and the start-method step.
  /// Continues to `/onboarding/start` with the extras it was handed.
  onboarding,

  /// Existing user, once at launch (`resolveAuthRedirect`). Continues to
  /// where they were going (`?return=`), or Home.
  launch,

  /// Opened from the Settings toggle to turn AI features on. Pops.
  settings,
}

/// Build the screen for the `/onboarding/ai-consent` and `/ai-consent`
/// routes. Shared by the app router and the router-level tests so both run
/// the same decoding of `extra` and the query string.
AiConsentScreen aiConsentScreenFromRouteState(
  GoRouterState state, {
  AiConsentScreenMode? mode,
}) {
  final extra = state.extra as Map<String, dynamic>?;
  final query = state.uri.queryParameters;
  final resolvedMode = mode ??
      (query['from'] == 'settings'
          ? AiConsentScreenMode.settings
          : AiConsentScreenMode.launch);
  return AiConsentScreen(
    mode: resolvedMode,
    name: extra?['name'] as String? ?? '',
    notificationPermissionStatus:
        extra?['notification_permission_status'] as String?,
    returnTo: query['return'],
  );
}

/// The one AI-consent screen (aicns2, Apple 5.1.2(i)).
///
/// Names who receives the data (OpenAI, Anthropic), what they receive, and
/// why; links the privacy policy; offers Allow and Not now as two
/// equally-sized buttons with nothing pre-selected and no "continue means
/// yes". Either answer is recorded through `PUT /v1/users/me/ai-consent`
/// and the screen moves on only once the server has it — so the launch
/// prompt, which is driven by the server's `needs_prompt`, cannot reappear
/// after an answer, and cannot be dismissed without one.
class AiConsentScreen extends StatefulWidget {
  const AiConsentScreen({
    super.key,
    required this.mode,
    this.name = '',
    this.notificationPermissionStatus,
    this.returnTo,
    this.controller,
    this.openPrivacyPolicy,
  });

  final AiConsentScreenMode mode;

  /// Onboarding hand-off: forwarded to `/onboarding/start` unchanged.
  final String name;
  final String? notificationPermissionStatus;

  /// Launch mode: the in-app URI to land on after answering. Anything that
  /// is not a plain in-app path (or that would loop back here) falls back
  /// to Home.
  final String? returnTo;

  /// Test seams. Production leaves both null.
  final AiConsentController? controller;
  final Future<void> Function(Uri url)? openPrivacyPolicy;

  @override
  State<AiConsentScreen> createState() => _AiConsentScreenState();
}

class _AiConsentScreenState extends State<AiConsentScreen> {
  late final AiConsentController _controller =
      widget.controller ?? AiConsentController();

  /// Which button is in flight, if any. Both are disabled meanwhile.
  bool? _submittingGranted;
  String? _error;
  String? _errorDetail;

  bool get _busy => _submittingGranted != null;

  Future<void> _answer({required bool granted}) async {
    if (_busy) return;
    setState(() {
      _submittingGranted = granted;
      _error = null;
      _errorDetail = null;
    });
    try {
      await _controller.setConsent(granted: granted);
      if (!mounted) return;
      _continue();
    } catch (e) {
      if (!mounted) return;
      final typed = aiConsentErrorFrom(e);
      setState(() {
        _submittingGranted = null;
        _error = typed is AiConsentVersionMismatchError
            ? 'This disclosure is out of date. Update Palateful to review '
                'the current one.'
            : "Couldn't save your choice. Check your connection and try "
                'again.';
        _errorDetail = ErrorReporter.detail(e);
      });
    }
  }

  void _continue() {
    switch (widget.mode) {
      case AiConsentScreenMode.onboarding:
        context.pushReplacement(
          '/onboarding/start',
          extra: {
            'name': widget.name,
            'notification_permission_status':
                widget.notificationPermissionStatus,
          },
        );
      case AiConsentScreenMode.launch:
        context.go(_safeReturnPath(widget.returnTo));
      case AiConsentScreenMode.settings:
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(kAiConsentSettingsPath);
        }
    }
  }

  /// Only an in-app path that will not bounce straight back here.
  static String _safeReturnPath(String? raw) {
    if (raw == null || !raw.startsWith('/') || raw.startsWith('//')) {
      return '/';
    }
    if (raw.startsWith('/ai-consent') ||
        raw.startsWith('/login') ||
        raw.startsWith('/onboarding')) {
      return '/';
    }
    return raw;
  }

  Future<void> _openPrivacyPolicy() async {
    final uri = Uri.parse(kPrivacyPolicyUrl);
    final open = widget.openPrivacyPolicy;
    if (open != null) {
      await open(uri);
      return;
    }
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open $kPrivacyPolicyUrl')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final showBack = widget.mode != AiConsentScreenMode.launch;

    return PopScope(
      // The launch prompt has to be answered: a back gesture that dismissed
      // it would leave AI silently off until the next cold start re-asked.
      canPop: showBack,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          automaticallyImplyLeading: false,
          leading: showBack
              ? IconButton(
                  icon: Icon(Icons.arrow_back, color: colorScheme.onSurface),
                  onPressed: _busy ? null : () => context.pop(),
                )
              : null,
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                Center(
                  child: Icon(
                    Icons.auto_awesome_outlined,
                    size: 72,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Use AI to read your recipes?',
                  style: textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  'Palateful uses AI services from OpenAI and Anthropic to '
                  'turn what you import into recipes, to answer you in the '
                  'AI assistant, and to find recipes that match what you '
                  'mean, not just what you typed.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                _WhatIsShared(colorScheme: colorScheme, textTheme: textTheme),
                const SizedBox(height: 20),
                Text(
                  'OpenAI and Anthropic receive only what the feature you '
                  'use needs, to produce that result. If you choose Not '
                  'now, importing from photos, voice memos and videos, the '
                  'AI assistant and smart search are off; everything else '
                  'keeps working. You can change this any time in Settings.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Center(
                  child: TextButton.icon(
                    key: const Key('ai-consent-privacy-link'),
                    onPressed: _openPrivacyPolicy,
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Read our Privacy Policy'),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  ErrorBanner(message: _error!, detail: _errorDetail),
                ],
                const SizedBox(height: 24),
                // Two buttons of the same size, one after the other, neither
                // pre-selected. Allow is the brand's filled style and Not
                // now its outlined style; same height, same width, same
                // weight of label — no "continue means yes".
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    key: const Key('ai-consent-allow'),
                    onPressed: _busy ? null : () => _answer(granted: true),
                    child: _submittingGranted == true
                        ? const _ButtonSpinner()
                        : const Text(kAiConsentAllowLabel),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 48,
                  child: OutlinedButton(
                    key: const Key('ai-consent-decline'),
                    onPressed: _busy ? null : () => _answer(granted: false),
                    child: _submittingGranted == false
                        ? const _ButtonSpinner()
                        : const Text(kAiConsentDeclineLabel),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ButtonSpinner extends StatelessWidget {
  const _ButtonSpinner();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 20,
      height: 20,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }
}

/// The disclosure itself: what each provider receives, per feature.
class _WhatIsShared extends StatelessWidget {
  const _WhatIsShared({required this.colorScheme, required this.textTheme});

  final ColorScheme colorScheme;
  final TextTheme textTheme;

  static const _rows = <(IconData, String)>[
    (
      Icons.photo_camera_outlined,
      'Recipe text, photos, voice memos and videos you import, so they can '
          'be turned into recipes.',
    ),
    (
      Icons.chat_bubble_outline,
      'Messages you send the AI assistant, and the recipes it looks up to '
          'answer you.',
    ),
    (
      Icons.search,
      'Recipe names and descriptions, and your search terms, for smart '
          'search.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'What OpenAI and Anthropic receive',
            style: textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          for (final (icon, text) in _rows)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 20, color: colorScheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      text,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurface,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
