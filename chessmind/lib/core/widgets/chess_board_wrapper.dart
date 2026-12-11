import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/app_storage.dart';
import '../theme/app_theme.dart';

/// Smooth, Lotus-calibrated chessboard wrapper (`Q3 -> A`, `Q5 -> A`).
/// Fixes the Board Sync Glitch:
/// - Tracks `viaDragAndDrop`: dragged pieces settle instantaneously (`0ms` re-animation)
///   while tap-to-move and bot replies glide at a uniform `140ms`.
/// - Deep-compares `validMoves` and board state so unrelated rebuilds (eval bar,
///   coach banner, clock ticks) never interrupt an active piece drag or re-trigger animations.
class ChessBoardWrapper extends StatefulWidget {
  const ChessBoardWrapper({
    super.key,
    required this.size,
    required this.gameData,
    required this.orientation,
    required this.boardTheme,
    required this.pieceSet,
    this.showCoordinates = true,
    this.enablePremoves = false,
    this.animateMoves = true,
    this.animationDuration = const Duration(milliseconds: 140),
    this.onMove,
    this.onPremoveChanged,
    this.shapes = const {},
    this.annotations = const {},
    this.edgeToEdge = false,
  });

  final double size;
  final GameData gameData;
  final Side orientation;
  final BoardThemeOption boardTheme;
  final PieceSetOption pieceSet;
  final bool showCoordinates;
  final bool enablePremoves;
  final bool animateMoves;
  final Duration animationDuration;
  final void Function(Move, {bool? viaDragAndDrop})? onMove;
  final void Function(Move?)? onPremoveChanged;
  final Set<Shape> shapes;
  final Map<Square, Annotation> annotations;
  final bool edgeToEdge;

  /// Preloads all SVG piece assets for [pieceSet] cleanly without throwing in headless tests.
  static Future<void> preloadPieceSet(
    PieceSetOption pieceSet,
    double? dpr,
  ) async {
    try {
      await ChessgroundImages.instance.loadAll(
        pieceSet.pieceSet.assets,
        devicePixelRatio: dpr,
      );
    } catch (_) {}
  }

  @override
  State<ChessBoardWrapper> createState() => _ChessBoardWrapperState();
}

