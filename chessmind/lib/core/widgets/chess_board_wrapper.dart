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

class _ChessBoardWrapperState extends State<ChessBoardWrapper> {
  late final ChessboardController _controller;
  bool _skipNextAnimation = false;
  bool _suppressPremoveNotify = false;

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
      final shouldAnimate =
          widget.animateMoves && fenChanged && !_skipNextAnimation;
      _skipNextAnimation = false;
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Safely read global board preferences (showPossibleMoves, fastMoves, colorBlindMode)
    // without breaking any standalone widget tests that omit ProviderScope.
    var showValidMoves = true;
    var animDuration = widget.animationDuration;
    var scheme = widget.boardTheme.scheme;
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      final s = container.read(settingsProvider);
      showValidMoves = s.showPossibleMoves;
      if (s.fastMoves) {
        animDuration = const Duration(milliseconds: 45);
      }
      if (s.colorBlindMode) {
        scheme = ChessboardColorScheme.blue;
      }
    } catch (_) {}

    // Always force LTR for the chessboard so files a-h never invert under Arabic RTL.
    // Isolate board painting into its own raster layer for locked 60fps.
    return RepaintBoundary(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Chessboard(
          size: widget.size,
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
        ),
      ),
    );
  }
}
