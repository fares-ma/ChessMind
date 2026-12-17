import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/shell_transitions.dart';
import 'package:chessmind/features/boss_battles/boss_catalog.dart';
import 'package:chessmind/features/boss_battles/boss_controller.dart';
import 'package:chessmind/features/boss_battles/engine/boss_engine_dart.dart';
import 'package:chessmind/features/boss_battles/engine/boss_models.dart';
import 'package:chessmind/features/boss_battles/screens/boss_battle_screen.dart';
import 'package:chessmind/features/boss_battles/screens/boss_map_screen.dart';
import 'package:chessmind/features/boss_battles/widgets/boss_board_widget.dart';
import 'package:chessmind/features/boss_battles/widgets/boss_briefing_sheet.dart';
import 'package:chessmind/features/boss_battles/widgets/boss_summary_dialog.dart';
import 'package:chessmind/features/profile/profile_screen.dart';
import 'package:chessmind/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Boss Battles Engine & Golden Parity', () {
    test('passes all shared Golden Parity vectors', () {
      final file = File('../shared/boss_battles/parity_vectors.json');
      expect(file.existsSync(), isTrue);
      final jsonMap =
          jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final vectors = jsonMap['vectors'] as List<dynamic>;
      expect(vectors.length, greaterThanOrEqualTo(33));

      for (final rawVec in vectors) {
        final vec = rawVec as Map<String, dynamic>;
        final id = vec['id'] as String;
        final state = BossState.fromJson(vec['state'] as Map<String, dynamic>);
        final action =
            BossAction.fromJson(vec['action'] as Map<String, dynamic>);
        final expectMap = vec['expect'] as Map<String, dynamic>;

        final res = BossEngineDart.applyAction(state, action);
        expect(
          res != null,
          expectMap['legal'] as bool,
          reason: 'Vector $id legality mismatch',
        );
        if (res == null) continue;

        final next = res.state;
        if (expectMap.containsKey('outcome')) {
          expect(next.outcome.wire, expectMap['outcome'], reason: id);
        }
        if (expectMap.containsKey('queen_leap_cd')) {
          expect(next.queenLeapCd, expectMap['queen_leap_cd'], reason: id);
        }
        if (expectMap.containsKey('hive_march_cd')) {
          expect(next.hiveMarchCd, expectMap['hive_march_cd'], reason: id);
        }
        if (expectMap.containsKey('white_kills')) {
          expect(next.whiteKills, expectMap['white_kills'], reason: id);
        }
        if (expectMap.containsKey('alien_count')) {
          expect(next.alienCount, expectMap['alien_count'], reason: id);
        }
        if (expectMap.containsKey('piece_at_to')) {
          expect(
            next.board[action.to]?.kind.wire,
            expectMap['piece_at_to'],
            reason: id,
          );
        }
        for (final entry in expectMap.entries) {
          final k = entry.key;
          if (k.startsWith('piece_at_') && k != 'piece_at_to') {
            final sq = int.parse(k.substring('piece_at_'.length));
            expect(next.board[sq]?.kind.wire, entry.value, reason: '$id $k');
          } else if (k.startsWith('empty_at_') && entry.value == true) {
            final sq = int.parse(k.substring('empty_at_'.length));
            expect(next.board[sq], isNull, reason: '$id $k');
          } else if (k.startsWith('shield_at_')) {
            final sq = int.parse(k.substring('shield_at_'.length));
            expect(next.board[sq]?.shieldHp, entry.value, reason: '$id $k');
          } else if (k.startsWith('diag_at_')) {
            final sq = int.parse(k.substring('diag_at_'.length));
            expect(next.board[sq]?.diagAttack, entry.value, reason: '$id $k');
          }
        }
        if (expectMap.containsKey('wall_rank')) {
          expect(next.wallRank, expectMap['wall_rank'], reason: id);
        }
        if (expectMap.containsKey('wall_hp')) {
          expect(next.wallHp, expectMap['wall_hp'], reason: id);
        }
        if (expectMap.containsKey('wall_t5_applied')) {
          expect(next.wallT5Applied, expectMap['wall_t5_applied'], reason: id);
        }
        if (expectMap.containsKey('special_cd')) {
          expect(next.specialCd, expectMap['special_cd'], reason: id);
        }
        if (expectMap.containsKey('mutate_charges')) {
          expect(next.mutateCharges, expectMap['mutate_charges'], reason: id);
        }
        if (expectMap.containsKey('arcane_energy')) {
          expect(next.arcaneEnergy, expectMap['arcane_energy'], reason: id);
        }
        if (expectMap.containsKey('arcane_shield_hp')) {
          expect(next.arcaneShieldHp, expectMap['arcane_shield_hp'], reason: id);
        }
        if (expectMap.containsKey('mothership_used')) {
          expect(next.mothershipUsed, expectMap['mothership_used'], reason: id);
        }
        if (expectMap['frozen_at_36'] != null) {
          expect(next.board[36]?.frozenTurns, expectMap['frozen_at_36'], reason: id);
        }
        if (expectMap['cow_turns_at_59'] != null) {
          expect(next.board[59]?.cowTurns, expectMap['cow_turns_at_59'], reason: id);
        }
        if (expectMap.containsKey('event_types')) {
          final actualTypes = res.events.map((e) => e.type).toSet();
          for (final expectedType in expectMap['event_types'] as List<dynamic>) {
            expect(
              actualTypes.contains(expectedType),
              isTrue,
              reason: '$id missing event $expectedType (got $actualTypes)',
            );
          }
        }
        if (expectMap.containsKey('summoned_kind')) {
          final summon =
              res.events.firstWhere((e) => e.type == 'hex_summon');
          expect(summon.kind?.wire, expectMap['summoned_kind'], reason: id);
        }
      }
    });

    test('Hex King enforces No Turn-1 Mate and Stalemate warning flag', () {
      final board = List<BossSlot?>.filled(64, null);
      // Black king at a8(56); White King at h1(7); White HexRook at b1(1) guards b8(57) & b7(49).
      // White HexKing at c5(34) moving to c7(50) covers a7(48) without checking a8(56) -> STALEMATE!
      board[7] = const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
      board[56] = const BossSlot(side: BossSide.black, kind: BossPieceKind.king);
      board[34] =
          const BossSlot(side: BossSide.white, kind: BossPieceKind.hexKing);
      board[1] =
          const BossSlot(side: BossSide.white, kind: BossPieceKind.hexRook);

      final stalemateSetup = BossState(
        stage: BossStageId.hexKing,
        difficulty: BossDifficulty.easy,
        turn: BossSide.white,
        turnNumber: 4,
        whiteKills: 9,
        queenLeapCd: 1,
        hiveMarchCd: 0,
        blackCastling: 0,
        outcome: BossOutcome.ongoing,
        outcomeReason: '',
        board: board,
        historyHashes: const [],
      );
      final legal = BossEngineDart.legalActionsDetailed(stalemateSetup);
      expect(
        legal.any((a) => a.action.from == 34 && a.action.to == 50 && a.causesStalemate),
        isTrue,
      );

      // No Turn-1 Mate: HexQueen at c1(2) -> a6(40) would mate a8, so Turn 1 must forbid it
      final mateBoard = List<BossSlot?>.filled(64, null);
      mateBoard[7] = const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
      mateBoard[56] = const BossSlot(side: BossSide.black, kind: BossPieceKind.king);
      mateBoard[4] = const BossSlot(side: BossSide.white, kind: BossPieceKind.hexKing);
      mateBoard[1] = const BossSlot(side: BossSide.white, kind: BossPieceKind.hexRook);
      mateBoard[2] = const BossSlot(side: BossSide.white, kind: BossPieceKind.hexQueen);

      final turn1Setup = stalemateSetup.copyWith(turnNumber: 1, board: mateBoard);
      final turn1Legal = BossEngineDart.legalActionsFast(turn1Setup);
      for (final act in turn1Legal) {
        final r = BossEngineDart.applyAction(turn1Setup, act)!;
        expect(r.state.outcome == BossOutcome.whiteWin, isFalse);
      }
    });

    test('Alien Pawn disables En Passant', () {
      final board = List<BossSlot?>.filled(64, null);
      board[4] = const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
      board[36] =
          const BossSlot(side: BossSide.white, kind: BossPieceKind.alienPawn); // e5
      board[35] =
          const BossSlot(side: BossSide.black, kind: BossPieceKind.pawn); // d5
      board[60] = const BossSlot(side: BossSide.black, kind: BossPieceKind.king);

      final s = BossState(
        stage: BossStageId.alienPawn,
        difficulty: BossDifficulty.easy,
        turn: BossSide.white,
        turnNumber: 3,
        whiteKills: 0,
        queenLeapCd: 0,
        hiveMarchCd: 0,
        blackCastling: 0,
        outcome: BossOutcome.ongoing,
        outcomeReason: '',
        board: board,
        historyHashes: const [],
      );
      final legal = BossEngineDart.legalActionsFast(s);
      // d6(43) must NOT be legal as an En Passant capture
      expect(legal.any((a) => a.from == 36 && a.to == 43), isFalse);
    });

    test('AI picks legal Black moves across all 5 stages and 3 tiers within 250ms budget', () {
      for (final stage in BossStageId.values) {
        for (final diff in BossDifficulty.values) {
          final init = BossEngineDart.initStage(stage, diff);
          final whiteAct = init.legalActions.first.action;
          final afterWhite = BossEngineDart.applyAction(init.state, whiteAct)!;
          final sw = Stopwatch()..start();
          final botRes = BossEngineDart.pickBestMove(
            afterWhite.state,
            diff,
            budgetMs: 160,
          );
          sw.stop();
          expect(botRes, isNotNull, reason: '${stage.wire}/${diff.wire}');
          expect(botRes!.chosenAction, isNotNull);
          expect(botRes.state.turn, BossSide.white);
          expect(
            sw.elapsedMilliseconds,
            lessThanOrEqualTo(250),
            reason: '${stage.wire}/${diff.wire} exceeded budget (${sw.elapsedMilliseconds}ms)',
          );
        }
      }
    });

    test('The Wall: Black Knights jump Wall, Rooks blocked, Retreat blocks on White King, T15 shield bounce', () {
      final board = List<BossSlot?>.filled(64, null);
      board[4] = const BossSlot(side: BossSide.white, kind: BossPieceKind.king); // e1
      for (var f = 0; f < 8; f++) {
        board[8 + f] =
            const BossSlot(side: BossSide.white, kind: BossPieceKind.wallSegment); // rank 2
      }
      board[17] = const BossSlot(side: BossSide.black, kind: BossPieceKind.knight); // b3
      board[20] = const BossSlot(side: BossSide.black, kind: BossPieceKind.rook); // e3
      board[27] = const BossSlot(
        side: BossSide.white,
        kind: BossPieceKind.spearKnight,
        shieldHp: 1,
        diagAttack: true,
      ); // d4
      board[36] = const BossSlot(side: BossSide.black, kind: BossPieceKind.pawn); // e5
      board[60] = const BossSlot(side: BossSide.black, kind: BossPieceKind.king); // e8

      final blackTurn = BossState(
        stage: BossStageId.theWall,
        difficulty: BossDifficulty.hard,
        turn: BossSide.black,
        turnNumber: 15,
        whiteKills: 0,
        queenLeapCd: 0,
        hiveMarchCd: 0,
        wallRank: 1,
        wallHp: 5,
        wallT5Applied: true,
        blackCastling: 0,
        outcome: BossOutcome.ongoing,
        outcomeReason: '',
        board: board,
        historyHashes: const [],
      );

      final blackLegal = BossEngineDart.legalActionsFast(blackTurn);
      // Black Knight at b3(17) CAN jump over Rank-2 Wall to a1(0) or c1(2)!
      expect(blackLegal.any((a) => a.from == 17 && a.to == 2), isTrue);
      // Black Rook at e3(20) CANNOT slide through Wall to e1(4)
      expect(blackLegal.any((a) => a.from == 20 && a.to == 4), isFalse);

      // Black Rook captures Spear Knight on d4(27) -> bounces due to 1-HP shield
      final shieldHit = BossEngineDart.applyAction(
        blackTurn,
        const BossAction(from: 20, to: 27),
      );
      expect(shieldHit, isNull); // e3->d4 isn't orthogonal; move Pawn or test rook on d5
      // Black Queen/Pawn? e5(36) pawn cannot capture d4(27) backwards... Wait black pawn at e5 captures d4(27) diagonally downward!
      final pawnHitShield = BossEngineDart.applyAction(
        blackTurn,
        const BossAction(from: 36, to: 27),
      );
      expect(pawnHitShield, isNotNull);
      expect(pawnHitShield!.state.board[27]?.kind, BossPieceKind.spearKnight);
      expect(pawnHitShield.state.board[27]?.shieldHp, 0);
      expect(pawnHitShield.state.board[36]?.kind, BossPieceKind.pawn);

      // White turn on Rank 2 (wallRank == 1) with White King on e1(4) CANNOT retreat into e1!
      final whiteTurn = blackTurn.copyWith(turn: BossSide.white);
      expect(
        BossEngineDart.applyAction(whiteTurn, const BossAction.wallRetreat()),
        isNull,
      );
      // T15 Spear Knight on d4(27) CAN capture diagonally forward onto e5(36)
      final whiteLegal = BossEngineDart.legalActionsFast(whiteTurn);
      expect(whiteLegal.any((a) => a.from == 27 && a.to == 36), isTrue);
    });

    test('Alchemist starts with 1 Shield and 5 Energy on all tiers; Gambit has e1 King + 2 HP Shield', () {
      for (final diff in BossDifficulty.values) {
        final alchemist =
            BossEngineDart.initialState(BossStageId.arcaneBoss, diff);
        expect(alchemist.arcaneShieldHp, 1);
        expect(alchemist.arcaneEnergy, 5);
      }
      final gambitInit =
          BossEngineDart.initStage(BossStageId.hexKing, BossDifficulty.medium);
      expect(gambitInit.state.board[4]?.kind, BossPieceKind.king);
      expect(gambitInit.state.board[12]?.kind, BossPieceKind.hexKing);
      expect(gambitInit.state.board[12]?.shieldHp, 2);
      // Gambit steps e2(12)->c4(26) then Queen Leaps onto defended black pawn on c7(50)!
      final step1 = BossEngineDart.applyAction(
        gambitInit.state,
        const BossAction(from: 12, to: 26),
      )!;
      final afterStep1 = step1.state.copyWith(turn: BossSide.white, turnNumber: 2);
      final legalT2 = BossEngineDart.legalActionsDetailed(afterStep1);
      expect(
        legalT2.any(
          (la) =>
              la.action.kind == BossActionKind.move &&
              la.action.from == 26 &&
              la.action.to == 50 &&
              la.action.isQueenLeap &&
              la.isCapture,
        ),
        isTrue,
      );
    });

    test('Gambit e2->e4, a6, Queen Leap e4xe7 is NOT instant checkmate and Black King Wall collapse clears castling', () {
      final init =
          BossEngineDart.initStage(BossStageId.hexKing, BossDifficulty.medium);
      final w1 = BossEngineDart.applyAction(
        init.state,
        const BossAction(from: 12, to: 28), // e2 -> e4
      )!;
      final b1 = BossEngineDart.applyAction(
        w1.state,
        const BossAction(from: 48, to: 40), // a7 -> a6
      )!;
      final w2 = BossEngineDart.applyAction(
        b1.state,
        const BossAction(from: 28, to: 52, isQueenLeap: true), // e4 x e7
      )!;
      expect(w2.state.outcome, BossOutcome.ongoing);
      expect(w2.legalActions, isNotEmpty);

      // Black Queen d8(59) captures shielded checking Gambit on e7(52): recoils with 1 HP!
      final b2 = BossEngineDart.applyAction(
        w2.state,
        const BossAction(from: 59, to: 52),
      )!;
      expect(b2.state.outcome, BossOutcome.ongoing);
      expect(b2.state.board[52], isNull);
      final gambitSq = b2.state.findKind(BossSide.white, BossPieceKind.hexKing)!;
      expect(b2.state.board[gambitSq]?.shieldHp, 1);
      expect(BossEngineDart.isInCheck(b2.state, BossSide.black), isFalse);

      // Black King capturing Wall last HP clears blackCastling
      final wallBoard = List<BossSlot?>.filled(64, null);
      wallBoard[4] = const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
      wallBoard[60] = const BossSlot(side: BossSide.black, kind: BossPieceKind.king);
      wallBoard[63] = const BossSlot(side: BossSide.black, kind: BossPieceKind.rook);
      for (var f = 0; f < 8; f++) {
        wallBoard[48 + f] =
            const BossSlot(side: BossSide.white, kind: BossPieceKind.wallSegment);
      }
      final wallState = BossState(
        stage: BossStageId.theWall,
        difficulty: BossDifficulty.hard,
        turn: BossSide.black,
        turnNumber: 6,
        whiteKills: 0,
        queenLeapCd: 0,
        hiveMarchCd: 0,
        wallRank: 6,
        wallHp: 1,
        wallT5Applied: true,
        blackCastling: 1,
        outcome: BossOutcome.ongoing,
        outcomeReason: '',
        board: wallBoard,
        historyHashes: const [],
      );
      final kHitsWall = BossEngineDart.applyAction(
        wallState,
        const BossAction(from: 60, to: 52),
      )!;
      expect(kHitsWall.state.wallHp, 0);
      expect(kHitsWall.state.wallRank, -1);
      expect(kHitsWall.state.blackCastling, 0);
    });

    test('Gambit: old forced mate (Leap e2xe7, Nxe7, Gxd7) no longer mates; summon guards the White king', () {
      final init =
          BossEngineDart.initStage(BossStageId.hexKing, BossDifficulty.hard);
      final w1 = BossEngineDart.applyAction(
        init.state,
        const BossAction(from: 12, to: 52, isQueenLeap: true), // e2 x e7+
      )!;
      expect(w1.state.outcome, BossOutcome.ongoing);
      final b1 = BossEngineDart.applyAction(
        w1.state,
        const BossAction(from: 62, to: 52), // Ng8xe7 bounces off the shield
      )!;
      final gambitSq =
          b1.state.findKind(BossSide.white, BossPieceKind.hexKing)!;
      final w2 = BossEngineDart.applyAction(
        b1.state,
        BossAction(from: gambitSq, to: 51), // G x d7 (2nd kill -> summon)
      )!;
      expect(w2.state.outcome, BossOutcome.ongoing);
      expect(w2.legalActions, isNotEmpty);
      final summon = w2.events.firstWhere((e) => e.type == 'hex_summon');
      final wk = w2.state.findKing(BossSide.white)!;
      final spawn = summon.squares.single;
      expect(
        math.max((spawn % 8 - wk % 8).abs(), (spawn ~/ 8 - wk ~/ 8).abs()),
        1,
        reason: 'summon must appear next to the White king',
      );
    });

    test('The Wall: Spear Knights cannot be summoned onto rank 8', () {
      final board = List<BossSlot?>.filled(64, null);
      board[4] = const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
      for (var f = 0; f < 8; f++) {
        board[48 + f] = const BossSlot(
          side: BossSide.white,
          kind: BossPieceKind.wallSegment,
        );
      }
      board[63] =
          const BossSlot(side: BossSide.black, kind: BossPieceKind.king);
      final s = BossState(
        stage: BossStageId.theWall,
        difficulty: BossDifficulty.easy,
        turn: BossSide.white,
        turnNumber: 9,
        whiteKills: 0,
        queenLeapCd: 0,
        hiveMarchCd: 0,
        wallRank: 6,
        wallHp: 4,
        wallT5Applied: true,
        blackCastling: 0,
        outcome: BossOutcome.ongoing,
        outcomeReason: '',
        board: board,
        historyHashes: const [],
      );
      expect(
        BossEngineDart.legalActionsFast(s)
            .any((a) => a.kind == BossActionKind.summonSpear),
        isFalse,
      );
      expect(
        BossEngineDart.applyAction(s, const BossAction.summonSpear(58)),
        isNull,
      );
    });

    test('bot RNG and seeded root choice match the shared Rust vectors', () {
      final jsonMap = jsonDecode(
        File('../shared/boss_battles/parity_vectors.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final rngVectors = jsonMap['bot_rng_vectors'] as List<dynamic>;
      expect(rngVectors, isNotEmpty);
      for (final raw in rngVectors) {
        final v = raw as Map<String, dynamic>;
        expect(
          BossEngineDart.botRng(v['seed'] as int, v['turn_number'] as int),
          v['value'],
          reason: '$v',
        );
      }
      for (final raw in jsonMap['root_choice_vectors'] as List<dynamic>) {
        final v = raw as Map<String, dynamic>;
        final scores = (v['scores'] as List<dynamic>).cast<int>();
        final scored = [
          for (var i = 0; i < scores.length; i++)
            (BossAction(from: i, to: i + 8), scores[i]),
        ];
        final picked = BossEngineDart.seededRootChoice(
          scored,
          BossDifficulty.fromWire(v['difficulty'] as String),
          v['rng'] as int,
        )!;
        expect(picked.$1.from, v['expect_index'], reason: '$v');
      }
    });

    test('Bot replies are reproducible per seed and vary between seeds', () {
      final init =
          BossEngineDart.initStage(BossStageId.hexKing, BossDifficulty.easy);
      final afterWhite = BossEngineDart.applyAction(
        init.state,
        init.legalActions.first.action,
      )!
          .state;
      final replies = <String>{};
      for (var seed = 1; seed <= 12; seed++) {
        final s = afterWhite.copyWith(seed: seed * 7919);
        final a = BossEngineDart.pickBestMove(s, BossDifficulty.easy)!;
        final b = BossEngineDart.pickBestMove(s, BossDifficulty.easy)!;
        if (a.depth == b.depth) {
          expect(b.chosenAction, a.chosenAction, reason: 'seed $seed');
        }
        expect(a.state.seed, s.seed, reason: 'seed survives the reply');
        replies.add('${a.chosenAction!.from}-${a.chosenAction!.to}');
      }
      expect(replies.length, greaterThan(1));
    });
  });

  group('UserStats Boss Progression & XP Economy (Q13)', () {
    test('awards +100/+200/+350 once per star, caps replays 3/day, unlocks next stage', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(userStatsProvider.notifier);

      // Easy win on hex_king -> +100 XP, unlocks alien_pawn
      final r1 = notifier.recordBossBattleResult(
        stageId: 'hex_king',
        difficulty: 'easy',
        won: true,
        turns: 22,
      );
      expect(r1.xpAwarded, 100);
      expect(r1.isNewStar, isTrue);
      expect(r1.unlockedNextStageId, 'alien_pawn');
      expect(container.read(userStatsProvider).isBossStageUnlocked('alien_pawn'), isTrue);
      expect(container.read(userStatsProvider).streakScore, greaterThanOrEqualTo(1));

      // Medium & Hard wins -> +200 and +350
      final r2 = notifier.recordBossBattleResult(
        stageId: 'hex_king',
        difficulty: 'medium',
        won: true,
        turns: 18,
      );
      final r3 = notifier.recordBossBattleResult(
        stageId: 'hex_king',
        difficulty: 'hard',
        won: true,
        turns: 15,
      );
      expect(r2.xpAwarded, 200);
      expect(r3.xpAwarded, 350);
      expect(container.read(userStatsProvider).totalBossStars, 3);

      // Replays capped at 3/day (+15 each, 4th gives 0)
      for (var i = 0; i < 3; i++) {
        final rep = notifier.recordBossBattleResult(
          stageId: 'hex_king',
          difficulty: 'easy',
          won: true,
          turns: 20,
        );
        expect(rep.xpAwarded, 15);
        expect(rep.isNewStar, isFalse);
      }
      final rep4 = notifier.recordBossBattleResult(
        stageId: 'hex_king',
        difficulty: 'easy',
        won: true,
        turns: 20,
      );
      expect(rep4.xpAwarded, 0);

      // Cloud sync payload + monotonic merge preserves best stars & lower bestTurns
      final payload = notifier.buildSyncStatePayload();
      expect(
        (payload['boss_progress'] as Map)['hex_king']['hard_won'],
        isTrue,
      );
      await notifier.applyMergedServerState({
        'xp': 700,
        'boss_progress': {
          'hex_king': {
            'unlocked': true,
            'easy_won': true,
            'medium_won': false,
            'hard_won': false,
            'best_turns': 11,
          },
          'arcane_boss': {
            'unlocked': true,
            'easy_won': true,
            'medium_won': false,
            'hard_won': false,
            'best_turns': 24,
          },
        },
      }, '2026-12-10T11:00:00Z');
      final synced = container.read(userStatsProvider);
      expect(synced.bossProgress['hex_king']?.hardWon, isTrue);
      expect(synced.bossProgress['hex_king']?.bestTurns, 11);
      expect(synced.bossProgress['arcane_boss']?.easyWon, isTrue);
      expect(synced.totalBossStars, 4);
    });
  });

  group('Boss Battles UI Widgets', () {
    testWidgets('BossMapScreen renders all 5 stages and star counter', (tester) async {
      SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(home: BossMapScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Boss Battles'), findsOneWidget);
      expect(find.text('0/15'), findsOneWidget);
      // Phase 2: stage cards are titled by the boss character (the champion
      // name moved to the subtitle).
      expect(find.text('1. Royal Gambit'), findsOneWidget);
      expect(find.text('2. Emerald Vanguard'), findsOneWidget);
    });

    testWidgets('BossBattleScreen enables Undo on Easy and hides it on Hard', (tester) async {
      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        'boss_briefing_seen_hex_king': true,
      });
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: BossBattleScreen(
              stageId: BossStageId.hexKing,
              difficulty: BossDifficulty.easy,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Queen Leap'), findsOneWidget);
      expect(find.byIcon(Icons.undo_rounded), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: BossBattleScreen(
              stageId: BossStageId.hexKing,
              difficulty: BossDifficulty.hard,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.undo_rounded), findsNothing);
    });

    testWidgets('Play tab exposes Boss Battles entry button', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({
        'settings_locale': 'ar',
        'settings_onboarding_done': true,
        'intro_seen_play_v1': true, // skip the one-time Play intro card
      });
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            chessEngineProvider.overrideWithValue(LocalDartEngineService()),
          ],
          child: const ChessMindApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final navBar = find.byType(FloatingGlassNavBar);
      await tester.tap(find.descendant(of: navBar, matching: find.text('العب')));
      await tester.pumpAndSettle();

      // Quiet mode switcher reaches King's Guard directly with star badge.
      expect(find.byKey(const ValueKey('play_mode_switcher')), findsOneWidget);
      expect(find.byIcon(Icons.shield_moon_rounded), findsOneWidget);
      expect(find.text('حراس الملك'), findsOneWidget);
      expect(find.text('0/15'), findsOneWidget);
    });

    testWidgets('BossBattleScreen renders Arcane Boss dock and ProfileScreen shows Boss Stars', (tester) async {
      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        'boss_briefing_seen_arcane_boss': true,
        'boss_briefing_seen_alien_ufo': true,
      });
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: BossBattleScreen(
              stageId: BossStageId.arcaneBoss,
              difficulty: BossDifficulty.easy,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Frost (5)'), findsOneWidget);
      expect(find.text('Blast (10)'), findsOneWidget);
      expect(find.text('Shield Active'), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: BossBattleScreen(
              stageId: BossStageId.alienUfo,
              difficulty: BossDifficulty.medium,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.radar_rounded), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Boss Stars: 0/15'), findsOneWidget);
    });

    testWidgets('The Wall renders unified barrier and controls on Phone & Tablet RTL', (tester) async {
      SharedPreferences.setMockInitialValues({
        'settings_locale': 'ar',
        'boss_briefing_seen_the_wall': true,
        'stats_boss_progress_json': jsonEncode({
          'hex_king': {'unlocked': true, 'easyWon': true, 'mediumWon': false, 'hardWon': false, 'bestTurns': 20},
          'alien_pawn': {'unlocked': true, 'easyWon': true, 'mediumWon': false, 'hardWon': false, 'bestTurns': 22},
          'arcane_boss': {'unlocked': true, 'easyWon': true, 'mediumWon': false, 'hardWon': false, 'bestTurns': 25},
          'alien_ufo': {'unlocked': true, 'easyWon': true, 'mediumWon': false, 'hardWon': false, 'bestTurns': 24},
          'the_wall': {'unlocked': true, 'easyWon': false, 'mediumWon': false, 'hardWon': false, 'bestTurns': 0},
        }),
      });
      final prefs = await SharedPreferences.getInstance();

      // Check BossMapScreen has all 5 stages unlocked/playable
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(home: BossMapScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('5. الجدار الحصين'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('5. الجدار الحصين'), findsOneWidget);
      expect(find.text('قريباً في المرحلة 3'), findsNothing);

      // Phone layout in Arabic RTL
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: BossBattleScreen(
                stageId: BossStageId.theWall,
                difficulty: BossDifficulty.medium,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('6 HP'), findsOneWidget);
      expect(find.byIcon(Icons.shield_rounded), findsOneWidget);
      expect(find.text('تقدّم'), findsOneWidget);
      expect(find.text('تراجع'), findsOneWidget);
      expect(find.text('استدعاء'), findsOneWidget);

      // 10-inch Tablet landscape layout in Arabic RTL
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(find.text('6 HP'), findsOneWidget);
      expect(find.byIcon(Icons.shield_rounded), findsOneWidget);
      expect(find.text('تقدّم'), findsOneWidget);
    });

    test('AlienPawn Rank-8 promotion spawns clone on Rank 7 instead of stuck on Rank 8', () {
      final board = List<BossSlot?>.filled(64, null);
      board[4] = const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
      board[48] =
          const BossSlot(side: BossSide.white, kind: BossPieceKind.alienPawn); // a7
      board[63] = const BossSlot(side: BossSide.black, kind: BossPieceKind.king);

      final s = BossState(
        stage: BossStageId.alienPawn,
        difficulty: BossDifficulty.medium,
        turn: BossSide.white,
        turnNumber: 6,
        whiteKills: 0,
        queenLeapCd: 0,
        hiveMarchCd: 0,
        blackCastling: 0,
        outcome: BossOutcome.ongoing,
        outcomeReason: '',
        board: board,
        historyHashes: const [],
      );
      final res = BossEngineDart.applyAction(
        s,
        const BossAction(
          from: 48,
          to: 56,
          promotion: BossPieceKind.alienBeast,
        ),
      )!;
      expect(res.state.board[56]?.kind, BossPieceKind.alienBeast);
      // Rank 8 b8(57) must NOT receive a stuck AlienPawn; clone should be on Rank 7 b7(49).
      expect(res.state.board[57], isNull);
      expect(res.state.board[49]?.kind, BossPieceKind.alienPawn);
    });

    test('AlienUfo Mothership Sacrifice never leaves Black King in check on White turn', () {
      final board = List<BossSlot?>.filled(64, null);
      board[0] = const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
      board[63] =
          const BossSlot(side: BossSide.white, kind: BossPieceKind.alienUfo);
      board[8] = const BossSlot(side: BossSide.black, kind: BossPieceKind.rook);
      board[1] = const BossSlot(side: BossSide.black, kind: BossPieceKind.queen);
      board[52] = const BossSlot(side: BossSide.black, kind: BossPieceKind.king); // e7 -> file 4, directly above e2(12)

      final s = BossState(
        stage: BossStageId.alienUfo,
        difficulty: BossDifficulty.hard,
        turn: BossSide.black,
        turnNumber: 7,
        whiteKills: 0,
        queenLeapCd: 0,
        hiveMarchCd: 0,
        mothershipUsed: false,
        blackCastling: 0,
        outcome: BossOutcome.ongoing,
        outcomeReason: '',
        board: board,
        historyHashes: const [],
      );
      // Queen moves b1(1) -> d1(3) (covered by rook on a2 or simple checkmate on a1).
      // Actually place Rook on b8(57) and move Queen b1(1)->b2(9) to mate a1(0).
      board[8] = null;
      board[1] = const BossSlot(side: BossSide.black, kind: BossPieceKind.queen);
      board[9] = const BossSlot(side: BossSide.black, kind: BossPieceKind.rook);
      board[26] = const BossSlot(side: BossSide.black, kind: BossPieceKind.bishop); // c4 guards b3/a2 -> let's play Rc2(10) no, play Qd1(3)?
      // Keep simple: setup White in checkmate by Qa2(8) guarded by bishop d5(35).
      board[9] = null;
      board[35] = const BossSlot(side: BossSide.black, kind: BossPieceKind.bishop);
      board[1] = const BossSlot(side: BossSide.black, kind: BossPieceKind.queen);
      final res = BossEngineDart.applyAction(s, const BossAction(from: 1, to: 8))!;
      expect(res.state.mothershipUsed, isTrue);
      expect(res.state.turn, BossSide.white);
      expect(BossEngineDart.isInCheck(res.state, BossSide.black), isFalse);
    });

    test('BossStageProgress.fromJson parses both camelCase and snake_case', () {
      final camel = BossStageProgress.fromJson({
        'unlocked': true,
        'easyWon': true,
        'mediumWon': false,
        'hardWon': true,
        'bestTurns': 17,
      });
      final snake = BossStageProgress.fromJson({
        'unlocked': true,
        'easy_won': true,
        'medium_won': false,
        'hard_won': true,
        'best_turns': 17,
      });
      expect(camel.easyWon && camel.hardWon && !camel.mediumWon, isTrue);
      expect(snake.easyWon && snake.hardWon && !snake.mediumWon, isTrue);
      expect(camel.bestTurns, 17);
      expect(snake.bestTurns, 17);
    });

    testWidgets('Arabic RTL BossBoardWidget preserves LTR file order (a left of h)', (tester) async {
      final init = BossEngineDart.initStage(BossStageId.hexKing, BossDifficulty.easy);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Center(
                child: BossBoardWidget(
                  size: 320,
                  state: init.state,
                  legalActions: init.legalActions,
                  boardTheme: BoardThemeOption.green,
                  pieceSet: PieceSetOption.cburnett,
                  showCoordinates: true,
                  onSquareTap: (_) {},
                  onDragMove: (_, _) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final ax = tester.getTopLeft(find.text('a')).dx;
      final hx = tester.getTopLeft(find.text('h')).dx;
      expect(ax, lessThan(hx));
    });

    testWidgets('Queen Leap requires arming before 3-7 square leap executes', (tester) async {
      SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
      final prefs = await SharedPreferences.getInstance();

      late BossBattleController ctrl;
      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            home: Consumer(
              builder: (_, ref, _) {
                capturedRef = ref;
                ref.watch(bossBattleProvider);
                ctrl = ref.read(bossBattleProvider.notifier);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      ctrl.startBattle(BossStageId.hexKing, BossDifficulty.easy);
      // Gambit starts on e2(12) while White King guards e1(4).
      // Tap e2(12) then e5(36) WITHOUT arming Queen Leap -> must NOT move!
      ctrl.onSquareTapped(12);
      ctrl.onSquareTapped(36);
      expect(
        capturedRef
            .read(bossBattleProvider)
            .state
            .findKind(BossSide.white, BossPieceKind.hexKing),
        12,
      );
      expect(capturedRef.read(bossBattleProvider).abilitiesUsedCount, 0);

      // Now arm Queen Leap and tap e5(36) -> executes Queen Leap!
      ctrl.toggleQueenLeap();
      expect(capturedRef.read(bossBattleProvider).queenLeapArmed, isTrue);
      ctrl.onSquareTapped(36);
      expect(
        capturedRef
            .read(bossBattleProvider)
            .state
            .findKind(BossSide.white, BossPieceKind.hexKing),
        36,
      );
      expect(capturedRef.read(bossBattleProvider).abilitiesUsedCount, 1);

      // Pump past 180ms minimum bot reply delay cleanly before test exits
      await tester.pump(const Duration(milliseconds: 260));
    });

    testWidgets('Free Play toggle unlocks all 5 Boss stages immediately', (tester) async {
      SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(home: BossMapScreen()),
        ),
      );
      await tester.pumpAndSettle();
      // Initially locked Stages 2..5 render lock icons in viewport
      expect(find.byIcon(Icons.lock_rounded), findsWidgets);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(prefs.getBool(kBossFreePlayKey), isTrue);
      expect(find.byIcon(Icons.lock_rounded), findsNothing);
      await tester.scrollUntilVisible(
        find.text('5. Royal Bastion'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byIcon(Icons.lock_rounded), findsNothing);
    });

    testWidgets('Small phone (360x640) renders BossMapScreen, Briefing, Battle, Summary with zero overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({
        'settings_locale': 'ar',
        'boss_briefing_seen_hex_king': true,
      });
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: BossMapScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: BossBattleScreen(
                stageId: BossStageId.hexKing,
                difficulty: BossDifficulty.easy,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: BossBriefingSheet(
                stage: BossCatalog.byId(BossStageId.theWall),
                isArabic: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: BossSummaryDialog(
              stage: BossCatalog.byId(BossStageId.hexKing),
              difficulty: BossDifficulty.easy,
              outcome: BossOutcome.whiteWin,
              outcomeReason: 'checkmate',
              turns: 19,
              captures: 6,
              abilitiesUsed: 3,
              rewardResult: const BossRewardResult(
                xpAwarded: 100,
                isNewStar: true,
                unlockedNextStageId: 'alien_pawn',
                totalStars: 1,
              ),
              isArabic: true,
              onRematch: () {},
              onBackToMap: () {},
              onNextStage: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('Free Play battles award no XP, stars or unlocks', (tester) async {
      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        kBossFreePlayKey: true,
      });
      final prefs = await SharedPreferences.getInstance();

      late BossBattleController ctrl;
      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            home: Consumer(
              builder: (_, ref, _) {
                capturedRef = ref;
                ref.watch(bossBattleProvider);
                ctrl = ref.read(bossBattleProvider.notifier);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      BossBattleUiState ui() => capturedRef.read(bossBattleProvider);
      BossState won() => ui().state.copyWith(
            outcome: BossOutcome.whiteWin,
            outcomeReason: 'checkmate',
          );

      ctrl.startBattle(BossStageId.hexKing, BossDifficulty.easy);
      expect(ui().isFreePlay, isTrue);
      final xpBefore = capturedRef.read(userStatsProvider).xp;
      ctrl.debugFinishBattle(won());
      expect(ui().rewardResult, isNotNull);
      expect(ui().rewardResult!.xpAwarded, 0);
      expect(ui().rewardResult!.isNewStar, isFalse);
      expect(ui().rewardResult!.unlockedNextStageId, isNull);
      final stats = capturedRef.read(userStatsProvider);
      expect(stats.xp, xpBefore);
      expect(stats.totalBossStars, 0);
      expect(stats.isBossStageUnlocked('alien_pawn'), isFalse);

      // The same win with Free Play off is rewarded normally.
      await prefs.setBool(kBossFreePlayKey, false);
      ctrl.startBattle(BossStageId.hexKing, BossDifficulty.easy);
      expect(ui().isFreePlay, isFalse);
      ctrl.debugFinishBattle(won());
      expect(ui().rewardResult!.xpAwarded, 100);
      expect(
        capturedRef.read(userStatsProvider).isBossStageUnlocked('alien_pawn'),
        isTrue,
      );

      // Summary shows the practice note instead of rewards.
      await tester.pumpWidget(
        MaterialApp(
          home: BossSummaryDialog(
            stage: BossCatalog.byId(BossStageId.hexKing),
            difficulty: BossDifficulty.easy,
            outcome: BossOutcome.whiteWin,
            outcomeReason: 'checkmate',
            turns: 9,
            captures: 4,
            abilitiesUsed: 2,
            rewardResult: const BossRewardResult(
              xpAwarded: 0,
              isNewStar: false,
              unlockedNextStageId: null,
              totalStars: 0,
            ),
            isFreePlay: true,
            isArabic: false,
            onRematch: () {},
            onBackToMap: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Free Play — no rewards'), findsOneWidget);
      expect(find.text('Daily replay XP cap reached (3/3)'), findsNothing);
    });

    testWidgets('Bot reply survives a throwing, hanging or invalid engine', (tester) async {
      SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
      final prefs = await SharedPreferences.getInstance();
      addTearDown(() => BossBattleController.debugBotSearchOverride = null);

      late BossBattleController ctrl;
      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            home: Consumer(
              builder: (_, ref, _) {
                capturedRef = ref;
                ref.watch(bossBattleProvider);
                ctrl = ref.read(bossBattleProvider.notifier);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      Future<void> playAndExpectOneBlackReply() async {
        ctrl.startBattle(BossStageId.hexKing, BossDifficulty.easy);
        ctrl.onSquareTapped(12); // Gambit e2
        ctrl.onSquareTapped(28); // -> e4
        expect(capturedRef.read(bossBattleProvider).isBotThinking, isTrue);
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 300));
        final ui = capturedRef.read(bossBattleProvider);
        expect(ui.isBotThinking, isFalse);
        expect(ui.state.outcome, BossOutcome.ongoing);
        expect(ui.state.turn, BossSide.white);
        expect(ui.state.turnNumber, 2);
        // Initial position + White's move + exactly one Black move: White
        // never gets two moves in a row.
        expect(ui.state.historyHashes.length, 3);
        expect(ui.state.findKind(BossSide.white, BossPieceKind.hexKing), 28);
        expect(ui.legalActions, isNotEmpty);
      }

      BossBattleController.debugBotSearchOverride =
          (_) async => throw StateError('native engine crashed');
      await playAndExpectOneBlackReply();

      BossBattleController.debugBotSearchOverride =
          (_) => Completer<BossStepResult?>().future; // never answers
      await playAndExpectOneBlackReply();

      BossBattleController.debugBotSearchOverride = (s) async =>
          BossStepResult(state: s, legalActions: const []); // still Black's turn
      await playAndExpectOneBlackReply();
    });

    testWidgets('Summary captures include Cow abductions on Black\'s turn', (tester) async {
      SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
      final prefs = await SharedPreferences.getInstance();
      // Deterministic Black: the engine "fails" so Black plays its first
      // legal move through the fallback path.
      BossBattleController.debugBotSearchOverride =
          (_) async => throw StateError('use fallback');
      addTearDown(() => BossBattleController.debugBotSearchOverride = null);

      late BossBattleController ctrl;
      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            home: Consumer(
              builder: (_, ref, _) {
                capturedRef = ref;
                ref.watch(bossBattleProvider);
                ctrl = ref.read(bossBattleProvider.notifier);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      ctrl.startBattle(BossStageId.alienUfo, BossDifficulty.easy);
      ctrl.onSquareTapped(12); // UFO e2
      ctrl.onSquareTapped(63); // Tractor Beam on h8 rook (cow, 2 turns)
      await tester.pump(const Duration(milliseconds: 400));
      expect(capturedRef.read(bossBattleProvider).capturesCount, 0);
      ctrl.onSquareTapped(4); // King e1
      ctrl.onSquareTapped(3); // -> d1
      await tester.pump(const Duration(milliseconds: 400));
      final ui = capturedRef.read(bossBattleProvider);
      expect(ui.recentEvents.any((e) => e.type == 'cow_abduct'), isTrue);
      expect(ui.capturesCount, 1);
    });

    testWidgets('A new battle never renders the previous battle', (tester) async {
      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        'boss_briefing_seen_hex_king': true,
        'boss_briefing_seen_alien_pawn': true,
      });
      final prefs = await SharedPreferences.getInstance();

      late BossBattleController ctrl;
      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            home: Consumer(
              builder: (_, ref, _) {
                capturedRef = ref;
                ref.watch(bossBattleProvider);
                ctrl = ref.read(bossBattleProvider.notifier);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      // Leave a finished Gambit battle in the global provider.
      ctrl.startBattle(BossStageId.hexKing, BossDifficulty.easy);
      ctrl.debugFinishBattle(
        capturedRef.read(bossBattleProvider).state.copyWith(
              outcome: BossOutcome.whiteWin,
              outcomeReason: 'checkmate',
            ),
      );
      await tester.pump();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: BossBattleScreen(
              stageId: BossStageId.alienPawn,
              difficulty: BossDifficulty.easy,
            ),
          ),
        ),
      );
      // First frame: a loading placeholder, not the finished Gambit board.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(BossBoardWidget), findsNothing);
      expect(find.text('View Boss Summary'), findsNothing);

      await tester.pumpAndSettle();
      expect(find.byType(BossBoardWidget), findsOneWidget);
      expect(find.text('View Boss Summary'), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(BossBattleScreen)),
      );
      final ui = container.read(bossBattleProvider);
      expect(ui.state.stage, BossStageId.alienPawn);
      expect(ui.state.turnNumber, 1);
      expect(ui.isGameOver, isFalse);
    });

    testWidgets('Check glow comes from the board state, not from events', (tester) async {
      final board = List<BossSlot?>.filled(64, null);
      board[4] = const BossSlot(side: BossSide.white, kind: BossPieceKind.king);
      board[12] =
          const BossSlot(side: BossSide.white, kind: BossPieceKind.hexRook);
      board[60] =
          const BossSlot(side: BossSide.black, kind: BossPieceKind.king);
      final inCheck = BossState(
        stage: BossStageId.hexKing,
        difficulty: BossDifficulty.easy,
        turn: BossSide.black,
        turnNumber: 6,
        whiteKills: 2,
        queenLeapCd: 0,
        hiveMarchCd: 0,
        blackCastling: 0,
        outcome: BossOutcome.ongoing,
        outcomeReason: '',
        board: board,
        historyHashes: const [],
      );
      final quietBoard = List<BossSlot?>.from(board)
        ..[12] = null
        ..[8] =
            const BossSlot(side: BossSide.white, kind: BossPieceKind.hexBishop);
      final quiet = inCheck.copyWith(board: quietBoard);
      expect(BossEngineDart.isInCheck(inCheck, BossSide.black), isTrue);
      expect(BossEngineDart.isInCheck(quiet, BossSide.black), isFalse);

      Finder checkGlow() => find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration! as BoxDecoration).gradient is RadialGradient &&
                (w.decoration! as BoxDecoration).shape == BoxShape.rectangle,
          );

      Future<void> pumpBoard(BossState s) => tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: BossBoardWidget(
                    size: 320,
                    state: s,
                    legalActions: const [],
                    boardTheme: BoardThemeOption.green,
                    pieceSet: PieceSetOption.cburnett,
                    // No 'check' event (e.g. right after Undo).
                    recentEvents: const [],
                    onSquareTap: (_) {},
                    onDragMove: (_, _) {},
                  ),
                ),
              ),
            ),
          );

      await pumpBoard(inCheck);
      expect(checkGlow(), findsOneWidget);
      await pumpBoard(quiet);
      expect(checkGlow(), findsNothing);
    });

    testWidgets('Phase 3 Boss Battles: Hero cards, Restraint Beam button, 3x3 preview, Wall board tap, disabled feedback & spotlight', (tester) async {
      // 1. Hero Banner Cards show Champion vs Enemy Army & ability tags
      SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
      var prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(home: BossMapScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1. Royal Gambit'), findsOneWidget);
      expect(find.textContaining('vs Black Guard'), findsOneWidget);
      expect(find.text('Queen Leap'), findsOneWidget);

      // 2. First-time 3-step Spotlight appears when boss_briefing_seen is false and persists on Skip
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: BossBattleScreen(
              stageId: BossStageId.hexKing,
              difficulty: BossDifficulty.easy,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.text('Next'), findsWidgets);
      await tester.tap(find.text('Skip').last);
      await tester.pumpAndSettle();
      expect(find.text('1 / 3'), findsNothing);
      expect(prefs.getBool('boss_briefing_seen_hex_king'), isTrue);

      // 3. Disabled ability button explains lock reason in live contextual banner (Alchemist Blast costs 10, starts with 5)
      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        'boss_briefing_seen_arcane_boss': true,
        'boss_briefing_seen_alien_ufo': true,
        'boss_briefing_seen_the_wall': true,
      });
      prefs = await SharedPreferences.getInstance();
      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return const BossBattleScreen(
                  stageId: BossStageId.arcaneBoss,
                  difficulty: BossDifficulty.easy,
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blast (10)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Need 10 Energy'), findsOneWidget);

      // With 12 Energy, Blast enters preview and shows live enemy count + energy refund
      final s12 = capturedRef
          .read(bossBattleProvider)
          .state
          .copyWith(arcaneEnergy: 12);
      capturedRef.read(bossBattleProvider.notifier).debugLoadPosition(s12);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blast (10)'));
      await tester.pumpAndSettle();
      final blastAction = capturedRef
          .read(bossBattleProvider)
          .legalActions
          .firstWhere((a) => a.action.kind == BossActionKind.arcaneBlast);
      capturedRef
          .read(bossBattleProvider.notifier)
          .onSquareTapped(blastAction.action.to);
      await tester.pumpAndSettle();
      expect(find.textContaining('Hits '), findsOneWidget);
      expect(find.text('Cast'), findsOneWidget);

      // 4. Shepherd exposes explicit Restraint Beam button & arms tractorBeam mode
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return const BossBattleScreen(
                  stageId: BossStageId.alienUfo,
                  difficulty: BossDifficulty.easy,
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Restraint Beam'), findsOneWidget);
      // Move Shepherd to e4 (28) so major black pieces on rank 8/7 are in line
      final ufoBoard = List<BossSlot?>.from(
        capturedRef.read(bossBattleProvider).state.board,
      );
      final oldUfoSq = capturedRef
          .read(bossBattleProvider)
          .state
          .findKind(BossSide.white, BossPieceKind.alienUfo)!;
      ufoBoard[28] = ufoBoard[oldUfoSq];
      ufoBoard[oldUfoSq] = null;
      capturedRef.read(bossBattleProvider.notifier).debugLoadPosition(
            capturedRef.read(bossBattleProvider).state.copyWith(board: ufoBoard),
          );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restraint Beam'));
      await tester.pumpAndSettle();
      expect(
        capturedRef.read(bossBattleProvider).targetingMode,
        BossTargetingMode.tractorBeam,
      );

      // 5. Wall direct board tap advances Wall when tapping rank ahead
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return const BossBattleScreen(
                  stageId: BossStageId.theWall,
                  difficulty: BossDifficulty.easy,
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final wallCtrl = capturedRef.read(bossBattleProvider.notifier);
      final wallRank = capturedRef.read(bossBattleProvider).state.wallRank;
      wallCtrl.onSquareTapped(wallRank * 8); // tap wall
      await tester.pumpAndSettle();
      expect(
        capturedRef.read(bossBattleProvider).targetingMode,
        BossTargetingMode.wallMove,
      );
      wallCtrl.onSquareTapped((wallRank + 1) * 8); // tap rank ahead
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        capturedRef.read(bossBattleProvider).state.wallRank,
        wallRank + 1,
      );
      await tester.pump(const Duration(milliseconds: 260));
    });
  });
}
