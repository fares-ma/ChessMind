import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../features/review/game_review_service.dart';
import '../storage/app_storage.dart';
import '../theme/app_theme.dart';

/// Minimalist Swiss/Apple Staunton Knight brand emblem.
/// Automatically adapts contrast cleanly between Light and Dark themes
/// and fills the entire icon background with the selected [AppIconOption] gradient.
class ChessMindBrandLogo extends ConsumerWidget {
  const ChessMindBrandLogo({super.key, this.size = 36, this.iconOption});

  final double size;
  final AppIconOption? iconOption;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    AppIconOption resolved = iconOption ?? AppIconOption.classic;
    if (iconOption == null) {
      try {
        resolved = ref.watch(settingsProvider.select((s) => s.appIcon));
      } catch (_) {}
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (resolved == AppIconOption.classic) {
      final asset = isDark
          ? 'assets/branding/chessmind_mark_light.svg'
          : 'assets/branding/chessmind_mark.svg';
      return ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: SvgPicture.asset(
          asset,
          width: size,
          height: size,
          fit: BoxFit.contain,
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.04),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [resolved.primary, resolved.secondary],
        ),
      ),
      child: SvgPicture.asset(
        'assets/branding/chessmind_mark_foreground.svg',
        fit: BoxFit.contain,
      ),
    );
  }
}

/// Crisp Lotus-style SVG move classification badge (`!!`, `!`, `★`, `✓`, `B`, `?!`, `?`, `??`).
class MoveQualityBadge extends StatelessWidget {
  const MoveQualityBadge({
    super.key,
    required this.classification,
    this.size = 24,
  });

  final String classification;
  final double size;

  static const Set<String> _valid = {
    'brilliant',
    'great',
    'best',
    'good',
    'book',
    'inaccuracy',
    'mistake',
    'blunder',
  };

  @override
  Widget build(BuildContext context) {
    final clean = _valid.contains(classification) ? classification : 'good';
    return SvgPicture.asset(
      'assets/branding/badges/badge_$clean.svg',
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
  }
}

/// Decorative ChessMind emblem placed beside the winding Learning Path
/// (mirrors Lotus Chess's calm path-side mascot without third-party assets).
class LotusPathMascot extends StatelessWidget {
  const LotusPathMascot({
    super.key,
    required this.accentColor,
    this.size = 86,
  });

  final Color accentColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  accentColor.withValues(alpha: isDark ? 0.30 : 0.20),
                  accentColor.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
          Container(
            width: size * 0.72,
            height: size * 0.72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFFF7F8FA),
              border: Border.all(
                color: accentColor.withValues(alpha: 0.75),
                width: 2.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: accentColor.withValues(alpha: isDark ? 0.38 : 0.22),
                  blurRadius: 16,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: ClipOval(
              child: Center(
                child: SvgPicture.asset(
                  'assets/branding/chessmind_mark_foreground_dark.svg',
                  width: size * 0.48,
                  height: size * 0.48,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Saturated Lotus-style circular move classification icon (`7_Analysis.png`).
class LotusMoveClassCircle extends StatelessWidget {
  const LotusMoveClassCircle({
    super.key,
    required this.classification,
    this.size = 24,
  });

  final MoveClassification classification;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Widget inner = switch (classification) {
      MoveClassification.book => Icon(
          Icons.menu_book_rounded,
          color: Colors.white,
          size: size * 0.56,
        ),
      MoveClassification.best => Icon(
          Icons.star_rounded,
          color: Colors.white,
          size: size * 0.62,
        ),
      MoveClassification.good => Icon(
          Icons.check_rounded,
          color: Colors.white,
          size: size * 0.62,
        ),
      MoveClassification.mistake => Icon(
          Icons.close_rounded,
          color: Colors.white,
          size: size * 0.60,
        ),
      MoveClassification.brilliant ||
      MoveClassification.inaccuracy ||
      MoveClassification.blunder =>
        Text(
          classification.symbol,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: classification == MoveClassification.blunder
                ? size * 0.46
                : size * 0.56,
            height: 1.0,
          ),
        ),
    };

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: classification.color,
      ),
      child: inner,
    );
  }
}
