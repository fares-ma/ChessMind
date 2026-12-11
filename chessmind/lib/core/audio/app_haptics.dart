import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/app_storage.dart';

/// Haptic intensities used by UI controls.
enum AppHapticKind { selection, light, medium }

/// Plays a haptic only when the user has haptics enabled in Settings.
///
/// UI code used to call [HapticFeedback] directly in many places, which
/// ignored the "Haptics" setting entirely.
void appHaptic(WidgetRef ref, [AppHapticKind kind = AppHapticKind.selection]) {
  _triggerIfEnabled(ref.read(settingsProvider).hapticsEnabled, kind);
}

/// Safe [BuildContext] variant for reusable widgets that may also run inside
/// standalone widget tests without a `ProviderScope`.
void appHapticFromContext(
  BuildContext context, [
  AppHapticKind kind = AppHapticKind.selection,
]) {
  var enabled = false;
  try {
    enabled =
        ProviderScope.containerOf(context, listen: false).read(settingsProvider).hapticsEnabled;
  } catch (_) {}
  _triggerIfEnabled(enabled, kind);
}

void _triggerIfEnabled(bool enabled, AppHapticKind kind) {
  if (!enabled) return;
  switch (kind) {
    case AppHapticKind.selection:
      HapticFeedback.selectionClick();
    case AppHapticKind.light:
      HapticFeedback.lightImpact();
    case AppHapticKind.medium:
      HapticFeedback.mediumImpact();
  }
}
