import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Vector arrow drawn on a [MiniChessBoard] thumbnail.
class MiniBoardArrow {
  const MiniBoardArrow({
    required this.from,
    required this.to,
    this.color = const Color(0xFF1F9D55),
  });

  final Square from;
  final Square to;
  final Color color;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MiniBoardArrow &&
          other.from == from &&
          other.to == to &&
          other.color == color;

  @override
  int get hashCode => Object.hash(from, to, color);
}

/// Lightweight, controller-free static chessboard thumbnail for Opening cards,
/// Variation lines, and cropped tactical Puzzle Motif diagrams.
///
/// Renders bundled [PieceSetOption] vector/raster assets instead of Unicode
/// chess glyphs so Web/Android never show missing-glyph tofu boxes (`⊠`).
class MiniChessBoard extends StatelessWidget {
  const MiniChessBoard({
    super.key,
    required this.fen,
    this.size = 120,
    this.orientation = Side.white,
    this.boardTheme = BoardThemeOption.lotus,
    this.pieceSet = PieceSetOption.chessnut,
    this.arrows = const [],
    this.highlightedSquares = const {},
    this.minFile = 0,
    this.maxFile = 7,
    this.minRank = 0,
    this.maxRank = 7,
    this.borderRadius = 8,
    this.semanticsLabel,
  });

  final String fen;
  final double size;
  final Side orientation;
  final BoardThemeOption boardTheme;
  final PieceSetOption pieceSet;
  final List<MiniBoardArrow> arrows;
  final Set<Square> highlightedSquares;

  /// Inclusive board crop bounds (`0 = a / rank 1`, `7 = h / rank 8`).
  final int minFile;
  final int maxFile;
  final int minRank;
  final int maxRank;
  final double borderRadius;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final cMinF = minFile.clamp(0, 7);
    final cMaxF = math.max(cMinF, maxFile.clamp(0, 7));
    final cMinR = minRank.clamp(0, 7);
    final cMaxR = math.max(cMinR, maxRank.clamp(0, 7));

    final pieces = _parseFenPieces(fen);
    final cols = math.max(1, cMaxF - cMinF + 1);
    final rows = math.max(1, cMaxR - cMinR + 1);
    final w = size;
    final h = size * (rows / cols);
    final cellW = w / cols;
    final cellH = h / rows;

    final assets = pieceSet.assets;
    final pieceWidgets = <Widget>[];
    for (final entry in pieces.entries) {
      final f = entry.key.file.value;
      final r = entry.key.rank.value;
      if (f < cMinF || f > cMaxF || r < cMinR || r > cMaxR) continue;
      final col = orientation == Side.white ? (f - cMinF) : (cMaxF - f);
      final row = orientation == Side.white ? (cMaxR - r) : (r - cMinR);
      final kind = _toPieceKind(entry.value.side, entry.value.role);
      final provider = assets[kind];
      if (provider == null) continue;
      pieceWidgets.add(
        Positioned(
          left: col * cellW,
          top: row * cellH,
          width: cellW,
          height: cellH,
          child: Image(
            image: provider,
            width: cellW,
            height: cellH,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      );
    }

    final board = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: w,
        height: h,
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _MiniBoardGridPainter(
                  orientation: orientation,
                  lightSquare: boardTheme.scheme.lightSquare,
                  darkSquare: boardTheme.scheme.darkSquare,
                  highlightedSquares: highlightedSquares,
                  minFile: cMinF,
                  maxFile: cMaxF,
                  minRank: cMinR,
                  maxRank: cMaxR,
                ),
              ),
            ),
            ...pieceWidgets,
            if (arrows.isNotEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _MiniBoardArrowsPainter(
                      orientation: orientation,
                      arrows: arrows,
                      minFile: cMinF,
                      maxFile: cMaxF,
                      minRank: cMinR,
                      maxRank: cMaxR,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    if (semanticsLabel != null && semanticsLabel!.trim().isNotEmpty) {
      return Semantics(
        image: true,
        label: semanticsLabel,
        child: ExcludeSemantics(child: board),
      );
    }
    return ExcludeSemantics(child: board);
  }
}

PieceKind _toPieceKind(Side side, Role role) => switch ((side, role)) {
      (Side.white, Role.king) => PieceKind.whiteKing,
      (Side.white, Role.queen) => PieceKind.whiteQueen,
      (Side.white, Role.rook) => PieceKind.whiteRook,
      (Side.white, Role.bishop) => PieceKind.whiteBishop,
      (Side.white, Role.knight) => PieceKind.whiteKnight,
      (Side.white, Role.pawn) => PieceKind.whitePawn,
      (Side.black, Role.king) => PieceKind.blackKing,
      (Side.black, Role.queen) => PieceKind.blackQueen,
      (Side.black, Role.rook) => PieceKind.blackRook,
      (Side.black, Role.bishop) => PieceKind.blackBishop,
      (Side.black, Role.knight) => PieceKind.blackKnight,
      (Side.black, Role.pawn) => PieceKind.blackPawn,
    };

/// Parses FEN piece-placement (`a1..h8`) without throwing on partial strings.
Map<Square, ({Role role, Side side})> _parseFenPieces(String fen) {
  final out = <Square, ({Role role, Side side})>{};
  final placement = fen.trim().split(' ').first;
  final ranks = placement.split('/');
  for (var rIdx = 0; rIdx < ranks.length && rIdx < 8; rIdx++) {
    final rank = 7 - rIdx;
    var file = 0;
    for (final code in ranks[rIdx].runes) {
      if (file >= 8) break;
      final ch = String.fromCharCode(code);
      final skip = int.tryParse(ch);
      if (skip != null) {
        file += skip;
        continue;
      }
      final side = ch == ch.toUpperCase() ? Side.white : Side.black;
      final role = switch (ch.toLowerCase()) {
        'k' => Role.king,
        'q' => Role.queen,
        'r' => Role.rook,
        'b' => Role.bishop,
        'n' => Role.knight,
        'p' => Role.pawn,
        _ => null,
      };
      if (role != null) {
        final sq = Square.fromCoords(File.values[file], Rank.values[rank]);
        out[sq] = (role: role, side: side);
      }
      file++;
    }
  }
  return out;
}

class _MiniBoardGridPainter extends CustomPainter {
  const _MiniBoardGridPainter({
    required this.orientation,
    required this.lightSquare,
    required this.darkSquare,
    required this.highlightedSquares,
    required this.minFile,
    required this.maxFile,
    required this.minRank,
    required this.maxRank,
  });