class _ChessBoardWrapperState extends State<ChessBoardWrapper>
    with SingleTickerProviderStateMixin {
  late final ChessboardController _controller;
  bool _skipNextAnimation = false;
  bool _suppressPremoveNotify = false;

  /// Landing pulse on the destination square of each new move (Lotus
  /// `board_effects` parity). Purely decorative, drawn inside the board box.
  late final AnimationController _landing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );
  Square? _landingSquare;
  bool _landingEnabled = true;

  bool _hasProviderScope = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    try {
      ProviderScope.containerOf(context, listen: false);
      _hasProviderScope = true;
    } catch (_) {
      _hasProviderScope = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = ChessboardController(game: widget.gameData);
    _controller.premoveNotifier.addListener(_onPremoveNotifierChanged);
  }

  void _onPremoveNotifierChanged() {
    if (_suppressPremoveNotify) return;
    widget.onPremoveChanged?.call(_controller.premoveNotifier.value);
  }

  @override
  void didUpdateWidget(covariant ChessBoardWrapper oldWidget) {
    super.didUpdateWidget(widget);
    if (oldWidget.pieceSet != widget.pieceSet) {
      _reloadPieceAssets();
    }
    if (_gameChanged(oldWidget.gameData, widget.gameData)) {
      final fenChanged = oldWidget.gameData.fen != widget.gameData.fen;
      // Animate only real moves (a new lastMove). Position jumps — a new lesson
      // step or puzzle, new game, undo, history seek — switch instantly: an
      // animated jump could leave newly placed pieces unpainted (seen on web:
      // the lesson board rendered empty).
      final isNewMove = widget.gameData.lastMove != null &&
          widget.gameData.lastMove != oldWidget.gameData.lastMove;
      final shouldAnimate = widget.animateMoves &&
          fenChanged &&
          isNewMove &&
          !_skipNextAnimation;
      _skipNextAnimation = false;
      if (fenChanged && isNewMove && widget.animateMoves && _landingEnabled) {
        _landingSquare = widget.gameData.lastMove!.to;
        _landing.forward(from: 0);
      } else if (fenChanged && !isNewMove) {
        _landingSquare = null;
        _landing.value = 0;
      }
      _suppressPremoveNotify = true;
      try {
        _controller.updatePosition(
          widget.gameData,
          animate: shouldAnimate,
          resetPremove: fenChanged,
        );
      } finally {
        _suppressPremoveNotify = false;
      }
    }
  }

  void _handleMove(Move move, {bool? viaDragAndDrop}) {
    if (viaDragAndDrop == true) {
      _skipNextAnimation = true;
    }
    widget.onMove?.call(move, viaDragAndDrop: viaDragAndDrop);
  }

  bool _gameChanged(GameData a, GameData b) {
    if (identical(a, b)) return false;
    if (a.fen != b.fen ||
        a.playerSide != b.playerSide ||
        a.sideToMove != b.sideToMove ||
        a.lastMove != b.lastMove ||
        a.kingSquareInCheck != b.kingSquareInCheck ||
        a.validDropSquares?.length != b.validDropSquares?.length) {
      return true;
    }
    return !_validMovesEqual(a.validMoves, b.validMoves);
  }

  bool _validMovesEqual(ValidMoves a, ValidMoves b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      final other = b[entry.key];
      if (other == null) return false;
      if (identical(entry.value, other)) continue;
      if (entry.value.length != other.length) return false;
      for (final sq in entry.value) {
        if (!other.contains(sq)) return false;
      }
    }
    return true;
  }

  Future<void> _reloadPieceAssets() async {
    try {
      ChessgroundImages.instance.clear();
      await ChessBoardWrapper.preloadPieceSet(
        widget.pieceSet,
        MediaQuery.maybeDevicePixelRatioOf(context),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _controller.premoveNotifier.removeListener(_onPremoveNotifierChanged);
    _controller.dispose();
    _landing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Watch global board preferences (showPossibleMoves, fastMoves,
    // colorBlindMode, reduceVisualEffects) so a change in Settings reaches an
    // already-open board, without breaking standalone widget tests that omit
    // ProviderScope.
    if (!_hasProviderScope) {
      return _buildWithPrefs(context, const _BoardPrefs());
    }
    return Consumer(
      builder: (context, ref, _) {
        final prefs = ref.watch(
          settingsProvider.select(
            (s) => _BoardPrefs(
              showPossibleMoves: s.showPossibleMoves,
              fastMoves: s.fastMoves,
              colorBlindMode: s.colorBlindMode,
              reduceVisualEffects: s.reduceVisualEffects,
            ),
          ),
        );
        return _buildWithPrefs(context, prefs);
      },
    );
  }

  Widget _buildWithPrefs(BuildContext context, _BoardPrefs prefs) {
    final showValidMoves = prefs.showPossibleMoves;
    var animDuration = widget.animationDuration;
    var scheme = widget.boardTheme.scheme;
    if (prefs.fastMoves) {
      animDuration = const Duration(milliseconds: 45);
    }
    if (prefs.colorBlindMode) {
      scheme = ChessboardColorScheme.blue;
    }
    _landingEnabled = !prefs.reduceVisualEffects &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

    // Always force LTR for the chessboard so files a-h never invert under Arabic RTL.
    // Isolate board painting into its own raster layer for locked 60fps.
    // Never paint a board larger than the box it is laid out in: chessground
    // clips its background to the incoming constraints but positions pieces
    // from `size`, so an oversized board shows pieces off their squares.
    return LayoutBuilder(
      builder: (context, constraints) {
        var size = widget.size;
        if (constraints.maxWidth.isFinite && constraints.maxWidth < size) {
          size = constraints.maxWidth;
        }
        if (constraints.maxHeight.isFinite && constraints.maxHeight < size) {
          size = constraints.maxHeight;
        }
        return _buildBoard(
          size: size,
          showValidMoves: showValidMoves,
          animDuration: animDuration,
          scheme: scheme,
        );
      },
    );
  }

  Widget _buildBoard({
    required double size,
    required bool showValidMoves,
    required Duration animDuration,
    required ChessboardColorScheme scheme,
  }) {
    final board = Chessboard(
          size: size,
          controller: _controller,
          orientation: widget.orientation,
          onMove: widget.onMove == null ? null : _handleMove,
          shapes: widget.shapes,
          annotations: widget.annotations,
          settings: ChessboardSettings(
            colorScheme: scheme,
            pieceAssets: widget.pieceSet.pieceSet.assets,
            enableCoordinates: widget.showCoordinates,
            enablePremoves: widget.enablePremoves,
            showValidMoves: showValidMoves,
            animationDuration: animDuration,
            pieceShiftMethod: PieceShiftMethod.either,
            dragFeedbackScale: 1.45,
            dragFeedbackOffset: const Offset(0, -0.7),
            borderRadius:
                widget.edgeToEdge ? BorderRadius.zero : BorderRadius.circular(10),
            boxShadow: const [],
          ),
        );
    return RepaintBoundary(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              board,
              _LandingPulse(
                animation: _landing,
                square: _landingSquare,
                boardSize: size,
                orientation: widget.orientation,
                color: scheme.lastMove.solidColor ?? const Color(0xFFFFC73F),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

@immutable
class _BoardPrefs {
  const _BoardPrefs({
    this.showPossibleMoves = true,
    this.fastMoves = false,
    this.colorBlindMode = false,
    this.reduceVisualEffects = false,
  });

  final bool showPossibleMoves;
  final bool fastMoves;
  final bool colorBlindMode;
  final bool reduceVisualEffects;

  @override
  bool operator ==(Object other) =>
      other is _BoardPrefs &&
      other.showPossibleMoves == showPossibleMoves &&
      other.fastMoves == fastMoves &&
      other.colorBlindMode == colorBlindMode &&
      other.reduceVisualEffects == reduceVisualEffects;

  @override
  int get hashCode => Object.hash(
        showPossibleMoves,
        fastMoves,
        colorBlindMode,
        reduceVisualEffects,
      );
}

/// Soft expanding ring + glow on the square a piece just landed on.
/// Never paints outside its square (so never beyond the board box) and is
/// skipped entirely while idle.
class _LandingPulse extends StatelessWidget {
  const _LandingPulse({
    required this.animation,
    required this.square,
    required this.boardSize,
    required this.orientation,
    required this.color,
  });

  final AnimationController animation;
  final Square? square;
  final double boardSize;
  final Side orientation;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final sq = square;
    if (sq == null) return const SizedBox.shrink();
    final cell = boardSize / 8;
    final int file = sq.file;
    final int rank = sq.rank;
    final left = (orientation == Side.white ? file : 7 - file) * cell;
    final top = (orientation == Side.white ? 7 - rank : rank) * cell;
    final base = color.withValues(alpha: 1.0);
    return Positioned(
      left: left,
      top: top,
      width: cell,
      height: cell,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: animation,
          builder: (context, _) {
            final t = animation.value;
            if (!animation.isAnimating || t <= 0 || t >= 1) {
              return const SizedBox.shrink();
            }
            final fade = 1 - Curves.easeOut.transform(t);
            final inset = cell * 0.18 * (1 - Curves.easeOutCubic.transform(t));
            return Padding(
              padding: EdgeInsets.all(inset),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(cell * 0.12),
                  border: Border.all(
                    color: base.withValues(alpha: 0.85 * fade),
                    width: (cell * 0.06).clamp(1.5, 4.0),
                  ),
                  color: base.withValues(alpha: 0.18 * fade),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
