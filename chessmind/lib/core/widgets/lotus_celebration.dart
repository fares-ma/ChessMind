import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../motion/app_motion.dart';
import '../theme/app_theme.dart';

/// Which moment is being celebrated (drives art, colours and copy).
enum LotusCelebrationKind { rankUp, streak, lessonDone, puzzleStreak }

/// Native re-implementation of Lotus Chess 4.0.6's two Lottie effects
/// (`animations/light.json`: a soft rotating glow with rays, 1.5 s; and
/// `animations/star_burst.json`: three stars that pop in sequence, 1.0 s) plus
/// a ring of sparkles. No `lottie` dependency, finite (safe for
/// `pumpAndSettle`) and one `CustomPaint` per frame, so it stays cheap on Web.
class LotusStarBurst extends StatefulWidget {
  const LotusStarBurst({
    super.key,
    this.size = 160,
    this.color = const Color(0xFFFFC73F),
    this.glowColor,
    this.duration = const Duration(milliseconds: 1500),
    this.enabled = true,
    this.child,
  });

  final double size;

  /// Star / sparkle colour (Lotus achievement gold by default).
  final Color color;

  /// Glow + ray colour (defaults to [color]).
  final Color? glowColor;
  final Duration duration;

  /// When false (reduce motion / reduced effects) nothing animates and only
  /// [child] is shown.
  final bool enabled;

  /// Badge drawn at the centre, above the glow and below the stars.
  final Widget? child;

  @override
  State<LotusStarBurst> createState() => _LotusStarBurstState();
}

class _LotusStarBurstState extends State<LotusStarBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AppMotion.reduce(context);
    if (widget.enabled && !reduce) {
      if (_ctrl.status == AnimationStatus.dismissed) _ctrl.forward();
    } else {
      _ctrl.value = 1.0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = AppMotion.reduce(context);
    final animate = widget.enabled && !reduce;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (animate)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _GlowRaysPainter(
                      progress: _ctrl,
                      color: widget.glowColor ?? widget.color,
                    ),
                  ),
                ),
              ),
            ),
          if (widget.child != null)
            ScaleTransition(
              scale: animate
                  ? CurvedAnimation(
                      parent: _ctrl,
                      curve: const Interval(0.0, 0.45, curve: Curves.easeOutCubic),
                    )
                  : const AlwaysStoppedAnimation<double>(1.0),
              child: widget.child,
            ),
          if (animate)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _StarsPainter(
                      progress: _ctrl,
                      color: widget.color,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// `light.json` equivalent: a radial glow that blooms and fades while 12 soft
/// rays rotate slowly behind the badge.
class _GlowRaysPainter extends CustomPainter {
  _GlowRaysPainter({required this.progress, required this.color})
      : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t <= 0 || t >= 1) return;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    // Bloom in for the first 30%, hold, fade out over the last 40%.
    final alpha = t < 0.3 ? t / 0.3 : (t > 0.6 ? (1 - t) / 0.4 : 1.0);
    final grow = 0.55 + 0.45 * Curves.easeOutCubic.transform(math.min(1, t * 1.6));

    final glow = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: 0.14 * alpha),
          color.withValues(alpha: 0.04 * alpha),
          color.withValues(alpha: 0),
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(Rect.fromCircle(center: c, radius: r * grow));
    canvas.drawCircle(c, r * grow, glow);

    const rays = 12;
    final rayPaint = Paint()
      ..color = color.withValues(alpha: 0.08 * alpha)
      ..style = PaintingStyle.fill;
    final rot = t * math.pi / 5;
    for (var i = 0; i < rays; i++) {
      final a = rot + i * 2 * math.pi / rays;
      const half = math.pi / 40;
      final inner = r * 0.22;
      final outer = r * grow * 0.98;
      final path = Path()
        ..moveTo(c.dx + inner * math.cos(a - half), c.dy + inner * math.sin(a - half))
        ..lineTo(c.dx + outer * math.cos(a), c.dy + outer * math.sin(a))
        ..lineTo(c.dx + inner * math.cos(a + half), c.dy + inner * math.sin(a + half))
        ..close();
      canvas.drawPath(path, rayPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GlowRaysPainter old) =>
      old.color != color || old.progress != progress;
}

