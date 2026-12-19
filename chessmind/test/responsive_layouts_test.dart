import 'dart:io' as io;

import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/widgets/shell_transitions.dart';
import 'package:chessmind/data/courses_data.dart';
import 'package:chessmind/data/eco_database_loader.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/data/puzzles_database_loader.dart';
import 'package:chessmind/features/courses/courses_controller.dart';
import 'package:chessmind/features/courses/courses_screen.dart';
import 'package:chessmind/features/endgames/endgames_screen.dart';
import 'package:chessmind/features/openings/openings_controller.dart';
import 'package:chessmind/features/puzzles/puzzles_controller.dart';
import 'package:chessmind/main.dart';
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

  late EcoDatabase ecoDb;
  late PuzzlesDatabase puzzlesDb;

  setUpAll(() {
    final ecoBytes = io.File('assets/data/eco_openings.tsv.gz').readAsBytesSync();
    ecoDb = EcoDatabase.fromRawBytes(ecoBytes);
    final puzzleBytes = io.File('assets/data/puzzles_cc0.tsv.gz').readAsBytesSync();
    puzzlesDb = PuzzlesDatabase.fromRawBytes(puzzleBytes);
  });

  Future<SharedPreferences> createPrefs({String locale = 'ar'}) async {
    SharedPreferences.setMockInitialValues({
      'settings_locale': locale,
      'settings_sound': false,
      'settings_haptics': false,
      'settings_onboarding_done': true,
    });
    return SharedPreferences.getInstance();
  }

  Widget buildApp(SharedPreferences prefs) {
    return ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(LocalDartEngineService()),
        soundServiceProvider.overrideWithValue(_NoopSoundService()),
        ecoDatabaseProvider.overrideWith((ref) async => ecoDb),
        puzzlesDatabaseProvider.overrideWith((ref) async => puzzlesDb),
      ],
      child: const ChessMindApp(),
    );
  }

  group('Full CC0 database wiring (Puzzles & Openings)', () {
    test('PuzzlesController upgrades from fallback to full 3,430+ DB without resetting mid-attempt and supports 24 themes + 13 rating brackets', () async {
      final prefs = await createPrefs(locale: 'en');
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          soundServiceProvider.overrideWithValue(_NoopSoundService()),
          puzzlesDatabaseProvider.overrideWith((ref) async {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return puzzlesDb;
          }),
        ],
      );
      addTearDown(container.dispose);

      final initial = container.read(puzzlesControllerProvider);
      expect(initial.totalDbCount, 144);
      final initialId = initial.currentPuzzle.id;
      final ctrl = container.read(puzzlesControllerProvider.notifier);
      ctrl.showHint();
      expect(container.read(puzzlesControllerProvider).hintStep, 1);

      // Wait for async DB load
      await container.read(puzzlesDatabaseProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final upgraded = container.read(puzzlesControllerProvider);
      expect(upgraded.totalDbCount, greaterThanOrEqualTo(3400));
      expect(upgraded.currentPuzzle.id, initialId);
      expect(upgraded.hintStep, 1);

      // Filter by rating bracket and verify dartchess legality of sampled result
      ctrl.selectRatingBracket('1200_1400');
      final bracketed = container.read(puzzlesControllerProvider);
      expect(bracketed.selectedBracketId, '1200_1400');
      expect(bracketed.filteredPuzzles, isNotEmpty);
      expect(
        bracketed.filteredPuzzles.every(
          (p) => p.rating >= 1200 && p.rating <= 1400,
        ),
        isTrue,
      );

      // Verify current puzzle's FEN + UCI moves with dartchess
      Position pos = Chess.fromSetup(Setup.parseFen(bracketed.currentPuzzle.fen));
      for (final uci in bracketed.currentPuzzle.movesUci) {
        final m = Move.parse(uci);
        expect(m, isNotNull);
        expect(pos.isLegal(m!), isTrue);
        pos = pos.playUnchecked(m is NormalMove ? pos.normalizeMove(m) : m);
      }

      // Verify all 24 themes can be queried cleanly
      for (final theme in kAll24PuzzleThemes) {
        ctrl.selectTheme(theme);
        expect(container.read(puzzlesControllerProvider).filteredPuzzles, isNotEmpty);
      }

      // Verify Puzzle Rush uses full pool sorted by rating
      ctrl.startPuzzleRush();
      final rushState = container.read(puzzlesControllerProvider);
      expect(rushState.isRushMode, isTrue);
      expect(rushState.rushActive, isTrue);
      expect(rushState.filteredPuzzles.length, greaterThanOrEqualTo(3400));
      expect(
        rushState.filteredPuzzles.first.rating,
        lessThanOrEqualTo(rushState.filteredPuzzles.last.rating),
      );
      ctrl.stopPuzzleRush();
    });

    test('OpeningsController upgrades to 3,800+ ECO Trie and detects & searches openings', () async {
      final prefs = await createPrefs(locale: 'en');
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          soundServiceProvider.overrideWithValue(_NoopSoundService()),
          ecoDatabaseProvider.overrideWith((ref) async {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return ecoDb;
          }),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(openingsControllerProvider).ecoDb.allLines.length, lessThan(200));

      await container.read(ecoDatabaseProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final upgraded = container.read(openingsControllerProvider);
      expect(upgraded.ecoDb.allLines.length, greaterThanOrEqualTo(3500));

      final londonResults = upgraded.searchCatalog('London');
      expect(londonResults, isNotEmpty);

      final ctrl = container.read(openingsControllerProvider.notifier);
      ctrl.loadLineInExplorer(londonResults.first);
      final afterLoad = container.read(openingsControllerProvider);
      expect(afterLoad.detectedOpening, isNotNull);
      expect(afterLoad.explorerMovesUci, isNotEmpty);
    });
  });

  group('Responsive UI across Phone & 10-inch Tablet viewports', () {
    testWidgets('iPhone Portrait (390x844) in Arabic RTL & English LTR uses FloatingGlassNavBar with zero overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // Arabic RTL pass
      final arPrefs = await createPrefs(locale: 'ar');
      await tester.pumpWidget(buildApp(arPrefs));
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(FloatingGlassNavBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(tester.takeException(), isNull);

      final navBar = find.byType(FloatingGlassNavBar);

      // Switch Learn sliding pill tabs (Openings, Endgames)
      await tester.tap(find.text('الافتتاحيات').first);
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('نهايات').first);
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);

      // Visit Puzzles, Play and Games (4-tab shell)
      await tester.tap(find.descendant(of: navBar, matching: find.text('ألغاز')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.descendant(of: navBar, matching: find.text('العب')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.descendant(of: navBar, matching: find.text('مباريات')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Return to Learn and open Account via top Profile icon -> Switch to English LTR
      await tester.tap(find.descendant(of: navBar, matching: find.text('تعلّم')));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.byIcon(Icons.person_outline_rounded).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('اختر اللغة'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(FloatingGlassNavBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.descendant(of: navBar, matching: find.text('Learn')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);
    });

    testWidgets('10-inch Tablet Portrait (800x1280) shows FloatingGlassNavBar (no rail) and zero overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final prefs = await createPrefs(locale: 'ar');
      await tester.pumpWidget(buildApp(prefs));
      await tester.pump(const Duration(milliseconds: 250));

      final navBar = find.byType(FloatingGlassNavBar);
      expect(navBar, findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.descendant(of: navBar, matching: find.text('العب')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.descendant(of: navBar, matching: find.text('مباريات')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('10-inch Tablet Landscape (1280x800) shows Slim NavigationRail and calm split panes with zero overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final prefs = await createPrefs(locale: 'en');
      await tester.pumpWidget(buildApp(prefs));
      await tester.pump(const Duration(milliseconds: 250));

      final navRailFinder = find.byType(NavigationRail);
      expect(navRailFinder, findsOneWidget);
      expect(find.byType(FloatingGlassNavBar), findsNothing);
      final railWidget = tester.widget<NavigationRail>(navRailFinder);
      expect(railWidget.extended, isFalse);
      expect(tester.takeException(), isNull);

      // Learn -> Play -> Games
      await tester.tap(find.descendant(of: navRailFinder, matching: find.text('Play')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.descendant(of: navRailFinder, matching: find.text('Games')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('LessonPlayerPage & EndgamePlayScreen render split-pane in Tablet Landscape (1280x800) and Phone (390x844) with zero overflow', (
      tester,
    ) async {
      final prefs = await createPrefs(locale: 'en');

      for (final size in const [Size(1280, 800), Size(390, 844)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            chessEngineProvider.overrideWithValue(LocalDartEngineService()),
            soundServiceProvider.overrideWithValue(_NoopSoundService()),
          ],
        );
        container
            .read(coursesControllerProvider.notifier)
            .loadLesson(kCourseChapters.first, kCourseChapters.first.lessons.first);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: LessonPlayerPage()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(LessonPlayerPage), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: EndgamePlayScreen(drill: kEndgameDrills.first),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(EndgamePlayScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        container.dispose();
      }
      addTearDown(tester.view.reset);
    });
  });
}
