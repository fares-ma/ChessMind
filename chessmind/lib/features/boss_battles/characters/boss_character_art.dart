import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'boss_character.dart';

/// A boss character drawn in Flutter: a comic chess piece with a face.
///
/// The expression only changes on real game events. Changing it plays one
/// short motion (bounce, shake, pop or slump); there is no looping
/// animation, so the widget is idle between events.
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
    duration: const Duration(milliseconds: 460),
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
                dy = -math.sin(t * math.pi) * s * 0.07;
              case BossExpression.angry:
                dx = math.sin(t * math.pi * 6) * (1 - t) * s * 0.05;
              case BossExpression.shocked:
                scale = 1 + math.sin(t * math.pi) * 0.09;
              case BossExpression.defeated:
                angle = -0.2 * Curves.easeOut.transform(t);
                dy = s * 0.04 * t;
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

/// Paints one character on a 100x100 design grid scaled to the canvas.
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

  static const _cream = Color(0xFFFBF6EE);
  static const _ink = Color(0xFF1C1917);

  Color get _body => isDark ? const Color(0xFF4A423C) : const Color(0xFF2E2A27);
  Color get _bodyLight =>
      isDark ? const Color(0xFF5C534C) : const Color(0xFF45403B);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final body = Paint()..color = _body;
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = isDark ? const Color(0xFF7A6F66) : _body;

    // Pedestal and collar shared by every piece.
    final base = RRect.fromLTRBR(16, 84, 84, 96, const Radius.circular(5));
    final collar = RRect.fromLTRBR(26, 76, 74, 86, const Radius.circular(4));
    canvas.drawRRect(base, body);
    canvas.drawRRect(collar, Paint()..color = _bodyLight);
    if (isDark) {
      canvas.drawRRect(base, outline);
    }

    final face = switch (piece) {
      BossCharacterPiece.king => _paintKing(canvas, body, outline),
      BossCharacterPiece.knight => _paintKnight(canvas, body, outline),
      BossCharacterPiece.bishop => _paintBishop(canvas, body, outline),
      BossCharacterPiece.rook => _paintRook(canvas, body, outline),
      BossCharacterPiece.queen => _paintQueen(canvas, body, outline),
    };
    _paintFace(canvas, face);
    canvas.restore();
  }

  // ---- Bodies. Each returns the face anchor (eye line y, mouth y, centre).

  _Face _paintKing(Canvas c, Paint body, Paint outline) {
    final torso = RRect.fromLTRBR(26, 32, 74, 80, const Radius.circular(18));
    c.drawRRect(torso, body);
    if (isDark) c.drawRRect(torso, outline);
    // Crown in the accent colour, slightly tilted: a lazy king.
    c.save();
    c.translate(50, 28);
    c.rotate(-0.12);
    final crown = Path()
      ..moveTo(-18, 6)
      ..lineTo(-18, -6)
      ..lineTo(-11, 0)
      ..lineTo(-5, -10)
      ..lineTo(0, -2)
      ..lineTo(5, -10)
      ..lineTo(11, 0)
      ..lineTo(18, -6)
      ..lineTo(18, 6)
      ..close();
    c.drawPath(crown, Paint()..color = accent);
    c.drawRect(const Rect.fromLTRB(-1.6, -19, 1.6, -9), Paint()..color = accent);
    c.drawRect(const Rect.fromLTRB(-5, -16, 5, -13), Paint()..color = accent);
    c.restore();
    return const _Face(cx: 50, eyeY: 50, mouthY: 66, eyeGap: 9);
  }

  _Face _paintKnight(Canvas c, Paint body, Paint outline) {
    // Ears.
    final ears = Path()
      ..moveTo(32, 30)
      ..lineTo(36, 8)
      ..lineTo(46, 24)
      ..close()
      ..moveTo(54, 24)
      ..lineTo(64, 8)
      ..lineTo(68, 30)
      ..close();
    c.drawPath(ears, body);
    final head = RRect.fromLTRBR(28, 20, 72, 80, const Radius.circular(20));
    c.drawRRect(head, body);
    if (isDark) c.drawRRect(head, outline);
    // Mane tuft in the accent colour.
    final mane = Path()
      ..moveTo(42, 22)
      ..lineTo(45, 12)
      ..lineTo(48, 20)
      ..lineTo(51, 10)
      ..lineTo(54, 20)
      ..lineTo(57, 13)
      ..lineTo(58, 24)
      ..close();
    c.drawPath(mane, Paint()..color = accent);
    // Muzzle with nostrils.
    final muzzle = RRect.fromLTRBR(34, 56, 66, 80, const Radius.circular(12));
    c.drawRRect(muzzle, Paint()..color = _bodyLight);
    final nostril = Paint()..color = _ink;
    c.drawOval(const Rect.fromLTWH(41, 60, 4, 3), nostril);
    c.drawOval(const Rect.fromLTWH(55, 60, 4, 3), nostril);
    // A plaster on the forehead: a reckless knight.
    c.save();
    c.translate(63, 30);
    c.rotate(0.6);
    c.drawRRect(
      RRect.fromLTRBR(-7, -2.5, 7, 2.5, const Radius.circular(1.5)),
      Paint()..color = _cream,
    );
    c.restore();
    return const _Face(cx: 50, eyeY: 42, mouthY: 71, eyeGap: 9);
  }

  _Face _paintBishop(Canvas c, Paint body, Paint outline) {
    final mitre = Path()
      ..moveTo(50, 14)
      ..cubicTo(72, 26, 76, 56, 70, 80)
      ..lineTo(30, 80)
      ..cubicTo(24, 56, 28, 26, 50, 14)
      ..close();
    c.drawPath(mitre, body);
    if (isDark) c.drawPath(mitre, outline);
    c.drawCircle(const Offset(50, 11), 5, Paint()..color = accent);
    // The mitre slit.
    c.drawLine(
      const Offset(57, 22),
      const Offset(65, 34),
      Paint()
        ..color = _cream
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    return const _Face(
      cx: 50,
      eyeY: 46,
      mouthY: 68,
      eyeGap: 8.5,
      mustache: true,
    );
  }

  _Face _paintRook(Canvas c, Paint body, Paint outline) {
    final tower = Path()
      ..moveTo(28, 80)
      ..lineTo(30, 30)
      ..lineTo(70, 30)
      ..lineTo(72, 80)
      ..close();
    c.drawPath(tower, body);
    final top = Path()
      ..addRect(const Rect.fromLTRB(24, 24, 76, 32))
      ..addRect(const Rect.fromLTRB(24, 12, 35, 24))
      ..addRect(const Rect.fromLTRB(44.5, 12, 55.5, 24))
      ..addRect(const Rect.fromLTRB(65, 12, 76, 24));
    c.drawPath(top, body);
    if (isDark) {
      c.drawPath(tower, outline);
      c.drawPath(top, outline);
    }
    // Brick joints below the face.
    final joint = Paint()
      ..color = _bodyLight
      ..strokeWidth = 1.4;
    c.drawLine(const Offset(31, 74), const Offset(69, 74), joint);
    c.drawLine(const Offset(42, 74), const Offset(42, 80), joint);
    c.drawLine(const Offset(58, 74), const Offset(58, 80), joint);
    c.drawRect(const Rect.fromLTRB(24, 28, 76, 31), Paint()..color = accent);
    return const _Face(
      cx: 50,
      eyeY: 48,
      mouthY: 64,
      eyeGap: 9,
      unibrow: true,
    );
  }

  _Face _paintQueen(Canvas c, Paint body, Paint outline) {
    final torso = Path()
      ..moveTo(30, 80)
      ..cubicTo(26, 56, 28, 36, 34, 28)
      ..lineTo(66, 28)
      ..cubicTo(72, 36, 74, 56, 70, 80)
      ..close();
    c.drawPath(torso, body);
    if (isDark) c.drawPath(torso, outline);
    // Coronet: five spikes tipped with accent balls.
    final spikes = Path();
    const xs = [32.0, 41.0, 50.0, 59.0, 68.0];
    for (final x in xs) {
      spikes
        ..moveTo(x - 4, 30)
        ..lineTo(x, 16)
        ..lineTo(x + 4, 30)
        ..close();
    }
    c.drawPath(spikes, body);
    final ball = Paint()..color = accent;
    for (final x in xs) {
      c.drawCircle(Offset(x, 14), 3.2, ball);
    }
    return const _Face(cx: 50, eyeY: 48, mouthY: 65, eyeGap: 9, lashes: true);
  }

  // ---- Face.

  void _paintFace(Canvas c, _Face f) {
    final stroke = Paint()
      ..color = _cream
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    final white = Paint()..color = Colors.white;
    final pupil = Paint()..color = _ink;
    final cheek = Paint()..color = accent.withValues(alpha: 0.42);
    final lx = f.cx - f.eyeGap;
    final rx = f.cx + f.eyeGap;
    final ey = f.eyeY;
    final sleepy = piece == BossCharacterPiece.king;

    // Cheeks.
    if (expression == BossExpression.happy ||
        expression == BossExpression.angry) {
      c.drawCircle(Offset(lx - 6, ey + 10), 4, cheek);
      c.drawCircle(Offset(rx + 6, ey + 10), 4, cheek);
    }

    // Eyes and brows.
    switch (expression) {
      case BossExpression.neutral:
        for (final x in [lx, rx]) {
          c.drawOval(
              Rect.fromCenter(center: Offset(x, ey), width: 10, height: 12),
              white);
          c.drawCircle(Offset(x, ey + 1), 2.8, pupil);
          if (sleepy) {
            // Heavy lids: a lazy king.
            c.drawRect(
              Rect.fromLTRB(x - 6, ey - 7, x + 6, ey),
              Paint()..color = _body,
            );
            c.drawLine(Offset(x - 5, ey), Offset(x + 5, ey), stroke);
          }
        }
        _brows(c, f, stroke, tilt: 0, lift: 0);
      case BossExpression.happy:
        for (final x in [lx, rx]) {
          c.drawArc(
            Rect.fromCenter(center: Offset(x, ey + 2), width: 10, height: 9),
            math.pi,
            math.pi,
            false,
            stroke,
          );
        }
        _brows(c, f, stroke, tilt: 0, lift: 3);
      case BossExpression.angry:
        for (final x in [lx, rx]) {
          c.drawOval(
              Rect.fromCenter(center: Offset(x, ey + 1), width: 10, height: 9),
              white);
          c.drawCircle(Offset(x, ey + 2), 2.6, pupil);
        }
        _brows(c, f, stroke..strokeWidth = 3.2, tilt: 4, lift: -1);
        // Anger mark in the accent colour.
        final mark = Paint()
          ..color = accent
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round;
        const mx = 76.0;
        const my = 34.0;
        c.drawLine(const Offset(mx - 5, my - 2), const Offset(mx - 1, my - 2), mark);
        c.drawLine(const Offset(mx + 1, my - 2), const Offset(mx + 5, my - 2), mark);
        c.drawLine(const Offset(mx - 2, my - 6), const Offset(mx - 2, my - 3), mark);
        c.drawLine(const Offset(mx - 2, my - 1), const Offset(mx - 2, my + 3), mark);
      case BossExpression.shocked:
        for (final x in [lx, rx]) {
          c.drawCircle(Offset(x, ey), 6.6, white);
          c.drawCircle(Offset(x, ey), 1.9, pupil);
        }
        _brows(c, f, stroke, tilt: -2, lift: 6);
      case BossExpression.defeated:
        for (final x in [lx, rx]) {
          c.drawLine(Offset(x - 4, ey - 4), Offset(x + 4, ey + 4), stroke);
          c.drawLine(Offset(x + 4, ey - 4), Offset(x - 4, ey + 4), stroke);
        }
        // A drop of sweat.
        final drop = Path()
          ..moveTo(rx + 12, ey - 8)
          ..quadraticBezierTo(rx + 16, ey - 1, rx + 12, ey + 1)
          ..quadraticBezierTo(rx + 8, ey - 1, rx + 12, ey - 8)
          ..close();
        c.drawPath(drop, Paint()..color = _cream);
    }

    if (f.lashes && expression != BossExpression.defeated) {
      final lash = Paint()
        ..color = _cream
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;
      c.drawLine(Offset(lx - 6, ey - 5), Offset(lx - 9, ey - 8), lash);
      c.drawLine(Offset(rx + 6, ey - 5), Offset(rx + 9, ey - 8), lash);
      c.drawCircle(Offset(rx + 8, f.mouthY - 1), 1.3, Paint()..color = _cream);
    }

    if (f.mustache) {
      final m = Path()
        ..moveTo(f.cx, f.mouthY - 7)
        ..cubicTo(f.cx - 6, f.mouthY - 11, f.cx - 14, f.mouthY - 6,
            f.cx - 15, f.mouthY - 10)
        ..cubicTo(f.cx - 14, f.mouthY - 2, f.cx - 4, f.mouthY - 3, f.cx,
            f.mouthY - 5)
        ..cubicTo(f.cx + 4, f.mouthY - 3, f.cx + 14, f.mouthY - 2,
            f.cx + 15, f.mouthY - 10)
        ..cubicTo(f.cx + 14, f.mouthY - 6, f.cx + 6, f.mouthY - 11, f.cx,
            f.mouthY - 7)
        ..close();
      c.drawPath(m, Paint()..color = _cream);
    }

    // Mouth.
    final my = f.mouthY;
    final mouthStroke = Paint()
      ..color = _cream
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    switch (expression) {
      case BossExpression.neutral:
        if (sleepy) {
          c.drawOval(
            Rect.fromCenter(center: Offset(f.cx, my), width: 5, height: 4),
            mouthStroke,
          );
          _zz(c);
        } else {
          c.drawLine(Offset(f.cx - 5, my), Offset(f.cx + 5, my), mouthStroke);
        }
      case BossExpression.happy:
        final smile = Path()
          ..moveTo(f.cx - 8, my - 2)
          ..quadraticBezierTo(f.cx, my + 9, f.cx + 8, my - 2)
          ..close();
        c.drawPath(smile, Paint()..color = accent);
        c.drawPath(smile, mouthStroke..strokeWidth = 2);
      case BossExpression.angry:
        final frown = Path()
          ..moveTo(f.cx - 7, my + 3)
          ..quadraticBezierTo(f.cx, my - 4, f.cx + 7, my + 3);
        c.drawPath(frown, mouthStroke);
      case BossExpression.shocked:
        final o =
            Rect.fromCenter(center: Offset(f.cx, my + 1), width: 8, height: 10);
        c.drawOval(o, Paint()..color = _ink);
        c.drawOval(o, mouthStroke..strokeWidth = 2);
      case BossExpression.defeated:
        final wave = Path()..moveTo(f.cx - 8, my + 1);
        for (var i = 0; i < 4; i++) {
          final x0 = f.cx - 8 + i * 4.0;
          wave.quadraticBezierTo(x0 + 2, i.isEven ? my - 2 : my + 4, x0 + 4, my + 1);
        }
        c.drawPath(wave, mouthStroke);
    }
  }

  void _brows(Canvas c, _Face f, Paint stroke,
      {required double tilt, required double lift}) {
    final y = f.eyeY - 10 - lift;
    final lx = f.cx - f.eyeGap;
    final rx = f.cx + f.eyeGap;
    if (f.unibrow && tilt <= 0) {
      final p = Paint()
        ..color = _cream
        ..strokeWidth = 3.6
        ..strokeCap = StrokeCap.round;
      c.drawLine(Offset(lx - 6, y + tilt), Offset(rx + 6, y + tilt), p);
      return;
    }
    // tilt > 0: inner ends down (angry); tilt < 0: inner ends up (worried).
    c.drawLine(Offset(lx - 5, y - tilt), Offset(lx + 4, y + tilt), stroke);
    c.drawLine(Offset(rx - 4, y + tilt), Offset(rx + 5, y - tilt), stroke);
  }

  void _zz(Canvas c) {
    final p = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round;
    for (final (x, y, s) in const [(78.0, 30.0, 7.0), (87.0, 20.0, 5.0)]) {
      final z = Path()
        ..moveTo(x, y)
        ..lineTo(x + s, y)
        ..lineTo(x, y + s)
        ..lineTo(x + s, y + s);
      c.drawPath(z, p);
    }
  }

  @override
  bool shouldRepaint(covariant BossCharacterPainter old) =>
      old.piece != piece ||
      old.expression != expression ||
      old.accent != accent ||
      old.isDark != isDark;
}

class _Face {
  const _Face({
    required this.cx,
    required this.eyeY,
    required this.mouthY,
    required this.eyeGap,
    this.mustache = false,
    this.unibrow = false,
    this.lashes = false,
  });

  final double cx;
  final double eyeY;
  final double mouthY;
  final double eyeGap;
  final bool mustache;
  final bool unibrow;
  final bool lashes;
}
