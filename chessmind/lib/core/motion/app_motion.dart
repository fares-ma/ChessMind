import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../audio/app_haptics.dart';
import '../storage/app_storage.dart';
import '../theme/app_theme.dart';

/// Unified ChessMind motion tokens, context-aware GoRouter transitions, and
/// tactile interactive controls. Every animation short-circuits when reduced
/// motion is enabled.
class AppMotion {
  const AppMotion._();

  static const Duration fast = Duration(milliseconds: 140);
  static const Duration normal = Duration(milliseconds: 180);
  static const Duration morph = Duration(milliseconds: 200);

  static const Curve curve = Curves.easeOutCubic;
  static const Curve spring = Curves.easeOutCubic;

  static bool reduce(BuildContext context, {bool settingReduce = false}) {
    if (settingReduce || (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return true;
    }
    try {
      if (ProviderScope.containerOf(context, listen: false)
          .read(settingsProvider)
          .reduceVisualEffects) {
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Horizontal RTL-aware slide for learning drills (Courses, Openings,
  /// Endgames, Flashcards) with opaque scaffold backing.
  static CustomTransitionPage<T> drillPage<T>({
    required GoRouterState state,
    required Widget child,
  }) {
    return CustomTransitionPage<T>(
      key: state.pageKey,
      opaque: true,
      transitionDuration: normal,
      reverseTransitionDuration: fast,
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final opaqueChild = ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: child,
        );
        if (reduce(context)) return opaqueChild;
        final isRtl = Directionality.of(context) == TextDirection.rtl;
        final beginX = isRtl ? -0.07 : 0.07;
        final curved = CurvedAnimation(parent: animation, curve: curve);
        return SlideTransition(
          position: Tween<Offset>(
            begin: Offset(beginX, 0),
            end: Offset.zero,
          ).animate(curved),
          child: opaqueChild,
        );
      },
    );
  }

  /// Subtle zoom for entering competitive/match views (Play, Boss
  /// Battles, Puzzles themes, Post-Game) with opaque scaffold backing.
  static CustomTransitionPage<T> matchPage<T>({
    required GoRouterState state,
    required Widget child,
  }) {
    return CustomTransitionPage<T>(
      key: state.pageKey,
      opaque: true,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: fast,
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final opaqueChild = ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: child,
        );
        if (reduce(context)) return opaqueChild;
        final curved = CurvedAnimation(parent: animation, curve: curve);
        return ScaleTransition(
          scale: Tween<double>(begin: 0.985, end: 1.0).animate(curved),
          child: opaqueChild,
        );
      },
    );
  }

  /// Upward lift for secondary sheets/utilities (Profile,
  /// Account, Settings, Social, Diagnostics) with opaque scaffold backing.
  static CustomTransitionPage<T> sheetPage<T>({
    required GoRouterState state,
    required Widget child,
  }) {
    return CustomTransitionPage<T>(
      key: state.pageKey,
      opaque: true,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: fast,
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final opaqueChild = ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: child,
        );
        if (reduce(context)) return opaqueChild;
        final curved = CurvedAnimation(parent: animation, curve: curve);
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.05),
            end: Offset.zero,
          ).animate(curved),
          child: opaqueChild,
        );
      },
    );
  }
}

/// Interactive press-scale wrapper for buttons, cards, and chips.
/// When [onTap] is null, acts as a passthrough listener so child buttons keep
/// their own tap/semantics handling.
class TactilePress extends StatefulWidget {
  const TactilePress({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.955,
    this.enableHaptic = false,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final bool enableHaptic;
  final bool enabled;

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _down = false;
  bool _focused = false;

  void _setDown(bool value) {
    if (_down != value && mounted) setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final reduce = AppMotion.reduce(context);
    final duration = reduce ? Duration.zero : const Duration(milliseconds: 120);
    final inner = AnimatedScale(
      scale: _down && !reduce ? widget.pressedScale : 1.0,
      duration: duration,
      curve: _down ? AppMotion.curve : AppMotion.spring,
      child: AnimatedOpacity(
        opacity: _down && !reduce ? 0.92 : 1.0,
        duration: duration,
        child: widget.child,
      ),
    );

    if (widget.onTap == null) {
      return Listener(
        onPointerDown: (_) => _setDown(true),
        onPointerUp: (_) => _setDown(false),
        onPointerCancel: (_) => _setDown(false),
        child: inner,
      );
    }

    return Semantics(
      button: true,
      enabled: true,
      child: FocusableActionDetector(
        onShowFocusHighlight: (v) {
          if (_focused != v && mounted) setState(() => _focused = v);
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              if (widget.enableHaptic) {
                appHapticFromContext(context, AppHapticKind.light);
              }
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: _focused
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 2,
                  ),
                )
              : const BoxDecoration(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _setDown(true),
            onTapUp: (_) {
              _setDown(false);
              if (widget.enableHaptic) {
                appHapticFromContext(context, AppHapticKind.light);
              }
              widget.onTap?.call();
            },
            onTapCancel: () => _setDown(false),
            child: inner,
          ),
        ),
      ),
    );
  }
}

