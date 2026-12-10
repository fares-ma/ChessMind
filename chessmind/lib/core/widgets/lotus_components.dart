import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Calm centered reading column for browse/training/account tabs on tablets
/// (mirrors Lotus Chess `wide_reading_column.dart`, `Q7 -> A`).
class WideReadingColumn extends StatelessWidget {
  const WideReadingColumn({
    super.key,
    required this.child,
    this.maxWidth = 760,
    this.horizontalPadding = 20,
  });

  final Widget child;
  final double maxWidth;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: child,
        ),
      ),
    );
  }
}

/// Tactile spring-scale wrapper (0.97 press feedback like Lotus Chess).
class LotusPressable extends StatefulWidget {
  const LotusPressable({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.968,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  @override
  State<LotusPressable> createState() => _LotusPressableState();
}

class _LotusPressableState extends State<LotusPressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    return Semantics(
      button: true,
      enabled: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) {
          setState(() => _pressed = false);
          widget.onTap?.call();
        },
        onTapCancel: () => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: _pressed ? widget.pressedScale : 1.0,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Gentle floating callout bubble beside or above the active node on the Lotus Snake Path
/// (mirrors `widgets/course_path/start_bubble.dart`).
class LotusFloatingBubble extends StatefulWidget {
  const LotusFloatingBubble({
    super.key,
    required this.label,
    this.accentColor,
    this.sidePointer = false,
    this.pointerOnRight = true,
  });

  final String label;
  final Color? accentColor;
  final bool sidePointer;
  final bool pointerOnRight;

  @override
  State<LotusFloatingBubble> createState() => _LotusFloatingBubbleState();
}

class _LotusFloatingBubbleState extends State<LotusFloatingBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _delta;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _delta = Tween<double>(begin: 0, end: -4).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOutSine),
    );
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
    final bg = isDark ? AppColors.darkSurfaceElevated : Colors.white;
    var fg = widget.accentColor ?? theme.colorScheme.primary;
    if (!isDark && fg.computeLuminance() > 0.75) {
      fg = AppColors.lightText;
    } else if (isDark && fg.computeLuminance() < 0.22) {
      fg = AppColors.darkText;
    }

    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: isDark
            ? Border.all(
                color: fg.withValues(alpha: 0.35),
                width: 1.0,
              )
            : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Text(
        widget.label,
        style: TextStyle(
          color: fg,
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );

    final Widget content;
    if (widget.sidePointer) {
      final pointer = CustomPaint(
        size: const Size(7, 12),
        painter: _SideBubblePointerPainter(
          bg,
          pointRight: widget.pointerOnRight,
        ),
      );
      content = Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: widget.pointerOnRight
              ? [pill, pointer]
              : [pointer, pill],
        ),
      );
    } else {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          pill,
          CustomPaint(
            size: const Size(12, 6),
            painter: _BubblePointerPainter(bg),
          ),
        ],
      );
    }

    return AnimatedBuilder(
      animation: _delta,
      builder: (context, child) => Transform.translate(
        offset: widget.sidePointer
            ? Offset(widget.pointerOnRight ? _delta.value * 0.6 : -_delta.value * 0.6, 0)
            : Offset(0, _delta.value),
        child: child,
      ),
      child: content,
    );
  }
}

class _BubblePointerPainter extends CustomPainter {
  _BubblePointerPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _BubblePointerPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _SideBubblePointerPainter extends CustomPainter {
  _SideBubblePointerPainter(this.color, {required this.pointRight});
  final Color color;
  final bool pointRight;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path();
    if (pointRight) {
      p
        ..moveTo(0, 0)
        ..lineTo(size.width, size.height / 2)
        ..lineTo(0, size.height)
        ..close();
    } else {
      p
        ..moveTo(size.width, 0)
        ..lineTo(0, size.height / 2)
        ..lineTo(size.width, size.height)
        ..close();
    }
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _SideBubblePointerPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.pointRight != pointRight;
}

/// Tactile, minimalist Lotus-inspired elevated surface card.
class LotusElevatedCard extends StatelessWidget {
  const LotusElevatedCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(18),
    this.radius = 18,
    this.color,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = color ?? (isDark ? AppColors.darkSurface : AppColors.lightSurface);
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final inner = Padding(padding: padding, child: child);

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: border.withValues(alpha: isDark ? 0.75 : 0.9),
          width: 0.75,
        ),
        boxShadow: isDark
            ? const []
            : const [
                BoxShadow(
                  color: Color(0x0A000000),
                  blurRadius: 12,
                  offset: Offset(0, 3),
                ),
              ],
      ),
      child: onTap == null
          ? inner
          : Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(radius),
                onTap: onTap,
                child: inner,
              ),
            ),
    );
  }
}

/// Single calm focal card on the Train tab (`SystemFocusCard` equivalent).
/// Neutral monochrome Swiss/Apple styling — zero noisy gradients or chip clutter.
class LotusFocusCard extends StatelessWidget {
  const LotusFocusCard({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.ctaLabel,
    required this.onPressed,
    this.icon = Icons.play_arrow_rounded,
    this.progress,
    this.metaLabel,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final String ctaLabel;
  final VoidCallback onPressed;
  final IconData icon;
  final double? progress;
  final String? metaLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    return LotusElevatedCard(
      padding: const EdgeInsets.all(22),
      radius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkSurfaceElevated
                      : AppColors.lightSurfaceElevated,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  eyebrow,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: muted,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              const Spacer(),
              if (metaLabel != null)
                Text(
                  metaLabel!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: muted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: 21,
              height: 1.28,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: muted,
              height: 1.45,
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress!.clamp(0.0, 1.0),
                minHeight: 5,
                backgroundColor: isDark
                    ? AppColors.darkSurfaceElevated
                    : AppColors.lightSurfaceElevated,
                valueColor: AlwaysStoppedAnimation<Color>(
                  theme.colorScheme.primary,
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onPressed,
              icon: Icon(icon, size: 19),
              label: Text(ctaLabel),
            ),
          ),
        ],
      ),
    );
  }
}

