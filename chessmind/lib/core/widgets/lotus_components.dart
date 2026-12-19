import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../motion/app_motion.dart';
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
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    return Semantics(
      button: true,
      enabled: true,
      child: FocusableActionDetector(
        onShowFocusHighlight: (v) {
          if (_focused != v) setState(() => _focused = v);
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) {
            setState(() => _pressed = false);
            widget.onTap?.call();
          },
          onTapCancel: () => setState(() => _pressed = false),
          child: DecoratedBox(
            decoration: _focused
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: 2,
                    ),
                  )
                : const BoxDecoration(),
            child: AnimatedScale(
              scale: _pressed ? widget.pressedScale : 1.0,
              duration: (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
                  ? Duration.zero
                  : const Duration(milliseconds: 110),
              curve: Curves.easeOutCubic,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Press-scale micro-interaction for any button (FilledButton, OutlinedButton,
/// cards…). Unlike [LotusPressable] it does not consume the tap: it only
/// listens to raw pointer events, so the child keeps its own gestures,
/// semantics, focus and ripple. Instant under reduce motion.
class LotusPressScale extends StatefulWidget {
  const LotusPressScale({
    super.key,
    required this.child,
    this.pressedScale = 0.965,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;
  final bool enabled;

  @override
  State<LotusPressScale> createState() => _LotusPressScaleState();
}

class _LotusPressScaleState extends State<LotusPressScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down && !reduce ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Static calm matte callout bubble beside or above the active node on the Lotus Snake Path
/// (mirrors `widgets/course_path/start_bubble.dart`).
class LotusFloatingBubble extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkSurfaceElevated : Colors.white;
    final fg = AppColors.ensureForegroundContrast(
      accentColor ?? theme.colorScheme.primary,
      bg,
    );

    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark
              ? AppColors.darkBorder
              : AppColors.lightBorder,
          width: 0.9,
        ),
        boxShadow: isDark
            ? const []
            : const [
                BoxShadow(
                  color: Color(0x0E000000),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );

    if (sidePointer) {
      final pointer = CustomPaint(
        size: const Size(7, 12),
        painter: _SideBubblePointerPainter(
          bg,
          pointRight: pointerOnRight,
        ),
      );
      return Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: pointerOnRight
              ? [pill, pointer]
              : [pointer, pill],
        ),
      );
    }
    return Column(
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

    final card = Container(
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
    return onTap == null ? card : LotusPressScale(pressedScale: 0.985, child: card);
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
            child: Semantics(
              button: true,
              selected: selected,
              inMutuallyExclusiveGroup: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: AppMotion.reduce(context)
                      ? Duration.zero
                      : AppMotion.fast,
                  curve: Curves.easeOutCubic,
                  // >= 48 dp touch target for Android accessibility.
                  constraints: const BoxConstraints(minHeight: 48),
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
            ),
          );
        }),
      ),
    );
  }
}