/// Top segmented pill selector with a smoothly sliding active capsule and
/// morphing text scale/weight. Minimum 48dp tap target height.
class AnimatedSlidingPillTabs extends StatefulWidget {
  const AnimatedSlidingPillTabs({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.icons,
  });

  final List<String> labels;
  final List<IconData>? icons;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  State<AnimatedSlidingPillTabs> createState() =>
      _AnimatedSlidingPillTabsState();
}

class _AnimatedSlidingPillTabsState extends State<AnimatedSlidingPillTabs> {
  int? _pressedIndex;
  int? _focusedIndex;

  @override
  Widget build(BuildContext context) {
    if (widget.labels.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final reduce = AppMotion.reduce(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final trackBg =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceElevated;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final onPillFg = theme.colorScheme.onPrimary;
    final pillFill = AppColors.ensureContrast(
      theme.colorScheme.primary,
      onPillFg,
    );
    final mutedText =
        isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    final count = widget.labels.length;
    final safeIdx = widget.selectedIndex.clamp(0, count - 1);

    return Container(
      height: 58,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: borderColor.withValues(alpha: 0.85),
          width: 0.75,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final slotWidth = constraints.maxWidth / count;
          final visualIndex = isRtl ? (count - 1 - safeIdx) : safeIdx;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: reduce ? Duration.zero : AppMotion.morph,
                curve: AppMotion.curve,
                left: visualIndex * slotWidth,
                top: 0,
                bottom: 0,
                width: slotWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: pillFill,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              Row(
                children: List.generate(count, (i) {
                  final selected = i == safeIdx;
                  final pressing = _pressedIndex == i;
                  final focused = _focusedIndex == i;
                  final fg = selected ? onPillFg : mutedText;
                  final iconData =
                      widget.icons != null && i < widget.icons!.length
                          ? widget.icons![i]
                          : null;
                  return Expanded(
                    child: Semantics(
                      button: true,
                      selected: selected,
                      inMutuallyExclusiveGroup: true,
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
                              widget.onChanged(i);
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
                            onTapCancel: () =>
                                setState(() => _pressedIndex = null),
                            onTapUp: (_) {
                              setState(() => _pressedIndex = null);
                              appHapticFromContext(
                                context,
                                AppHapticKind.selection,
                              );
                              widget.onChanged(i);
                            },
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Center(
                                child: AnimatedScale(
                                  scale: reduce
                                      ? 1.0
                                      : (pressing
                                          ? 0.94
                                          : (selected ? 1.02 : 0.98)),
                                  duration: reduce ? Duration.zero : AppMotion.fast,
                                  curve: AppMotion.curve,
                                  child: Padding(
                                    padding:
                                        const EdgeInsets.symmetric(horizontal: 6),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (iconData != null) ...[
                                            Icon(
                                              iconData,
                                              size: selected ? 16 : 14,
                                              color: fg,
                                            ),
                                            const SizedBox(width: 5),
                                          ],
                                          AnimatedDefaultTextStyle(
                                            duration: reduce
                                                ? Duration.zero
                                                : AppMotion.fast,
                                            style: (theme.textTheme.labelLarge ??
                                                    const TextStyle(fontSize: 13.5))
                                                .copyWith(
                                              fontSize: 13.5,
                                              fontWeight: selected
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: fg,
                                            ),
                                            child: Text(
                                              widget.labels[i],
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
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Subtle staggered entrance (vertical drift + fade) for list cards and grids.
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
    this.offsetY = 10,
  });

  final int index;
  final Widget child;
  final double offsetY;

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _curved;
  Timer? _delayTimer;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: AppMotion.normal);
    _curved = CurvedAnimation(parent: _ctrl, curve: AppMotion.curve);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduled) return;
    _scheduled = true;
    if (AppMotion.reduce(context)) {
      _ctrl.value = 1.0;
      return;
    }
    final delayMs = (widget.index * 32).clamp(0, 192);
    _delayTimer = Timer(Duration(milliseconds: delayMs), () {
      if (mounted) _ctrl.forward();
    });
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AppMotion.reduce(context)) return widget.child;
    return AnimatedBuilder(
      animation: _curved,
      child: widget.child,
      builder: (context, child) {
        final t = _curved.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - t) * widget.offsetY),
            child: child,
          ),
        );
      },
    );
  }
}