/// Smooth Apple/Lotus segmented sub-tab control (`home_tabs.dart` equivalent).
class LotusSegmentedTabs extends StatelessWidget {
  const LotusSegmentedTabs({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.activeColors,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final List<Color>? activeColors;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final trackBg = isDark
        ? AppColors.darkSurface
        : AppColors.lightSurfaceElevated;
    final activeBg = isDark
        ? AppColors.darkSurfaceElevated
        : AppColors.lightSurface;
    final defaultActiveText = isDark ? AppColors.darkText : AppColors.lightText;
    final inactiveText = isDark
        ? AppColors.darkTextMuted
        : AppColors.lightTextMuted;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: (isDark ? AppColors.darkBorder : AppColors.lightBorder)
              .withValues(alpha: 0.7),
          width: 0.75,
        ),
      ),
      child: Row(
        children: List.generate(labels.length, (i) {
          final selected = i == selectedIndex;
          var activeText = defaultActiveText;
          if (selected &&
              activeColors != null &&
              i < activeColors!.length) {
            final c = activeColors![i];
            if (!isDark && c.computeLuminance() < 0.55) {
              activeText = c;
            } else if (isDark && c.computeLuminance() > 0.12) {
              activeText = Color.lerp(c, Colors.white, 0.25) ?? c;
            }
          }
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 3),
                decoration: BoxDecoration(
                  color: selected ? activeBg : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: selected && !isDark
                      ? const [
                          BoxShadow(
                            color: Color(0x0F000000),
                            blurRadius: 6,
                            offset: Offset(0, 1),
                          ),
                        ]
                      : const [],
                ),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      labels[i],
                      maxLines: 1,
                      softWrap: false,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? activeText : inactiveText,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Quiet Apple/Lotus inset grouped list card with hairline dividers.
class LotusGroupedList extends StatelessWidget {
  const LotusGroupedList({
    super.key,
    required this.children,
    this.radius = 18,
  });

  final List<Widget> children;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dividerColor = (isDark ? AppColors.darkBorder : AppColors.lightBorder)
        .withValues(alpha: 0.7);

    final spaced = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      spaced.add(children[i]);
      if (i < children.length - 1) {
        spaced.add(
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 60),
            child: Divider(height: 0.7, thickness: 0.7, color: dividerColor),
          ),
        );
      }
    }

    return LotusElevatedCard(
      padding: EdgeInsets.zero,
      radius: radius,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: spaced,
        ),
      ),
    );
  }
}

/// Clean single row inside a [LotusGroupedList].
class LotusListRow extends StatelessWidget {
  const LotusListRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailingText,
    this.trailing,
    this.iconColor,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final Widget? trailing;
  final Color? iconColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final badgeBg = isDark
        ? AppColors.darkSurfaceElevated
        : AppColors.lightSurfaceElevated;

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              size: 18,
              color: iconColor ?? theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 14.5,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: muted,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null)
            trailing!
          else ...[
            if (trailingText != null) ...[
              const SizedBox(width: 8),
              Text(
                trailingText!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (onTap != null) ...[
              const SizedBox(width: 4),
              LotusChevron(color: muted.withValues(alpha: 0.7)),
            ],
          ],
        ],
      ),
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: onTap, child: content),
    );
  }
}

/// Direction-aware trailing chevron that mirrors automatically in RTL Arabic.
class LotusChevron extends StatelessWidget {
  const LotusChevron({super.key, this.size = 19, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return Icon(
      isRtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
      size: size,
      color: color,
    );
  }
}

/// Calm section label above a [LotusGroupedList].
class LotusSectionHeader extends StatelessWidget {
  const LotusSectionHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, left: 4, right: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: muted,
                fontSize: 13,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Full-width flush explanation strip placed directly beneath the chessboard
/// (mirrors Lotus Chess's `#E8E7EC` cue bar).
class LotusExplanationBar extends StatelessWidget {
  const LotusExplanationBar({
    super.key,
    required this.text,
    this.leading,
    this.trailing,
    this.minHeight = 56,
  });

  final String text;
  final Widget? leading;
  final Widget? trailing;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? AppColors.lotusExplanationBarDark
        : AppColors.lotusExplanationBarLight;
    final fg = isDark ? AppColors.darkText : AppColors.lightText;

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(minHeight: minHeight),
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      alignment: Alignment.center,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: fg,
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 10),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Full-width flush green/red move feedback banner placed directly beneath the board
/// (mirrors Lotus Chess's `✓ Well done` green bar in `6_Puzzles.png`).
class LotusFeedbackBanner extends StatelessWidget {
  const LotusFeedbackBanner({
    super.key,
    required this.isSuccess,
    required this.text,
    this.trailing,
  });

  final bool isSuccess;
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = isSuccess
        ? const [Color(0xFF4BBA3A), Color(0xFF22C55E)]
        : const [Color(0xFFEF4444), Color(0xFFDC2626)];

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 50),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: colors),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isSuccess ? Icons.check_rounded : Icons.close_rounded,
            color: Colors.white,
            size: 20,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 10),
            trailing!,
          ],
        ],
      ),
    );
  }
}
