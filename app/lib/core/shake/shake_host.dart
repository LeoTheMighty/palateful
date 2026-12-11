import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../features/profile/services/feedback_launcher.dart';
import '../config/environment.dart';
import '../di/injection.dart';
import '../services/auth_service.dart';
import '../services/error_reporter.dart';
import '../services/perf_flags_service.dart';
import 'motion_source.dart';
import 'shake_recognizer.dart';
import 'shake_settings.dart';

/// PRD FR-1's platform rule: shake exists only in the iOS and Android app
/// builds. Where this is false there is no shake, no switch (FR-11) and no
/// hint (FR-12).
///
/// [platform] is meant to be `defaultTargetPlatform`, never `dart:io`'s
/// `Platform`, which does not exist on web and cannot be overridden in a
/// test. On web `defaultTargetPlatform` reports the browser's OS, so [isWeb]
/// is checked first.
bool shakePlatformSupported({
  required TargetPlatform platform,
  required bool isWeb,
}) =>
    !isWeb &&
    (platform == TargetPlatform.iOS || platform == TargetPlatform.android);

/// PRD FR-8 (with FR-1, FR-2, FR-4's mute and FR-11's switch) as one rule:
/// may this app, right now, listen for motion at all?
///
/// Pure, so it can be tested for every platform without a device
/// (`test/core/shake/shake_eligibility_test.dart`, E-5).
bool shakeEligible({
  required TargetPlatform platform,
  required bool isWeb,
  required bool isE2E,
  required bool signedIn,
  required bool onboarded,
  required ShakeRing ring,
  required bool isAdmin,
  required bool switchedOn,
  required bool muted,
  required bool motionAvailable,
  required bool resumed,
}) {
  if (isE2E || !shakePlatformSupported(platform: platform, isWeb: isWeb)) {
    return false;
  }
  return signedIn &&
      onboarded &&
      ring.admits(isAdmin: isAdmin) &&
      switchedOn &&
      !muted &&
      motionAvailable &&
      resumed;
}

/// What [ShakeHost] tells the screens under it, for Profile's switch row
/// (FR-11) and its Send Feedback hint (FR-12). Read with [ShakeHost.maybeOf].
@immutable
class ShakeStatus {
  const ShakeStatus({
    required this.settings,
    required this.supported,
    required this.offersFeedback,
  });

  /// The device switch the host listens to.
  final ShakeSettings settings;

  /// FR-1's platform rule ([shakePlatformSupported]). Where false, there is
  /// no switch to show.
  final bool supported;

  /// FR-12: shake is eligible for this user in the foreground and they are
  /// not an admin, so a shake would offer the feedback sheet. Admins get no
  /// hint.
  final bool offersFeedback;

  @override
  bool operator ==(Object other) =>
      other is ShakeStatus &&
      identical(other.settings, settings) &&
      other.supported == supported &&
      other.offersFeedback == offersFeedback;

  @override
  int get hashCode =>
      Object.hash(identityHashCode(settings), supported, offersFeedback);
}

class _ShakeScope extends InheritedWidget {
  const _ShakeScope({required this.status, required super.child});

  final ShakeStatus status;

  @override
  bool updateShouldNotify(_ShakeScope oldWidget) => oldWidget.status != status;
}

/// Opens the feedback sheet for a shake, over [context]'s navigator.
typedef ShakeFeedbackOpener = Future<void> Function(
    BuildContext context, String route);

