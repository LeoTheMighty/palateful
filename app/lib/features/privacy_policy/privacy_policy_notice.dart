import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/di/injection.dart';
import '../../core/privacy_policy/privacy_policy.dart';
import '../../core/services/api_client.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/error_reporter.dart';

/// Button labels, shared with tests and any e2e helper that taps through.
const String kPrivacyPolicyNoticeDismissLabel = 'Got it';
const String kPrivacyPolicyNoticeReadLabel = 'Read the policy';

/// Hosts the one-time "We updated our Privacy Policy" notice below [child]
/// (pvnote1, policy §9).
///
/// Mounted once, in `ScaffoldWithBottomNav`, so every tab shows it and no
/// full-screen route — login, onboarding, the AI-consent screen — can.
/// Listens to `AuthService`: the notice is due when the server's record says
/// this user has not been told about the version this build describes, and
/// the AI-consent prompt is not due ([shouldShowPrivacyPolicyNotice]).
///
/// Dismissing it, or opening the policy from it, records the notice with
/// `PUT /v1/users/me/privacy-policy-notice`. The banner goes at the tap —
/// the user has read it — and the server's answer replaces the record in
/// `AuthService`. A write the server did not keep is not patched over on the
/// device: nothing is persisted here, so the next cold start reads `/me`
/// and shows the notice again. The once-only guarantee is the server record,
/// as it is for the AI-consent prompt (aicns2).
class PrivacyPolicyNoticeHost extends StatefulWidget {
  const PrivacyPolicyNoticeHost({
    super.key,
    required this.child,
    this.authService,
    this.apiClient,
    this.openPolicy,
  });

  final Widget child;

  /// Test seams. Production leaves all three null and resolves from GetIt.
  final AuthService? authService;
  final ApiClient? apiClient;
  final Future<void> Function(Uri url)? openPolicy;

  @override
  State<PrivacyPolicyNoticeHost> createState() =>
      _PrivacyPolicyNoticeHostState();
}

class _PrivacyPolicyNoticeHostState extends State<PrivacyPolicyNoticeHost>
    with WidgetsBindingObserver {
  /// Tolerant of an unregistered `AuthService`, as the perf observer is of
  /// a missing ingest: a shell booted without one (widget tests of the shell
  /// itself) shows its content and no notice, rather than a red error box.
  late final AuthService? _auth = widget.authService ??
      (getIt.isRegistered<AuthService>() ? getIt<AuthService>() : null);
  late final ApiClient _api = widget.apiClient ?? getIt<ApiClient>();

  @override
  void initState() {
    super.initState();
    // For the keyboard: the shell's Scaffold strips the bottom view inset
    // from its body's MediaQuery (it resizes instead), so the inset is read
    // from the view itself below, and this is what re-runs build when it
    // changes.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  /// The version the user acknowledged in this session, set at the tap so
  /// the banner goes at once. In memory only: it dies with the process, and
  /// a fresh launch trusts the server's record alone.
  String? _acknowledgedVersion;

  /// One rule, owned by `AuthService` ([shouldShowPrivacyPolicyNotice]),
  /// minus what this session already acknowledged.
  bool get _due =>
      _acknowledgedVersion != kPrivacyPolicyVersion &&
      (_auth?.privacyPolicyNoticeDue ?? false);

  Future<void> _acknowledge({required bool openPolicy}) async {
    if (_acknowledgedVersion == kPrivacyPolicyVersion) return;
    setState(() => _acknowledgedVersion = kPrivacyPolicyVersion);
    if (openPolicy) {
      try {
        await _openPolicy();
      } catch (e, st) {
        // A launcher that throws must not stop the record below: the user
        // asked to be taken to the page, and that is notice given.
        ErrorReporter.report(e, st,
            area: 'privacy_policy',
            operation: 'openPolicy',
            extras: {'url': kPrivacyPolicyUrl});
      }
    }
    try {
      final response = await _api.acknowledgePrivacyPolicy(
        version: kPrivacyPolicyVersion,
      );
      final state = PrivacyPolicyState.fromWire(response.data);
      if (state != null) _auth?.updatePrivacyPolicyState(state);
    } catch (e, st) {
      // Not shown: the user has read the notice, and a record the server
      // did not keep means the next cold start shows it again. Reported so
      // a run of these is visible in error_logs rather than as a mystery
      // re-notice.
      ErrorReporter.report(e, st,
          area: 'privacy_policy',
          operation: 'acknowledgeNotice',
          extras: {'version': kPrivacyPolicyVersion});
    }
  }

  Future<void> _openPolicy() async {
    final uri = Uri.parse(kPrivacyPolicyUrl);
    final open = widget.openPolicy;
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
    final auth = _auth;
    if (auth == null) return widget.child;
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        // Not while the keyboard is up: the shell's Scaffold resizes for the
        // inset, and a banner riding on top of the keyboard would take the
        // space the field the user is typing into needs. It comes back when
        // the keyboard goes.
        final keyboardUp = View.of(context).viewInsets.bottom > 0;
        final due = _due && !keyboardUp;
        return Column(
          children: [
            Expanded(child: widget.child),
            if (due)
              _PrivacyPolicyNoticeBanner(
                onDismiss: () => _acknowledge(openPolicy: false),
                onRead: () => _acknowledge(openPolicy: true),
              ),
          ],
        );
      },
    );
  }
}

/// The notice itself: headline, the "what changed" lines, and two actions.
/// Sits between the content and the bottom navigation, so it never covers
/// what the user was doing and no screen's own app bar moves.
class _PrivacyPolicyNoticeBanner extends StatelessWidget {
  const _PrivacyPolicyNoticeBanner({
    required this.onDismiss,
    required this.onRead,
  });

  final VoidCallback onDismiss;
  final VoidCallback onRead;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      key: const Key('privacy-policy-notice'),
      color: colorScheme.surfaceContainerHigh,
      elevation: 2,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.privacy_tip_outlined,
                      size: 20, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      kPrivacyPolicyNoticeTitle,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final line in kPrivacyPolicyWhatChanged)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '• $line',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.3,
                    ),
                  ),
                ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    key: const Key('privacy-notice-dismiss'),
                    onPressed: onDismiss,
                    child: const Text(kPrivacyPolicyNoticeDismissLabel),
                  ),
                  const SizedBox(width: 4),
                  FilledButton.tonalIcon(
                    key: const Key('privacy-notice-read'),
                    onPressed: onRead,
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text(kPrivacyPolicyNoticeReadLabel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
