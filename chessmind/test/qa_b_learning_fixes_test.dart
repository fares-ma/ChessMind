import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/features/train/mistake_flashcards_service.dart';
import 'package:chessmind/features/train/placement_and_roadmap.dart';
import 'package:chessmind/features/train/placement_test_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

PersonalMistakeCard _card({
  required String added,
  String? updated,
  int reps = 0,
  int points = 0,
}) =>
    PersonalMistakeCard(
      id: 'k',
      sourceTitle: 't',
      fen: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
      bestMoveUci: 'e7e5',
      playedUci: 'a7a6',
      playedSan: 'a6',
      bestSan: 'e5',
      explanationAr: '',
      explanationEn: '',
      centipawnLoss: 80,
      repetitions: reps,
      points: points,
      addedAtIso: added,
      updatedAtIso: updated ?? added,
    );

void main() {
  group('mistake flashcards XP (once per card per day)', () {
    final now = DateTime.utc(2026, 12, 10, 15);

    test('a never-reviewed card earns XP even when added today', () {
      final c = _card(added: '2026-12-10T09:00:00.000Z');
      expect(UserStatsNotifier.mistakeReviewEarnsXp(c, now), isTrue);
    });

    test('a card already reviewed today earns nothing more', () {
      final c = _card(
        added: '2026-12-01T09:00:00.000Z',
        updated: '2026-12-10T14:59:00.000Z',
        reps: 1,
        points: 2,
      );
      expect(UserStatsNotifier.mistakeReviewEarnsXp(c, now), isFalse);
      // A failed attempt today (points back to 0) still counts as reviewed.
      final failed = _card(
        added: '2026-12-01T09:00:00.000Z',
        updated: '2026-12-10T10:00:00.000Z',
      );
      expect(UserStatsNotifier.mistakeReviewEarnsXp(failed, now), isFalse);
    });

    test('the first review on a later day earns XP again', () {
      final c = _card(
        added: '2026-12-01T09:00:00.000Z',
        updated: '2026-12-09T23:00:00.000Z',
        reps: 3,
        points: 6,
      );
      expect(UserStatsNotifier.mistakeReviewEarnsXp(c, now), isTrue);
    });
  });

  group('roadmap Elo projection copy', () {
    test('does not promise the target rating faster than the 90-day forecast',
        () {
      final p = SkillCalibrator.computeEloProjection(
        currentElo: 219,
        completedItems: 1,
        totalItems: 162,
      );
      expect(p.projectedElo90d, lessThan(p.targetElo));
      // The weeks figure is about the curriculum, not the rating target.
      expect(p.summaryEn, contains('remaining curriculum'));
      expect(p.summaryEn, isNot(contains('reach ${p.targetElo} Elo in')));
      expect(p.summaryAr, contains('بدرسين يومياً'));
      expect(p.summaryAr, isNot(contains('2 تمرين')));
    });

    test('Arabic week counts agree with the number', () {
      final two = SkillCalibrator.computeEloProjection(
        currentElo: 1210,
        completedItems: 150,
        totalItems: 162,
        lessonsPerDay: 1,
      );
      expect(two.estimatedWeeks, 2);
      expect(two.summaryAr, contains('أسبوعين'));
      expect(two.summaryAr, contains('بدرس واحد يومياً'));
      final many = SkillCalibrator.computeEloProjection(
        currentElo: 600,
        completedItems: 0,
        totalItems: 162,
        lessonsPerDay: 1,
      );
      expect(many.estimatedWeeks, 16);
      expect(many.summaryAr, contains('16 أسبوعاً'));
    });
  });

  group('placement test', () {
    test('Arabic notation runs are pinned LTR with LRM marks', () {
      const lrm = '\u200E';
      expect(
        isolateChessNotation('رائع! Nxe5! تضحية'),
        'رائع! ${lrm}Nxe5!$lrm تضحية',
      );
      expect(
        isolateChessNotation('مثلاً Kd8 e6 Ke8 e7 ثم'),
        'مثلاً ${lrm}Kd8 e6 Ke8 e7$lrm ثم',
      );
      expect(isolateChessNotation('بلا نقلات'), 'بلا نقلات');
    });

    testWidgets('"Brand new" skips the board test instead of starting it',
        (tester) async {
      tester.view.physicalSize = const Size(430, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        'settings_locale': 'ar',
        'settings_sound': false,
        'settings_haptics': false,
      });
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            chessEngineProvider.overrideWithValue(LocalDartEngineService()),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: PlacementTestScreen(),
            ),
          ),
        ),
      );
      await tester.pump();
      // Default (not "brand new"): the 8-position test is the main action.
      expect(find.text('ابدأ المواقف الـ 8 الآن'), findsOneWidget);

      await tester.tap(find.textContaining('مبتدئ من الصفر'));
      await tester.pump();
      expect(find.text('ابدأ المواقف الـ 8 الآن'), findsNothing);
      expect(find.text('ابدأ التعلّم من الدرس الأول'), findsOneWidget);
      expect(find.text('أريد حلّ المواقف الـ 8 على أي حال'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