/// `star_burst.json` equivalent: three 5-point stars pop in sequence
/// (scale overshoot + small spin) while sparkles fly outwards.
class _StarsPainter extends CustomPainter {
  _StarsPainter({required this.progress, required this.color})
      : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  static const _stars = <(double dx, double dy, double scale, double delay)>[
    (-0.62, -0.30, 0.16, 0.00),
    (0.00, -0.66, 0.21, 0.10),
    (0.64, -0.24, 0.15, 0.20),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t <= 0 || t >= 1) return;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final fadeOut = t > 0.72 ? (1 - t) / 0.28 : 1.0;

    // Sparkles: 14 diamonds on a ring, staggered, flying outwards.
    final spark = Paint()..color = color.withValues(alpha: 0.9 * fadeOut);
    for (var i = 0; i < 14; i++) {
      final local = ((t - 0.08 - (i % 3) * 0.04) / 0.6).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final a = i * 2 * math.pi / 14 + 0.3;
      final dist = r * (0.42 + 0.55 * Curves.easeOutCubic.transform(local));
      final s = r * 0.035 * (1 - local * 0.6);
      final p = c + Offset(math.cos(a) * dist, math.sin(a) * dist);
      final d = Path()
        ..moveTo(p.dx, p.dy - s * 1.6)
        ..lineTo(p.dx + s, p.dy)
        ..lineTo(p.dx, p.dy + s * 1.6)
        ..lineTo(p.dx - s, p.dy)
        ..close();
      canvas.drawPath(d, spark);
    }

    final fill = Paint()..color = color.withValues(alpha: fadeOut);
    final edge = Paint()
      ..color = Colors.white.withValues(alpha: 0.85 * fadeOut)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, r * 0.012)
      ..strokeJoin = StrokeJoin.round;
    for (final (dx, dy, scale, delay) in _stars) {
      final local = ((t - delay) / 0.42).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final pop = Curves.easeOutCubic.transform(local);
      final radius = r * scale * pop;
      final center = c + Offset(dx * r, dy * r);
      final spin = (1 - local) * -0.6;
      final path = _starPath(center, radius, spin);
      canvas.drawPath(path, fill);
      canvas.drawPath(path, edge);
    }
  }

  static Path _starPath(Offset c, double outer, double rotation) {
    final inner = outer * 0.48;
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final rr = i.isEven ? outer : inner;
      final a = -math.pi / 2 + rotation + i * math.pi / 5;
      final p = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path..close();
  }

  @override
  bool shouldRepaint(covariant _StarsPainter old) =>
      old.color != color || old.progress != progress;
}

/// Short-lived, non-blocking celebration toast shown at the top of the app
/// (rank-up, streak, lesson done, puzzle streak). Tap to dismiss.
class LotusCelebrationToast extends StatefulWidget {
  const LotusCelebrationToast({
    super.key,
    required this.kind,
    required this.title,
    this.subtitle,
    this.badge,
    this.reduceEffects = false,
    this.onDone,
    this.holdFor = const Duration(milliseconds: 2200),
  });

  final LotusCelebrationKind kind;
  final String title;
  final String? subtitle;
  final Widget? badge;
  final bool reduceEffects;
  final VoidCallback? onDone;
  final Duration holdFor;

  static Color accentFor(LotusCelebrationKind kind) => switch (kind) {
        LotusCelebrationKind.rankUp => const Color(0xFFFFC73F),
        LotusCelebrationKind.streak => const Color(0xFFFF8500),
        LotusCelebrationKind.lessonDone => const Color(0xFF52C41A),
        LotusCelebrationKind.puzzleStreak => const Color(0xFF40A9FF),
      };

  static String defaultBadgeAsset(LotusCelebrationKind kind) => switch (kind) {
        LotusCelebrationKind.rankUp => 'assets/icons/badges/medal_gold.webp',
        LotusCelebrationKind.streak => 'assets/icons/badges/flame_new.webp',
        LotusCelebrationKind.lessonDone => 'assets/icons/badges/trophy_gold.webp',
        LotusCelebrationKind.puzzleStreak =>
          'assets/icons/badges/medal_silver.webp',
      };

  @override
  State<LotusCelebrationToast> createState() => _LotusCelebrationToastState();
}

