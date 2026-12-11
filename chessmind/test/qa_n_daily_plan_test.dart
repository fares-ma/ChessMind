import 'dart:convert';

import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/features/account/guided_coach_plan.dart';
import 'package:chessmind/features/openings/openings_controller.dart';
import 'package:chessmind/features/puzzles/puzzle_progress_store.dart';
import 'package:chessmind/features/review/mistake_review_schedule.dart';
import 'package:chessmind/features/train/mistake_flashcards_service.dart';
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

PersonalMistakeCard _card(String fen, {MistakeBucket bucket = MistakeBucket.mistake}) =>
    PersonalMistakeCard(
      id: fen,
      sourceTitle: 'Game',
      fen: fen,
      bestMoveUci: 'e2e4',
      playedUci: 'a2a3',
      playedSan: 'a3',
      bestSan: 'e4',
      explanationAr: '',
      explanationEn: 'x',
      centipawnLoss: 200,
      bucket: bucket,
      addedAtIso: '2026-12-01T00:00:00Z',
      updatedAtIso: '2026-12-01T00:00:00Z',
    );

const _settingsEn = AppSettings(locale: Locale('en'));

void main() {
  group('choose', () {
    test('weak spots first: due mistakes, weakest puzzle theme, due openings', () {
      final specs = DailyTenPlan.choose(
        dueMistakes: 4,
        themeStats: const {
          'fork': ThemeStat(attempts: 10, solved: 9),
          'pin': ThemeStat(attempts: 8, solved: 2),
          'skewer': ThemeStat(attempts: 5, solved: 3),
        },
        dueOpeningPositions: 6,
      );
      expect(specs.map((s) => s.id), ['mistakes', 'puzzles', 'openings']);
      expect(specs[1].theme, 'pin');
      expect(specs[1].dataDriven, isTrue);
    });

    test('fills with the next lesson; ~10 minutes in total', () {
      final specs = DailyTenPlan.choose(dueMistakes: 0, themeStats: const {}, dueOpeningPositions: 0);
      expect(specs.map((s) => s.id), ['puzzles', 'lesson']);
      final full = DailyTenPlan.choose(dueMistakes: 2, themeStats: const {}, dueOpeningPositions: 3);
      final plan = DailyTenPlan.evaluate(full, doneChainIds: const {}, themeStats: const {});
      expect(plan.steps, hasLength(3));
      expect(plan.totalMinutes, 10);
    });

    test('a thin history is never called a weakness', () {
      final specs = DailyTenPlan.choose(
        dueMistakes: 0,
        themeStats: const {'fork': ThemeStat(attempts: 1, solved: 0)},
        dueOpeningPositions: 0,
      );
      final step = DailyTenPlan.evaluate(specs, doneChainIds: const {}, themeStats: const {}).steps.first;
      expect(step.spec.dataDriven, isFalse);
      expect(step.reason(_settingsEn), contains('Not enough results yet'));
      expect(step.reason(_settingsEn), isNot(contains('weakest theme so far')));
    });

    test('a data-driven weak theme quotes the real numbers', () {
      final stats = {
        'fork': const ThemeStat(attempts: 10, solved: 9),
        'pin': const ThemeStat(attempts: 8, solved: 2),
        'skewer': const ThemeStat(attempts: 6, solved: 5),
      };
      final specs = DailyTenPlan.choose(dueMistakes: 0, themeStats: stats, dueOpeningPositions: 0);
      final step = DailyTenPlan.evaluate(specs, doneChainIds: const {}, themeStats: stats).steps.first;
      expect(step.spec.theme, 'pin');
      expect(step.reason(_settingsEn), 'Your weakest theme so far: 25% solved in 8 attempts.');
    });
  });

  group('evaluate', () {
    test('completion from guided-chain marks and puzzles played today', () {
      final specs = [
        const DailyPlanSpec(id: 'mistakes', count: 3),
        const DailyPlanSpec(id: 'puzzles', theme: 'pin', baseAttempts: 8),
        const DailyPlanSpec(id: 'lesson'),
      ];
      var plan = DailyTenPlan.evaluate(
        specs,
        doneChainIds: const {},
        themeStats: const {'pin': ThemeStat(attempts: 9, solved: 3)},
      );
      expect(plan.doneCount, 0);
      expect(plan.steps[1].progress, 1);
      expect(plan.reminder(_settingsEn), '3 short steps, about 10 minutes.');
      plan = DailyTenPlan.evaluate(
        specs,
        doneChainIds: const {'fix_mistakes', 'guided_lesson'},
        themeStats: const {'pin': ThemeStat(attempts: 11, solved: 4)},
      );
      expect(plan.allDone, isTrue);
      expect(plan.reminder(_settingsEn), "Today's plan is done.");
      plan = DailyTenPlan.evaluate(specs, doneChainIds: const {'fix_mistakes'}, themeStats: const {});
      expect(plan.reminder(_settingsEn), '2 steps left, about 7 minutes.');
    });

    test('spec JSON round trip rejects unknown ids', () {
      const spec = DailyPlanSpec(id: 'puzzles', theme: 'fork', baseAttempts: 4, dataDriven: true, attempts: 4, solved: 1);
      final back = DailyPlanSpec.fromJson(jsonDecode(jsonEncode(spec.toJson())));
      expect(back!.theme, 'fork');
      expect(back.baseAttempts, 4);
      expect(back.dataDriven, isTrue);
      expect(DailyPlanSpec.fromJson({'id': 'hack'}), isNull);
      expect(DailyPlanSpec.fromJson('x'), isNull);
    });

    test('due mistake cards: never-scheduled or due today, not mastered', () {
      final stats = UserStats(mistakeCards: {
        'a': _card('a'),
        'b': _card('b'),
        'c': _card('c', bucket: MistakeBucket.mastered),
      });
      final keyA = stats.mistakeCards['a']!.canonicalKey;
      final keyB = stats.mistakeCards['b']!.canonicalKey;
      final now = DateTime(2026, 12, 11, 10);
      expect(dueMistakeCardCount(stats, const {}, now), 2);
      final schedule = {
        keyA: const MistakeSchedule(step: 1, dueDay: '2026-12-20', lastDay: '2026-12-10'),
        keyB: const MistakeSchedule(step: 1, dueDay: '2026-12-11', lastDay: '2026-12-08'),
      };
      expect(dueMistakeCardCount(stats, schedule, now), 1);
    });
  });

  group('provider + UI', () {
    Future<ProviderContainer> pump(WidgetTester tester, Map<String, Object> prefsValues) async {
      SharedPreferences.setMockInitialValues({'settings_locale': 'en', ...prefsValues});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            soundServiceProvider.overrideWithValue(_NoopSoundService()),
            openingEngineEvalProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => Column(
                  children: [
                    DailyTenPlanToolRow(onOpen: () => showDailyTenPlanSheet(context)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(tester.element(find.byType(DailyTenPlanToolRow)));
    }

    testWidgets('tools entry shows a gentle reminder and the plan sheet', (tester) async {
      final c = await pump(tester, {});
      expect(find.text("Today's 10-minute plan"), findsOneWidget);
      expect(find.textContaining('short steps, about'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('daily_ten_plan_row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('daily_ten_plan_sheet')), findsOneWidget);
      expect(find.byKey(const ValueKey('daily_plan_step_puzzles')), findsOneWidget);
      // The choice is frozen for today once the opening data is loaded.
      final key = DailyTenPlan.storageKeyFor(DateTime.now());
      final plan = c.read(dailyTenPlanProvider);
      expect(plan.steps.first.id, anyOf('mistakes', 'puzzles'));
      final prefs = c.read(sharedPreferencesProvider);
      if (prefs.getString(key) != null) {
        final frozen = jsonDecode(prefs.getString(key)!) as List;
        expect(frozen.map((e) => (e as Map)['id']), plan.steps.map((s) => s.id));
      }
    });

    testWidgets('a frozen plan is reused and completion is per day', (tester) async {
      final key = DailyTenPlan.storageKeyFor(DateTime.now());
      final c = await pump(tester, {
        key: jsonEncode([
          const DailyPlanSpec(id: 'mistakes', count: 2).toJson(),
          const DailyPlanSpec(id: 'puzzles', theme: 'fork', baseAttempts: 0).toJson(),
          const DailyPlanSpec(id: 'lesson').toJson(),
        ]),
      });
      expect(c.read(dailyTenPlanProvider).steps.map((s) => s.id), ['mistakes', 'puzzles', 'lesson']);
      await c.read(guidedChainProgressProvider.notifier).markDone('fix_mistakes');
      await tester.pumpAndSettle();
      expect(c.read(dailyTenPlanProvider).doneCount, 1);
      expect(find.text('2 steps left, about 7 minutes.'), findsOneWidget);
    });
  });
}
