import 'package:dartchess/dartchess.dart';

/// Computes captured pieces and signed material advantage from a live chess [Board]
/// (Harvested from MAUI `MaterialBalanceHelper.cs` for Lotus/Chess.com parity).
class MaterialBalance {
  const MaterialBalance({
    required this.capturedByWhite,
    required this.capturedByBlack,
    required this.whiteAdvantage,
  });

  /// Black pieces captured by White (ordered Q, R, B, N, P).
  final List<Role> capturedByWhite;

  /// White pieces captured by Black (ordered Q, R, B, N, P).
  final List<Role> capturedByBlack;

  /// Positive if White is ahead in material, negative if Black is ahead.
  final int whiteAdvantage;

  int advantageFor(Side side) =>
      side == Side.white ? whiteAdvantage : -whiteAdvantage;

  List<Role> capturedBy(Side side) =>
      side == Side.white ? capturedByWhite : capturedByBlack;

  static const _startCounts = <Role, int>{
    Role.queen: 1,
    Role.rook: 2,
    Role.bishop: 2,
    Role.knight: 2,
    Role.pawn: 8,
  };

  static const _values = <Role, int>{
    Role.queen: 9,
    Role.rook: 5,
    Role.bishop: 3,
    Role.knight: 3,
    Role.pawn: 1,
  };

  static String glyph(Role role, {required bool isBlackPiece}) {
    return switch (role) {
      Role.queen => isBlackPiece ? '♛' : '♕',
      Role.rook => isBlackPiece ? '♜' : '♖',
      Role.bishop => isBlackPiece ? '♝' : '♗',
      Role.knight => isBlackPiece ? '♞' : '♘',
      Role.pawn => isBlackPiece ? '♟' : '♙',
      Role.king => isBlackPiece ? '♚' : '♔',
    };
  }

  static MaterialBalance fromBoard(Board board) {
    final whiteOnBoard = <Role, int>{};
    final blackOnBoard = <Role, int>{};
    var whitePts = 0;
    var blackPts = 0;

    for (final role in _startCounts.keys) {
      final wCount = (board.bySide(Side.white) & board.byRole(role)).size;
      final bCount = (board.bySide(Side.black) & board.byRole(role)).size;
      whiteOnBoard[role] = wCount;
      blackOnBoard[role] = bCount;
      whitePts += wCount * _values[role]!;
      blackPts += bCount * _values[role]!;
    }

    final capByWhite = <Role>[];
    final capByBlack = <Role>[];
    for (final role in const [
      Role.queen,
      Role.rook,
      Role.bishop,
      Role.knight,
      Role.pawn,
    ]) {
      final missingBlack = (_startCounts[role]! - (blackOnBoard[role] ?? 0)).clamp(0, 8);
      final missingWhite = (_startCounts[role]! - (whiteOnBoard[role] ?? 0)).clamp(0, 8);
      for (var i = 0; i < missingBlack; i++) {
        capByWhite.add(role);
      }
      for (var i = 0; i < missingWhite; i++) {
        capByBlack.add(role);
      }
    }

    return MaterialBalance(
      capturedByWhite: capByWhite,
      capturedByBlack: capByBlack,
      whiteAdvantage: whitePts - blackPts,
    );
  }
}
