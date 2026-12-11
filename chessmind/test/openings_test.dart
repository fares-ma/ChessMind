import 'dart:convert';

import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/features/openings/openings_controller.dart';
import 'package:chessmind/features/openings/openings_screen.dart';
import 'package:chessmind/features/openings/training/flash_session.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Openings dataset verification', () {
    test('contains at least 60 distinct authentic ECO openings', () {
      expect(kOpeningLines.length, greaterThanOrEqualTo(60));

      final ids = kOpeningLines.map((e) => e.id).toSet();
      expect(ids.length, kOpeningLines.length, reason: 'IDs must be unique');

      final ecoPattern = RegExp(r'^[A-E][0-9]{2}$');
      for (final line in kOpeningLines) {
        expect(
          ecoPattern.hasMatch(line.eco),
          isTrue,
          reason: 'Invalid ECO code ${line.eco} on ${line.id}',
        );
        expect(line.nameAr.trim(), isNotEmpty);
        expect(line.nameEn.trim(), isNotEmpty);
        expect(line.ideaAr.trim(), isNotEmpty);
        expect(line.ideaEn.trim(), isNotEmpty);
        expect(line.keyTrapAr.trim(), isNotEmpty);
        expect(line.keyTrapEn.trim(), isNotEmpty);
        expect(line.difficulty, inInclusiveRange(1, 3));
      }

      expect(
        kOpeningLines.any((l) => l.side == Side.white),
        isTrue,
        reason: 'Must include White repertoire lines',
      );
      expect(
        kOpeningLines.any((l) => l.side == Side.black),
        isTrue,
        reason: 'Must include Black repertoire lines',
      );
    });

    test('every opening movesUci is legal and movesSan matches dartchess', () {
      for (final line in kOpeningLines) {
        expect(
          line.movesUci.length,
          line.movesSan.length,
          reason: 'SAN/UCI length mismatch on ${line.id}',
        );
        expect(line.movesUci, isNotEmpty, reason: '${line.id} has no moves');

        Position pos = Chess.initial;
        for (var i = 0; i < line.movesUci.length; i++) {
          final uci = line.movesUci[i];
          final move = Move.parse(uci);
          expect(move, isNotNull, reason: '${line.id} bad UCI $uci at $i');
          expect(
            pos.isLegal(move!),
            isTrue,
            reason:
                '${line.id} illegal move $uci at index $i (fen=${pos.fen})',
          );

          final norm = move is NormalMove ? pos.normalizeMove(move) : move;
          final (nextPos, expectedSan) = pos.makeSan(norm);
          expect(
            line.movesSan[i],
            expectedSan,
            reason:
                '${line.id} SAN mismatch at $i: got ${line.movesSan[i]}, expected $expectedSan',
          );
          pos = nextPos;
        }
      }
    });

    test('detectOpeningFromUci returns longest matching prefix or exact match', () {
      expect(detectOpeningFromUci(const []), isNull);

      final italian = detectOpeningFromUci(
        const ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4'],
      );
      expect(italian?.id, 'italian_game');

      final giuocoPlusExtra = detectOpeningFromUci(
        const [
          'e2e4',
          'e7e5',
          'g1f3',
          'b8c6',
          'f1c4',
          'f8c5',
          'c2c3',
          'g8f6',
          'd2d3',
        ],
      );
      expect(giuocoPlusExtra?.id, 'giuoco_piano');

      final najdorf = detectOpeningFromUci(
        const [
          'e2e4',
          'c7c5',
          'g1f3',
          'd7d6',
          'd2d4',
          'c5d4',
          'f3d4',
          'g8f6',
          'b1c3',
          'a7a6',
        ],
      );
      expect(najdorf?.id, 'sicilian_najdorf');
    });

    test('candidateOpeningMoves returns legal next book moves in the tree', () {
      final rootCandidates = candidateOpeningMoves(const []);
      expect(rootCandidates, isNotEmpty);
      expect(rootCandidates.any((c) => c.uci == 'e2e4' && c.san == 'e4'), isTrue);
      expect(rootCandidates.any((c) => c.uci == 'd2d4' && c.san == 'd4'), isTrue);

      final afterNc6 = candidateOpeningMoves(
        const ['e2e4', 'e7e5', 'g1f3', 'b8c6'],
      );
      final ucis = afterNc6.map((c) => c.uci).toSet();
      expect(ucis, containsAll(['f1c4', 'f1b5', 'd2d4', 'b1c3']));
    });
  });

  group('SM-2 Spaced Repetition', () {
    final now = DateTime.utc(2026, 11, 30, 12);

    test('quality >= 3 increments repetitions and intervals 1 -> 6 -> scaled', () {
      const initial = FlashCardProgress(lineId: 'italian_game');
      expect(initial.masteryPct, 0.0);
      expect(initial.isDue(now), isTrue);

      final r1 = applySm2Review(initial, 4, now);
      expect(r1.repetitions, 1);
      expect(r1.intervalDays, 1);
      expect(r1.totalReviews, 1);
      expect(r1.correctReviews, 1);
      expect(r1.isDue(now), isFalse);
      expect(r1.isDue(now.add(const Duration(days: 1))), isTrue);

      final r2 = applySm2Review(r1, 5, now.add(const Duration(days: 1)));
      expect(r2.repetitions, 2);
      expect(r2.intervalDays, 6);
      expect(r2.correctReviews, 2);

      final expectedR3Interval = (6 * r2.easeFactor).round();
      final r3 = applySm2Review(r2, 4, now.add(const Duration(days: 7)));
      expect(r3.repetitions, 3);
      expect(r3.intervalDays, expectedR3Interval);
      expect(r3.intervalDays, greaterThan(6));
      expect(r3.masteryPct, greaterThan(70.0));
    });

    test('quality < 3 resets repetitions to 0 and intervalDays to 1', () {
      const progressed = FlashCardProgress(
        lineId: 'sicilian_najdorf',
        repetitions: 4,
        intervalDays: 22,
        easeFactor: 2.5,
        dueAtIso: '2026-11-30T00:00:00Z',
        totalReviews: 4,
        correctReviews: 4,
      );

      final lapsed = applySm2Review(progressed, 2, now);
      expect(lapsed.repetitions, 0);
      expect(lapsed.intervalDays, 1);
      expect(lapsed.totalReviews, 5);
      expect(lapsed.correctReviews, 4);
      expect(lapsed.easeFactor, greaterThanOrEqualTo(1.3));

      // Repeated failures clamp easeFactor at 1.3 minimum
      var card = lapsed;
      for (var i = 0; i < 10; i++) {
        card = applySm2Review(card, 0, now);
      }
      expect(card.easeFactor, closeTo(1.3, 0.0001));
    });
  });

  group('OpeningsController behavior', () {
    Future<ProviderContainer> createContainer() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      return ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          soundServiceProvider.overrideWithValue(_NoopSoundService()),
        ],
      );
    }

    test('pre-seeds 6 starter repertoire lines (3 White, 3 Black)', () async {
      final container = await createContainer();
      addTearDown(container.dispose);

      final state = container.read(openingsControllerProvider);
      expect(state.repertoireLines.length, 6);
      expect(
        state.repertoireLines.where((l) => l.side == Side.white).length,
        3,
      );
      expect(
        state.repertoireLines.where((l) => l.side == Side.black).length,
        3,
      );
      // Never-learned lines are NEW (learn phase first), not due for recall.
      // The old expectation (6 due) was the "test before teaching" bug.
      expect(state.dueCount, 0);
      expect(state.newLines.length, 6);
    });

    test('Explorer move, undo, reset, load, and custom line work', () async {
      final container = await createContainer();
      addTearDown(container.dispose);

      final ctrl = container.read(openingsControllerProvider.notifier);
      ctrl.playExplorerMove('e2e4');
      ctrl.playExplorerMove('e7e5');
      expect(container.read(openingsControllerProvider).explorerMovesSan, [
        'e4',
        'e5',
      ]);

      ctrl.undoExplorerMove();
      expect(container.read(openingsControllerProvider).explorerMovesSan, [
        'e4',
      ]);

      ctrl.resetExplorer();
      expect(
        container.read(openingsControllerProvider).explorerMovesUci,
        isEmpty,
      );

      final ok = ctrl.addCustomLine(
        nameEn: 'My Vienna Prep',
        side: Side.white,
        movesUci: const ['e2e4', 'e7e5', 'b1c3'],
      );
      expect(ok, isTrue);
      expect(container.read(openingsControllerProvider).customLines.length, 1);
      expect(
        container.read(openingsControllerProvider).repertoireLines.length,
        7,
      );
    });

    /// Marks every position card as due (simulates time passing).
    Future<void> makeAllDue(ProviderContainer c) async {
      final prefs = c.read(sharedPreferencesProvider);
      final raw = prefs.getString('openings_position_deck_v1') ?? '{}';
      final deck = jsonDecode(raw) as Map<String, dynamic>;
      for (final v in deck.values) {
        (v as Map<String, dynamic>)['due'] =
            DateTime.now().toUtc().subtract(const Duration(minutes: 1)).toIso8601String();
      }
      await prefs.setString('openings_position_deck_v1', jsonEncode(deck));
      c.invalidate(openingsControllerProvider);
    }

    test('Flash Mode: Black line is learned first, then reviewed per position', () async {
      final container = await createContainer();
      addTearDown(container.dispose);

      final ctrl = container.read(openingsControllerProvider.notifier);
      final ok = ctrl.addCustomLine(
        nameEn: 'Quick Black Test',
        side: Side.black,
        movesUci: const ['e2e4', 'c7c5'],
      );
      expect(ok, isTrue);

      final customCard =
          container.read(openingsControllerProvider).customLines.single;
      for (final id
          in List<String>.from(
            container.read(openingsControllerProvider).repertoireIds,
          )) {
        if (id != customCard.id) {
          ctrl.toggleRepertoire(id);
        }
      }

      ctrl.startFlashSession();
      final started = container.read(openingsControllerProvider);
      expect(started.currentFlashCard?.id, customCard.id);
      expect(started.currentFlashItem?.mode, FlashItemMode.learn);
      // White's 1.e4 should already be auto-played so it is Black's turn!
      expect(started.flashPos.turn, Side.black);
      expect(started.flashCursor, 1);

      // Guided -> unguided (wrong book move recorded) -> fix -> replay.
      await ctrl.onFlashUserMove(Move.parse('c7c5')!);
      expect(container.read(openingsControllerProvider).learnPhase,
          LearnPhase.unguided);
      await ctrl.onFlashUserMove(Move.parse('e7e5')!);
      expect(
        container.read(openingsControllerProvider).flashStatus,
        FlashStatus.wrong,
      );
      await ctrl.onFlashUserMove(Move.parse('c7c5')!);
      expect(container.read(openingsControllerProvider).learnPhase,
          LearnPhase.fixMistakes);
      await ctrl.onFlashUserMove(Move.parse('c7c5')!);
      expect(container.read(openingsControllerProvider).learnPhase,
          LearnPhase.replay);
      await ctrl.onFlashUserMove(Move.parse('c7c5')!);
      final learned = container.read(openingsControllerProvider);
      expect(learned.flashStatus, FlashStatus.completed);
      expect(learned.isLearned(customCard.id), isTrue);
      expect(learned.dueCount, 0, reason: 'first review is in 5 minutes');
      expect(container.read(userStatsProvider).flashReviewsCompleted, 1);

      // Five minutes later the position is due and is rehearsed.
      await makeAllDue(container);
      expect(container.read(openingsControllerProvider).dueCount, 1);
      container.read(openingsControllerProvider.notifier).startFlashSession();
      final review = container.read(openingsControllerProvider);
      expect(review.currentFlashItem?.mode, FlashItemMode.review);
      expect(review.flashCursor, 1);
      final ctrl2 = container.read(openingsControllerProvider.notifier);
      await ctrl2.onFlashUserMove(Move.parse('c7c5')!);
      final done = container.read(openingsControllerProvider);
      expect(done.flashStatus, FlashStatus.completed);
      expect(done.dueCount, 0);
      expect(done.sm2Cards[customCard.id]?.totalReviews, 2);
      expect(container.read(userStatsProvider).flashReviewsCompleted, 2);
    });

    test('Retrying a reviewed card does not re-grade its positions', () async {
      final container = await createContainer();
      addTearDown(container.dispose);
      final ctrl = container.read(openingsControllerProvider.notifier);
      ctrl.addCustomLine(
        nameEn: 'Retry Test',
        side: Side.black,
        movesUci: const ['e2e4', 'c7c5'],
      );
      final card = container.read(openingsControllerProvider).customLines.single;
      for (final id in List<String>.from(
        container.read(openingsControllerProvider).repertoireIds,
      )) {
        if (id != card.id) ctrl.toggleRepertoire(id);
      }
      // Learn cleanly (guided + unguided).
      ctrl.startFlashSession();
      await ctrl.onFlashUserMove(Move.parse('c7c5')!);
      await ctrl.onFlashUserMove(Move.parse('c7c5')!);
      expect(
        container.read(openingsControllerProvider).isLearned(card.id),
        isTrue,
      );
      await makeAllDue(container);
      final c2 = container.read(openingsControllerProvider.notifier);
      c2.startFlashSession();
      await c2.onFlashUserMove(Move.parse('c7c5')!); // graded once
      final first = container.read(openingsControllerProvider).deck.cards.values.single;

      for (var i = 0; i < 3; i++) {
        c2.retryFlashCard();
        await c2.onFlashUserMove(Move.parse('c7c5')!);
      }
      final after = container.read(openingsControllerProvider).deck.cards.values.single;
      expect(after.level, first.level);
      expect(after.dueAtIso, first.dueAtIso);
      expect(after.reviews, first.reviews);
      expect(container.read(userStatsProvider).flashReviewsCompleted, 2);
    });
  });

  group('OpeningsScreen widget smoke tests', () {
    testWidgets('renders standalone and embedded across all 3 sub-tabs without overflow', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            soundServiceProvider.overrideWithValue(_NoopSoundService()),
          ],
          child: const MaterialApp(
            home: OpeningsScreen(embedded: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(OpeningsScreen), findsOneWidget);

      // Switch to Course (Repertoire) tab and Drill (Flash Mode) tab
      await tester.tap(find.text('الدورة'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('تمرين'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('ابدأ جلسة الفلاش'));
      await tester.pumpAndSettle();

      // Embedded mode inside a Scaffold/TabBarView
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            soundServiceProvider.overrideWithValue(_NoopSoundService()),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: OpeningsScreen(embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(OpeningsScreen), findsOneWidget);
    });
  });
}
