// Phase 2 "Boss Battles": characters, factual talk, tactics, phases,
// Focus abilities, adaptive difficulty, after-battle review, retry from a
// mistake and the /boss-battles?stage= deep link.
import 'dart:math' as math;

import 'package:chessmind/core/coach/coach_text.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/router/app_router.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/features/boss_battles/boss_catalog.dart';
import 'package:chessmind/features/boss_battles/boss_controller.dart';
import 'package:chessmind/features/boss_battles/characters/boss_character.dart';
import 'package:chessmind/features/boss_battles/characters/boss_character_art.dart';
import 'package:chessmind/features/boss_battles/engine/boss_engine_dart.dart';
import 'package:chessmind/features/boss_battles/engine/boss_models.dart';
import 'package:chessmind/features/boss_battles/review/boss_review.dart';
import 'package:chessmind/features/boss_battles/screens/boss_battle_screen.dart';
import 'package:chessmind/features/boss_battles/talk/boss_facts.dart';
import 'package:chessmind/features/boss_battles/talk/boss_lines.dart';
import 'package:chessmind/features/boss_battles/widgets/boss_summary_dialog.dart';
import 'package:chessmind/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _w = BossSide.white;
const _b = BossSide.black;

BossSlot _p(BossSide side, BossPieceKind kind) =>
    BossSlot(side: side, kind: kind);

BossState _pos(
  BossStageId stage,
  Map<int, BossSlot> pieces, {
  BossDifficulty diff = BossDifficulty.easy,
  BossSide turn = _w,
}) {
  final board = List<BossSlot?>.filled(64, null);
  pieces.forEach((sq, slot) => board[sq] = slot);
  return BossState(
    stage: stage,
    difficulty: diff,
    turn: turn,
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
}

/// Gambit d4 next to a 28-point Black army: Gxd6 takes a rook (phase 2)
/// and forks the queen on b8 and the bishop on f8.
BossState _forkPosition({BossDifficulty diff = BossDifficulty.easy}) => _pos(
      BossStageId.hexKing,
      {
        0: _p(_w, BossPieceKind.king),
        27: _p(_w, BossPieceKind.hexKing),
        63: _p(_b, BossPieceKind.king),
        57: _p(_b, BossPieceKind.queen),
        43: _p(_b, BossPieceKind.rook),
        23: _p(_b, BossPieceKind.rook),
        58: _p(_b, BossPieceKind.bishop),
        61: _p(_b, BossPieceKind.bishop),
        62: _p(_b, BossPieceKind.knight),
      },
      diff: diff,
    );

/// Gambit e4 can take an undefended queen on e6; the queen attacks it.
BossState _hangingQueenPosition() => _pos(BossStageId.hexKing, {
      0: _p(_w, BossPieceKind.king),
      28: _p(_w, BossPieceKind.hexKing),
      63: _p(_b, BossPieceKind.king),
      44: _p(_b, BossPieceKind.queen),
      55: _p(_b, BossPieceKind.pawn),
    });

Future<(BossBattleController, ProviderContainer)> _pumpController(
  WidgetTester tester,
  Map<String, Object> prefsValues,
) async {
  SharedPreferences.setMockInitialValues(prefsValues);
  final prefs = await SharedPreferences.getInstance();
  late BossBattleController ctrl;
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) {
            ref.watch(bossBattleProvider);
            ctrl = ref.read(bossBattleProvider.notifier);
            container = ProviderScope.containerOf(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    ),
  );
  return (ctrl, container);
}