/// Lotus-style text tabs: plain labels, the selected one bold with a thin
/// underline, a hairline under the whole row. No pills, no fills.
class LotusUnderlineTabs extends StatelessWidget {
  const LotusUnderlineTabs({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final active = isDark ? AppColors.darkText : AppColors.lightText;
    final inactive = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final hairline = (isDark ? AppColors.darkBorder : AppColors.lightBorder);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: hairline, width: 0.8)),
      ),
      child: Row(
        children: List.generate(labels.length, (i) {
          final selected = i == selectedIndex;
          return Expanded(
            child: Semantics(
              button: true,
              selected: selected,
              inMutuallyExclusiveGroup: true,
              child: InkWell(
                onTap: () => onChanged(i),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: selected ? active : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      labels[i],
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? active : inactive,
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
    this.mergeSemantics = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final Widget? trailing;
  final Color? iconColor;
  final VoidCallback? onTap;
  final bool mergeSemantics;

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
                  // Descriptive subtitles get a second line instead of being
                  // cut mid-sentence (long Arabic explanations were truncated).
                  Text(
                    subtitle!,
                    maxLines: 2,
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
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ] else ...[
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

    if (onTap == null) {
      // A trailing Switch/Checkbox is announced together with the title, while
      // multi-control widgets (SegmentedButton / DropdownButton) opt out so
      // screen readers can focus each option separately.
      return (trailing != null && mergeSemantics)
          ? MergeSemantics(child: content)
          : content;
    }
    return MergeSemantics(
      child: Material(
        color: Colors.transparent,
        child: InkWell(onTap: onTap, child: content),
      ),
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
    // chevron_right_rounded has matchTextDirection: true, so Flutter mirrors it
    // in RTL. Swapping it by hand as well mirrored it twice (wrong in Arabic).
    return Icon(
      Icons.chevron_right_rounded,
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
    // White text needs >= 4.5:1: #15803D / #166534 (5.0 / 7.1:1) and
    // #DC2626 / #B91C1C (4.8 / 6.5:1). The old #4BBA3A green was 2.5:1.
    final colors = isSuccess
        ? const [Color(0xFF15803D), Color(0xFF166534)]
        : const [Color(0xFFDC2626), Color(0xFFB91C1C)];

    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 50),
      // Flat fill (no gradient), Lotus-style.
      color: colors.first,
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
      ),
    );
  }
}

/// AppBar `leading` for full-screen routes that can also be opened directly
/// by URL (deep link, browser refresh, notification). Pops when there is a
/// previous page; otherwise goes to the main Learn tab, so the player is never
/// stranded on a screen without a way back.
class LotusBackOrHomeButton extends StatelessWidget {
  const LotusBackOrHomeButton({super.key, this.homeLocation = '/train'});

  final String homeLocation;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const BackButtonIcon(),
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: () {
        final navigator = Navigator.of(context);
        if (navigator.canPop()) {
          navigator.maybePop();
        } else {
          GoRouter.maybeOf(context)?.go(homeLocation);
        }
      },
    );
  }
}

/// Shared empty / loading / error state (Lotus `centered_message.dart` /
/// `framed_message.dart` parity): one icon, one line, one optional action.
class LotusStateView extends StatelessWidget {
  const LotusStateView.empty({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.inbox_outlined,
    this.actionLabel,
    this.onAction,
  }) : kind = LotusStateKind.empty;

  const LotusStateView.loading({
    super.key,
    required this.title,
    this.message,
  })  : kind = LotusStateKind.loading,
        icon = Icons.hourglass_empty_rounded,
        actionLabel = null,
        onAction = null;

  const LotusStateView.error({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.error_outline_rounded,
    this.actionLabel,
    this.onAction,
  }) : kind = LotusStateKind.error;

  final LotusStateKind kind;
  final String title;
  final String? message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final tint = kind == LotusStateKind.error ? theme.colorScheme.error : muted;
    return Semantics(
      liveRegion: kind != LotusStateKind.empty,
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (kind == LotusStateKind.loading)
              const SizedBox(
                width: 32,
                height: 32,
                child: CircularProgressIndicator(strokeWidth: 2.6),
              )
            else
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: tint, size: 28),
              ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (message != null && message!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: muted,
                  height: 1.4,
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              LotusPressScale(
                child: FilledButton.tonal(
                  onPressed: onAction,
                  style: FilledButton.styleFrom(minimumSize: const Size(120, 44)),
                  child: Text(actionLabel!),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum LotusStateKind { empty, loading, error }

/// Fixed-height cue/feedback slot placed adjacent to a chessboard so swapping
/// between short prompts, multi-line hints, and success/mistake banners NEVER
/// shifts the board vertically (`0.0px` layout shift). Height depends ONLY on
/// [MediaQuery.textScalerOf] clamped between [baseHeight] and [maxHeight].
class LotusFixedCueSlot extends StatelessWidget {
  const LotusFixedCueSlot({
    super.key,
    required this.child,
    this.baseHeight = 62.0,
    this.maxHeight = 96.0,
  });

  final Widget child;
  final double baseHeight;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final height = (baseHeight * textScale).clamp(baseHeight, maxHeight);
    final reduce = AppMotion.reduce(context);
    return SizedBox(
      width: double.infinity,
      height: height,
      child: ClipRect(
        child: Center(
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: AnimatedSwitcher(
              duration: reduce ? Duration.zero : AppMotion.fast,
              switchInCurve: AppMotion.curve,
              switchOutCurve: AppMotion.curve,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