/// Shake to report: the widget above every route that listens for a
/// deliberate shake and offers the feedback sheet (design § Host).
///
/// It sits in `MaterialApp.router(builder:)`, so it is below the app's
/// `ScaffoldMessenger` and above the router's navigators. It owns:
///
/// - **Eligibility** ([shakeEligible]), recomputed when auth, the ring, the
///   device switch or the app lifecycle changes. The motion subscription
///   follows it: it exists only while eligible and is cancelled the moment
///   eligibility ends (FR-2, FR-11). The screens under it read what it
///   decided through [ShakeHost.maybeOf] (FR-11's row, FR-12's hint).
/// - **Suppression** (FR-6): a recognition shows nothing, and is not
///   queued, while a text field has focus, a dialog or sheet is topmost on
///   any navigator, the prompt or the sheet it opened is up, or another
///   snackbar is showing (a prompt shown then would queue behind it and
///   appear later, which FR-6 forbids).
/// - **The prompt** (FR-5): a floating snackbar that takes no focus and
///   navigates nowhere.
/// - **Routing** (FR-7): every admitted user, admins included, gets the
///   feedback sheet in this phase; the admin dev-request route is plan
///   phase 6.
/// - **Mute** (FR-4): two prompts in a row that end without a tap mute
///   shake until the next cold start.
///
/// It never navigates on its own, never pops, never requests focus: the
/// sheet is pushed over the current route, so that route's `State`, timers
/// and half-typed text stay as they were (E-3).
class ShakeHost extends StatefulWidget {
  const ShakeHost({
    super.key,
    required this.child,
    required this.messengerKey,
    required this.navigatorKey,
    required this.location,
    required this.modalOnTop,
    this.auth,
    this.ring,
    this.settings,
    this.motion,
    this.openFeedback,
    this.isWeb = kIsWeb,
    this.isE2E = kE2EMode,
  });

  final Widget child;

  /// The app's messenger: the prompt shows on whatever `Scaffold` is
  /// current.
  final GlobalKey<ScaffoldMessengerState> messengerKey;

  /// The root navigator, which the sheet is pushed on.
  final GlobalKey<NavigatorState> navigatorKey;

  /// The router location's path, read when the prompt appears: the screen
  /// the user shook on.
  final String Function() location;

  /// Whether a dialog or sheet is topmost on any navigator
  /// (`ModalRouteTracker.modalOnTop`).
  final bool Function() modalOnTop;

  /// Defaults to the app's `AuthService`.
  final AuthService? auth;

  /// Defaults to `PerfFlagsService.shakeRing`.
  final ValueListenable<ShakeRing>? ring;

  /// Defaults to the app's [ShakeSettings], which `main` loads before the
  /// first frame.
  final ShakeSettings? settings;

  /// Defaults to a [MotionSource] held for the life of this widget, which
  /// is the app session: a sensor that errors stays off until the next
  /// cold start (FR-1).
  final MotionSource? motion;

  /// Defaults to `FeedbackLauncher.instance.open` with trigger `shake`.
  final ShakeFeedbackOpener? openFeedback;

  /// For tests; `kIsWeb` and `kE2EMode` are compile-time constants.
  final bool isWeb;
  final bool isE2E;

  /// FR-5 copy. The evals find the prompt by this text.
  static const promptText = 'Send feedback?';
  static const promptAction = 'Report';

  /// FR-5: the prompt fades after this long, unless accessible navigation
  /// is on.
  static const promptDuration = Duration(seconds: 4);

  /// FR-4: this many prompts in a row ending without a tap mute shake for
  /// the session.
  static const ignoredPromptsToMute = 2;

  /// What the nearest host above [context] decided, or null where there is
  /// none (a screen pumped on its own in a test). Rebuilds [context] when it
  /// changes.
  static ShakeStatus? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ShakeScope>()?.status;

  @override
  State<ShakeHost> createState() => _ShakeHostState();
}

class _ShakeHostState extends State<ShakeHost> with WidgetsBindingObserver {
  late final AuthService _auth;
  late final ValueListenable<ShakeRing> _ring;
  late final ShakeSettings _settings;
  late final MotionSource _motion;

  /// Set once `initState` is done; before that, `_sync` may not `setState`.
  bool _initialized = false;

  /// FR-12's hint condition, as last handed down through [_ShakeScope].
  bool _offersFeedback = false;