class _LotusCelebrationToastState extends State<LotusCelebrationToast>
    with SingleTickerProviderStateMixin {
  static const _inOut = Duration(milliseconds: 280);
  late final AnimationController _ctrl;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    final total = _inOut * 2 + widget.holdFor;
    _ctrl = AnimationController(vsync: this, duration: total)
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onDone?.call();
      })
      ..forward();
  }

  void _dismiss() {
    if (_closing) return;
    _closing = true;
    final total = _ctrl.duration!.inMilliseconds;
    final outStart = 1 - _inOut.inMilliseconds / total;
    if (_ctrl.value < outStart) _ctrl.forward(from: outStart);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = LotusCelebrationToast.accentFor(widget.kind);
    final total = _ctrl.duration!.inMilliseconds;
    final edge = _inOut.inMilliseconds / total;
    final reduce =
        AppMotion.reduce(context, settingReduce: widget.reduceEffects);
    final enter = CurvedAnimation(
      parent: _ctrl,
      curve: Interval(0, edge, curve: Curves.easeOutCubic),
    );
    final exit = CurvedAnimation(
      parent: _ctrl,
      curve: Interval(1 - edge, 1, curve: Curves.easeIn),
    );
    final badge = widget.badge ??
        Image.asset(
          LotusCelebrationToast.defaultBadgeAsset(widget.kind),
          width: 40,
          height: 40,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) =>
              Icon(Icons.emoji_events_rounded, color: accent, size: 34),
        );

    final card = Container(
      constraints: const BoxConstraints(maxWidth: 420, minHeight: 72),
      padding: const EdgeInsetsDirectional.fromSTEB(10, 10, 18, 10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurfaceElevated : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          width: 1.0,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x18000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LotusStarBurst(
            size: 64,
            color: const Color(0xFFFFC73F),
            glowColor: accent,
            enabled: !reduce,
            duration: const Duration(milliseconds: 1400),
            child: SizedBox(width: 40, height: 40, child: badge),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
                  Text(
                    widget.subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.3),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final inV = enter.value;
        final outV = exit.value;
        final opacity = (inV.clamp(0.0, 1.0) * (1 - outV)).clamp(0.0, 1.0);
        final dy = (1 - inV) * 24 + outV * 16;
        return Opacity(
          opacity: opacity,
          child: Transform.translate(offset: Offset(0, dy), child: child),
        );
      },
      child: Semantics(
        liveRegion: true,
        container: true,
        label: [widget.title, if (widget.subtitle != null) widget.subtitle!]
            .join('، '),
        child: ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _dismiss,
            child: Material(type: MaterialType.transparency, child: card),
          ),
        ),
      ),
    );
  }
}

/// Inserts / removes [LotusCelebrationToast]s on the root overlay; at most one
/// is visible at a time (a newer, higher-priority one replaces the current).
class LotusCelebrations {
  LotusCelebrations._();

  static OverlayEntry? _current;
  static LotusCelebrationKind? _currentKind;

  static bool get isShowing => _current != null;

  static void show(
    BuildContext context, {
    required LotusCelebrationKind kind,
    required String title,
    String? subtitle,
    Widget? badge,
    bool reduceEffects = false,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final shownAt = _shownAt;
    if (_current != null &&
        shownAt != null &&
        DateTime.now().difference(shownAt) > const Duration(seconds: 6)) {
      _current = null; // stale entry (its overlay was torn down)
      _currentKind = null;
    }
    if (_current != null &&
        _currentKind != null &&
        _currentKind!.index < kind.index) {
      return; // a more important celebration is already on screen
    }
    dismiss();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) {
        final bottom = MediaQuery.paddingOf(ctx).bottom + 24;
        return Positioned(
          bottom: bottom,
          left: 16,
          right: 16,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: LotusCelebrationToast(
              kind: kind,
              title: title,
              subtitle: subtitle,
              badge: badge,
              reduceEffects: reduceEffects,
              onDone: () {
                if (identical(_current, entry)) {
                  _current = null;
                  _currentKind = null;
                }
                _safeRemove(entry);
              },
            ),
          ),
        );
      },
    );
    _current = entry;
    _currentKind = kind;
    _shownAt = DateTime.now();
    overlay.insert(entry);
  }

  static DateTime? _shownAt;

  static void dismiss() {
    final e = _current;
    _current = null;
    _currentKind = null;
    if (e != null) _safeRemove(e);
  }

  static void _safeRemove(OverlayEntry e) {
    try {
      e.remove();
    } catch (_) {
      // Already removed, or its overlay was disposed with the widget tree.
    }
  }
}
