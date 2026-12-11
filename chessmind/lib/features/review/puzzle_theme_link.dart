import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/puzzle_theme_catalog.dart';
import '../puzzles/puzzles_controller.dart';
import '../puzzles/puzzles_screen.dart';
import '../puzzles/weakness_radar_screen.dart';

/// Deep link `/puzzles/theme/:theme` used by the post-game plan: selects the
/// theme through the puzzles controller's public API, then shows the normal
/// puzzles screen. An unknown theme id opens the Weakness Radar instead.
class PuzzleThemeLinkScreen extends ConsumerStatefulWidget {
  const PuzzleThemeLinkScreen({super.key, required this.themeId});

  final String themeId;

  static bool isKnownTheme(String id) => kPuzzleThemeCatalog.any((t) => t.id == id);

  @override
  ConsumerState<PuzzleThemeLinkScreen> createState() => _PuzzleThemeLinkScreenState();
}

class _PuzzleThemeLinkScreenState extends ConsumerState<PuzzleThemeLinkScreen> {
  @override
  void initState() {
    super.initState();
    if (PuzzleThemeLinkScreen.isKnownTheme(widget.themeId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctrl = ref.read(puzzlesControllerProvider.notifier);
        if (ref.read(puzzlesControllerProvider).selectedTheme != widget.themeId) {
          ctrl.selectTheme(widget.themeId);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!PuzzleThemeLinkScreen.isKnownTheme(widget.themeId)) {
      return const WeaknessRadarScreen();
    }
    return const PuzzlesScreen();
  }
}