  AppLifecycleState? _lifecycle;
  StreamSubscription<MotionSample>? _samples;
  bool _subscribeScheduled = false;

  /// The platform ended the sample stream on its own. Treated like a
  /// sensor error: no resubscribing for the rest of the session, or a
  /// platform that keeps closing the stream would be asked again every
  /// frame.
  bool _streamEnded = false;

  bool _muted = false;
  int _ignoredInARow = 0;
  bool _prompting = false;
  bool _sheetOpen = false;

  @override
  void initState() {
    super.initState();
    _auth = widget.auth ?? getIt<AuthService>();
    _ring = widget.ring ?? getIt<PerfFlagsService>().shakeRing;
    _settings = widget.settings ?? getIt<ShakeSettings>();
    _motion = widget.motion ?? MotionSource();
    // An app that resumed before this widget mounted sends no further
    // event, so the current state is read, not waited for.
    _lifecycle = WidgetsBinding.instance.lifecycleState;
    WidgetsBinding.instance.addObserver(this);
    _auth.addListener(_sync);
    _ring.addListener(_sync);
    _settings.addListener(_sync);
    _sync();
    _initialized = true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth.removeListener(_sync);
    _ring.removeListener(_sync);
    _settings.removeListener(_sync);
    _cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    _sync();
  }

  bool get _eligible =>
      _eligibleWhen(resumed: _lifecycle == AppLifecycleState.resumed);

  bool _eligibleWhen({required bool resumed}) => shakeEligible(
        platform: defaultTargetPlatform,
        isWeb: widget.isWeb,
        isE2E: widget.isE2E,
        signedIn: _auth.isAuthenticated,
        onboarded: _auth.hasCompletedOnboarding,
        ring: _ring.value,
        isAdmin: _auth.isAdmin,
        switchedOn: _settings.value,
        muted: _muted,
        motionAvailable: _motion.available && !_streamEnded,
        resumed: resumed,
      );

