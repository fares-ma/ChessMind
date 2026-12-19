import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/router/shell_nav_state.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/mini_chess_board.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/features/openings/openings_controller.dart';
import 'package:chessmind/features/openings/openings_screen.dart';
import 'package:chessmind/features/openings/pro_opening_picker_sheet.dart';
import 'package:chessmind/features/puzzles/puzzles_screen.dart';
import 'package:chessmind/features/train/train_home_screen.dart';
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

Widget _wrapAr(SharedPreferences prefs, Widget child) => ProviderScope(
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
        theme: AppTheme.light(isArabic: true),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: child,
        ),
      ),
    );

void main() {
  testWidgets('Wave 2.1: Puzzles home and active solver match Lotus minimalism', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_wrapAr(prefs, const PuzzlesScreen(inShell: true)));
    await tester.pumpAndSettle();

    // Home: no weak-spots link, no quick-modes section heading.
    expect(find.text('نقاط ضعفي'), findsNothing);
    expect(find.text('أوضاع سريعة'), findsNothing);
    expect(find.byKey(const ValueKey('puzzles_start')), findsOneWidget);

    // Enter active solver.
    final container =
        ProviderScope.containerOf(tester.element(find.byType(PuzzlesScreen)));
    expect(container.read(shellNavHiddenProvider), isFalse);
    await tester.tap(find.byKey(const ValueKey('puzzles_start')));
    await tester.pumpAndSettle();
    expect(container.read(shellNavHiddenProvider), isTrue);

    expect(find.byIcon(Icons.tune_rounded), findsNothing);
    expect(find.byIcon(Icons.radar_rounded), findsNothing);
    expect(find.byKey(const ValueKey('puzzle_more_menu')), findsNothing);
    expect(find.byIcon(Icons.chevron_left_rounded), findsNothing);
    expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
    expect(find.byKey(const ValueKey('puzzle_hint_button')), findsOneWidget);
    expect(find.text('الحل'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('puzzles_back_home')));
    await tester.pumpAndSettle();
    expect(container.read(shellNavHiddenProvider), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Wave 2.2: Openings home shows White & Black sections only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_wrapAr(prefs, const TrainHomeScreen()));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('الافتتاحيات'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('الأبيض'), findsOneWidget);
    expect(find.text('الأسود'), findsOneWidget);
    expect(find.byKey(const ValueKey('openings_visual_add_card')), findsOneWidget);
    expect(find.byKey(const ValueKey('openings_visual_add_black')), findsOneWidget);
    expect(find.text('عرض المسار الكامل'), findsNothing);
    expect(find.text('شجرة الافتتاحيات'), findsNothing);
    expect(find.text('مواقف الفلاش'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Wave 2.3: Active opening drill hides sub-tab bar and shows book icon', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_wrapAr(prefs, const OpeningsScreen()));
    await tester.pumpAndSettle();

    final container =
        ProviderScope.containerOf(tester.element(find.byType(OpeningsScreen)));
    container
        .read(openingsControllerProvider.notifier)
        .startLearnLine(kOpeningLines.first);
    await tester.pumpAndSettle();

    // Sub-tab bar is hidden during active drill; book sheet button is visible.
    expect(find.byKey(const ValueKey('openings_drill_lines_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('openings_drill_explore_fab')), findsOneWidget);
    expect(find.text('الدورة'), findsNothing);
    expect(find.text('تخطي'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Wave 2.4: ProOpeningPickerSheet pre-filters side and uses visual cards', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
    final prefs = await SharedPreferences.getInstance();
    var started = false;
    await tester.pumpWidget(
      _wrapAr(
        prefs,
        Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showProOpeningPickerSheet(
                ctx,
                initialSide: Side.black,
                onStartedTraining: () => started = true,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('أضف افتتاحية'), findsOneWidget);
    expect(find.text('للأسود'), findsOneWidget);
    expect(find.text('كل العائلات'), findsNothing);
    expect(find.text('مسار 15 خط'), findsNothing);
    expect(find.byType(MiniChessBoard), findsWidgets);

    await tester.tap(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('picker_opening_'),
      ).first,
    );
    await tester.pumpAndSettle();
    expect(started, isTrue);
  });

  test('Wave 2.5: buildDistinctOpeningTitles disambiguates duplicate prefixes', () {
    const sic1 = OpeningLine(
      id: 'sic_1',
      eco: 'B90',
      nameAr: 'الصقلي: ناجدورف',
      nameEn: 'Sicilian Defense: Najdorf',
      side: Side.black,
      category: 'semiOpen',
      movesUci: ['e2e4', 'c7c5'],
      movesSan: ['e4', 'c5'],
      ideaAr: '',
      ideaEn: '',
      keyTrapAr: '',
      keyTrapEn: '',
    );
    const sic2 = OpeningLine(
      id: 'sic_2',
      eco: 'B70',
      nameAr: 'الصقلي: التنين (كلاسيكي)',
      nameEn: 'Sicilian Defense: Dragon (Classical)',
      side: Side.black,
      category: 'semiOpen',
      movesUci: ['e2e4', 'c7c5'],
      movesSan: ['e4', 'c5'],
      ideaAr: '',
      ideaEn: '',
      keyTrapAr: '',
      keyTrapEn: '',
    );
    const caro = OpeningLine(
      id: 'caro',
      eco: 'B10',
      nameAr: 'دفاع كارو-كان: الكلاسيكي',
      nameEn: 'Caro-Kann Defense: Classical',
      side: Side.black,
      category: 'semiOpen',
      movesUci: ['e2e4', 'c7c6'],
      movesSan: ['e4', 'c6'],
      ideaAr: '',
      ideaEn: '',
      keyTrapAr: '',
      keyTrapEn: '',
    );
    expect(
      buildDistinctOpeningTitles([sic1, sic2, caro], true),
      ['الصقلي: ناجدورف', 'الصقلي: التنين', 'دفاع كارو-كان'],
    );
  });
}
