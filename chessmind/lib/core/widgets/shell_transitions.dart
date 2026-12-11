import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../audio/app_haptics.dart';
import '../motion/app_motion.dart';
import '../theme/app_theme.dart';

/// Branch container for `StatefulShellRoute` that keeps every tab alive
/// (like `IndexedStack`) but fades + lifts the incoming tab in over 220 ms.
///
/// - Inactive tabs are `Offstage` + `TickerMode(enabled: false)` once the
///   transition finishes, so they cost nothing per frame.
/// - Only the incoming tab animates; the outgoing one is hidden immediately,
///   so finders in tests never see two tabs at once.
/// - Honours `MediaQuery.disableAnimations` (switches instantly).
class FadeThroughBranchContainer extends StatefulWidget {
  const FadeThroughBranchContainer({
    super.key,
    required this.currentIndex,
    required this.children,
    this.duration = const Duration(milliseconds: 220),
  });

  final int currentIndex;
  final List<Widget> children;
  final Duration duration;

  @override
  State<FadeThroughBranchContainer> createState() =>
      _FadeThroughBranchContainerState();
}

class _FadeThroughBranchContainerState extends State<FadeThroughBranchContainer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1.0,
  );
  late final Animation<double> _fade =
      CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
  late final Animation<Offset> _lift = Tween<Offset>(
    begin: const Offset(0, 0.012),
    end: Offset.zero,
  ).animate(_fade);
  static const Animation<Offset> _still =
      AlwaysStoppedAnimation<Offset>(Offset.zero);

  @override
  void didUpdateWidget(covariant FadeThroughBranchContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (reduce) {
        _ctrl.value = 1.0;
      } else {
        _ctrl.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          _branch(i, widget.children[i]),
      ],
    );
  }

  Widget _branch(int index, Widget child) {
    final active = index == widget.currentIndex;
    return Offstage(
      key: ValueKey<int>(index),
      offstage: !active,
      child: TickerMode(
        enabled: active,
        child: FadeTransition(
          opacity: active ? _fade : kAlwaysCompleteAnimation,
          child: SlideTransition(
            position: active ? _lift : _still,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Destination metadata for [FloatingGlassNavBar].
class FloatingNavTabItem {
  const FloatingNavTabItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// Custom 4-tab floating frosted-glass dock with a morphing high-contrast
/// active capsule, icon scale/swap bounce, and tactile press feedback.
class FloatingGlassNavBar extends StatefulWidget {
  const FloatingGlassNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.reduceMotion = false,
  });

  final List<FloatingNavTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool reduceMotion;

  @override
  State<FloatingGlassNavBar> createState() => _FloatingGlassNavBarState();
}

class _FloatingGlassNavBarState extends State<FloatingGlassNavBar> {
  int? _pressedIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final reduce = AppMotion.reduce(context, settingReduce: widget.reduceMotion);
    final onSurface = theme.colorScheme.onSurface;
    final pillColor = AppColors.ensureContrast(
      theme.colorScheme.primary,
      Colors.white,
    );
    final inactiveColor = onSurface.withValues(alpha: isDark ? 0.66 : 0.62);

    final glassBg = (isDark ? AppColors.darkSurface : AppColors.lightSurface)
        .withValues(alpha: reduce ? 0.96 : (isDark ? 0.84 : 0.90));

    final barBody = Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: glassBg,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(
          color: (isDark ? AppColors.darkBorder : AppColors.lightBorder)
              .withValues(alpha: 0.9),
          width: 0.9,
        ),
      ),
      child: Row(
        children: List.generate(widget.items.length, (i) {
          final item = widget.items[i];
          final selected = i == widget.selectedIndex;
          final pressing = _pressedIndex == i;
          final fg = selected ? Colors.white : inactiveColor;
          final itemDuration = reduce ? Duration.zero : AppMotion.morph;

          return Expanded(
            flex: selected ? 14 : 10,
            child: Semantics(
              button: true,
              selected: selected,
              label: item.label,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => setState(() => _pressedIndex = i),
                onTapCancel: () => setState(() => _pressedIndex = null),
                onTapUp: (_) {
                  setState(() => _pressedIndex = null);
                  appHapticFromContext(context, AppHapticKind.selection);
                  widget.onSelected(i);
                },
                child: Center(
                  child: AnimatedScale(
                    scale: reduce
                        ? 1.0
                        : (pressing ? 0.90 : (selected ? 1.0 : 0.95)),
                    duration: reduce ? Duration.zero : AppMotion.fast,
                    curve: pressing ? AppMotion.curve : AppMotion.spring,
                    child: AnimatedContainer(
                      duration: itemDuration,
                      curve: AppMotion.curve,
                      constraints: const BoxConstraints(minHeight: 46),
                      padding: EdgeInsets.symmetric(
                        horizontal: selected ? 10 : 6,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: selected ? pillColor : Colors.transparent,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: selected
                            ? [
                                BoxShadow(
                                  color: pillColor.withValues(
                                    alpha: isDark ? 0.30 : 0.22,
                                  ),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ]
                            : null,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnimatedScale(
                              scale: reduce ? 1.0 : (selected ? 1.12 : 0.96),
                              duration: itemDuration,
                              curve: AppMotion.spring,
                              child: Icon(
                                selected ? item.selectedIcon : item.icon,
                                size: 21,
                                color: fg,
                              ),
                            ),
                            const SizedBox(width: 5),
                            AnimatedDefaultTextStyle(
                              duration: reduce ? Duration.zero : AppMotion.fast,
                              style: (theme.textTheme.labelMedium ??
                                      const TextStyle(fontSize: 11.5))
                                  .copyWith(
                                fontSize: selected ? 12 : 11,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: fg,
                              ),
                              child: Text(
                                item.label,
                                maxLines: 1,
                              ),
                            ),
                          ],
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

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.10),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: reduce
                ? barBody
                : BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                    child: barBody,
                  ),
          ),
        ),
      ),
    );
  }
}

/// Navigation-bar glyph from a Lotus tab SVG, tinted with the surrounding
/// [IconTheme] (preserved for compatibility).
class ShellTabIcon extends StatelessWidget {
  const ShellTabIcon({
    super.key,
    required this.asset,
    required this.fallback,
    this.selected = false,
  });

  final String asset;
  final IconData fallback;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final size = (theme.size ?? 24) - 1;
    final color = theme.color ?? Theme.of(context).colorScheme.onSurface;
    final glyph = SvgPicture.asset(
      asset,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      placeholderBuilder: (_) => Icon(fallback, size: size, color: color),
      excludeFromSemantics: true,
    );
    if (!selected || (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return glyph;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.82, end: 1.0),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutBack,
      builder: (context, s, child) => Transform.scale(scale: s, child: child),
      child: glyph,
    );
  }
}
