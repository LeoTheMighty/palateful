import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/ai_consent/ai_consent.dart';
import '../../core/di/injection.dart';
import '../../core/services/auth_service.dart';

/// The declined state at an AI entry point (aicns2).
///
/// One explanation, one path to Settings, used by every gated surface so
/// a user who said Not now never meets "something went wrong". Two ways
/// in:
///
/// - [ensureAiConsent] BEFORE the call, from the state the app already has
///   (`AuthService.aiConsentBlocked`), so a photo is not OCR'd and a video
///   is not uploaded only to be refused.
/// - [handleAiConsentError] AFTER a refusal, from the server's typed 403
///   (`AI_CONSENT_REQUIRED`), for a stale client view or a path only the
///   server gates.
///
/// Both open the consent screen when the server says the user was never
/// asked (`needs_prompt`), and the explanation + Settings otherwise.

const String kAiFeaturesOffTitle = 'AI features are off';
const String kOpenAiSettingsLabel = 'Open Settings';

/// One sentence naming the feature and the fix. [feature] is a noun phrase
/// with a capital, e.g. "Importing from photos" or "The AI assistant".
String aiFeaturesOffMessage(String feature) =>
    '$feature uses AI, and AI features are off for your account. '
    'Turn them on in Settings to use it.';

/// A web page without structured recipe data (JSON-LD) can only be read by
/// AI. Shown by the URL and share import screens when the item failed with
/// `AI_CONSENT_REQUIRED`.
const String kAiConsentPageNeedsAiMessage =
    'This page has no structured recipe data, so reading it needs AI — and '
    'AI features are off for your account. Turn them on in Settings, or '
    'paste the recipe text instead.';

/// Smart search degrades rather than fails: the server answers with exact
/// and fuzzy matches only. Said once above the results.
const String kSmartSearchOffMessage =
    'Smart search is off — showing exact matches only. '
    'Turn on AI features in Settings to search by meaning.';

/// Whether [context]'s current user may start AI work. When not, shows the
/// explanation (or the consent screen, if the server has not asked yet)
/// and returns false. Unknown state (no `/me` yet, or an older server) is
/// not a refusal — the server decides, and [handleAiConsentError] catches
/// its answer.
Future<bool> ensureAiConsent(
  BuildContext context, {
  required String feature,
  AuthService? authService,
}) async {
  final auth = authService ?? getIt<AuthService>();
  if (!auth.aiConsentBlocked) return true;
  if (auth.aiConsentNeedsPrompt) {
    // Granted an older disclosure (or a stale record): the screen, not a
    // dead end, is the fix.
    context.push('/ai-consent?from=settings');
    return false;
  }
  await showAiFeaturesOffDialog(context, feature: feature);
  return false;
}

/// If [error] is the typed consent refusal, show the explanation (or the
/// consent screen when `data.needs_prompt` is true) and return true. Any
/// other error returns false untouched, for the caller's own handling.
Future<bool> handleAiConsentError(
  BuildContext context,
  Object error, {
  required String feature,
}) async {
  final typed = aiConsentErrorFrom(error);
  if (typed is! AiConsentRequiredError) return false;
  if (typed.needsPrompt) {
    context.push('/ai-consent?from=settings');
    return true;
  }
  await showAiFeaturesOffDialog(context, feature: feature);
  return true;
}

/// Modal explanation with Cancel and Open Settings.
Future<void> showAiFeaturesOffDialog(
  BuildContext context, {
  required String feature,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: const Icon(Icons.auto_awesome_outlined),
      title: const Text(kAiFeaturesOffTitle),
      content: Text(aiFeaturesOffMessage(feature)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(dialogContext).pop();
            openAiSettings(context);
          },
          child: const Text(kOpenAiSettingsLabel),
        ),
      ],
    ),
  );
}

/// SnackBar form, for list rows where a dialog would be heavy (the Imports
/// tab's Retry).
void showAiFeaturesOffSnackBar(
  BuildContext context, {
  required String feature,
}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(aiFeaturesOffMessage(feature)),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
        label: 'Settings',
        onPressed: () => openAiSettings(context),
      ),
    ),
  );
}

/// The profile screen holds the AI-features toggle.
void openAiSettings(BuildContext context) {
  GoRouter.of(context).go(kAiConsentSettingsPath);
}

/// Inline explanation for screens that have a place to put one (the import
/// screens' error slot, the search results header). Informational styling,
/// not the error container: nothing went wrong, the user chose this.
class AiFeaturesOffCard extends StatelessWidget {
  const AiFeaturesOffCard({
    super.key,
    required this.feature,
    this.message,
    this.dense = false,
  });

  /// Noun phrase for [aiFeaturesOffMessage]; ignored when [message] is set.
  final String feature;

  /// Full replacement copy, e.g. [kSmartSearchOffMessage].
  final String? message;

  /// Tighter padding for a header strip.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: EdgeInsets.all(dense ? 10 : 12),
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(dense ? 8 : 12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            Icons.auto_awesome_outlined,
            size: 20,
            color: colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message ?? aiFeaturesOffMessage(feature),
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSecondaryContainer,
                height: 1.3,
              ),
            ),
          ),
          const SizedBox(width: 4),
          TextButton(
            onPressed: () => openAiSettings(context),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 36),
            ),
            child: const Text('Settings'),
          ),
        ],
      ),
    );
  }
}

/// [AiFeaturesOffCard] that shows itself only while the current user's AI
/// consent is a known "no", and redraws when that changes (the user comes
/// back from Settings). For the top of an AI-only screen, so the refusal is
/// visible before anything is picked or uploaded.
class AiConsentBlockedBanner extends StatelessWidget {
  const AiConsentBlockedBanner({
    super.key,
    required this.feature,
    this.message,
    this.dense = false,
    this.padding = EdgeInsets.zero,
    this.authService,
  });

  final String feature;
  final String? message;
  final bool dense;
  final EdgeInsetsGeometry padding;

  /// Test seam. Production resolves [AuthService] from GetIt.
  final AuthService? authService;

  @override
  Widget build(BuildContext context) {
    final auth = authService ?? getIt<AuthService>();
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        if (!auth.aiConsentBlocked) return const SizedBox.shrink();
        return Padding(
          padding: padding,
          child: AiFeaturesOffCard(
            feature: feature,
            message: message,
            dense: dense,
          ),
        );
      },
    );
  }
}
