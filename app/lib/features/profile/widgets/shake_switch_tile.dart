import 'package:flutter/material.dart';

import '../../../core/shake/shake_settings.dart';

/// Profile → Settings: the `Shake to report` switch (PRD FR-11).
///
/// Profile shows it only where shake can exist at all (iOS and Android app
/// builds, `ShakeStatus.supported`). Styled like Profile's other tiles and
/// the switch rows of the notification preferences screen.
class ShakeSwitchTile extends StatelessWidget {
  const ShakeSwitchTile({super.key, required this.settings});

  final ShakeSettings settings;

  /// FR-11 copy.
  static const label = 'Shake to report';
  static const subtitle = 'On this device only';

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    return Material(
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      shape: shape,
      child: ValueListenableBuilder<bool>(
        valueListenable: settings,
        builder: (context, on, _) => SwitchListTile(
          value: on,
          onChanged: settings.setEnabled,
          shape: shape,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          secondary: Icon(Icons.vibration, color: colorScheme.onSurfaceVariant),
          title: Text(label, style: textTheme.bodyLarge),
          subtitle: Text(
            subtitle,
            style: textTheme.bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}
