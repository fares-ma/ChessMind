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
  int? _focusedIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final reduce = AppMotion.reduce(context, settingReduce: widget.reduceMotion);
    final bg = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final hairline = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final activeFg = AppColors.ensureForegroundContrast(
      theme.colorScheme.primary,
      bg,
    );
    final inactiveFg =
        theme.colorScheme.onSurface.withValues(alpha: isDark ? 0.62 : 0.56);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          top: BorderSide(color: hairline, width: 0.8),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: List.generate(widget.items.length, (i) {
              final item = widget.items[i];
              final selected = i == widget.selectedIndex;
              final pressing = _pressedIndex == i;
              final focused = _focusedIndex == i;
              final fg = selected ? activeFg : inactiveFg;
              final itemDuration = reduce ? Duration.zero : AppMotion.fast;

              return Expanded(
                child: Semantics(
                  button: true,
                  selected: selected,
                  label: item.label,
                  child: FocusableActionDetector(
                    onShowFocusHighlight: (v) {
                      if (!mounted) return;
                      if (v) {
                        setState(() => _focusedIndex = i);
                      } else if (_focusedIndex == i) {
                        setState(() => _focusedIndex = null);
                      }
                    },
                    actions: {
                      ActivateIntent: CallbackAction<ActivateIntent>(
                        onInvoke: (_) {
                          appHapticFromContext(
                            context,
                            AppHapticKind.selection,
                          );
                          widget.onSelected(i);
                          return null;
                        },
                      ),
                    },
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: focused
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: theme.colorScheme.primary,
                                width: 2,
                              ),
                            )
                          : const BoxDecoration(),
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
                        scale: reduce ? 1.0 : (pressing ? 0.92 : 1.0),
                        duration: itemDuration,
                        curve: AppMotion.curve,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  selected ? item.selectedIcon : item.icon,
                                  size: 22,
                                  color: fg,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  item.label,
                                  maxLines: 1,
                                  style: (theme.textTheme.labelSmall ??
                                          const TextStyle(fontSize: 11))
                                      .copyWith(
                                    fontSize: 11,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: fg,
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
                ),
                ),
              );
            }),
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
      tween: Tween(begin: 0.9, end: 1.0),
      duration: AppMotion.fast,
      curve: AppMotion.curve,
      builder: (context, s, child) => Transform.scale(scale: s, child: child),
      child: glyph,
    );
  }
}
