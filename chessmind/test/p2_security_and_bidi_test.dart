import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/online_import_service.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('P2.1 Chess.com archive URL trust guard', () {
    test('accepts HTTPS api.chess.com URLs regardless of host casing', () {
      expect(
        OnlineImportService.isTrustedChessComArchiveUri(
          Uri.parse('https://api.chess.com/pub/player/hikaru/games/2026/12'),
        ),
        isTrue,
      );
      expect(
        OnlineImportService.isTrustedChessComArchiveUri(
          Uri.parse('https://API.CHESS.COM/pub/player/magnuscarlsen/games/2026/01'),
        ),
        isTrue,
      );
    });

    test('rejects non-HTTPS, null, spoofed, and third-party archive URLs', () {
      expect(OnlineImportService.isTrustedChessComArchiveUri(null), isFalse);
      expect(
        OnlineImportService.isTrustedChessComArchiveUri(
          Uri.parse('http://api.chess.com/pub/player/hikaru/games/2026/12'),
        ),
        isFalse,
      );
      expect(
        OnlineImportService.isTrustedChessComArchiveUri(
          Uri.parse('https://api.chess.com.evil.example/pub/games'),
        ),
        isFalse,
      );
      expect(
        OnlineImportService.isTrustedChessComArchiveUri(
          Uri.parse('https://evil.example/api.chess.com'),
        ),
        isFalse,
      );
      expect(
        OnlineImportService.isTrustedChessComArchiveUri(
          Uri.parse('https://chess.com/pub/games'),
        ),
        isFalse,
      );
      expect(
        OnlineImportService.isTrustedChessComArchiveUri(
          Uri.parse('javascript:alert(1)'),
        ),
        isFalse,
      );
    });
  });

  group('P2.1 Key-moment Arabic BiDi isolation', () {
    test('isolates SAN tokens with LRI/PDI markers inside Arabic subtitles', () {
      final dummyMove = Move.parse('e2e4')!;
      final moves = <AnalyzedMove>[
        AnalyzedMove(
          ply: 11,
          san: 'Bxf7+',
          uci: 'c4f7',
          move: dummyMove,
          fenBefore: kInitialFEN,
          fenAfter: kInitialFEN,
          moverSide: Side.white,
          evalBefore: const EngineEvaluation(centipawns: 20),
          evalAfter: const EngineEvaluation(centipawns: 450),
          bestMoveUci: 'c4f7',
          classification: MoveClassification.brilliant,
          centipawnLoss: 0,
          isOnlyMove: true,
        ),
        AnalyzedMove(
          ply: 12,
          san: 'Kxf7',
          uci: 'e8f7',
          move: dummyMove,
          fenBefore: kInitialFEN,
          fenAfter: kInitialFEN,
          moverSide: Side.black,
          evalBefore: const EngineEvaluation(centipawns: 450),
          evalAfter: const EngineEvaluation(centipawns: -120),
          bestMoveUci: 'e8f8',
          classification: MoveClassification.blunder,
          centipawnLoss: 300,
        ),
        AnalyzedMove(
          ply: 13,
          san: 'Nd5#',
          uci: 'c3d5',
          move: dummyMove,
          fenBefore: kInitialFEN,
          fenAfter: kInitialFEN,
          moverSide: Side.white,
          evalBefore: const EngineEvaluation(centipawns: 450),
          evalAfter: const EngineEvaluation(mateIn: 0),
          bestMoveUci: 'c3d5',
          classification: MoveClassification.best,
          centipawnLoss: 0,
        ),
      ];

      final highlights = GameReviewService.extractHighlights(moves);
      expect(highlights.length, 3);
      for (final h in highlights) {
        expect(
          h.subtitleAr,
          contains('\u2066${h.san}\u2069'),
          reason: 'Expected Arabic subtitle for ${h.san} to isolate SAN with LRI/PDI.',
        );
      }
    });
  });
}
