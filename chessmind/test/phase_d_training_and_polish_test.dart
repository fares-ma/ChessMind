import 'package:chessmind/core/services/share_card_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/session_summary_dialog.dart';
import 'package:chessmind/core/widgets/starburst_celebration.dart';
import 'package:chessmind/data/binary_opening_book.dart';
import 'package:chessmind/data/opening_stats_loader.dart';
import 'package:chessmind/features/openings/dynamic_opening_course_service.dart';
import 'package:chessmind/features/openings/openings_controller.dart';
import 'package:chessmind/features/openings/openings_screen.dart';
import 'package:chessmind/features/profile/player_rarity.dart';
import 'package:chessmind/features/profile/profile_screen.dart';
import 'package:chessmind/features/train/mistake_flashcards_service.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase D — Dynamic Opening Courses, Streak Recovery, Starburst & Share', () {
    test('DynamicOpeningCourseGenerator branches opponent replies & honors preferredMovesByFen4', () async {
      // Position after 1.e4 e5 (Black played e5; now White to play move 2: Nf3 or Bc4).
      final posAfterE4E5 = Chess.initial
          .playUnchecked(Move.parse('e2e4')!)
          .playUnchecked(Move.parse('e7e5')!);
      final fen4AfterE4E5 = BinaryOpeningBook.normalizeFen4(posAfterE4E5.fen);

      Future<OpeningPositionStats?> stubLookup(
        String fen,
        List<String> prefix,
      ) async {
        final key = prefix.join(' ');
        if (key == 'e2e4') {
          return OpeningPositionStats(
            positionKey: key,
            moves: const [
              OpeningMoveStat(uci: 'e7e5', san: 'e5', whiteWins: 500, draws: 150, blackWins: 450, avgElo: 1500),
              OpeningMoveStat(uci: 'c7c5', san: 'c5', whiteWins: 420, draws: 130, blackWins: 400, avgElo: 1650),
              OpeningMoveStat(uci: 'e7e6', san: 'e6', whiteWins: 240, draws: 90, blackWins: 210, avgElo: 1550),
            ],
          );
        }
        if (key == 'e2e4 e7e5') {
          return OpeningPositionStats(
            positionKey: key,
            moves: const [
              OpeningMoveStat(uci: 'g1f3', san: 'Nf3', whiteWins: 800, draws: 200, blackWins: 600, avgElo: 1600),
              OpeningMoveStat(uci: 'f1c4', san: 'Bc4', whiteWins: 300, draws: 80, blackWins: 250, avgElo: 1450),
            ],
          );
        }
        if (key == 'e2e4 c7c5' || key == 'e2e4 e7e6') {
          return OpeningPositionStats(
            positionKey: key,
            moves: const [
              OpeningMoveStat(uci: 'g1f3', san: 'Nf3', whiteWins: 350, draws: 100, blackWins: 300, avgElo: 1600),
            ],
          );
        }
        if (key.endsWith('f1c4') || key.endsWith('g1f3')) {
          return OpeningPositionStats(
            positionKey: key,
            moves: const [
              OpeningMoveStat(uci: 'b8c6', san: 'Nc6', whiteWins: 250, draws: 80, blackWins: 220, avgElo: 1550),
              OpeningMoveStat(uci: 'g8f6', san: 'Nf6', whiteWins: 180, draws: 60, blackWins: 170, avgElo: 1550),
            ],
          );
        }
        return null;
      }

      // Override White's reply after 1.e4 e5 to f1c4 (instead of book's top g1f3).
      final whiteLines = await DynamicOpeningCourseGenerator.generate(
        titleEn: "King's Pawn Prep",
        titleAr: 'تحضير 1.e4',
        eco: 'C20',
        seedMovesUci: const ['e2e4'],
        playerSide: Side.white,
        targetLines: 12,
        maxPly: 4,
        preferredMovesByFen4: {fen4AfterE4E5: 'f1c4'},
        lookup: stubLookup,
      );

      expect(whiteLines.length, greaterThanOrEqualTo(3));
      expect(whiteLines.every((l) => l.side == Side.white), isTrue);
      // Every e2e4 e7e5 line must play f1c4 per the user's preferred-move override!
      final e5Branches = whiteLines
          .where((l) => l.movesUci.length >= 3 && l.movesUci[1] == 'e7e5')
          .toList();
      expect(e5Branches, isNotEmpty);
      expect(e5Branches.every((l) => l.movesUci[2] == 'f1c4'), isTrue);

      // Black course from 1.e4 branches against White's candidate continuations.
      final blackLines = await DynamicOpeningCourseGenerator.generate(
        titleEn: 'Defense vs 1.e4',
        eco: 'B00',
        seedMovesUci: const ['e2e4'],
        playerSide: Side.black,
        targetLines: 8,
        maxPly: 4,
        lookup: stubLookup,
      );
      expect(blackLines, isNotEmpty);
      expect(blackLines.every((l) => l.side == Side.black), isTrue);
    });

    test('classifyOpeningConfidence maps 4 states & learn-phase errors stay out of Mistake Bucket', () async {
      expect(classifyOpeningConfidence(null), OpeningConfidenceState.newCard);
      expect(
        classifyOpeningConfidence(const FlashCardProgress(lineId: 'a', totalReviews: 0)),
        OpeningConfidenceState.newCard,
      );
      expect(
        classifyOpeningConfidence(const FlashCardProgress(lineId: 'a', repetitions: 0, totalReviews: 2)),
        OpeningConfidenceState.mistake,
      );
      expect(
        classifyOpeningConfidence(const FlashCardProgress(lineId: 'a', repetitions: 1, totalReviews: 2, correctReviews: 2)),
        OpeningConfidenceState.unsure,
      );
      expect(
        classifyOpeningConfidence(const FlashCardProgress(lineId: 'a', repetitions: 3, totalReviews: 3, correctReviews: 3)),
        OpeningConfidenceState.mastered,
      );

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(openingsControllerProvider.notifier);
      ctrl.startFlashSession(practiceAll: true);
      final card = container.read(openingsControllerProvider).currentFlashCard;
      expect(card, isNotNull);

      final oState = container.read(openingsControllerProvider);
      final expectedUci = card!.movesUci[oState.flashCursor];
      final legalMoves = makeLegalMoves(oState.flashPos);
      Move? wrongMove;
      for (final entry in legalMoves.entries) {
        for (final dest in entry.value) {
          final cand = NormalMove(from: entry.key, to: dest);
          if (cand.uci != expectedUci) {
            wrongMove = cand;
            break;
          }
        }
        if (wrongMove != null) break;
      }
      expect(wrongMove, isNotNull);
      await ctrl.onFlashUserMove(wrongMove!);

      // A never-learned line starts in the learn phase: errors there are
      // part of learning and must NOT create personal mistake cards
      // (old behaviour = audit bug A3-c). Mistakes on *learned* lines are
      // covered by qa_h_openings_training_test ("a real mistake lapses...").
      final stats = container.read(userStatsProvider);
      expect(stats.mistakeCards.values.where((c) => c.bucket == MistakeBucket.mistake), isEmpty);
    });

    test('Forgiving Streak Score can recover yesterday once and prevents same-day repeat', () async {
      final now = DateTime(2026, 12, 8, 12, 0);
      final twoDaysAgo = UserStats.dateKey(now.subtract(const Duration(days: 2)));
      final todayKey = UserStats.dateKey(now);

      expect(
        PlayerRarityCalculator.canRecoverYesterday(
          streakScore: 5,
          lastTrainedDateKey: twoDaysAgo,
          todayDateKey: todayKey,
          dailyActivity: {twoDaysAgo: 2},
          lastRecoveryDateKey: null,
        ),
        isTrue,
      );

      SharedPreferences.setMockInitialValues({
        'stats_streak_score': 5,
        'stats_last_trained_date': twoDaysAgo,
        'stats_daily_activity': '{"$twoDaysAgo":2}',
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(userStatsProvider.notifier);
      expect(container.read(userStatsProvider).canRecoverYesterdayAt(now), isTrue);

      final ok = notifier.recoverYesterdayStreak(now: now);
      expect(ok, isTrue);

      final after = container.read(userStatsProvider);
      expect(after.streakScore, greaterThanOrEqualTo(5));
      expect(after.canRecoverYesterdayAt(now), isFalse);
      // Second recovery attempt on the same day must be rejected.
      expect(notifier.recoverYesterdayStreak(now: now), isFalse);
    });

    test('Streak recovery cannot be chained day after day without training', () {
      final today = DateTime(2026, 12, 10, 12);
      String k(int daysAgo) =>
          UserStats.dateKey(today.subtract(Duration(days: daysAgo)));

      // Day-before-yesterday was a recovered (not trained) day and a recovery
      // happened yesterday: must not be recoverable again.
      expect(
        PlayerRarityCalculator.canRecoverYesterday(
          streakScore: 6,
          lastTrainedDateKey: k(2),
          todayDateKey: k(0),
          dailyActivity: {k(3): 1, k(2): 1},
          lastRecoveryDateKey: k(1),
        ),
        isFalse,
      );
      // Two missed days in a row cannot be recovered.
      expect(
        PlayerRarityCalculator.canRecoverYesterday(
          streakScore: 6,
          lastTrainedDateKey: k(3),
          todayDateKey: k(0),
          dailyActivity: {k(3): 1},
          lastRecoveryDateKey: null,
        ),
        isFalse,
      );
      // Training today keeps the offer for a single missed yesterday.
      expect(
        PlayerRarityCalculator.canRecoverYesterday(
          streakScore: 6,
          lastTrainedDateKey: k(0),
          todayDateKey: k(0),
          dailyActivity: {k(2): 1, k(0): 1},
          lastRecoveryDateKey: null,
        ),
        isTrue,
      );
    });

    testWidgets('StarburstCelebrationOverlay, SessionSummaryDialog, ProfileScreen & OpeningsScreen render cleanly at 390x844', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      final twoDaysAgo = UserStats.dateKey(now.subtract(const Duration(days: 2)));
      SharedPreferences.setMockInitialValues({
        'settings_locale': 'en',
        'settings_onboarding_done': true,
        'stats_xp': 450,
        'stats_streak_score': 6,
        'stats_last_trained_date': twoDaysAgo,
        'stats_daily_activity': '{"$twoDaysAgo":2}',
      });
      final prefs = await SharedPreferences.getInstance();

      // 1) ProfileScreen renders Player Card Share CTA + Recover Yesterday card cleanly.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.light(accent: AppAccentTheme.lotusOrange, isArabic: false),
            home: const ProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.ios_share_rounded), findsOneWidget);
      expect(find.text('Recover'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2) StarburstCelebrationOverlay + SessionSummaryDialog settle without timeout.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.light(accent: AppAccentTheme.lotusOrange, isArabic: false),
            home: const Scaffold(
              body: SessionSummaryDialog(
                titleAr: 'مكتمل',
                titleEn: 'Lesson Completed!',
                xpEarned: 25,
                accuracyPct: 92.0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(StarburstCelebrationOverlay), findsOneWidget);
      expect(find.text('Lesson Completed!'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 3) ShareCardService captures valid PNG header bytes from a RepaintBoundary.
      final cardKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: cardKey,
                child: Container(
                  width: 140,
                  height: 80,
                  color: AppColors.lotusOrange,
                  alignment: Alignment.center,
                  child: const Text('ChessMind Card'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final pngBytes = await tester.runAsync(
        () => ShareCardService.capturePngBytes(cardKey, pixelRatio: 1.0),
      );
      expect(pngBytes, isNotNull);
      expect(pngBytes!.length, greaterThan(16));
      expect(pngBytes.sublist(0, 4), equals(const [137, 80, 78, 71]));

      // 4) OpeningsScreen renders cleanly on 390x844 phone viewport.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.light(accent: AppAccentTheme.lotusOrange, isArabic: false),
            home: const OpeningsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.playlist_add_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
