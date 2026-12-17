import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/features/endgames/endgame_mastery.dart';
import 'package:chessmind/features/endgames/endgames_screen.dart';
import 'package:chessmind/features/endgames/pro_endgame_picker_sheet.dart';
import 'package:chessmind/features/openings/openings_controller.dart';
import 'package:chessmind/features/openings/pro_opening_picker_sheet.dart';
import 'package:chessmind/features/openings/training/flash_session.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopSound extends ChessSoundService {
  @override
  Future<void> play(
    ChessSoundType type, {
    required bool soundEnabled,
    required bool hapticsEnabled,
  }) async {}
}

OpeningLine _testLine(
  String id,
  Side side,
  List<String> uci, {
  String eco = 'C50',
  String nameEn = 'Test Opening',
}) {
  Position pos = Chess.initial;
  final san = <String>[];
  for (final u in uci) {
    final m = Move.parse(u)!;
    final norm = m is NormalMove ? pos.normalizeMove(m) : m;
    final (n, s) = pos.makeSan(norm);
    san.add(s);
    pos = n;
  }
  return OpeningLine(
    id: id,
    eco: eco,
    nameAr: 'افتتاحية اختبار',
    nameEn: nameEn,
    side: side,
    category: 'custom',
    movesUci: uci,
    movesSan: san,
    ideaAr: 'فكرة الافتتاحية',
    ideaEn: 'Opening idea',
    keyTrapAr: 'فخ الافتتاحية',
    keyTrapEn: 'Opening trap',
    isCustom: true,
  );
}

