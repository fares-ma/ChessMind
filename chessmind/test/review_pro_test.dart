import 'dart:convert';

import 'package:chessmind/core/audio/voice_coach_service.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/move_explainer_service.dart';
import 'package:chessmind/features/review/online_import_service.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

AnalyzedMove _buildAnalyzedMove({
  required int ply,
  required String fenBefore,
  required String uci,
  required EngineEvaluation evalBefore,
  required EngineEvaluation evalAfter,
  required String? bestMoveUci,
  required int centipawnLoss,
  required MoveClassification classification,
}) {
  final Position posBefore = Chess.fromSetup(Setup.parseFen(fenBefore));
  final parsed = Move.parse(uci)!;
  final norm = parsed is NormalMove ? posBefore.normalizeMove(parsed) : parsed;
  expect(posBefore.isLegal(norm), isTrue, reason: 'Move $uci must be legal in $fenBefore');
  final (nextPos, san) = posBefore.makeSan(norm);

  return AnalyzedMove(
    ply: ply,
    san: san,
    uci: norm.uci,
    move: norm,
    fenBefore: posBefore.fen,
    fenAfter: nextPos.fen,
    moverSide: posBefore.turn,
    evalBefore: evalBefore,
    evalAfter: evalAfter,
    bestMoveUci: bestMoveUci,
    centipawnLoss: centipawnLoss,
    classification: classification,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MoveExplainerService', () {
    test('explains book move with opening name in Arabic and English', () {
      final move = _buildAnalyzedMove(
        ply: 5,
        fenBefore: 'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3',
        uci: 'f1c4',
        evalBefore: const EngineEvaluation(centipawns: 30, bestMoveUci: 'f1c4'),
        evalAfter: const EngineEvaluation(centipawns: 28),
        bestMoveUci: 'f1c4',
        centipawnLoss: 2,
        classification: MoveClassification.book,
      );

      final ar = MoveExplainerService.explain(
        move,
        isArabic: true,
        openingName: 'Italian Game',
      );
      final en = MoveExplainerService.explain(
        move,
        isArabic: false,
        openingName: 'Italian Game',
      );

      expect(ar, contains('Italian Game'));
      expect(ar, contains('Bc4'));
      expect(en, contains('Italian Game'));
      expect(en, contains('Bc4'));
    });

    test('explains brilliant checkmate move in Arabic and English', () {
      // Back-rank checkmate: White Rd1 -> d8#
      const fenBefore = '6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1';
      final move = _buildAnalyzedMove(
        ply: 33,
        fenBefore: fenBefore,
        uci: 'd1d8',
        evalBefore: const EngineEvaluation(mateIn: 1, bestMoveUci: 'd1d8'),
        evalAfter: const EngineEvaluation(mateIn: 0),
        bestMoveUci: 'd1d8',
        centipawnLoss: 0,
        classification: MoveClassification.brilliant,
      );

      final Position after = Chess.fromSetup(Setup.parseFen(move.fenAfter));
      expect(after.isCheckmate, isTrue);

      final ar = MoveExplainerService.explain(move, isArabic: true);
      final en = MoveExplainerService.explain(move, isArabic: false);

      expect(ar, contains('كش مات'));
      expect(ar, contains('Rd8#'));
      expect(en.toLowerCase(), contains('checkmate'));
      expect(en, contains('Rd8#'));
    });

    test('explains blunder with missed forced checkmate and exact best SAN', () {
      // White can play Rd1d8# (mate in 1), but plays Kg1h1 instead.
      const fenBefore = '6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1';
      final move = _buildAnalyzedMove(
        ply: 33,
        fenBefore: fenBefore,
        uci: 'g1h1',
        evalBefore: const EngineEvaluation(mateIn: 1, bestMoveUci: 'd1d8'),
        evalAfter: const EngineEvaluation(centipawns: 120),
        bestMoveUci: 'd1d8',
        centipawnLoss: 900,
        classification: MoveClassification.blunder,
      );

      final ar = MoveExplainerService.explain(move, isArabic: true);
      final en = MoveExplainerService.explain(move, isArabic: false);

      expect(ar, contains('مات'));
      expect(ar, contains('Rd8#'));
      expect(en.toLowerCase(), contains('checkmate'));
      expect(en, contains('Rd8#'));
    });

    test('explains blunder leaving a valuable piece hanging with best SAN', () {
      // After 1. e4 e5 2. Nc3 g6, White plays Qd1-h5?? where g6 pawn attacks h5.
      const fenBefore = 'rnbqkbnr/pppp1p1p/6p1/4p3/4P3/2N5/PPPP1PPP/R1BQKBNR w KQkq - 0 3';
      final move = _buildAnalyzedMove(
        ply: 5,
        fenBefore: fenBefore,
        uci: 'd1h5',
        evalBefore: const EngineEvaluation(centipawns: 40, bestMoveUci: 'f1c4'),
        evalAfter: const EngineEvaluation(centipawns: -850),
        bestMoveUci: 'f1c4',
        centipawnLoss: 890,
        classification: MoveClassification.blunder,
      );

      final ar = MoveExplainerService.explain(move, isArabic: true);
      final en = MoveExplainerService.explain(move, isArabic: false);

      expect(ar, contains('الوزير'));
      expect(ar, contains('h5'));
      expect(ar, contains('Bc4'));
      expect(en, contains('queen'));
      expect(en, contains('h5'));
      expect(en, contains('Bc4'));
    });

    test('detects knight double attack / fork on >= 2 enemy non-king pieces', () {
      // White Knight on b5 moves to c7, forking Black Rook on a8 and Black Queen on d5? Wait: c7 attacks a8, a6, b5, d5, e6, e8!
      // Let's place Black King on g8, Black Rook on a8, Black Queen on d5. Nb5 -> Nc7!
      const fenBefore = 'r5k1/5ppp/8/1N1q4/8/8/5PPP/4R1K1 w - - 0 1';
      final move = _buildAnalyzedMove(
        ply: 25,
        fenBefore: fenBefore,
        uci: 'b5c7',
        evalBefore: const EngineEvaluation(centipawns: 400, bestMoveUci: 'b5c7'),
        evalAfter: const EngineEvaluation(centipawns: 420),
        bestMoveUci: 'b5c7',
        centipawnLoss: 0,
        classification: MoveClassification.best,
      );

      final ar = MoveExplainerService.explain(move, isArabic: true);
      final en = MoveExplainerService.explain(move, isArabic: false);

      expect(ar, contains('شوكة'));
      expect(en.toLowerCase(), contains('fork'));
    });

    test('produces non-empty Arabic and English explanations for all 7 classifications', () {
      const fenBefore = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
      for (final cls in MoveClassification.values) {
        final move = _buildAnalyzedMove(
          ply: 10,
          fenBefore: fenBefore,
          uci: 'e7e5',
          evalBefore: const EngineEvaluation(centipawns: 20, bestMoveUci: 'c7c5'),
          evalAfter: const EngineEvaluation(centipawns: 25),
          bestMoveUci: 'c7c5',
          centipawnLoss: 20,
          classification: cls,
        );
        final ar = MoveExplainerService.explain(move, isArabic: true);
        final en = MoveExplainerService.explain(move, isArabic: false);
        expect(ar.trim(), isNotEmpty, reason: 'Arabic failed for $cls');
        expect(en.trim(), isNotEmpty, reason: 'English failed for $cls');
      }
    });
  });

  group('OnlineImportService parsers', () {
    test('parseLichessNdjson parses multi-game NDJSON payload', () {
      final game1 = jsonEncode({
        'id': 'abc12345',
        'speed': 'rapid',
        'createdAt': 1700000000000,
        'winner': 'white',
        'players': {
          'white': {
            'user': {'name': 'KasparovFan'},
            'rating': 1850,
          },
          'black': {
            'user': {'name': 'TalEnjoyer'},
            'rating': 1820,
          },
        },
        'opening': {'eco': 'C50', 'name': 'Italian Game'},
        'moves': 'e4 e5 Nf3 Nc6 Bc4 Bc5',
        'pgn': '[Event "Rated Rapid game"]\n[White "KasparovFan"]\n[Black "TalEnjoyer"]\n[Result "1-0"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 1-0',
      });

      final game2 = jsonEncode({
        'id': 'xyz98765',
        'speed': 'blitz',
        'createdAt': 1700005000000,
        'status': 'draw',
        'players': {
          'white': {
            'user': {'name': 'PlayerA'},
            'rating': 1500,
          },
          'black': {
            'user': {'name': 'PlayerB'},
            'rating': 1510,
          },
        },
        'pgn': '[White "PlayerA"]\n[Black "PlayerB"]\n[Result "1/2-1/2"]\n\n1. d4 d5 2. c4 e6 1/2-1/2',
      });

      final ndjson = '$game1\n\nnot-valid-json\n$game2\n';
      final parsed = OnlineImportService.parseLichessNdjson(ndjson);

      expect(parsed.length, 2);
      expect(parsed[0].id, 'abc12345');
      expect(parsed[0].source, 'lichess');
      expect(parsed[0].white, 'KasparovFan');
      expect(parsed[0].black, 'TalEnjoyer');
      expect(parsed[0].whiteRating, 1850);
      expect(parsed[0].blackRating, 1820);
      expect(parsed[0].result, '1-0');
      expect(parsed[0].timeClass, 'rapid');
      expect(parsed[0].openingName, 'Italian Game');
      expect(parsed[0].moveCount, 3);

      expect(parsed[1].id, 'xyz98765');
      expect(parsed[1].result, '1/2-1/2');
      expect(parsed[1].timeClass, 'blitz');
      expect(parsed[1].moveCount, 2);
    });

    test('parseChessComArchiveJson parses newest-first and respects maxGames', () {
      final payload = jsonEncode({
        'games': [
          {
            'url': 'https://www.chess.com/game/live/1001',
            'time_class': 'bullet',
            'end_time': 1700000100,
            'white': {'username': 'OldWhite', 'rating': 1200, 'result': 'win'},
            'black': {'username': 'OldBlack', 'rating': 1190, 'result': 'resigned'},
            'pgn': '[White "OldWhite"]\n[Black "OldBlack"]\n[Result "1-0"]\n\n1. e4 e5 1-0',
          },
          {
            'url': 'https://www.chess.com/game/live/1002',
            'time_class': 'rapid',
            'end_time': 1700000200,
            'white': {'username': 'MidWhite', 'rating': 1450, 'result': 'agreed'},
            'black': {'username': 'MidBlack', 'rating': 1460, 'result': 'agreed'},
            'pgn': '[White "MidWhite"]\n[Black "MidBlack"]\n[ECOUrl "https://www.chess.com/openings/Sicilian-Defense"]\n[Result "1/2-1/2"]\n\n1. e4 c5 2. Nf3 d6 1/2-1/2',
          },
          {
            'url': 'https://www.chess.com/game/live/1003',
            'time_class': 'blitz',
            'end_time': 1700000300,
            'white': {'username': 'NewWhite', 'rating': 1700, 'result': 'checkmated'},
            'black': {'username': 'NewBlack', 'rating': 1725, 'result': 'win'},
            'pgn': '[White "NewWhite"]\n[Black "NewBlack"]\n[Opening "French Defense"]\n[Result "0-1"]\n\n1. e4 e6 2. d4 d5 3. Nc3 Bb4 0-1',
          },
        ],
      });

      final parsed = OnlineImportService.parseChessComArchiveJson(
        payload,
        maxGames: 2,
      );

      expect(parsed.length, 2);
      // Newest first!
      expect(parsed[0].id, '1003');
      expect(parsed[0].source, 'chess.com');
      expect(parsed[0].white, 'NewWhite');
      expect(parsed[0].black, 'NewBlack');
      expect(parsed[0].whiteRating, 1700);
      expect(parsed[0].blackRating, 1725);
      expect(parsed[0].result, '0-1');
      expect(parsed[0].timeClass, 'blitz');
      expect(parsed[0].openingName, 'French Defense');
      expect(parsed[0].moveCount, 3);

      expect(parsed[1].id, '1002');
      expect(parsed[1].result, '1/2-1/2');
      expect(parsed[1].openingName, 'Sicilian Defense');
      expect(parsed[1].moveCount, 2);
    });
  });

  group('VoiceCoachService headless resilience', () {
    test('handles MissingPluginException gracefully without throwing', () async {
      final voice = VoiceCoachService();
      expect(await voice.isAvailable(), isFalse);
      expect(await voice.speak('Good move', isArabic: false), isFalse);
      await voice.stop();
    });
  });

  group('Brilliant requires a material sacrifice', () {
    Position pos(String fen) => Chess.fromSetup(Setup.parseFen(fen));

    test('queen left en prise to a pawn is a sacrifice', () {
      final p = pos('4k3/8/8/3p4/8/8/8/3QK3 w - - 0 1');
      expect(
        GameReviewService.isMaterialSacrifice(p, Move.parse('d1c4')!),
        isTrue,
      );
    });

    test('an even recapture is not a sacrifice', () {
      final p = pos('3rk3/8/8/3r4/8/8/3R4/4K3 w - - 0 1');
      expect(
        GameReviewService.isMaterialSacrifice(p, Move.parse('d2d5')!),
        isFalse,
      );
    });

    test('pawn moves and safe moves are never sacrifices', () {
      expect(
        GameReviewService.isMaterialSacrifice(
          Chess.initial,
          Move.parse('c2c3')!,
        ),
        isFalse,
      );
      expect(
        GameReviewService.isMaterialSacrifice(
          Chess.initial,
          Move.parse('g1f3')!,
        ),
        isFalse,
      );
    });

    test('classify gives brilliant only with isSacrifice', () {
      MoveClassification run(bool sac) => GameReviewService.classify(
            ply: 20,
            centipawnLoss: 0,
            isBestMove: true,
            gaveMate: false,
            winDrop: 0,
            secondBestGapCp: 400,
            isSacrifice: sac,
          );
      expect(run(false), MoveClassification.great);
      expect(run(true), MoveClassification.brilliant);
    });
  });
}