  final Side orientation;
  final Color lightSquare;
  final Color darkSquare;
  final Set<Square> highlightedSquares;
  final int minFile;
  final int maxFile;
  final int minRank;
  final int maxRank;

  int get _cols => math.max(1, maxFile - minFile + 1);
  int get _rows => math.max(1, maxRank - minRank + 1);

  @override
  void paint(Canvas canvas, Size size) {
    final cellW = size.width / _cols;
    final cellH = size.height / _rows;
    final lightPaint = Paint()..color = lightSquare;
    final darkPaint = Paint()..color = darkSquare;
    final hlPaint = Paint()..color = const Color(0x66829769);

    for (var r = minRank; r <= maxRank; r++) {
      for (var f = minFile; f <= maxFile; f++) {
        final col = orientation == Side.white ? (f - minFile) : (maxFile - f);
        final row = orientation == Side.white ? (maxRank - r) : (r - minRank);
        final rect =
            Rect.fromLTWH(col * cellW, row * cellH, cellW + 0.4, cellH + 0.4);
        final isLight = (f + r).isOdd;
        canvas.drawRect(rect, isLight ? lightPaint : darkPaint);

        final sq = Square.fromCoords(File.values[f], Rank.values[r]);
        if (highlightedSquares.contains(sq)) {
          canvas.drawRect(rect, hlPaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MiniBoardGridPainter oldDelegate) =>
      oldDelegate.orientation != orientation ||
      oldDelegate.lightSquare != lightSquare ||
      oldDelegate.darkSquare != darkSquare ||
      !setEquals(oldDelegate.highlightedSquares, highlightedSquares) ||
      oldDelegate.minFile != minFile ||
      oldDelegate.maxFile != maxFile ||
      oldDelegate.minRank != minRank ||
      oldDelegate.maxRank != maxRank;
}

class _MiniBoardArrowsPainter extends CustomPainter {
  const _MiniBoardArrowsPainter({
    required this.orientation,
    required this.arrows,
    required this.minFile,
    required this.maxFile,
    required this.minRank,
    required this.maxRank,
  });

  final Side orientation;
  final List<MiniBoardArrow> arrows;
  final int minFile;
  final int maxFile;
  final int minRank;
  final int maxRank;

  int get _cols => math.max(1, maxFile - minFile + 1);
  int get _rows => math.max(1, maxRank - minRank + 1);

  Offset? _squareCenter(Square sq, double cellW, double cellH) {
    final f = sq.file.value;
    final r = sq.rank.value;
    if (f < minFile || f > maxFile || r < minRank || r > maxRank) return null;
    final col = orientation == Side.white ? (f - minFile) : (maxFile - f);
    final row = orientation == Side.white ? (maxRank - r) : (r - minRank);
    return Offset((col + 0.5) * cellW, (row + 0.5) * cellH);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cellW = size.width / _cols;
    final cellH = size.height / _rows;
    for (final arrow in arrows) {
      final start = _squareCenter(arrow.from, cellW, cellH);
      final end = _squareCenter(arrow.to, cellW, cellH);
      if (start == null || end == null || start == end) continue;
      _drawArrow(canvas, start, end, arrow.color, math.min(cellW, cellH));
    }
  }

  static void _drawArrow(
    Canvas canvas,
    Offset start,
    Offset end,
    Color color,
    double cellSize,
  ) {
    final vec = end - start;
    final len = vec.distance;
    if (len < 1) return;
    final dir = vec / len;
    final headLen = (cellSize * 0.42).clamp(6.0, len * 0.55);
    final headWidth = headLen * 0.72;
    final lineEnd = end - dir * (headLen * 0.75);

    final shaftPaint = Paint()
      ..color = color.withValues(alpha: 0.90)
      ..strokeWidth = (cellSize * 0.17).clamp(2.2, 6.0)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(start, lineEnd, shaftPaint);

    final perp = Offset(-dir.dy, dir.dx);
    final base = end - dir * headLen;
    final headPath = Path()
      ..moveTo(end.dx, end.dy)
      ..lineTo(
        base.dx + perp.dx * (headWidth / 2),
        base.dy + perp.dy * (headWidth / 2),
      )
      ..lineTo(
        base.dx - perp.dx * (headWidth / 2),
        base.dy - perp.dy * (headWidth / 2),
      )
      ..close();
    canvas.drawPath(headPath, Paint()..color = color.withValues(alpha: 0.95));
  }

  @override
  bool shouldRepaint(covariant _MiniBoardArrowsPainter oldDelegate) =>
      oldDelegate.orientation != orientation ||
      !listEquals(oldDelegate.arrows, arrows) ||
      oldDelegate.minFile != minFile ||
      oldDelegate.maxFile != maxFile ||
      oldDelegate.minRank != minRank ||
      oldDelegate.maxRank != maxRank;
}