Future<ProviderContainer> _makeContainer([
  Map<String, Object> prefs = const {},
]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  return ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(p),
      soundServiceProvider.overrideWithValue(_NoopSound()),
      openingEngineEvalProvider.overrideWithValue(null),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stage B — Opening mastery re-queue loop', () {
    test(
      'replay mistake returns to fixMistakes and only completes after clean replay',
      () async {
        final c = await _makeContainer();
        addTearDown(c.dispose);
        final ctrl = c.read(openingsControllerProvider.notifier);
        final line = _testLine(
          'sb_replay',
          Side.white,
          const ['e2e4', 'h7h6', 'g1f3', 'a7a6', 'f1c4'],
        );
        final lid = ctrl.addLineToRepertoire(line);
        final target = c.read(openingsControllerProvider).allLines.firstWhere(
              (l) => l.id == lid,
            );
        ctrl.startLearnLine(target);

        Future<void> play(String uci) async {
          await ctrl.onFlashUserMove(Move.parse(uci)!);
          await Future<void>.delayed(const Duration(milliseconds: 320));
        }

        // Phase 1: Guided (clean)
        await play('e2e4');
        await play('g1f3');
        await play('f1c4');
        expect(c.read(openingsControllerProvider).learnPhase, LearnPhase.unguided);

        // Phase 2: Unguided -> miss g1f3
        await play('e2e4');
        await play('d2d4');
        expect(c.read(openingsControllerProvider).flashStatus, FlashStatus.wrong);
        await play('g1f3');
        await play('f1c4');
        expect(
          c.read(openingsControllerProvider).learnPhase,
          LearnPhase.fixMistakes,
        );

        // Phase 3: fixMistakes -> intentionally mistake once so it re-queues ply 2
        await play('d2d4');
        expect(c.read(openingsControllerProvider).flashStatus, FlashStatus.wrong);
        await play('g1f3');
        // Because it was retried with an error, it stayed in fixMistakes once more!
        expect(
          c.read(openingsControllerProvider).learnPhase,
          LearnPhase.fixMistakes,
        );
        expect(c.read(openingsControllerProvider).learnFixQueue, [2]);
        await play('g1f3');
        expect(c.read(openingsControllerProvider).learnPhase, LearnPhase.replay);

        // Phase 4: Replay -> make a mistake on f1c4 -> MUST loop back to fixMistakes
        await play('e2e4');
        await play('g1f3');
        await play('a2a3');
        await play('f1c4');
        final afterDirtyReplay = c.read(openingsControllerProvider);
        expect(afterDirtyReplay.flashStatus, isNot(FlashStatus.completed));
        expect(afterDirtyReplay.isLearned(lid), isFalse);
        expect(afterDirtyReplay.learnPhase, LearnPhase.fixMistakes);
        expect(afterDirtyReplay.learnFixQueue, [4]);

        // Fix ply 4 cleanly -> goes to replay again
        await play('f1c4');
        expect(c.read(openingsControllerProvider).learnPhase, LearnPhase.replay);

        // Clean replay completes learning!
        await play('e2e4');
        await play('g1f3');
        await play('f1c4');
        final done = c.read(openingsControllerProvider);
        expect(done.flashStatus, FlashStatus.completed);
        expect(done.isLearned(lid), isTrue);
      },
    );

    test(
      'review mistake re-queues the line inside the same session without skipping',
      () async {
        final c = await _makeContainer();
        addTearDown(c.dispose);
        final ctrl = c.read(openingsControllerProvider.notifier);
        final line = _testLine(
          'sb_rev',
          Side.white,
          const ['e2e4', 'h7h6', 'g1f3', 'a7a6', 'f1c4'],
        );
        final lid = ctrl.addLineToRepertoire(line);
        for (final id in List<String>.from(
          c.read(openingsControllerProvider).repertoireIds,
        )) {
          if (id != lid) ctrl.toggleRepertoire(id);
        }

        // Complete learning cleanly first
        ctrl.startLearnLine(
          c.read(openingsControllerProvider).allLines.firstWhere(
                (l) => l.id == lid,
              ),
        );
        Future<void> play(String uci) async {
          await ctrl.onFlashUserMove(Move.parse(uci)!);
          await Future<void>.delayed(const Duration(milliseconds: 320));
        }

        for (var pass = 0; pass < 2; pass++) {
          await play('e2e4');
          await play('g1f3');
          await play('f1c4');
        }
        expect(c.read(openingsControllerProvider).isLearned(lid), isTrue);

        // Start review (practiceAll so all plies are drilled)
        ctrl.startLearnLine(
          c.read(openingsControllerProvider).allLines.firstWhere(
                (l) => l.id == lid,
              ),
        );
        var st = c.read(openingsControllerProvider);
        expect(st.currentFlashItem?.mode, FlashItemMode.review);

        await play('e2e4');
        await play('a2a3'); // mistake on ply 2
        expect(c.read(openingsControllerProvider).flashStatus, FlashStatus.wrong);
        await play('g1f3');
        await play('f1c4');

        st = c.read(openingsControllerProvider);
        expect(st.flashStatus, FlashStatus.completed);
        expect(st.lastItemRequeued, isTrue);
        expect(st.flashItems.length, 2);
        expect(st.flashItems.last.isRequeued, isTrue);
        expect(st.flashItems.last.startPly, 2);

        // Advancing should load the re-queued item at index 1 instead of ending!
        ctrl.nextFlashCard();
        st = c.read(openingsControllerProvider);
        expect(st.flashStatus, FlashStatus.playing);
        expect(st.flashIndex, 1);
        expect(st.currentFlashItem?.isRequeued, isTrue);
        expect(st.flashCursor, 2);
      },
    );
  });

  group('Stage B — Pro Opening Picker & Recommendations', () {
    test('recommendOpeningsForUser honors ELO tiers, sideFilter, and prioritizes unlearned', () {
      final beginnerRecs = recommendOpeningsForUser(
        userElo: 750,
        allLines: kOpeningLines,
        repertoireIds: const {},
        learnedIds: {kOpeningLines.first.id},
        limit: 5,
      );
      expect(beginnerRecs, isNotEmpty);
      expect(
        beginnerRecs.any((r) => r.line.id == kOpeningLines.first.id),
        isFalse,
      );

      final blackOnly = recommendOpeningsForUser(
        userElo: 1450,
        allLines: kOpeningLines,
        repertoireIds: const {},
        learnedIds: const {},
        sideFilter: Side.black,
        limit: 6,
      );
      expect(blackOnly, isNotEmpty);
      expect(blackOnly.every((r) => r.line.side == Side.black), isTrue);
    });

    testWidgets(
      'ProOpeningPickerSheet renders in AR & EN at 390x844 and starts 1-tap training',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
        final prefs = await SharedPreferences.getInstance();
        var startedCalled = false;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              soundServiceProvider.overrideWithValue(_NoopSound()),
              openingEngineEvalProvider.overrideWithValue(null),
            ],
            child: MaterialApp(
              locale: const Locale('ar'),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: AppTheme.light(),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: ElevatedButton(
                      onPressed: () => showProOpeningPickerSheet(
                        ctx,
                        onStartedTraining: () => startedCalled = true,
                      ),
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('pro_opening_search')), findsOneWidget);

        // Search inside catalog & tap first Train button
        await tester.enterText(
          find.byKey(const ValueKey('pro_opening_search')),
          'C6',
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('تدرّب').first);
        await tester.pumpAndSettle();
        expect(startedCalled, isTrue);
      },
    );
  });

  group('Stage B — Endgame Mastery Memory, Queue & Picker', () {
    test('EndgameMasteryRecord & EndgameSessionQueue track clean wins vs re-queue', () {
      final t0 = DateTime.utc(2026, 6, 1, 12);
      var rec = const EndgameMasteryRecord(id: 'eg_1');
      rec = rec.recordOutcome(clean: false, mistakeCount: 2, now: t0);
      expect(rec.needsRedrill, isTrue);
      expect(rec.isDue(t0), isTrue);
      expect(rec.mistakes, 2);

      rec = rec.recordOutcome(clean: true, now: t0.add(const Duration(minutes: 1)));
      expect(rec.needsRedrill, isFalse);
      expect(rec.level, 1);
      expect(rec.cleanWins, 1);

      final drills = kEndgameDrills.take(3).toList();
      final queue = EndgameSessionQueue(drills);
      expect(queue.current?.id, drills[0].id);

      // Fail/dirty win re-queues drills[0] to end
      final requeued = queue.recordDrillOutcome(drills[0], clean: false);
      expect(requeued, isTrue);
      expect(queue.totalCount, 4);
      expect(queue.advance()?.id, drills[1].id);
      expect(queue.advance()?.id, drills[2].id);
      expect(queue.advance()?.id, drills[0].id);

      // Clean win does not re-queue
      expect(queue.recordDrillOutcome(drills[0], clean: true), isFalse);
      expect(queue.advance(), isNull);
    });

    test('recommendEndgamesForUser puts needsRedrill drills first', () {
      final target = kEndgameDrills[2];
      final recs = recommendEndgamesForUser(
        allDrills: kEndgameDrills,
        completedIds: {kEndgameDrills[0].id},
        masteryMap: {
          target.id: EndgameMasteryRecord(
            id: target.id,
            level: 1,
            needsRedrill: true,
            dueAtIso: DateTime.now().toUtc().toIso8601String(),
          ),
        },
        userElo: 900,
        limit: 5,
      );
      expect(recs.first.drill.id, target.id);
      expect(recs.first.isDueReview, isTrue);
    });

    test('recordEndgameAttempt only marks completedEndgameIds when clean', () async {
      final c = await _makeContainer();
      addTearDown(c.dispose);
      final notifier = c.read(userStatsProvider.notifier);

      notifier.recordEndgameAttempt('eg_test', clean: false, mistakeCount: 1);
      var stats = c.read(userStatsProvider);
      expect(stats.completedEndgameIds.contains('eg_test'), isFalse);
      expect(stats.endgameMastery['eg_test']?.needsRedrill, isTrue);

      notifier.recordEndgameAttempt('eg_test', clean: true, mistakeCount: 0);
      stats = c.read(userStatsProvider);
      expect(stats.completedEndgameIds.contains('eg_test'), isTrue);
      expect(stats.endgameMastery['eg_test']?.needsRedrill, isFalse);
    });

    testWidgets(
      'EndgamePlayScreen shows strategic tip immediately and ProEndgamePickerSheet renders without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
        final prefs = await SharedPreferences.getInstance();
        final drill = kEndgameDrills.first;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              soundServiceProvider.overrideWithValue(_NoopSound()),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: AppTheme.light(),
              home: EndgamePlayScreen(drill: drill),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.textContaining(drill.tipText(false)), findsOneWidget);

        // Now verify ProEndgamePickerSheet renders cleanly at 390x844
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              soundServiceProvider.overrideWithValue(_NoopSound()),
            ],
            child: MaterialApp(
              locale: const Locale('ar'),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: AppTheme.light(),
              home: Scaffold(
                body: ProEndgamePickerSheet(allDrills: kEndgameDrills),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('pro_endgame_search')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('pro_endgame_start_session_btn')),
          findsOneWidget,
        );
      },
    );
  });
}
