import 'dart:convert';
import 'dart:math' as math;

import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/storage/opening_training_store.dart';
import 'package:chessmind/data/opening_stats_loader.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/features/openings/openings_controller.dart';
import 'package:chessmind/features/openings/training/flash_session.dart';
import 'package:chessmind/features/openings/training/move_judge.dart';
import 'package:chessmind/features/openings/training/opening_rank_service.dart';
import 'package:chessmind/features/openings/training/position_deck.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopSoundService extends ChessSoundService {
  @override
  Future<void> play(
    ChessSoundType type, {
    required bool soundEnabled,
    required bool hapticsEnabled,
  }) async {}
}

OpeningLine _line(String id, Side side, List<String> uci, {String name = 'Test Opening'}) {
  Position pos = Chess.initial;
  final san = <String>[];
  for (final u in uci) {
    final m = Move.parse(u)!;
    final (n, s) = pos.makeSan(m is NormalMove ? pos.normalizeMove(m) : m);
    san.add(s);
    pos = n;
  }
  return OpeningLine(
    id: id,
    eco: 'C50',
    nameAr: 'افتتاحية اختبار',
    nameEn: name,
    side: side,
    category: 'custom',
    movesUci: uci,
    movesSan: san,
    ideaAr: 'فكرة',
    ideaEn: 'Idea',
    keyTrapAr: 'فخ',
    keyTrapEn: 'Trap',
    isCustom: true,
  );
}

Future<ProviderContainer> _container([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  return ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(p),
      soundServiceProvider.overrideWithValue(_NoopSoundService()),
      openingEngineEvalProvider.overrideWithValue(null),
    ],
  );
}

/// Keeps only [keep] in the repertoire.
void _onlyRepertoire(ProviderContainer c, Set<String> keep) {
  final ctrl = c.read(openingsControllerProvider.notifier);
  for (final id in List<String>.from(c.read(openingsControllerProvider).repertoireIds)) {
    if (!keep.contains(id)) ctrl.toggleRepertoire(id);
  }
}

Future<void> _makeAllDue(ProviderContainer c) async {
  final prefs = c.read(sharedPreferencesProvider);
  final raw = prefs.getString(OpeningTrainingStore.kPositionDeck) ?? '{}';
  final deck = jsonDecode(raw) as Map<String, dynamic>;
  for (final v in deck.values) {
    (v as Map<String, dynamic>)['due'] = DateTime.now()
        .toUtc()
        .subtract(const Duration(minutes: 1))
        .toIso8601String();
  }
  await prefs.setString(OpeningTrainingStore.kPositionDeck, jsonEncode(deck));
  c.invalidate(openingsControllerProvider);
}

