import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/error_reporter.dart';

/// The device's `Shake to report` switch (PRD FR-11): on by default, kept on
/// the device, one of the shake host's eligibility inputs (FR-8).
///
/// SharedPreferences in the pattern of `providers/theme_mode_provider.dart`:
/// read once before the first frame ([load], from `main`), written on every
/// change ([setEnabled]). Reading it before the first frame is what keeps a
/// device that turned shake off from listening for even a moment after a
/// restart (E-9).
///
/// A [ValueListenable] in `getIt` rather than a Riverpod provider, because
/// that is how the host takes its other inputs (the ring is
/// `PerfFlagsService.shakeRing`): the host listens, so turning the switch
/// off cancels the motion subscription in the same call (FR-11, "at once").
class ShakeSettings extends ChangeNotifier implements ValueListenable<bool> {
  ShakeSettings({Future<SharedPreferences> Function()? preferences})
      : _preferences = preferences ?? SharedPreferences.getInstance;

  /// SharedPreferences key holding the switch.
  static const prefsKey = 'shake_report_enabled';

  final Future<SharedPreferences> Function() _preferences;
  bool _enabled = true;

  /// Whether the switch is on.
  @override
  bool get value => _enabled;

  /// Reads the stored switch; nothing stored means on.
  ///
  /// `main` awaits this before `runApp`, so it must not throw: an error
  /// here would leave the app on its splash screen. A device whose
  /// preferences cannot be read is treated as switched off for the session,
  /// because a user who turned shake off must not be listened to on a guess
  /// (the ring fails closed for the same reason).
  Future<void> load() async {
    try {
      _set((await _preferences()).getBool(prefsKey) ?? true);
    } catch (e, st) {
      _set(false);
      // Pre-auth: this runs at boot, before any session exists.
      ErrorReporter.reportPreAuth(e, st, area: 'shake', operation: 'loadSwitch');
    }
  }

  /// Turns the switch on or off. Listeners hear it before this awaits
  /// anything; the write to the device follows.
  Future<void> setEnabled(bool enabled) async {
    _set(enabled);
    try {
      await (await _preferences()).setBool(prefsKey, enabled);
    } catch (e, st) {
      // In memory the switch is already where the user put it; only the
      // next cold start's starting value is lost.
      ErrorReporter.report(e, st, area: 'shake', operation: 'storeSwitch');
    }
  }

  void _set(bool enabled) {
    if (enabled == _enabled) return;
    _enabled = enabled;
    notifyListeners();
  }
}