  /// Brings the subscription in line with eligibility. Cancelling happens
  /// at once, so a pause or a sign-out stops sampling immediately.
  /// Subscribing waits for the next frame: it is never started from inside
  /// whatever notified us, and a burst of changes subscribes once.
  void _sync() {
    if (!mounted) return;
    final eligible = _eligible;
    // The hint describes the screen the user is looking at, which is only
    // ever seen resumed. Read with the lifecycle, it would flip behind
    // iOS's Notification Center (`inactive`) and back.
    _publish(offersFeedback: _eligibleWhen(resumed: true) && !_auth.isAdmin);
    if (!eligible) {
      _cancel();
      return;
    }
    if (_samples != null || _subscribeScheduled) return;
    _subscribeScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _subscribeScheduled = false;
      if (!mounted || _samples != null || !_eligible) return;
      _subscribe();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Rebuilds the scope when FR-12's hint condition changes, so Profile's
  /// subtitle follows the switch, the ring, the role and the mute.
  void _publish({required bool offersFeedback}) {
    if (offersFeedback == _offersFeedback) return;
    if (_initialized) {
      setState(() => _offersFeedback = offersFeedback);
    } else {
      // From initState: the first build reads the field.
      _offersFeedback = offersFeedback;
    }
  }

  void _subscribe() {
    final recognizer = ShakeRecognizer();
    _samples = _motion.samples().listen(
      (sample) {
        if (recognizer.add(sample)) _onShake();
      },
      // A sensor error ends the stream after MotionSource's one breadcrumb
      // and marks motion unavailable; any other end is treated the same.
      onDone: () {
        _samples = null;
        _streamEnded = true;
        _sync();
      },
    );
  }

  void _cancel() {
    final samples = _samples;
    _samples = null;
    if (samples != null) unawaited(samples.cancel());
  }

  void _onShake() {
    // Eligibility again: a recognition can be in flight across a change.
    if (!mounted || !_eligible || _suppressed) return;
    _showPrompt();
  }

  bool get _suppressed =>
      _prompting ||
      _sheetOpen ||
      widget.modalOnTop() ||
      _textFieldHasFocus() ||
      _snackBarShowing();

  /// A focused text input (design RQ7). This also keeps the prompt from
  /// stacking on iOS's Shake to Undo alert.
  bool _textFieldHasFocus() {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused != null &&
        focused.findAncestorStateOfType<EditableTextState>() != null;
  }

  /// Whether any snackbar is up. The messenger exposes no such getter, so
  /// the tree under it is searched; this runs once per recognition, which
  /// the recognizer's cooldown limits to one every 3 s.
  bool _snackBarShowing() {
    final root = widget.messengerKey.currentContext;
    if (root == null) return false;
    var found = false;
    void visit(Element element) {
      if (found) return;
      if (element.widget is SnackBar) {
        found = true;
        return;
      }
      element.visitChildElements(visit);
    }

    root.visitChildElements(visit);
    return found;
  }

  void _showPrompt() {
    final messenger = widget.messengerKey.currentState;
    if (messenger == null) return;
    final route = widget.location();
    _prompting = true;
    final controller = messenger.showSnackBar(SnackBar(
      content: const Text(ShakeHost.promptText),
      behavior: SnackBarBehavior.floating,
      duration: ShakeHost.promptDuration,
      // Must be explicit: in Flutter 3.41 a snackbar with an action never
      // times out unless `persist` is false (design RQ10). Screen-reader
      // users keep it until they dismiss it (FR-5); everyone else sees it
      // fade.
      persist: MediaQuery.accessibleNavigationOf(context),
      action: SnackBarAction(
        label: ShakeHost.promptAction,
        // Opened from the tap, not after the snackbar's exit animation:
        // the sheet should answer the tap, not 250 ms later.
        onPressed: () => unawaited(_openSheet(route)),
      ),
    ));
    unawaited(controller.closed.then(_onPromptClosed));
  }

  void _onPromptClosed(SnackBarClosedReason reason) {
    _prompting = false;
    if (!mounted) return;
    switch (reason) {
      case SnackBarClosedReason.action:
        _ignoredInARow = 0;
      case SnackBarClosedReason.timeout:
      case SnackBarClosedReason.swipe:
      case SnackBarClosedReason.dismiss:
        // Ignored: it faded, or the user swiped it (or, with a screen
        // reader, dismissed it) away.
        if (++_ignoredInARow >= ShakeHost.ignoredPromptsToMute) {
          _muted = true;
          _sync();
        }
      case SnackBarClosedReason.hide:
      case SnackBarClosedReason.remove:
        // Something else took the messenger: not the user's answer.
        break;
    }
  }

  Future<void> _openSheet(String route) async {
    if (!mounted || _sheetOpen) return;
    final navigatorContext = widget.navigatorKey.currentContext;
    if (navigatorContext == null) return;
    _sheetOpen = true;
    final open = widget.openFeedback ?? _openFeedback;
    try {
      // Resolves when the sheet closes, so a shake meanwhile is
      // suppressed and no second sheet stacks on the first (FR-6).
      await open(navigatorContext, route);
    } catch (e, st) {
      ErrorReporter.report(e, st, area: 'shake', operation: 'openFeedback');
    } finally {
      _sheetOpen = false;
    }
  }

  static Future<void> _openFeedback(BuildContext context, String route) =>
      FeedbackLauncher.instance
          .open(context, trigger: FeedbackTrigger.shake, route: route);

  @override
  Widget build(BuildContext context) => _ShakeScope(
        status: ShakeStatus(
          settings: _settings,
          supported: shakePlatformSupported(
            platform: defaultTargetPlatform,
            isWeb: widget.isWeb,
          ),
          offersFeedback: _offersFeedback,
        ),
        child: widget.child,
      );
}
