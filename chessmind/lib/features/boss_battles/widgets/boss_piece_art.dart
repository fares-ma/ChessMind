import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Shared renderer for Boss Battles artwork supporting crisp vector `.svg`
/// assets (with `flutter_svg`) as well as raster fallback paths.
class BossPieceArt extends StatelessWidget {
  const BossPieceArt({
    super.key,
    required this.assetPath,
    required this.size,
    this.fallback,
  });

  final String assetPath;
  final double size;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final fb = fallback ?? SizedBox(width: size, height: size);
    if (assetPath.toLowerCase().endsWith('.svg')) {
      return SvgPicture.asset(
        assetPath,
        width: size,
        height: size,
        fit: BoxFit.contain,
        placeholderBuilder: (_) => fb,
      );
    }
    return Image.asset(
      assetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) => fb,
    );
  }
}
