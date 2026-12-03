import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Minimalist Swiss/Apple Staunton Knight brand emblem.
/// Automatically adapts contrast cleanly between Light and Dark themes.
class ChessMindBrandLogo extends StatelessWidget {
  const ChessMindBrandLogo({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
