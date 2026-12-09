import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

/// Official FIDE / Scharnagl Chess960 (Fischer Random) #0–959 position generator.
/// Position #518 equals standard chess (`RNBQKBNR`).
class Chess960 {
  const Chess960._();

  static const List<(int, int)> _knightTable = [
    (0, 1),
    (0, 2),
    (0, 3),
    (0, 4),
    (1, 2),
    (1, 3),
    (1, 4),
    (2, 3),
    (2, 4),
    (3, 4),
  ];

  static int randomNumber([math.Random? rng]) => (rng ?? math.Random()).nextInt(960);

  /// Generates the initial 8-piece back rank letters (uppercase) for [sp] (`0..959`).
  static List<String> backRankPieces(int sp) {
    final n = sp % 960;
    final rank = List<String>.filled(8, '');

    final b1 = n % 4;
    final n2 = n ~/ 4;
    rank[b1 * 2 + 1] = 'B';

    final b2 = n2 % 4;
    final n3 = n2 ~/ 4;
    rank[b2 * 2] = 'B';

    final q = n3 % 6;
    final n4 = n3 ~/ 6;
    final emptyAfterBishops = <int>[
      for (var i = 0; i < 8; i++)
        if (rank[i].isEmpty) i,
    ];
    rank[emptyAfterBishops[q]] = 'Q';

    final emptyAfterQueen = <int>[
      for (var i = 0; i < 8; i++)
        if (rank[i].isEmpty) i,
    ];
    final (kA, kB) = _knightTable[n4 % 10];
    rank[emptyAfterQueen[kA]] = 'N';
    rank[emptyAfterQueen[kB]] = 'N';

    final emptyLast = <int>[
      for (var i = 0; i < 8; i++)
        if (rank[i].isEmpty) i,
    ];
    rank[emptyLast[0]] = 'R';
    rank[emptyLast[1]] = 'K';
    rank[emptyLast[2]] = 'R';
    return rank;
  }

  /// Generates the initial FEN (Shredder/X-FEN castling for Chess960, KQkq for #518).
  static String fenForNumber(int sp) {
    final norm = ((sp % 960) + 960) % 960;
    final upper = backRankPieces(norm);
    final whiteRank = upper.join();
    final blackRank = whiteRank.toLowerCase();

    final rookFiles = <int>[
      for (var f = 0; f < 8; f++)
        if (upper[f] == 'R') f,
    ];
    // rookFiles[0] is queenside rook (left of king), rookFiles[1] is kingside rook (right of king).
    final qFile = String.fromCharCode('A'.codeUnitAt(0) + rookFiles[0]);
    final kFile = String.fromCharCode('A'.codeUnitAt(0) + rookFiles[1]);
    final castling = (rookFiles[0] == 0 && rookFiles[1] == 7 && upper[4] == 'K')
        ? 'KQkq'
        : '$kFile$qFile${kFile.toLowerCase()}${qFile.toLowerCase()}';

    return '$blackRank/pppppppp/8/8/8/8/PPPPPPPP/$whiteRank w $castling - 0 1';
  }

  static Setup setupForNumber(int sp) => Setup.parseFen(fenForNumber(sp));

  static Chess positionForNumber(int sp) => Chess.fromSetup(setupForNumber(sp));

  static Chess parseFenPosition(String fen) => Chess.fromSetup(Setup.parseFen(fen));
}
