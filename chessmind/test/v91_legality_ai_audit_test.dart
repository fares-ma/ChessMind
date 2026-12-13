import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/features/boss_battles/boss_catalog.dart';
import 'package:chessmind/features/boss_battles/engine/boss_engine_dart.dart';
import 'package:chessmind/features/boss_battles/engine/boss_models.dart';
import 'package:chessmind/features/openings/training/position_deck.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/review_confidence.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Heroic Defender Catalog & Legality Fixes', () {
    test('all 5 stages use heroic defender titles distinct from enemy armies', () {
      for (final stage in BossCatalog.stages) {
        expect(stage.nameEn.toLowerCase(), isNot(contains('locust')));
        expect(stage.nameEn.toLowerCase(), isNot(contains('juggernaut')));
        expect(stage.nameEn, isNot(equals(stage.enemyArmyEn)));
      }
    });

    test('Spellbound abduction cannot leave Black King in check', () {
      final board = List<BossSlot?>.filled(64, null);
      board[4] = const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
      board[11] = const BossSlot(
        side: BossSide.white,
        kind: BossPieceKind.alienUfo,
      );
      // White Rook on d1 (3) attacks along the d-file; Black Queen on d6 (43)
      // has cowTurns == 1 right in front of Black King on d8 (59).
      board[3] = const BossSlot(side: BossSide.white, kind: BossPieceKind.rook);
      board[43] = const BossSlot(
        side: BossSide.black,
        kind: BossPieceKind.cow,
        cowTurns: 1,
      );
      board[59] = const BossSlot(side: BossSide.black, kind: BossPieceKind.king);
      board[56] = const BossSlot(side: BossSide.black, kind: BossPieceKind.pawn);

      final st = BossState(
        stage: BossStageId.alienUfo,
        difficulty: BossDifficulty.medium,
        turn: BossSide.black,
        turnNumber: 4,
        whiteKills: 0,
        queenLeapCd: 0,
        hiveMarchCd: 0,
        arcaneEnergy: 0,
        arcaneShieldHp: 0,
        mothershipUsed: false,
        wallRank: -1,
        wallHp: 0,
        wallT5Applied: false,
        specialCd: 0,
        mutateCharges: 0,
        seed: 7,
        blackCastling: 0,
        outcome: BossOutcome.ongoing,
        outcomeReason: '',
        board: board,
        historyHashes: const ['seed'],
      );

      // Moving the a8 pawn (56->48) leaves Black King on d8 exposed when cowTurns ticks to 0!
      final pawnPush = BossEngineDart.applyAction(
        st,
        const BossAction(from: 56, to: 48),
      );
      expect(
        pawnPush,
        isNull,
        reason: 'Abducted Cow vanishing must not leave Black King in check',
      );
    });

    test('Boss ability removing h8/a8 Rook clears blackCastling rights', () {
      final init = BossEngineDart.initStage(
        BossStageId.alienUfo,
        BossDifficulty.medium,
      ).state;
      final board = List<BossSlot?>.from(init.board);
      // Put Shepherd on h4 (31) aiming straight at Black Rook on h8 (63), clear h2..h7.
      board[15] = null;
      board[55] = null;
      board[31] = const BossSlot(
        side: BossSide.white,
        kind: BossPieceKind.alienUfo,
      );
      final st = init.copyWith(board: board, blackCastling: 3);
      final res = BossEngineDart.applyAction(
        st,
        const BossAction(
          kind: BossActionKind.tractorBeam,
          from: 31,
          to: 63,
        ),
      );
      expect(res, isNotNull);
      expect(res!.state.blackCastling & 1, 0);
      expect(res.state.blackCastling & 2, 2);
    });

    test('Medium Boss quiescence refuses to blunder Queen for defended Knight', () {
      final board = List<BossSlot?>.filled(64, null);
      board[4] = const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
      board[3] = const BossSlot(
        side: BossSide.white,
        kind: BossPieceKind.rook,
      ); // Rd1 defends d3 (19)
      board[19] = const BossSlot(
        side: BossSide.white,
        kind: BossPieceKind.knight,
      ); // Nd3 defended by Rd1 (Qd6xd3 loses Queen for Knight!)
      board[60] = const BossSlot(side: BossSide.black, kind: BossPieceKind.king);
      board[43] = const BossSlot(
        side: BossSide.black,
        kind: BossPieceKind.queen,
      );

      final st = BossState(
        stage: BossStageId.hexKing,
        difficulty: BossDifficulty.medium,
        turn: BossSide.black,
        turnNumber: 3,
        whiteKills: 0,
        queenLeapCd: 0,
        hiveMarchCd: 0,
        arcaneEnergy: 0,
        arcaneShieldHp: 0,
        mothershipUsed: false,
        wallRank: -1,
        wallHp: 0,
        wallT5Applied: false,
        specialCd: 0,
        mutateCharges: 0,
        seed: 1,
        blackCastling: 0,
        outcome: BossOutcome.ongoing,
        outcomeReason: '',
        board: board,
        historyHashes: const ['qtest'],
      );

      final picked = BossEngineDart.pickBestMove(
        st,
        BossDifficulty.medium,
        budgetMs: 200,
      );
      expect(picked, isNotNull);
      expect(picked!.chosenAction, isNot(const BossAction(from: 43, to: 19)));
    });
  });

  group('Engine, Confidence, Castling Display & Openings SM-2 Fixes', () {
    test('terminal checkmate/stalemate positions evaluate at depth 99', () async {
      final svc = StockfishEngineService();
      addTearDown(svc.dispose);

      // Fool's mate terminal FEN (Black won)
      const mateFen =
          'rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3';
      final mateEval = await svc.evaluate(mateFen);
      expect(mateEval.depth, 99);
      expect(mateEval.centipawns, -10000);

      // Stalemate FEN
      const staleFen = 'k7/2Q5/1K6/8/8/8/8/8 b - - 0 1';
      final staleEval = await svc.evaluate(staleFen);
      expect(staleEval.depth, 99);
      expect(staleEval.centipawns, 0);

      // ReviewConfidence must NOT mark a +12.0 -> Stalemate blunder as uncertain
      final verdict = ReviewConfidence.assess(
        classification: MoveClassification.blunder,
        cpLoss: 1200,
        winDropPct: 50.0,
        depth: staleEval.depth,
      );
      expect(verdict, VerdictConfidence.confident);
    });

    test('canonicalDisplayNormalMove maps castling e1h1 -> g1 landing square', () {
      final pos = Chess.fromSetup(
        Setup.parseFen('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1'),
      );
      final parsed = Move.parse('e1h1');
      final disp = canonicalDisplayNormalMove(pos, parsed)!;
      expect(disp.from, Square.e1);
      expect(disp.to, Square.g1);

      final after = pos.playUnchecked(parsed!);
      expect(landingSquareOf(after, parsed as NormalMove), Square.g1);
    });

    test('non-due Hint or Alternative keeps Mistake-pile card in mistake pile', () {
      final now = DateTime.utc(2026, 12, 13, 12, 0);
      final card = const PositionCard(
        fen4: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR',
        expectedUci: 'e7e5',
        lineIds: ['line1'],
      ).answer(PositionAnswer.mistake, now);

      expect(card.pile, FlashPile.mistake);
      final afterHintEarly = card.answer(
        PositionAnswer.hinted,
        now.add(const Duration(minutes: 1)),
      );
      expect(afterHintEarly.pile, FlashPile.mistake);
    });
  });
}
