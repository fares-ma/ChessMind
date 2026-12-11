import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import 'boss_character.dart';

/// Classic carved Staunton medallion portrait for a Boss rival.
///
/// Matches ChessMind's classic chess-piece aesthetics (ink outlines, warm ivory
/// and walnut tones, royal crest regalia, zero neon or cartoon faces).
/// Expression changes play a brief physical reaction (lift, recoil, or tilt).
class BossCharacterAvatar extends StatefulWidget {
  const BossCharacterAvatar({
    super.key,
    required this.character,
    this.expression = BossExpression.neutral,
    this.size = 56,
    this.reduceMotion = false,
    this.semanticLabel,
  });

  final BossCharacter character;
  final BossExpression expression;
  final double size;
  final bool reduceMotion;
  final String? semanticLabel;

  @override
  State<BossCharacterAvatar> createState() => _BossCharacterAvatarState();
}

class _BossCharacterAvatarState extends State<BossCharacterAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );

  @override
  void didUpdateWidget(covariant BossCharacterAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expression != widget.expression) {
      if (widget.reduceMotion) {
        _c.value = 1;
      } else {
        _c.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final painterChild = CustomPaint(
      size: Size.square(widget.size),
      painter: BossCharacterPainter(
        piece: widget.character.piece,
        expression: widget.expression,
        accent: theme.colorScheme.primary,
        isDark: isDark,
      ),
    );
    return Semantics(
      label: widget.semanticLabel,
      image: true,
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          child: painterChild,
          builder: (context, child) {
            final t = _c.value;
            final s = widget.size;
            var dx = 0.0;
            var dy = 0.0;
            var scale = 1.0;
            var angle = 0.0;
            switch (widget.expression) {
              case BossExpression.happy:
                dy = -math.sin(t * math.pi) * s * 0.06;
              case BossExpression.angry:
                dx = math.sin(t * math.pi * 5) * (1 - t) * s * 0.045;
              case BossExpression.shocked:
                scale = 1 + math.sin(t * math.pi) * 0.07;
              case BossExpression.defeated:
                angle = -0.18 * Curves.easeOut.transform(t);
                dy = s * 0.03 * t;
              case BossExpression.neutral:
                break;
            }
            return Transform.translate(
              offset: Offset(dx, dy),
              child: Transform.rotate(
                angle: angle,
                alignment: Alignment.bottomCenter,
                child: Transform.scale(scale: scale, child: child),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Paints a classic handcrafted Staunton emblem on a 100×100 coordinate grid.
class BossCharacterPainter extends CustomPainter {
  const BossCharacterPainter({
    required this.piece,
    required this.expression,
    required this.accent,
    required this.isDark,
  });

  final BossCharacterPiece piece;
  final BossExpression expression;
  final Color accent;
  final bool isDark;

  static const _ivory = Color(0xFFFAF4E8);
  static const _ivoryShade = Color(0xFFE3D5BE);
  static const _ebony = Color(0xFF282320);
  static const _ebonyShade = Color(0xFF3E3631);
  static const _ink = Color(0xFF1A1715);
  static const _brass = Color(0xFF8C6D32);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);

    final ringColor = switch (expression) {
      BossExpression.angry => AppColors.coral.withValues(alpha: 0.78),
      BossExpression.defeated =>
        (isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)
            .withValues(alpha: 0.55),
      BossExpression.happy => _brass,
      _ => isDark ? const Color(0xFF4A423B) : const Color(0xFFD0C5B4),
    };

    // Classic carved medallion frame (no neon glow).
    final medallionBg = Paint()
      ..color = isDark ? const Color(0xFF1E1B18) : const Color(0xFFF3ECE0);
    canvas.drawCircle(const Offset(50, 50), 47, medallionBg);
    canvas.drawCircle(
      const Offset(50, 50),
      46,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = ringColor,
    );
    canvas.drawCircle(
      const Offset(50, 50),
      41.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = ringColor.withValues(alpha: 0.55),
    );

    final fill = Paint()..color = isDark ? _ivory : _ebony;
    final shade = Paint()..color = isDark ? _ivoryShade : _ebonyShade;
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = isDark ? _ink : _ink;
    final trim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = _brass;

    if (expression == BossExpression.defeated) {
      canvas.save();
      canvas.translate(50, 82);
      canvas.rotate(-0.14);
      canvas.translate(-50, -82);
      _drawPiece(canvas, fill, shade, outline, trim);
      canvas.restore();
    } else {
      _drawPiece(canvas, fill, shade, outline, trim);
    }

    canvas.restore();
  }

  void _drawPiece(
    Canvas c,
    Paint fill,
    Paint shade,
    Paint outline,
    Paint trim,
  ) {
    // Classic Staunton pedestal & collar.
    final base = RRect.fromLTRBR(23, 78, 77, 86, const Radius.circular(3.5));
    final collar = RRect.fromLTRBR(28, 72, 72, 78.5, const Radius.circular(3));
    c.drawRRect(base, shade);
    c.drawRRect(base, outline);
    c.drawRRect(collar, fill);
    c.drawRRect(collar, outline);

    switch (piece) {
      case BossCharacterPiece.king:
        // Crossed royal sword behind King silhouette.
        c.drawLine(
          const Offset(26, 70),
          const Offset(74, 18),
          Paint()
            ..color = _ink
            ..strokeWidth = 3.2
            ..strokeCap = StrokeCap.round,
        );
        c.drawLine(const Offset(22, 63), const Offset(32, 72), trim);
        // King torso & double-tiered royal crown.
        final torso = Path()
          ..moveTo(31, 72)
          ..cubicTo(28, 52, 29, 38, 36, 34)
          ..lineTo(64, 34)
          ..cubicTo(71, 38, 72, 52, 69, 72)
          ..close();
        c.drawPath(torso, fill);
        c.drawPath(torso, outline);
        final crown = Path()
          ..moveTo(35, 34)
          ..lineTo(34, 21)
          ..lineTo(42, 27)
          ..lineTo(50, 18)
          ..lineTo(58, 27)
          ..lineTo(66, 21)
          ..lineTo(65, 34)
          ..close();
        c.drawPath(crown, shade);
        c.drawPath(crown, outline);
        c.drawLine(const Offset(50, 18), const Offset(50, 10), outline);
        c.drawLine(const Offset(46, 13.5), const Offset(54, 13.5), outline);
        // Crest emblem.
        final crest = Path()
          ..moveTo(50, 44)
          ..lineTo(57, 47.5)
          ..lineTo(57, 55.5)
          ..quadraticBezierTo(57, 61, 50, 64)
          ..quadraticBezierTo(43, 61, 43, 55.5)
          ..lineTo(43, 47.5)
          ..close();
        c.drawPath(crest, Paint()..color = _brass);
        c.drawPath(crest, outline);

      case BossCharacterPiece.knight:
        // Classic Staunton Knight with helm crest.
        final body = Path()
          ..moveTo(31, 72)
          ..cubicTo(31, 54, 42, 48, 42, 39)
          ..lineTo(31, 42)
          ..cubicTo(24, 42, 24, 34, 31, 28)
          ..lineTo(39, 17)
          ..lineTo(43, 12)
          ..lineTo(47, 17)
          ..cubicTo(61, 18, 70, 29, 68, 72)
          ..close();
        c.drawPath(body, fill);
        c.drawPath(body, outline);
        c.drawLine(const Offset(35, 65), const Offset(65, 65), trim);
        c.drawCircle(
          const Offset(39, 29),
          1.8,
          Paint()..color = isDark ? _ink : _ivory,
        );

      case BossCharacterPiece.bishop:
        // Classic Staunton Bishop with mitre finial & brass compass band.
        c.drawCircle(const Offset(50, 16), 4.2, Paint()..color = _brass);
        c.drawCircle(const Offset(50, 16), 4.2, outline);
        final mitre = Path()
          ..moveTo(50, 20.5)
          ..cubicTo(68, 28, 70, 52, 64, 72)
          ..lineTo(36, 72)
          ..cubicTo(30, 52, 32, 28, 50, 20.5)
          ..close();
        c.drawPath(mitre, fill);
        c.drawPath(mitre, outline);
        c.drawLine(const Offset(42, 45), const Offset(58, 45), trim);
        c.drawLine(const Offset(50, 37), const Offset(50, 53), trim);

      case BossCharacterPiece.rook:
        // Classic Staunton Rook with crenelated parapet & shepherd/guard motif.
        final tower = Path()
          ..moveTo(33, 72)
          ..lineTo(35, 34)
          ..lineTo(65, 34)
          ..lineTo(67, 72)
          ..close();
        c.drawPath(tower, fill);
        c.drawPath(tower, outline);
        final crown = Path()
          ..moveTo(31, 34)
          ..lineTo(31, 20)
          ..lineTo(38, 20)
          ..lineTo(38, 25)
          ..lineTo(46, 25)
          ..lineTo(46, 20)
          ..lineTo(54, 20)
          ..lineTo(54, 25)
          ..lineTo(62, 25)
          ..lineTo(62, 20)
          ..lineTo(69, 20)
          ..lineTo(69, 34)
          ..close();
        c.drawPath(crown, shade);
        c.drawPath(crown, outline);
        c.drawLine(const Offset(36, 48), const Offset(64, 48), trim);
        c.drawLine(const Offset(36, 56), const Offset(64, 56), trim);

      case BossCharacterPiece.queen:
        // Classic Staunton Queen / Bastion Monarch with five-point coronet.
        final torso = Path()
          ..moveTo(32, 72)
          ..cubicTo(29, 52, 31, 36, 36, 31)
          ..lineTo(64, 31)
          ..cubicTo(69, 36, 71, 52, 68, 72)
          ..close();
        c.drawPath(torso, fill);
        c.drawPath(torso, outline);
        final spikes = Path()
          ..moveTo(32, 31)
          ..lineTo(29, 19)
          ..lineTo(40, 27)
          ..lineTo(43, 15)
          ..lineTo(50, 26)
          ..lineTo(57, 15)
          ..lineTo(60, 27)
          ..lineTo(71, 19)
          ..lineTo(68, 31)
          ..close();
        c.drawPath(spikes, shade);
        c.drawPath(spikes, outline);
        for (final pt in const [
          Offset(29, 17),
          Offset(43, 14),
          Offset(50, 13),
          Offset(57, 14),
          Offset(71, 17),
        ]) {
          c.drawCircle(pt, 2.3, Paint()..color = _brass);
        }
        c.drawLine(const Offset(35, 58), const Offset(65, 58), trim);
    }
  }

  @override
  bool shouldRepaint(covariant BossCharacterPainter old) =>
      old.piece != piece ||
      old.expression != expression ||
      old.accent != accent ||
      old.isDark != isDark;
}
