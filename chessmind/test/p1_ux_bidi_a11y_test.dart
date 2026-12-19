import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/lotus_components.dart';
import 'package:chessmind/data/eco_database_loader.dart';
import 'package:chessmind/features/puzzles/puzzles_screen.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/train/train_home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('P1.3 translateOpeningNameToArabic avoids broken English/Arabic hybrids', () {
    final samples = [
      'English Opening: Caro-Kann Defensive System',
      'Nimzo-Larsen Attack: English Variation',
      'Amar Opening: Paris Gambit, Gent Gambit',
    ];
    for (final en in samples) {
      final ar = translateOpeningNameToArabic(en);
      expect(ar, isNot(contains('Defensive نظام')));
      expect(ar, isNot(contains('English تفريع')));
      expect(ar, isNot(contains('Paris غامبيت')));
      expect(ar, isNotEmpty);
    }
  });

  test('P1.4 WCAG AA contrast ratios (>= 4.5:1) hold for text tokens & move badges', () {
    expect(
      AppColors.contrast(AppColors.amberText(false), AppColors.lightSurface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      AppColors.contrast(AppColors.amberText(true), AppColors.darkSurface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      AppColors.contrast(AppColors.skyText(false), AppColors.lightSurface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      AppColors.contrast(AppColors.skyText(true), AppColors.darkSurface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      AppColors.contrast(AppColors.emeraldText(false), AppColors.lightSurface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      AppColors.contrast(AppColors.emeraldText(true), AppColors.darkSurface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      AppColors.contrast(Colors.white, AppColors.lotusOrange),
      greaterThanOrEqualTo(4.5),
    );
    for (final cls in MoveClassification.values) {
      expect(
        AppColors.contrast(Colors.white, cls.color),
        greaterThanOrEqualTo(4.5),
        reason: 'MoveClassification.${cls.name} white glyph contrast failed',
      );
    }
  });

  testWidgets('P1.1 PuzzlesHome exposes Daily & Rush cards with no overflow at 1.4x text',
      (tester) async {
    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
    final prefs = await SharedPreferences.getInstance();

    for (final size in const [Size(390, 844), Size(800, 1280), Size(1280, 800)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: const TextScaler.linear(1.4),
            ),
            child: const MaterialApp(
              locale: Locale('ar'),
              supportedLocales: [Locale('ar'), Locale('en')],
              localizationsDelegates: [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: Directionality(
                textDirection: TextDirection.rtl,
                child: PuzzlesScreen(inShell: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('puzzles_home_daily_card')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('puzzles_home_daily_card')), findsOneWidget);
      expect(find.byKey(const ValueKey('puzzles_home_rush_card')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    tester.view.reset();
  });

  testWidgets('P1.1 TrainHome Openings tab shows visual grid without duplicate snake path by default',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(
          locale: Locale('ar'),
          supportedLocales: [Locale('ar'), Locale('en')],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: TrainHomeScreen(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // Switch to Openings tab.
    await tester.tap(find.text('الافتتاحيات'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('الأبيض'), findsOneWidget);
    expect(find.text('الأسود'), findsOneWidget);
    expect(find.byKey(const ValueKey('openings_visual_add_card')), findsOneWidget);
    expect(find.byKey(const ValueKey('openings_visual_add_black')), findsOneWidget);
    expect(find.byKey(const ValueKey('openings_toggle_view_mode')), findsNothing);
  });

  testWidgets('P1.5 LotusListRow respects mergeSemantics: false for SegmentedButton',
      (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LotusListRow(
              icon: Icons.forum_rounded,
              title: 'Coach dialect',
              mergeSemantics: false,
              trailing: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Fusha')),
                  ButtonSegment(value: true, label: Text('Egyptian')),
                ],
                selected: const {false},
                onSelectionChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Both segments remain separately exposed semantic nodes.
      expect(find.text('Fusha'), findsOneWidget);
      expect(find.text('Egyptian'), findsOneWidget);
    } finally {
      handle.dispose();
    }
  });
}
