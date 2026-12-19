import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Breakpoint and board-sizing helpers for phones, portrait tablets, and
/// landscape tablets / iPads (including the 3-pane Split Telemetry cockpit).
class ResponsiveLayout {
  const ResponsiveLayout._();

  static bool isTablet(double width) => width >= 600;

  static bool isExpandedTablet(double width) => width >= 1040;

  static bool isSplitBoard(BoxConstraints c) =>
      c.maxWidth >= 760 && c.maxWidth > c.maxHeight * 0.95;

  /// Computes a square chessboard dimension that fits [c] without overflowing
  /// on compact phones (`375x667`, `390x844`) or tablets (`800x1280`, `1280x800`).
  static double boardSizeFor(
    BoxConstraints c, {
    double reservedVertical = 250,
    double reservedHorizontal = 24,
    double maxPhoneSize = 500,
    double maxTabletSize = 740,
  }) {
    if (isSplitBoard(c)) {
      final raw = math.min(
        c.maxHeight - 28,
        c.maxWidth * 0.54 - reservedHorizontal,
      );
      final upper = math.max(240.0, maxTabletSize);
      return raw.clamp(240.0, upper).toDouble();
    }

    final isPortraitTablet = c.maxWidth >= 600;
    final raw = math.min(
      c.maxWidth - reservedHorizontal,
      c.maxHeight - reservedVertical,
    );
    final upper = isPortraitTablet
        ? math.max(240.0, maxTabletSize)
        : math.max(170.0, maxPhoneSize);
    return raw.clamp(170.0, upper).toDouble();
  }
}

/// Centers [child] within a maximum readable width on wide tablet screens.
class ResponsiveContentBox extends StatelessWidget {
  const ResponsiveContentBox({
    super.key,
    required this.child,
    this.maxWidth = 1140,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// 3-pane Split Telemetry Cockpit for expanded tablets (`width >= 1040`):
/// Left [telemetryPane] + Center [primaryPane] + Right [inspectorPane].
/// Automatically collapses gracefully to 2-pane or single-column on smaller screens.
class SplitTelemetryCockpit extends StatelessWidget {
  const SplitTelemetryCockpit({
    super.key,
    required this.telemetryPane,
    required this.primaryPane,
    required this.inspectorPane,
    this.telemetryWidth = 260,
    this.inspectorWidth = 310,
  });

  final Widget telemetryPane;
  final Widget primaryPane;
  final Widget inspectorPane;
  final double telemetryWidth;
  final double inspectorWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (ResponsiveLayout.isExpandedTablet(constraints.maxWidth)) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: telemetryWidth, child: telemetryPane),
              const VerticalDivider(width: 1, thickness: 1),
              Expanded(child: primaryPane),
              const VerticalDivider(width: 1, thickness: 1),
              SizedBox(width: inspectorWidth, child: inspectorPane),
            ],
          );
        }
        if (ResponsiveLayout.isSplitBoard(constraints)) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 6, child: primaryPane),
              const VerticalDivider(width: 1, thickness: 1),
              Expanded(flex: 5, child: inspectorPane),
            ],
          );
        }
        return primaryPane;
      },
    );
  }
}
