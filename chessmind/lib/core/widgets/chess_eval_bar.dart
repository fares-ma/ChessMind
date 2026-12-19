import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../motion/app_motion.dart';

class ChessEvalBar extends StatelessWidget {
  const ChessEvalBar({
    super.key,
    required this.centipawns,
    required this.mateIn,
    required this.orientationWhiteBottom,
    this.width = 24,
    this.height = 320,
  });

  /// Normalized to White's perspective (+ means White advantage).
  final int? centipawns;

  /// Normalized to White's perspective (+ means White mates, - means Black mates).
  final int? mateIn;
  final bool orientationWhiteBottom;
  final double width;
  final double height;

  double get _whiteShare {
    if (mateIn != null) {
      return mateIn! > 0 ? 1.0 : 0.0;
    }
    final cp = (centipawns ?? 0).clamp(-1500, 1500);
    return 1.0 / (1.0 + math.exp(-0.00368208 * cp));
  }

  String get _label {
    if (mateIn != null) {
      return 'M${mateIn!.abs()}';
    }
    final pawns = ((centipawns ?? 0) / 100.0);
    if (pawns.abs() < 0.05) return '0.0';
    return pawns.abs() >= 10
        ? pawns.abs().toStringAsFixed(0)
        : pawns.abs().toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final whiteShare = _whiteShare;
    final whiteFavored = (mateIn != null ? mateIn! > 0 : (centipawns ?? 0) >= 0);

    final whiteColor = const Color(0xFFF3F4F6);
    final blackColor = const Color(0xFF1F2937);

    final topColor = orientationWhiteBottom ? blackColor : whiteColor;
    final bottomColor = orientationWhiteBottom ? whiteColor : blackColor;
    final bottomShare = orientationWhiteBottom ? whiteShare : (1.0 - whiteShare);

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: topColor,
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Stack(
            children: [
              Align(
                alignment: Alignment.bottomCenter,
                child: AnimatedContainer(
                  duration: AppMotion.reduce(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  width: width,
                  height: (height * bottomShare).clamp(0.0, height),
                  color: bottomColor,
                ),
              ),
              Align(
                alignment: whiteFavored == orientationWhiteBottom
                    ? Alignment.bottomCenter
                    : Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 1),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _label,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: whiteFavored
                            ? const Color(0xFF111827)
                            : const Color(0xFFF9FAFB),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
