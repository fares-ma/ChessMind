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
  if (!ref.read(settingsProvider).hapticsEnabled) return;
  switch (kind) {
    case AppHapticKind.selection:
      HapticFeedback.selectionClick();
    case AppHapticKind.light:
      HapticFeedback.lightImpact();
    case AppHapticKind.medium:
      HapticFeedback.mediumImpact();
  }
}
