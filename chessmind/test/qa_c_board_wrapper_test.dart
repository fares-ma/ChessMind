import 'package:chessground/chessground.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/chess_board_wrapper.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

GameData _game() => GameData(
      fen: kInitialFEN,
      playerSide: PlayerSide.white,
      sideToMove: Side.white,
      validMoves: makeLegalMoves(Chess.initial),
    );

Widget _host({required double box, required double size}) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: box,
            height: box,
            child: Center(
              child: ChessBoardWrapper(
                size: size,
                gameData: _game(),
                orientation: Side.white,
                boardTheme: BoardThemeOption.walnut,
                pieceSet: PieceSetOption.cburnett,
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('board never paints larger than its box (pieces stay on squares)', (
    tester,
  ) async {
    await tester.pumpWidget(_host(box: 240, size: 400));
    await tester.pump();
    final board = tester.widget<Chessboard>(find.byType(Chessboard));
    expect(board.size, 240);
    expect(tester.getSize(find.byType(Chessboard)), const Size(240, 240));
  });

  testWidgets('board keeps its requested size when it fits', (tester) async {
    await tester.pumpWidget(_host(box: 500, size: 320));
    await tester.pump();
    final board = tester.widget<Chessboard>(find.byType(Chessboard));
    expect(board.size, 320);
  });
}
