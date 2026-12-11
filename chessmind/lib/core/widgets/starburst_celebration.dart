import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'lotus_celebration.dart';

/// Finite single-shot celebratory burst (post-lesson / rank-up), kept for API
/// compatibility. Renders [LotusStarBurst] — the native re-implementation of
/// Lotus's `light.json` glow + `star_burst.json` stars (zero dependencies,
/// safe for `pumpAndSettle` in widget tests).
class StarburstCelebrationOverlay extends StatelessWidget {
  const StarburstCelebrationOverlay({
    super.key,
    this.enabled = true,
    this.size = 124,
    this.primaryColor,
    this.secondaryColor = AppColors.amber,
    this.child,
  });

  final bool enabled;
  final double size;

  /// Glow / ray colour (defaults to the theme primary).
  final Color? primaryColor;

  /// Star / sparkle colour.
  final Color secondaryColor;

  /// Optional badge drawn at the centre of the burst.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) {
      return SizedBox(
        width: size,
        height: size,
        child: child == null ? null : Center(child: child),
      );
    }
    return LotusStarBurst(
      size: size,
      color: secondaryColor,
      glowColor: primaryColor ?? Theme.of(context).colorScheme.primary,
      child: child,
    );
  }
}