void main() {
  group('Characters and lines', () {
    test('one original character per stage, every line written in 3 registers',
        () {
      expect(BossCharacters.all.length, BossStageId.values.length);
      final namesAr = <String>{};
      final namesEn = <String>{};
      final tactics = <BossTactic>{};
      for (final stage in BossStageId.values) {
        final c = BossCharacters.forStage(stage);
        expect(c.stage, stage);
        namesAr.add(c.nameAr);
        namesEn.add(c.nameEn);
        tactics.add(c.tactic);
        // Distinct Enemy Army titles match BossCatalog.enemyArmy, distinct from player Champion name.
        expect(c.nameEn, BossCatalog.byId(stage).enemyArmyEn);
        expect(c.nameAr, BossCatalog.byId(stage).enemyArmyAr);
        expect(c.nameEn, isNot(BossCatalog.byId(stage).nameEn));
        for (final t in [
          c.greeting,
          c.tacticIntro,
          c.phase2,
          c.phase3,
          c.bossLost,
          c.bossWon,
          c.draw,
        ]) {
          expect(t.fusha.trim(), isNotEmpty);
          expect(t.egy.trim(), isNotEmpty);
          expect(t.en.trim(), isNotEmpty);
        }
        expect(c.tacticInfo.rule(true), isNotEmpty);
        expect(c.tacticInfo.rule(false), isNotEmpty);
      }
      expect(namesAr.length, 5);
      expect(namesEn.length, 5);
      expect(tactics.length, 5, reason: 'each boss teaches its own tactic');
    });

    test('every line kind resolves in every register and names its pieces', () {
      final c = BossCharacters.forStage(BossStageId.hexKing);
      for (final r in CoachRegister.values) {
        for (final kind in BossLineKind.values) {
          final line = BossLine(
            kind: kind,
            expression: BossExpression.neutral,
            pieces: const [BossPieceKind.queen, BossPieceKind.rook],
            phase: 2,
            tactic: BossTactic.fork,
            eventType: 'frost_lock',
          );
          expect(resolveBossLine(line, c, r).trim(), isNotEmpty,
              reason: '$kind / $r');
        }
      }
      final fork = resolveBossLine(
        const BossLine(
          kind: BossLineKind.tactic,
          expression: BossExpression.shocked,
          tactic: BossTactic.fork,
          pieces: [BossPieceKind.queen, BossPieceKind.bishop],
        ),
        c,
        CoachRegister.egyptian,
      );
      expect(fork, contains('الوزير'));
      expect(fork, contains('الفيل'));
    });

    test('the "plays stronger" claim appears only when it is true', () {
      final c = BossCharacters.forStage(BossStageId.theWall);
      String phase({required bool stronger}) => resolveBossLine(
            BossLine(
              kind: BossLineKind.phase,
              expression: BossExpression.angry,
              phase: 2,
              stronger: stronger,
            ),
            c,
            CoachRegister.english,
          );
      expect(phase(stronger: true), contains('I play stronger'));
      expect(phase(stronger: false), isNot(contains('stronger')));
    });

    testWidgets('avatars draw every character and expression and settle',
        (tester) async {
      var expression = BossExpression.neutral;
      late StateSetter setOuter;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setOuter = setState;
                return Wrap(
                  children: [
                    for (final c in BossCharacters.all)
                      BossCharacterAvatar(
                        character: c,
                        expression: expression,
                        size: 64,
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      for (final e in BossExpression.values) {
        setOuter(() => expression = e);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(find.byType(BossCharacterAvatar), findsNWidgets(5));
    });
  });

  group('Board facts (tactics, threats, phases)', () {
    test('fork: Gambit takes d6 and attacks the queen and a bishop', () {
      final s = _forkPosition();
      const act = BossAction(from: 27, to: 43);
      final res = BossEngineDart.applyAction(s, act);
      expect(res, isNotNull);
      final sq =
          BossFacts.detectTactic(BossTactic.fork, s, act, res!.state);
      expect(sq, [43, 57, 61], reason: 'attacker, queen, bishop');
    });

    test('pin: the Alchemist pins a knight to its king', () {
      final s = _pos(BossStageId.arcaneBoss, {
        7: _p(_w, BossPieceKind.king),
        16: _p(_w, BossPieceKind.arcaneBoss),
        27: _p(_b, BossPieceKind.knight),
        36: _p(_b, BossPieceKind.king),
        55: _p(_b, BossPieceKind.pawn),
      });
      const act = BossAction(from: 16, to: 9);
      final res = BossEngineDart.applyAction(s, act);
      expect(res, isNotNull);
      expect(BossFacts.pins(s), isEmpty);
      expect(
        BossFacts.detectTactic(BossTactic.pin, s, act, res!.state),
        [9, 27, 36],
      );
    });

    test('skewer: the Shepherd lines up a queen in front of a rook', () {
      final s = _pos(BossStageId.alienUfo, {
        7: _p(_w, BossPieceKind.king),
        8: _p(_w, BossPieceKind.alienUfo),
        27: _p(_b, BossPieceKind.queen),
        45: _p(_b, BossPieceKind.rook),
        63: _p(_b, BossPieceKind.king),
      });
      const act = BossAction(from: 8, to: 0);
      final res = BossEngineDart.applyAction(s, act);
      expect(res, isNotNull);
      expect(
        BossFacts.detectTactic(BossTactic.skewer, s, act, res!.state),
        [0, 27, 45],
      );
    });

    test('back rank: check on g8 behind its own pawns, not with an escape', () {
      final pieces = {
        4: _p(_w, BossPieceKind.king),
        59: _p(_w, BossPieceKind.royalLancer),
        62: _p(_b, BossPieceKind.king),
        53: _p(_b, BossPieceKind.pawn),
        54: _p(_b, BossPieceKind.pawn),
        55: _p(_b, BossPieceKind.pawn),
      };
      final trapped = _pos(BossStageId.theWall, pieces, turn: _b);
      expect(BossFacts.isBackRankCheck(trapped), isTrue);
      final escape = _pos(
        BossStageId.theWall,
        Map.of(pieces)..remove(55),
        turn: _b,
      );
      expect(BossFacts.isBackRankCheck(escape), isFalse);
    });

    test('promotion: a Locust pawn reaching rank 8 counts, Mutate does not',
        () {
      final s = _pos(BossStageId.alienPawn, {
        4: _p(_w, BossPieceKind.king),
        48: _p(_w, BossPieceKind.alienPawn),
        63: _p(_b, BossPieceKind.king),
        15: _p(_b, BossPieceKind.pawn),
      });
      const act = BossAction(
        from: 48,
        to: 56,
        promotion: BossPieceKind.alienBeast,
      );
      final res = BossEngineDart.applyAction(s, act)!;
      expect(
        BossFacts.detectTactic(BossTactic.promotion, s, act, res.state),
        [56],
      );
    });

    test('threats list exactly the White pieces Black can take', () {
      final s = _hangingQueenPosition();
      expect(BossFacts.threatenedWhite(s), {28});
    });

    test('phases follow Black material; tiers rise but stay capped', () {
      final start =
          BossEngineDart.initialState(BossStageId.hexKing, BossDifficulty.easy);
      expect(BossFacts.blackMaterial(start), BossFacts.startMaterial);
      expect(BossFacts.phaseOf(start), 1);
      expect(BossFacts.phaseOf(_forkPosition()), 1); // 28 points
      expect(BossFacts.phaseOf(_hangingQueenPosition()), 3); // 10 points

      BossDifficulty t(BossDifficulty d, int p, {bool eased = false}) =>
          BossFacts.botTierFor(d, p, eased: eased);
      expect(t(BossDifficulty.easy, 1), BossDifficulty.easy);
      expect(t(BossDifficulty.easy, 2), BossDifficulty.medium);
      expect(t(BossDifficulty.easy, 3), BossDifficulty.medium);
      expect(t(BossDifficulty.medium, 2), BossDifficulty.hard);
      expect(t(BossDifficulty.hard, 3), BossDifficulty.hard);
      expect(t(BossDifficulty.easy, 3, eased: true), BossDifficulty.easy);
    });

    test('pieceAttacksSquare agrees with isSquareAttacked on the start boards',
        () {
      for (final stage in BossStageId.values) {
        final s = BossEngineDart.initialState(stage, BossDifficulty.medium);
        for (var sq = 0; sq < 64; sq++) {
          for (final side in BossSide.values) {
            var any = false;
            for (var i = 0; i < 64; i++) {
              final slot = s.board[i];
              if (slot == null || slot.side != side || slot.isFrozen) continue;
              if (BossEngineDart.pieceAttacksSquare(s.board, i, sq)) any = true;
            }
            expect(any, BossEngineDart.isSquareAttacked(s, sq, side),
                reason: '$stage $sq $side');
          }
        }
      }
    });
  });

  test('random games on every stage: facts, lines and judging never throw',
      () {
    for (final stage in BossStageId.values) {
      final rng = math.Random(7 + stage.index);
      var s = BossEngineDart.initialState(stage, BossDifficulty.medium);
      final character = BossCharacters.forStage(stage);
      for (var ply = 0; ply < 24 && s.outcome == BossOutcome.ongoing; ply++) {
        final legal = BossEngineDart.legalActionsFast(s);
        if (legal.isEmpty) break;
        final act = legal[rng.nextInt(legal.length)];
        if (s.turn == _w && ply % 6 == 0) {
          final rec = BossMoveRecord(
            ply: ply,
            before: s,
            legalBefore: const [],
            action: act,
            playerMovesCount: 0,
            capturesCount: 0,
            abilitiesUsedCount: 0,
            focus: 0,
            tacticUses: 0,
          ).judge();
          expect(rec.judged, isTrue, reason: '$stage ply $ply');
          for (final r in CoachRegister.values) {
            expect(describeBossAction(s, act, r), isNotEmpty);
          }
        }
        final next = BossEngineDart.applyAction(s, act)!.state;
        if (s.turn == _w) {
          for (final tactic in BossTactic.values) {
            final sq = BossFacts.detectTactic(tactic, s, act, next);
            if (sq != null) {
              expect(sq, isNotEmpty);
              for (final x in sq) {
                expect(x, inInclusiveRange(0, 63));
              }
            }
          }
        }
        for (final sq in BossFacts.threatenedWhite(next)) {
          expect(next.board[sq]?.side, _w);
        }
        expect(BossFacts.phaseOf(next), inInclusiveRange(1, 3));
        expect(
          resolveBossLine(
            BossLine(
              kind: BossLineKind.phase,
              expression: BossExpression.angry,
              phase: BossFacts.phaseOf(next),
            ),
            character,
            CoachRegister.egyptian,
          ),
          isNotEmpty,
        );
        s = next;
      }
    }
  });

  group('Move judgement and review', () {
    test('the engine finds the free queen; a quiet move is the mistake', () {
      final s = _hangingQueenPosition();
      final best = BossEngineDart.analyzeBest(s);
      expect(best?.$1, const BossAction(from: 28, to: 44));

      final quiet = BossMoveRecord(
        ply: 1,
        before: s,
        legalBefore: const [],
        action: const BossAction(from: 0, to: 1),
        playerMovesCount: 0,
        capturesCount: 0,
        abilitiesUsedCount: 0,
        focus: 0,
        tacticUses: 0,
      ).judge();
      final take = BossMoveRecord(
        ply: 2,
        before: s,
        legalBefore: const [],
        action: const BossAction(from: 28, to: 44),
        playerMovesCount: 1,
        capturesCount: 0,
        abilitiesUsedCount: 0,
        focus: 0,
        tacticUses: 0,
      ).judge();
      expect(quiet.loss, greaterThanOrEqualTo(BossBattleReview.mistakeThreshold));
      expect(take.loss, 0);

      final review = BossBattleReview.build([quiet, take], 0);
      expect(review.worst?.ply, 1);
      expect(review.worst?.bestAction, const BossAction(from: 28, to: 44));
      expect(review.best?.ply, 2);
      expect(
        describeBossAction(s, take.action, CoachRegister.english),
        contains('Gambit'),
      );
    });

    test('clean play reports no mistake instead of inventing one', () {
      final s = _hangingQueenPosition();
      final take = BossMoveRecord(
        ply: 1,
        before: s,
        legalBefore: const [],
        action: const BossAction(from: 28, to: 44),
        playerMovesCount: 0,
        capturesCount: 0,
        abilitiesUsedCount: 0,
        focus: 0,
        tacticUses: 0,
      ).judge();
      expect(BossBattleReview.build([take], 0).worst, isNull);
    });
  });

  group('Controller: talk, Focus, phases, adaptivity, retry', () {
    tearDown(() => BossBattleController.debugBotSearchOverride = null);

    testWidgets('pre-battle dialogue is 2 lines, 3 when adaptive easing is on',
        (tester) async {
      final (ctrl, container) = await _pumpController(tester, {
        'settings_locale': 'en',
        bossAdaptiveLossesKey(BossStageId.hexKing, BossDifficulty.easy): 2,
      });
      ctrl.startBattle(BossStageId.alienPawn, BossDifficulty.easy);
      var ui = container.read(bossBattleProvider);
      expect(ui.introActive, isTrue);
      expect(ui.introLines.length, 2);
      expect(ui.adaptiveEased, isFalse);
      ctrl.advanceIntro();
      expect(container.read(bossBattleProvider).introIndex, 1);
      ctrl.advanceIntro();
      expect(container.read(bossBattleProvider).introActive, isFalse);

      ctrl.startBattle(BossStageId.hexKing, BossDifficulty.easy);
      ui = container.read(bossBattleProvider);
      expect(ui.adaptiveEased, isTrue);
      expect(ui.introLines.last.kind, BossLineKind.easedIntro);
      ctrl.skipIntro();
      expect(container.read(bossBattleProvider).introActive, isFalse);

      // Eased: the boss never powers up, even in phase 3.
      ctrl.debugLoadPosition(_hangingQueenPosition());
      ui = container.read(bossBattleProvider);
      expect(ui.phase, 3);
      expect(ui.botTier, BossDifficulty.easy);
    });

    testWidgets('Free Play never turns on adaptive easing', (tester) async {
      final (ctrl, container) = await _pumpController(tester, {
        'settings_locale': 'en',
        kBossFreePlayKey: true,
        bossAdaptiveLossesKey(BossStageId.hexKing, BossDifficulty.easy): 5,
      });
      ctrl.startBattle(BossStageId.hexKing, BossDifficulty.easy);
      expect(container.read(bossBattleProvider).adaptiveEased, isFalse);
    });

    testWidgets('a fork that takes a rook: tactic + phase lines, Focus +3',
        (tester) async {
      BossBattleController.debugBotSearchOverride =
          (_) async => throw StateError('use fallback');
      final (ctrl, container) =
          await _pumpController(tester, {'settings_locale': 'en'});
      ctrl.startBattle(BossStageId.hexKing, BossDifficulty.easy);
      ctrl.debugLoadPosition(_forkPosition());
      ctrl.onSquareTapped(27);
      ctrl.onSquareTapped(43);
      var ui = container.read(bossBattleProvider);
      expect(ui.tacticUses, 1);
      expect(ui.focus, 3, reason: 'capture +1, tactic +2');
      expect(ui.lines.map((l) => l.kind),
          [BossLineKind.tactic, BossLineKind.phase]);
      expect(ui.lines.first.pieces,
          [BossPieceKind.queen, BossPieceKind.bishop]);
      expect(ui.lines.last.stronger, isTrue, reason: 'Easy -> Medium is real');
      expect(ui.botTier, BossDifficulty.medium);
      expect(ui.recentEvents.any((e) => e.type == 'ui_tactic'), isTrue);
      final text =
          resolveBossLine(ui.lines.first, ui.character, CoachRegister.english);
      expect(text, 'A fork! You\'re attacking my queen and bishop at once!');

      await tester.pump(const Duration(milliseconds: 400));
      ui = container.read(bossBattleProvider);
      expect(ui.isBotThinking, isFalse);
      expect(ui.history.single.judged, isTrue);
    });

    testWidgets('Insight costs 2 Focus and shows the engine move until a move',
        (tester) async {
      BossBattleController.debugBotSearchOverride =
          (_) async => throw StateError('use fallback');
      final (ctrl, container) =
          await _pumpController(tester, {'settings_locale': 'en'});
      ctrl.startBattle(BossStageId.hexKing, BossDifficulty.easy);
      ctrl.debugLoadPosition(_hangingQueenPosition(), focus: 1);
      expect(container.read(bossBattleProvider).canInsight, isFalse);
      ctrl.useInsight();
      expect(container.read(bossBattleProvider).hint, isNull);

      ctrl.debugLoadPosition(_hangingQueenPosition(), focus: 2);
      ctrl.useInsight();
      var ui = container.read(bossBattleProvider);
      expect(ui.focus, 0);
      expect(ui.hint, const BossAction(from: 28, to: 44));
      expect(ui.lines.single.kind, BossLineKind.insight);

      ctrl.onSquareTapped(28);
      ctrl.onSquareTapped(44);
      ui = container.read(bossBattleProvider);
      expect(ui.hint, isNull);
      expect(ui.lines.single.kind, BossLineKind.playerCapture);
      expect(ui.lines.single.pieces, [BossPieceKind.queen]);
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('Rewind (Medium) restores the position and never mints Focus',
        (tester) async {
      BossBattleController.debugBotSearchOverride =
          (_) async => throw StateError('use fallback');
      final (ctrl, container) =
          await _pumpController(tester, {'settings_locale': 'en'});
      ctrl.startBattle(BossStageId.hexKing, BossDifficulty.medium);
      final start = _forkPosition(diff: BossDifficulty.medium);
      ctrl.debugLoadPosition(start, focus: 3);
      ctrl.onSquareTapped(27);
      ctrl.onSquareTapped(43);
      await tester.pump(const Duration(milliseconds: 400));
      var ui = container.read(bossBattleProvider);
      expect(ui.focus, 4);
      expect(ui.canRewind, isTrue);
      expect(ui.canUndo, isFalse);

      ctrl.useRewind();
      ui = container.read(bossBattleProvider);
      expect(ui.state.board, start.board);
      expect(ui.history, isEmpty);
      expect(ui.focus, 1, reason: 'min(3 before the move, 4 - 3)');
      expect(ui.tacticUses, 0);
      expect(ui.lines.single.kind, BossLineKind.rewind);
      expect(ui.recentEvents.single.type, 'ui_rewind');
    });

    testWidgets('boss line names what it really took; retry from the mistake '
        'is practice only', (tester) async {
      BossBattleController.debugBotSearchOverride = (s) async =>
          BossEngineDart.applyAction(s, const BossAction(from: 44, to: 28));
      final (ctrl, container) =
          await _pumpController(tester, {'settings_locale': 'en'});
      ctrl.startBattle(BossStageId.hexKing, BossDifficulty.easy);
      final start = _hangingQueenPosition();
      ctrl.debugLoadPosition(start);
      ctrl.onSquareTapped(0); // King a1
      ctrl.onSquareTapped(1); // -> b1, leaving Gambit en prise
      await tester.pump(const Duration(milliseconds: 400));
      var ui = container.read(bossBattleProvider);
      expect(ui.lines.single.kind, BossLineKind.botCapture);
      expect(ui.lines.single.pieces, [BossPieceKind.hexKing]);
      expect(
        resolveBossLine(ui.lines.single, ui.character, CoachRegister.english),
        'Ha! I took your Royal Gambit.',
      );

      ctrl.debugFinishBattle(ui.state.copyWith(
        outcome: BossOutcome.blackWin,
        outcomeReason: 'checkmate',
      ));
      ui = container.read(bossBattleProvider);
      expect(ui.review?.worst?.ply, 1);
      expect(ui.review?.worst?.bestAction, const BossAction(from: 28, to: 44));
      expect(ui.lines.single.kind, BossLineKind.bossWon);
      final prefs = container.read(sharedPreferencesProvider);
      final key =
          bossAdaptiveLossesKey(BossStageId.hexKing, BossDifficulty.easy);
      expect(prefs.getInt(key), 1);

      ctrl.retryFromMistake();
      ui = container.read(bossBattleProvider);
      expect(ui.isPractice, isTrue);
      expect(ui.isGameOver, isFalse);
      expect(ui.state.board, start.board);
      expect(ui.history, isEmpty);
      expect(ui.introLines.single.kind, BossLineKind.retryIntro);

      ctrl.debugFinishBattle(ui.state.copyWith(
        outcome: BossOutcome.whiteWin,
        outcomeReason: 'checkmate',
      ));
      ui = container.read(bossBattleProvider);
      expect(ui.rewardResult?.xpAwarded, 0);
      expect(container.read(userStatsProvider).totalBossStars, 0);
      expect(prefs.getInt(key), 1, reason: 'practice runs are not counted');
    });

    testWidgets('a rewarded win resets the adaptive loss count', (tester) async {
      final key =
          bossAdaptiveLossesKey(BossStageId.alienPawn, BossDifficulty.hard);
      final (ctrl, container) = await _pumpController(tester, {
        'settings_locale': 'en',
        key: 3,
      });
      ctrl.startBattle(BossStageId.alienPawn, BossDifficulty.hard);
      ctrl.debugFinishBattle(container.read(bossBattleProvider).state.copyWith(
            outcome: BossOutcome.whiteWin,
            outcomeReason: 'checkmate',
          ));
      expect(container.read(sharedPreferencesProvider).getInt(key), 0);
      expect(
        container.read(bossBattleProvider).lines.single.kind,
        BossLineKind.bossLost,
      );
    });
  });

  group('Screens', () {
    testWidgets('battle screen: boss intro bubble, Next and Let\'s play',
        (tester) async {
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
              difficulty: BossDifficulty.medium,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final c = BossCharacters.forStage(BossStageId.hexKing);
      expect(find.text('Royal Gambit'), findsWidgets);
      expect(find.text(c.greeting.en), findsOneWidget);
      expect(find.byIcon(Icons.lightbulb_outline_rounded), findsOneWidget);
      expect(find.byIcon(Icons.history_rounded), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text(c.tacticIntro.en), findsOneWidget);
      await tester.tap(find.text('Let\'s play'));
      await tester.pumpAndSettle();
      expect(find.text('Skip'), findsNothing);
      expect(find.text(c.tacticIntro.en), findsNothing);
    });

    testWidgets('summary shows the lesson, the mistake and a retry button',
        (tester) async {
      final s = _hangingQueenPosition();
      final quiet = BossMoveRecord(
        ply: 1,
        before: s,
        legalBefore: const [],
        action: const BossAction(from: 0, to: 1),
        playerMovesCount: 0,
        capturesCount: 0,
        abilitiesUsedCount: 0,
        focus: 0,
        tacticUses: 0,
      ).judge();
      var retried = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: BossSummaryDialog(
            stage: BossCatalog.byId(BossStageId.hexKing),
            difficulty: BossDifficulty.easy,
            outcome: BossOutcome.blackWin,
            outcomeReason: 'checkmate',
            turns: 1,
            captures: 0,
            abilitiesUsed: 0,
            rewardResult: null,
            isArabic: false,
            stageStars: 1,
            review: BossBattleReview.build([quiet], 0),
            onRetryFromMistake: () => retried++,
            onRematch: () {},
            onBackToMap: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final c = BossCharacters.forStage(BossStageId.hexKing);
      expect(find.text(c.bossWon.en), findsOneWidget);
      expect(find.text('Skill: Fork'), findsOneWidget);
      expect(find.text('You did not use it this battle'), findsOneWidget);
      expect(find.text('Biggest mistake'), findsOneWidget);
      expect(find.textContaining('The engine preferred:'), findsOneWidget);
      await tester.tap(find.text('Retry from your mistake'));
      expect(retried, 1);
    });

    testWidgets('deep link /boss-battles?stage=…&difficulty=… opens that stage',
        (tester) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        'settings_onboarding_done': true,
        kBossFreePlayKey: true,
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
      final container =
          ProviderScope.containerOf(tester.element(find.byType(ChessMindApp)));
      container
          .read(appRouterProvider)
          .go('/boss-battles?stage=alien_ufo&difficulty=hard');
      await tester.pumpAndSettle();
      final brick = BossCharacters.forStage(BossStageId.alienUfo);
      expect(find.text(brick.personalityEn), findsOneWidget);
      expect(
        find.text(BossCatalog.difficultyDesc(BossDifficulty.hard, false)),
        findsOneWidget,
      );

      // Unknown stage ids just show the map.
      Navigator.of(tester.element(find.text(brick.personalityEn))).pop();
      await tester.pumpAndSettle();
      container.read(appRouterProvider).go('/boss-battles?stage=nope');
      await tester.pumpAndSettle();
      expect(find.text(brick.personalityEn), findsNothing);
      expect(find.text('Boss Battles'), findsOneWidget);
    });
  });
}
