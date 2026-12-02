import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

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
    this.onMove,
    this.shapes = const {},
    this.annotations = const {},
  });

  final double size;
  final GameData gameData;
  final Side orientation;
  final BoardThemeOption boardTheme;
  final PieceSetOption pieceSet;
  final bool showCoordinates;
  final bool enablePremoves;
  final bool animateMoves;
  final void Function(Move, {bool? viaDragAndDrop})? onMove;
  final Set<Shape> shapes;
  final Map<Square, Annotation> annotations;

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

  @override
  void initState() {
    super.initState();
    _controller = ChessboardController(game: widget.gameData);
  }

  @override
  void didUpdateWidget(covariant ChessBoardWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pieceSet != widget.pieceSet) {
      _reloadPieceAssets();
    }
    if (_gameChanged(oldWidget.gameData, widget.gameData)) {
      _controller.updatePosition(
        widget.gameData,
        animate: widget.animateMoves,
        resetPremove: true,
      );
    }
  }

  bool _gameChanged(GameData a, GameData b) {
    if (identical(a, b)) return false;
    return a.fen != b.fen ||
        a.playerSide != b.playerSide ||
        a.sideToMove != b.sideToMove ||
        a.lastMove != b.lastMove ||
        a.kingSquareInCheck != b.kingSquareInCheck ||
        a.validMoves.length != b.validMoves.length ||
        a.validDropSquares?.length != b.validDropSquares?.length;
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
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Always force LTR for the chessboard so files a-h never invert under Arabic RTL.
    // Isolate board painting into its own raster layer to prevent clock/eval repaints from redrawing it.
    return RepaintBoundary(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Chessboard(
          size: widget.size,
          controller: _controller,
          orientation: widget.orientation,
          onMove: widget.onMove,
          shapes: widget.shapes,
          annotations: widget.annotations,
          settings: ChessboardSettings(
            colorScheme: widget.boardTheme.scheme,
            pieceAssets: widget.pieceSet.pieceSet.assets,
            enableCoordinates: widget.showCoordinates,
            enablePremoves: widget.enablePremoves,
            // Zero blur BoxShadow / saveLayer overhead on budget tablet GPUs (60fps lock)
            borderRadius: BorderRadius.circular(8),
            boxShadow: const [],
          ),
        ),
      ),
    );
  }
}
