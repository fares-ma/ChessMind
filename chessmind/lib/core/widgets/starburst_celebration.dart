import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Finite single-shot celebratory starburst painter inspired by Lotus's
/// post-lesson / rank-up burst animation (zero external dependencies, safe for
/// `pumpAndSettle` in widget tests).
class StarburstCelebrationOverlay extends StatefulWidget {
  const StarburstCelebrationOverlay({
    super.key,
    this.enabled = true,
    this.size = 124,
    this.primaryColor,
    this.secondaryColor = AppColors.amber,
  });

  final bool enabled;
  final double size;
  final Color? primaryColor;
  final Color secondaryColor;

  @override
  State<StarburstCelebrationOverlay> createState() =>
      _StarburstCelebrationOverlayState();
}

class _StarburstCelebrationOverlayState
    extends State<StarburstCelebrationOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
    if (widget.enabled) {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(covariant StarburstCelebrationOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !oldWidget.enabled && _controller.status == AnimationStatus.dismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox.shrink();
    return IgnorePointer(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return CustomPaint(
              painter: _StarburstPainter(
                progress: Curves.easeOutCubic.transform(_controller.value),
                primaryColor:
                    widget.primaryColor ?? Theme.of(context).colorScheme.primary,
                secondaryColor: widget.secondaryColor,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _StarburstPainter extends CustomPainter {
  const _StarburstPainter({
    required this.progress,
    required this.primaryColor,
    required this.secondaryColor,
  });

  final double progress;
  final Color primaryColor;
  final Color secondaryColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(size.width, size.height) * 0.48;

    // Gentle expanding halo that rests softly at completion.
    final haloAlpha = (1.0 - progress * 0.55).clamp(0.0, 1.0);
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          secondaryColor.withValues(alpha: 0.28 * haloAlpha),
          primaryColor.withValues(alpha: 0.10 * haloAlpha),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: maxR));
    canvas.drawCircle(center, maxR * (0.65 + 0.35 * progress), haloPaint);

    const rayCount = 14;
    for (var i = 0; i < rayCount; i++) {
      final angle = (i * 2 * math.pi) / rayCount - math.pi / 2;
      final isMajor = i.isEven;
      final color = isMajor ? primaryColor : secondaryColor;

      final startR = maxR * (0.48 + 0.16 * progress);
      final endR = maxR * (isMajor ? 0.96 : 0.80) * (0.68 + 0.32 * progress);
      final fade = (0.35 + 0.65 * (1.0 - progress * 0.65)).clamp(0.0, 1.0);

      final rayPaint = Paint()
        ..color = color.withValues(alpha: (isMajor ? 0.78 : 0.58) * fade)
        ..strokeWidth = isMajor ? 2.6 : 1.8
        ..strokeCap = StrokeCap.round;

      final p1 = center + Offset(math.cos(angle), math.sin(angle)) * startR;
      final p2 = center + Offset(math.cos(angle), math.sin(angle)) * endR;
      canvas.drawLine(p1, p2, rayPaint);

      final dotR = maxR * (isMajor ? 1.02 : 0.86) * (0.72 + 0.28 * progress);
      final dotCenter =
          center + Offset(math.cos(angle + 0.12), math.sin(angle + 0.12)) * dotR;
      final dotPaint = Paint()
        ..color = color.withValues(alpha: 0.82 * fade)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(dotCenter, isMajor ? 2.8 : 2.0, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _StarburstPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.secondaryColor != secondaryColor;
}
