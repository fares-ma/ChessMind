import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/data/puzzles_database_loader.dart';
import 'package:chessmind/features/profile/ranks_and_badges.dart';
import 'package:chessmind/features/puzzles/puzzles_controller.dart';
import 'package:chessmind/data/puzzles_data.dart';
import 'package:chessmind/features/puzzles/puzzles_screen.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Puzzles v2 dataset verification (144 puzzles / 12 themes)', () {
    test('kPuzzleThemes has exact 12 expected themes', () {
      expect(kPuzzleThemes, const <String>[
        'mateIn1',
        'mateIn2',
        'mateIn3',
        'fork',
        'pin',
        'skewer',
        'discoveredAttack',
        'sacrifice',
        'deflection',
        'backRank',
        'trappedPiece',
        'endgame',
      ]);
      expect(kPuzzleThemes.length, 12);
    });

    test('contains 144 puzzles with unique IDs and 12 per theme', () {
      expect(kChessPuzzles.length, 144);
      final ids = kChessPuzzles.map((p) => p.id).toList();
      expect(ids.toSet().length, 144, reason: 'All puzzle IDs must be unique');

      for (final theme in kPuzzleThemes) {
        final count = kChessPuzzles.where((p) => p.theme == theme).length;
        expect(count, 12, reason: 'Theme $theme should have exactly 12 puzzles');
      }

      // Ensure all 48 original puzzle IDs remain intact.
      const legacyPrefixes = ['m1', 'm2', 'fk', 'pn', 'da', 'sc', 'df', 'eg'];
      for (final prefix in legacyPrefixes) {
        for (var i = 1; i <= 6; i++) {
          expect(
            ids.contains('${prefix}_$i'),
            isTrue,
            reason: 'Legacy puzzle ${prefix}_$i must be preserved',
          );
        }
      }
    });

    test('every puzzle has bilingual titles, hints, and valid rating', () {
      for (final puzzle in kChessPuzzles) {
        expect(puzzle.title(true).trim(), isNotEmpty, reason: '${puzzle.id} titleAr');
        expect(puzzle.title(false).trim(), isNotEmpty, reason: '${puzzle.id} titleEn');
        expect(puzzle.hintText(true).trim(), isNotEmpty, reason: '${puzzle.id} hintAr');
        expect(puzzle.hintText(false).trim(), isNotEmpty, reason: '${puzzle.id} hintEn');
        expect(puzzle.rating, inInclusiveRange(400, 2600), reason: '${puzzle.id} rating');
        expect(
          kPuzzleThemes.contains(puzzle.theme),
          isTrue,
          reason: 'Puzzle ${puzzle.id} has unknown theme ${puzzle.theme}',
        );
      }
    });

    test('every puzzle FEN and UCI move sequence is legal and mates are verified', () {
      final errors = <String>[];
      for (final puzzle in kChessPuzzles) {
        try {
          Position pos = Chess.fromSetup(Setup.parseFen(puzzle.fen));
          if (puzzle.movesUci.length < 2 || !puzzle.movesUci.length.isEven) {
            errors.add('${puzzle.id}: bad length ${puzzle.movesUci.length}');
            continue;
          }
          if (puzzle.theme == 'mateIn1' && puzzle.movesUci.length != 2) {
            errors.add('${puzzle.id}: mateIn1 length ${puzzle.movesUci.length}');
          } else if (puzzle.theme == 'mateIn2' && puzzle.movesUci.length != 4) {
            errors.add('${puzzle.id}: mateIn2 length ${puzzle.movesUci.length}');
          } else if (puzzle.theme == 'mateIn3' && puzzle.movesUci.length != 6) {
            errors.add('${puzzle.id}: mateIn3 length ${puzzle.movesUci.length}');
          }

          var ok = true;
          for (var i = 0; i < puzzle.movesUci.length; i++) {
            final uci = puzzle.movesUci[i];
            final move = Move.parse(uci);
            if (move == null) {
              errors.add('${puzzle.id}: bad UCI $uci at $i');
              ok = false;
              break;
            }
            if (!pos.isLegal(move)) {
              errors.add('${puzzle.id}: illegal move $uci at $i (fen=${pos.fen})');
              ok = false;
              break;
            }
            pos = pos.playUnchecked(
              move is NormalMove ? pos.normalizeMove(move) : move,
            );
          }

          if (ok &&
              (puzzle.theme == 'mateIn1' ||
                  puzzle.theme == 'mateIn2' ||
                  puzzle.theme == 'mateIn3' ||
                  puzzle.theme == 'backRank') &&
              !pos.isCheckmate) {
            errors.add('${puzzle.id} (${puzzle.theme}): did not end in checkmate (fen=${pos.fen})');
          }
        } catch (e) {
          errors.add('${puzzle.id}: exception $e');
        }
      }
      expect(errors, isEmpty, reason: errors.join('\n'));
    });
  });

  group('UserStats streak & v2 profile metrics', () {
    test('currentStreakAt counts consecutive days ending today or yesterday', () {
      final today = DateTime.utc(2026, 11, 30);
      final statsToday = UserStats(
        dailyActivity: {
          UserStats.dateKey(DateTime.utc(2026, 11, 27)): 1,
          UserStats.dateKey(DateTime.utc(2026, 11, 28)): 2,
          UserStats.dateKey(DateTime.utc(2026, 11, 29)): 3,
          UserStats.dateKey(DateTime.utc(2026, 11, 30)): 1,
        },
      );
      expect(statsToday.currentStreakAt(today), 4);
      expect(statsToday.longestDailyStreak, 4);
      expect(statsToday.activeDaysCount, 4);

      final statsYesterdayOnly = UserStats(
        dailyActivity: {
          UserStats.dateKey(DateTime.utc(2026, 11, 28)): 1,
          UserStats.dateKey(DateTime.utc(2026, 11, 29)): 2,
        },
      );
      expect(statsYesterdayOnly.currentStreakAt(today), 2);
      expect(statsYesterdayOnly.longestDailyStreak, 2);

      final statsBroken = UserStats(
        dailyActivity: {
          UserStats.dateKey(DateTime.utc(2026, 11, 25)): 2,
          UserStats.dateKey(DateTime.utc(2026, 11, 26)): 2,
          UserStats.dateKey(DateTime.utc(2026, 11, 27)): 2,
        },
      );
      expect(statsBroken.currentStreakAt(today), 0);
      expect(statsBroken.longestDailyStreak, 3);
    });

    test('longestDailyStreak finds max contiguous run across gaps', () {
      final stats = UserStats(
        dailyActivity: {
          '2026-11-01': 1,
          '2026-11-02': 2,
          '2026-11-04': 1,
          '2026-11-05': 3,
          '2026-11-06': 1,
          '2026-11-07': 4,
          '2026-11-10': 0,
        },
      );
      expect(stats.longestDailyStreak, 4);
      expect(stats.activeDaysCount, 6);
    });

    test('UserStats preserves puzzleRushBest and xp via copyWith', () {
      const initial = UserStats(puzzleRushBest: 5, xp: 120);
      final updated = initial.copyWith(puzzleRushBest: 14, xp: 240);
      expect(updated.puzzleRushBest, 14);
      expect(updated.xp, 240);
    });
  });

  group('Ranks, Achievements, Streak Calendar & Puzzle Rush', () {
    test('rankForXp & progressToNextRank compute 10 ranks accurately', () {
      expect(kChessRanks.length, 10);
      expect(rankForXp(0).id, 'starter');
      expect(rankForXp(100).id, 'beginner');
      expect(rankForXp(6000).id, 'legend');
      expect(nextRankForXp(6000), isNull);
      expect(progressToNextRank(50), closeTo(0.5, 0.01));
      expect(progressToNextRank(7000), 1.0);
    });

    test('StreakCalendarHelper builds 16x7 cells and achievements unlock', () {
      final today = DateTime.utc(2026, 11, 30);
      final weeks = StreakCalendarHelper.buildWeeks(
        {UserStats.dateKey(today): 4},
        weeks: 16,
        now: today,
      );
      expect(weeks.length, 16);
      expect(weeks.first.length, 7);
      expect(weeks.last.last.level, 3);

      final stats = UserStats(
        puzzlesSolvedIds: {'p1'},
        completedLessonIds: {'l1'},
        puzzleRushBest: 12,
      );
      final unlockedIds = unlockedAchievements(stats).map((a) => a.id).toSet();
      expect(unlockedIds, containsAll(['first_puzzle', 'courses_1', 'rush_10']));
    });

    test('PuzzlesController Puzzle Rush ends after 3 strikes and saves best', () async {
      SharedPreferences.setMockInitialValues({
        'settings_sound': false,
        'settings_haptics': false,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(puzzlesControllerProvider.notifier);
      ctrl.toggleRushMode();
      ctrl.startPuzzleRush();

      expect(container.read(puzzlesControllerProvider).rushActive, isTrue);
      expect(container.read(puzzlesControllerProvider).rushStrikesLeft, 3);

      // Play 3 wrong moves cleanly (pick any legal move != expected move).
      for (var i = 0; i < 3; i++) {
        final st = container.read(puzzlesControllerProvider);
        final expected = st.currentPuzzle.movesUci[st.moveCursor];
        Move? wrongMove;
        for (final entry in st.position.legalMoves.entries) {
          for (final dest in entry.value.squares) {
            final cand = NormalMove(from: entry.key, to: dest);
            if (cand.uci != expected) {
              wrongMove = cand;
              break;
            }
          }
          if (wrongMove != null) break;
        }
        expect(wrongMove, isNotNull);
        await ctrl.onUserMove(wrongMove!);
      }

      final ended = container.read(puzzlesControllerProvider);
      expect(ended.rushActive, isFalse);
      expect(ended.rushGameOver, isTrue);
      expect(ended.rushStrikesLeft, 0);
    });

    test('MoveClassification.lotusLabel returns Lotus AR and EN labels', () {
      expect(MoveClassification.book.lotusLabel(false), 'Book Move');
      expect(MoveClassification.brilliant.lotusLabel(false), 'Brilliant');
      expect(MoveClassification.best.lotusLabel(false), 'Best Move');
      expect(MoveClassification.good.lotusLabel(false), 'Good Move');
      expect(MoveClassification.inaccuracy.lotusLabel(false), 'Inaccuracy');
      expect(MoveClassification.mistake.lotusLabel(false), 'Mistake');
      expect(MoveClassification.blunder.lotusLabel(false), 'Blunder');

      expect(MoveClassification.book.lotusLabel(true), 'نقلة افتتاحية');
      expect(MoveClassification.brilliant.lotusLabel(true), 'نقلة عبقرية');
      expect(MoveClassification.best.lotusLabel(true), 'الأفضل');
      expect(MoveClassification.good.lotusLabel(true), 'نقلة جيدة');
      expect(MoveClassification.inaccuracy.lotusLabel(true), 'غير دقيقة');
      expect(MoveClassification.mistake.lotusLabel(true), 'خطأ');
      expect(MoveClassification.blunder.lotusLabel(true), 'خطأ فادح');
    });

    test('SettingsNotifier.setAppIcon persists all 7 AppIconOption values', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      expect(container.read(settingsProvider).appIcon, AppIconOption.classic);
      for (final icon in AppIconOption.values) {
        await container.read(settingsProvider.notifier).setAppIcon(icon);
        expect(container.read(settingsProvider).appIcon, icon);
        expect(prefs.getInt('settings_app_icon'), icon.index);
      }
    });

    testWidgets('PuzzlesScreen(embedded: true) steps Level cleanly at 393x852', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        'settings_sound': false,
        'settings_haptics': false,
      });
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.light(isArabic: false),
            home: const Scaffold(
              body: PuzzlesScreen(embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Embedded puzzles open on the Lotus-style home; start a session.
      expect(find.byKey(const ValueKey('puzzles_start')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('puzzles_start')));
      await tester.pumpAndSettle();

      expect(find.text('Mixed'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(find.text(kRatingBrackets[0].label), findsOneWidget);

      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(find.text(kRatingBrackets[1].label), findsOneWidget);

      await tester.tap(find.byIcon(Icons.remove_rounded));
      await tester.pumpAndSettle();
      expect(find.text(kRatingBrackets[0].label), findsOneWidget);
    });
  });
}