Future<void> _learnCleanly(ProviderContainer c, OpeningLine moves) async {
  final ctrl = c.read(openingsControllerProvider.notifier);
  // Use the repertoire line with the same moves (catalogue lines are reused).
  final line = c.read(openingsControllerProvider).repertoireLines.firstWhere(
        (l) => l.side == moves.side && l.movesUci.join(' ') == moves.movesUci.join(' '),
      );
  ctrl.startLearnLine(line);
  for (var pass = 0; pass < 2; pass++) {
    var guard = 0;
    while (c.read(openingsControllerProvider).flashStatus == FlashStatus.playing &&
        guard++ < 40) {
      final st = c.read(openingsControllerProvider);
      await ctrl.onFlashUserMove(Move.parse(line.movesUci[st.flashCursor])!);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (st.learnPhase != c.read(openingsControllerProvider).learnPhase) break;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Confidence ladder (per-position)', () {
    test('5m/30m/2h/8h/24h/3d/7d/1mo ladder', () {
      expect(ConfidenceLadder.intervals.sublist(1), const [
        Duration(minutes: 5),
        Duration(minutes: 30),
        Duration(hours: 2),
        Duration(hours: 8),
        Duration(hours: 24),
        Duration(days: 3),
        Duration(days: 7),
        Duration(days: 30),
      ]);
    });

    test('correct answers before the due time never climb (no farming)', () {
      final t0 = DateTime.utc(2026, 1, 1, 12);
      var c = const PositionCard(fen4: 'x w - -', expectedUci: 'e2e4');
      c = c.answer(PositionAnswer.correct, t0); // learn -> level 1
      expect(c.level, 1);
      for (var i = 0; i < 10; i++) {
        c = c.answer(PositionAnswer.correct, t0.add(const Duration(minutes: 1)));
      }
      expect(c.level, 1, reason: 'not due yet: level must not increase');
      c = c.answer(PositionAnswer.correct, t0.add(const Duration(minutes: 6)));
      expect(c.level, 2);
      expect(c.pile, FlashPile.unsure);
      c = c.answer(PositionAnswer.mistake, t0.add(const Duration(minutes: 7)));
      expect(c.level, 1);
      expect(c.lapses, 1);
      expect(c.pile, FlashPile.mistake);
    });

    test('Done pile needs >= 24h rung, reachable only over spaced reviews', () {
      var t = DateTime.utc(2026, 1, 1);
      var c = const PositionCard(fen4: 'x w - -', expectedUci: 'e2e4');
      c = c.answer(PositionAnswer.correct, t);
      while (c.level < ConfidenceLadder.doneLevel) {
        t = c.dueAt!.add(const Duration(seconds: 1));
        c = c.answer(PositionAnswer.correct, t);
      }
      expect(c.pile, FlashPile.done);
      expect(
        t.difference(DateTime.utc(2026, 1, 1)),
        greaterThan(const Duration(hours: 10)),
      );
    });
  });

  group('SM-2 -> position deck migration', () {
    final white = _line('m_w', Side.white, const ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4']);
    final white2 = _line('m_w2', Side.white, const ['e2e4', 'e7e5', 'g1f3', 'g8f6', 'f3e5']);
    final black = _line('m_b', Side.black, const ['e2e4', 'c7c5', 'g1f3', 'd7d6']);

    test('pure migration keeps schedule, merges shared positions, is idempotent', () {
      final now = DateTime.utc(2026, 6, 1);
      final due = now.add(const Duration(days: 4)).toIso8601String();
      final sm2 = {
        'm_w': (repetitions: 2, intervalDays: 6, dueAtIso: due, totalReviews: 3, correctReviews: 3),
        'm_w2': (repetitions: 0, intervalDays: 1, dueAtIso: due, totalReviews: 2, correctReviews: 1),
        'm_b': (repetitions: 1, intervalDays: 1, dueAtIso: due, totalReviews: 1, correctReviews: 1),
      };
      final r = migrateSm2ToPositionDeck(
        sm2: sm2,
        lines: [white, white2, black],
        deck: PositionDeck.empty,
        learned: const {},
        now: now,
      );
      expect(r.migratedLines, 3);
      expect(r.learned.keys, containsAll(['m_w', 'm_w2', 'm_b']));
      // Start position + after 1.e4 e5 are shared by both White lines:
      // the better (higher) level wins, no progress lost.
      final start = userPositionsOfLine(white).first;
      expect(r.deck[start.fen4]!.level, 7);
      expect(r.deck[start.fen4]!.lineIds, containsAll(['m_w', 'm_w2']));
      expect(r.deck[start.fen4]!.dueAtIso, DateTime.parse(due).toIso8601String());
      // The private position of the failed line starts in the Mistake pile.
      final lastW2 = userPositionsOfLine(white2).last;
      expect(r.deck[lastW2.fen4]!.level, 1);
      expect(r.deck[lastW2.fen4]!.pile, FlashPile.mistake);
      expect(r.deck[userPositionsOfLine(black).first.fen4]!.level, 5);

      final again = migrateSm2ToPositionDeck(
        sm2: sm2,
        lines: [white, white2, black],
        deck: r.deck,
        learned: r.learned,
        now: now.add(const Duration(days: 1)),
      );
      expect(again.migratedLines, 0);
      expect(jsonEncode(again.deck.toJson()), jsonEncode(r.deck.toJson()));
    });

    test('controller migrates stored SM-2 cards on startup without losing them', () async {
      final due = DateTime.now().toUtc().add(const Duration(days: 2)).toIso8601String();
      final sm2 = {
        'm_w': FlashCardProgress(
          lineId: 'm_w',
          repetitions: 2,
          intervalDays: 6,
          dueAtIso: due,
          totalReviews: 4,
          correctReviews: 4,
        ).toJson(),
        'm_b': FlashCardProgress(
          lineId: 'm_b',
          repetitions: 0,
          intervalDays: 1,
          dueAtIso: DateTime.now().toUtc().subtract(const Duration(hours: 1)).toIso8601String(),
          totalReviews: 2,
          correctReviews: 1,
        ).toJson(),
      };
      final rawSm2 = jsonEncode(sm2);
      final c = await _container({
        'openings_repertoire_ids': ['m_w', 'm_b', 'm_w2'],
        'openings_custom_lines': jsonEncode([white.toJson(), black.toJson(), white2.toJson()]),
        'openings_sm2_cards': rawSm2,
      });
      addTearDown(c.dispose);
      final s = c.read(openingsControllerProvider);
      expect(s.isLearned('m_w'), isTrue);
      expect(s.isLearned('m_b'), isTrue);
      expect(s.isLearned('m_w2'), isFalse, reason: 'no SM-2 reviews -> NEW');
      expect(s.newLines.map((l) => l.id), ['m_w2']);
      // m_b was overdue in SM-2 -> its positions are due now.
      expect(s.dueCount, userPositionsOfLine(black).length);
      expect(s.lineMastery(white), greaterThan(5));
      // Legacy key untouched (sync still reads it).
      final prefs = c.read(sharedPreferencesProvider);
      expect(prefs.getString('openings_sm2_cards'), rawSm2);
      expect(prefs.getBool(OpeningTrainingStore.kDeckMigrated), isTrue);
      final storedDeck = prefs.getString(OpeningTrainingStore.kPositionDeck);
      expect(storedDeck, isNotNull);

      // Restart: nothing is re-imported or changed.
      c.invalidate(openingsControllerProvider);
      final s2 = c.read(openingsControllerProvider);
      expect(jsonEncode(s2.deck.toJson()), jsonEncode(s.deck.toJson()));
      expect(prefs.getString(OpeningTrainingStore.kPositionDeck), storedDeck);
    });
  });

  group('Learn phase', () {
    test('guided -> unguided -> fix mistakes -> replay, only then in deck', () async {
      final c = await _container();
      addTearDown(c.dispose);
      final line = _line('l_w', Side.white, const ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4']);
      final ctrl = c.read(openingsControllerProvider.notifier);
      final lid = ctrl.addLineToRepertoire(line);
      _onlyRepertoire(c, {lid});
      expect(c.read(openingsControllerProvider).dueCount, 0);

      ctrl.startSession(OpeningSessionMode.discover);
      var s = c.read(openingsControllerProvider);
      expect(s.currentFlashItem!.mode, FlashItemMode.learn);
      expect(s.learnPhase, LearnPhase.guided);
      expect(s.flashShapes, isNotEmpty, reason: 'guided step shows the arrow');

      Future<void> play(String uci) async {
        await ctrl.onFlashUserMove(Move.parse(uci)!);
        await Future<void>.delayed(const Duration(milliseconds: 320));
      }

      await play('e2e4');
      await play('g1f3');
      await play('f1c4');
      s = c.read(openingsControllerProvider);
      expect(s.learnPhase, LearnPhase.unguided);
      expect(s.flashShapes, isEmpty, reason: 'no arrows when unguided');

      await play('e2e4');
      await play('d2d4'); // wrong at ply 2 (book move: alternative)
      expect(c.read(openingsControllerProvider).flashStatus, FlashStatus.wrong);
      await play('g1f3');
      await play('f1c4');
      s = c.read(openingsControllerProvider);
      expect(s.learnPhase, LearnPhase.fixMistakes);
      expect(s.learnFixQueue, [2]);
      expect(s.flashCursor, 2);
      expect(s.isLearned(lid), isFalse);
      expect(s.deck.cards, isEmpty, reason: 'nothing enters the deck before the end');

      await play('g1f3');
      s = c.read(openingsControllerProvider);
      expect(s.learnPhase, LearnPhase.replay);
      expect(s.flashCursor, 0);
      await play('e2e4');
      await play('g1f3');
      await play('f1c4');
      s = c.read(openingsControllerProvider);
      expect(s.flashStatus, FlashStatus.completed);
      expect(s.isLearned(lid), isTrue);
      expect(s.deck.cards.length, 3);
      expect(s.deck.cards.values.every((p) => p.level == 1), isTrue);
      final missed = s.deck[userPositionsOfLine(line)[1].fen4]!;
      expect(missed.pile, FlashPile.mistake);
      // Learn-phase errors never create personal mistake cards.
      expect(c.read(userStatsProvider).mistakeCards, isEmpty);

      ctrl.nextFlashCard();
      s = c.read(openingsControllerProvider);
      expect(s.flashStatus, FlashStatus.idle);
      expect(s.lastSummary, isNotNull);
      expect(s.lastSummary!.newLinesLearned, 1);
      expect(s.lastSummary!.masteryDelta, greaterThan(0));
    });

    test('discover respects the new-lines cap; NEW and TRAINED counts', () async {
      final c = await _container();
      addTearDown(c.dispose);
      final ctrl = c.read(openingsControllerProvider.notifier);
      expect(c.read(openingsControllerProvider).newLines.length, 6);
      ctrl.setNewLinesCap(2);
      ctrl.startSession(OpeningSessionMode.discover);
      final s = c.read(openingsControllerProvider);
      expect(s.flashItems.length, 2);
      expect(s.flashItems.every((i) => i.mode == FlashItemMode.learn), isTrue);
      expect(s.trainedLines, isEmpty);
      expect(
        c.read(sharedPreferencesProvider).getInt(OpeningTrainingStore.kNewLinesCap),
        2,
      );
    });
  });

  group('Review deck per position', () {
    test('review starts at the first due position and grades it once', () async {
      final c = await _container();
      addTearDown(c.dispose);
      final a = _line('r_a', Side.white, const ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4']);
      final b = _line('r_b', Side.white, const ['e2e4', 'e7e5', 'g1f3', 'g8f6', 'f3e5']);
      final ctrl = c.read(openingsControllerProvider.notifier);
      final aid = ctrl.addLineToRepertoire(a);
      final bid = ctrl.addLineToRepertoire(b);
      _onlyRepertoire(c, {aid, bid});
      await _learnCleanly(c, a);
      c.read(openingsControllerProvider.notifier).nextFlashCard();
      await _learnCleanly(c, b);
      c.read(openingsControllerProvider.notifier).nextFlashCard();
      var s = c.read(openingsControllerProvider);
      expect(s.trainedLines.length, 2);
      // Shared positions: start and after 1.e4 e5; the third differs
      // (2...Nc6 vs 2...Nf6) -> 2 + 2 distinct positions.
      expect(s.deck.cards.length, 4);

      // Make ONLY the last position of line b due.
      final prefs = c.read(sharedPreferencesProvider);
      final deck = jsonDecode(prefs.getString(OpeningTrainingStore.kPositionDeck)!) as Map<String, dynamic>;
      final lastB = userPositionsOfLine(b).last;
      (deck[lastB.fen4] as Map<String, dynamic>)['due'] =
          DateTime.now().toUtc().subtract(const Duration(minutes: 1)).toIso8601String();
      await prefs.setString(OpeningTrainingStore.kPositionDeck, jsonEncode(deck));
      c.invalidate(openingsControllerProvider);

      s = c.read(openingsControllerProvider);
      expect(s.dueCount, 1);
      expect(s.allDueCards.map((l) => l.id), [bid]);
      final ctrl2 = c.read(openingsControllerProvider.notifier);
      ctrl2.startSession(OpeningSessionMode.rehearse);
      s = c.read(openingsControllerProvider);
      expect(s.flashItems.length, 1);
      expect(s.flashCursor, lastB.ply, reason: 'starts at the due position');
      final before = s.deck[lastB.fen4]!.level;
      await ctrl2.onFlashUserMove(Move.parse('f3e5')!);
      s = c.read(openingsControllerProvider);
      expect(s.flashStatus, FlashStatus.completed);
      expect(s.deck[lastB.fen4]!.level, before + 1);
      expect(s.dueCount, 0);
      // Mastery of the line moved but stays well below 10 after one review.
      expect(s.lineMastery(b), lessThan(5));
    });

    test('a real mistake lapses the position and records eval-based cost', () async {
      final c = await _container();
      addTearDown(c.dispose);
      final a = _line('x_a', Side.white,
          const ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'f8c5', 'c2c3']);
      final ctrl = c.read(openingsControllerProvider.notifier);
      final aid = ctrl.addLineToRepertoire(a);
      _onlyRepertoire(c, {aid});
      await _learnCleanly(c, a);
      await _makeAllDue(c);
      final ctrl2 = c.read(openingsControllerProvider.notifier);
      ctrl2.startSession(OpeningSessionMode.rehearse);
      expect(c.read(openingsControllerProvider).flashCursor, 0);
      for (final m in const ['e2e4', 'g1f3', 'f1c4']) {
        await ctrl2.onFlashUserMove(Move.parse(m)!);
        await Future<void>.delayed(const Duration(milliseconds: 320));
      }
      expect(c.read(openingsControllerProvider).flashCursor, 6);
      await ctrl2.onFlashUserMove(Move.parse('a2a3')!);
      final s = c.read(openingsControllerProvider);
      expect(s.flashStatus, FlashStatus.wrong);
      expect(s.lastVerdict!.kind, MoveVerdictKind.mistake);
      final start = s.deck[userPositionsOfLine(a).last.fen4]!;
      expect(start.level, 1);
      expect(start.lapses, 1);
      final cards = c.read(userStatsProvider).mistakeCards.values;
      expect(cards, hasLength(1));
      expect(cards.single.centipawnLoss, isNot(150));
    });
  });

  group('Move judge', () {
    OpeningMoveStat stat(String uci, int w, int d, int b) => OpeningMoveStat(
          uci: uci,
          san: uci,
          whiteWins: w,
          draws: d,
          blackWins: b,
          avgElo: 1800,
        );
    final pos = Chess.initial;
    final book = [
      stat('e2e4', 450, 100, 450), // 1000 games, 50%
      stat('d2d4', 300, 80, 220), // 600 games, best score
      stat('c2c4', 40, 20, 60), // 120, weak score
      stat('b2b3', 20, 0, 10), // 30 games (< 5% share, but >= 1%)
      stat('g2g4', 3, 0, 9), // tiny and bad
    ];

    test('classifies expected / repertoire / recommended / book / mistake', () {
      MoveVerdict j(String played, {Set<String> rep = const {}}) => judgeOpeningMove(
            pos: pos,
            expectedUci: 'e2e4',
            playedUci: played,
            repertoireMoves: rep,
            bookMoves: book,
          );
      expect(j('e2e4').kind, MoveVerdictKind.expected);
      expect(j('c2c4', rep: {'c2c4'}).kind, MoveVerdictKind.repertoire);
      expect(j('d2d4').kind, MoveVerdictKind.recommended);
      expect(j('c2c4').kind, MoveVerdictKind.book);
      expect(j('b2b3').kind, MoveVerdictKind.book);
      final bad = j('h2h4');
      expect(bad.kind, MoveVerdictKind.mistake);
      expect(bad.isAlternative, isFalse);
      expect(j('d2d4').canSwitchLine, isTrue);
      expect(j('c2c4', rep: {'c2c4'}).canSwitchLine, isFalse);
    });

    test('mistake cost comes from book score or engine, not a fixed 150', () {
      final low = judgeOpeningMove(
        pos: pos,
        expectedUci: 'd2d4',
        playedUci: 'g2g4',
        bookMoves: book,
      );
      expect(low.kind, MoveVerdictKind.mistake);
      expect(low.cpLoss, isNotNull);
      expect(low.cpLoss, greaterThan(100));
      final engine = judgeOpeningMove(
        pos: pos,
        expectedUci: 'e2e4',
        playedUci: 'f2f3',
        engineBestUci: 'e2e4',
        engineCpLoss: 87,
      );
      expect(engine.kind, MoveVerdictKind.mistake);
      expect(engine.cpLoss, 87);
      final best = judgeOpeningMove(
        pos: pos,
        expectedUci: 'e2e4',
        playedUci: 'g1f3',
        engineBestUci: 'g1f3',
        engineCpLoss: 0,
      );
      expect(best.kind, MoveVerdictKind.engineBest);
      expect(best.isAlternative, isTrue);
    });

    test('messages exist in Arabic and English for every verdict', () {
      for (final k in MoveVerdictKind.values) {
        final v = MoveVerdict(kind: k, playedUci: 'e2e4', playedSan: 'e4', cpLoss: 120);
        expect(v.message(true), matches(RegExp(r'[؀-ۿ]')));
        expect(v.title(true), matches(RegExp(r'[؀-ۿ]')));
        expect(v.message(false), isNot(matches(RegExp(r'[؀-ۿ]'))));
      }
    });

    test('switch to this line after a book move replaces the line', () async {
      final c = await _container();
      addTearDown(c.dispose);
      final a = _line('s_a', Side.white, const ['e2e4', 'e7e5', 'g1f3']);
      final ctrl = c.read(openingsControllerProvider.notifier);
      final aid = ctrl.addLineToRepertoire(a);
      _onlyRepertoire(c, {aid});
      await _learnCleanly(c, a);
      await _makeAllDue(c);
      final ctrl2 = c.read(openingsControllerProvider.notifier);
      ctrl2.startSession(OpeningSessionMode.rehearse);
      await ctrl2.onFlashUserMove(Move.parse('d2d4')!);
      var s = c.read(openingsControllerProvider);
      expect(s.lastVerdict!.isAlternative, isTrue);
      expect(s.lastVerdict!.canSwitchLine, isTrue);
      // An alternative is not a lapse.
      expect(s.deck[userPositionsOfLine(a).first.fen4]!.lapses, 0);
      final target = ctrl2.switchToPlayedMove();
      expect(target, isNotNull);
      expect(target!.movesUci.first, 'd2d4');
      s = c.read(openingsControllerProvider);
      expect(s.repertoireIds, isNot(contains(aid)));
      expect(s.repertoireIds, contains(target.id));
      expect(s.currentFlashItem!.line.id, target.id);
      expect(s.currentFlashItem!.mode, FlashItemMode.learn);
    });
  });

  group('Opening ranks', () {
    PositionDeck learnAll(Iterable<OpeningLine> lines, int level) {
      var deck = PositionDeck.empty;
      for (final l in lines) {
        for (final p in userPositionsOfLine(l)) {
          deck = deck.put(PositionCard(fen4: p.fen4, expectedUci: p.expectedUci, level: level));
        }
      }
      return deck;
    }

    final w = _line('k_w', Side.white, const ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'f8c5', 'c2c3', 'g8f6'],
        name: 'Italian Game');
    final b1 = _line('k_b1', Side.black, const ['e2e4', 'c7c5', 'g1f3', 'd7d6', 'd2d4', 'c5d4', 'f3d4', 'g8f6'],
        name: 'Sicilian Defense');
    final b2 = _line('k_b2', Side.black, const ['d2d4', 'g8f6', 'c2c4', 'g7g6', 'b1c3', 'f8g7', 'e2e4', 'd7d6'],
        name: "King's Indian Defense");

    test('one review per line (level 1-2) never ranks up', () {
      final r = computeOpeningRanks(repertoire: [w, b1, b2], deck: learnAll([w, b1, b2], 2));
      expect(r.rank, 0);
      expect(r.systems.every((s) => s.rank == 0), isTrue);
    });

    test('overall rank needs 1 White and 2 Black openings', () {
      final onlyW = computeOpeningRanks(repertoire: [w, b1, b2], deck: learnAll([w, b1], 5));
      expect(onlyW.bestWhite!.rank, greaterThan(0));
      expect(onlyW.rank, 0, reason: 'second Black opening not ranked');
      final all = computeOpeningRanks(repertoire: [w, b1, b2], deck: learnAll([w, b1, b2], 5));
      expect(all.rank, 1); // 4 positions each -> Beginner (top 3)
      expect(all.systems.first.positionsToNext, greaterThanOrEqualTo(0));
      expect(all.systems.first.missingPositionsForNext, 2); // Novice needs 6
    });

    test('rank test samples only the user positions, up to 50', () {
      final lines = <OpeningLine>[w, b1, b2];
      final deck = learnAll(lines, 3);
      final items = sampleRankTestPositions(learnedLines: lines, deck: deck, random: math.Random(1));
      expect(items.length, 12);
      for (final i in items) {
        expect(deck[i.fen4], isNotNull);
      }
      expect(items.length, lessThanOrEqualTo(kRankTestMaxPositions));
      expect(rankTestPassed(43, 50), isTrue);
      expect(rankTestPassed(42, 50), isFalse);
    });

    test('rank XP is granted once per rank', () {
      expect(rankTestXpFor(rank: 1, alreadyAwardedRank: 0), 50);
      expect(rankTestXpFor(rank: 1, alreadyAwardedRank: 1), 0);
      expect(rankTestXpFor(rank: 3, alreadyAwardedRank: 1), 250);
    });

    test('controller rank test: 50-cap, one try, XP not farmable, 24h cooldown', () async {
      final now = DateTime.now().toUtc();
      final lines = [w, b1, b2];
      final deck = <String, dynamic>{};
      for (final l in lines) {
        for (final p in userPositionsOfLine(l)) {
          deck[p.fen4] = PositionCard(
            fen4: p.fen4,
            expectedUci: p.expectedUci,
            lineIds: [l.id],
            level: 5,
            dueAtIso: now.add(const Duration(days: 1)).toIso8601String(),
          ).toJson();
        }
      }
      final c = await _container({
        'openings_repertoire_ids': ['k_w', 'k_b1', 'k_b2'],
        'openings_custom_lines': jsonEncode([for (final l in lines) l.toJson()]),
        OpeningTrainingStore.kPositionDeck: jsonEncode(deck),
        OpeningTrainingStore.kLearnedLines: jsonEncode({for (final l in lines) l.id: now.toIso8601String()}),
      });
      addTearDown(c.dispose);
      final ctrl = c.read(openingsControllerProvider.notifier);
      expect(ctrl.openingRanks.rank, 1);
      expect(ctrl.canStartRankTest, isTrue);

      Future<void> runTest({required bool allCorrect}) async {
        ctrl.startRankTest(random: math.Random(3));
        var s = c.read(openingsControllerProvider);
        expect(s.sessionMode, OpeningSessionMode.rankTest);
        expect(s.flashItems.length, 12);
        while (c.read(openingsControllerProvider).currentFlashItem != null) {
          s = c.read(openingsControllerProvider);
          final item = s.currentFlashItem!;
          final expected = item.line.movesUci[s.flashCursor];
          final move = allCorrect ? expected : (expected == 'h2h3' ? 'a2a3' : (s.flashPos.turn == Side.white ? 'h2h3' : 'h7h6'));
          await ctrl.onFlashUserMove(Move.parse(move)!);
          expect(c.read(openingsControllerProvider).flashStatus, FlashStatus.completed);
          ctrl.nextFlashCard();
        }
      }

      final xp0 = c.read(userStatsProvider).xp;
      await runTest(allCorrect: true);
      var summary = c.read(openingsControllerProvider).lastSummary!;
      expect(summary.rankTestPassed, isTrue);
      expect(summary.rankTestXp, 50);
      expect(c.read(userStatsProvider).xp, xp0 + 50);
      expect(c.read(openingsControllerProvider).rankTestPassedRank, 1);

      await runTest(allCorrect: true);
      summary = c.read(openingsControllerProvider).lastSummary!;
      expect(summary.rankTestPassed, isTrue);
      expect(summary.rankTestXp, 0, reason: 'XP once per rank');
      expect(c.read(userStatsProvider).xp, xp0 + 50);

      await runTest(allCorrect: false);
      expect(c.read(openingsControllerProvider).lastSummary!.rankTestPassed, isFalse);
      expect(ctrl.canStartRankTest, isFalse, reason: '24h cooldown after a fail');
    });
  });
}
