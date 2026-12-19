import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/l10n/app_strings.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/session_summary_dialog.dart';
import 'package:chessmind/features/account/account_hub_screen.dart';
import 'package:chessmind/features/train/train_home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(SharedPreferences prefs, Widget child, {bool isAr = true}) =>
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        chessEngineProvider.overrideWithValue(LocalDartEngineService()),
      ],
      child: MaterialApp(
        locale: Locale(isAr ? 'ar' : 'en'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.light(isArabic: isAr),
        home: Directionality(
          textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
          child: child,
        ),
      ),
    );

void main() {
  testWidgets(
    'Wave 4.1: TrainHomeScreen portrait tablet hides tools drawer & shows Profile icon + streak',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(_wrap(prefs, const TrainHomeScreen(), isAr: true));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byIcon(Icons.grid_view_outlined), findsNothing);
      expect(find.byTooltip('أدوات التدريب'), findsNothing);
      expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);
      expect(find.byTooltip('الحساب والإعدادات'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('سلسلة .* يوم')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Wave 4.2: AccountHubScreen unifies Ranks & Settings in 2 tabs with zero tech/marketing jargon',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        _wrap(prefs, const AccountHubScreen(initialTab: 1), isAr: true),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('profile_settings_tabs')), findsOneWidget);
      expect(find.text('الرتب'), findsOneWidget);
      expect(find.text('الإعدادات'), findsWidgets);
      expect(find.text('اختر اللغة'), findsOneWidget);
      expect(find.textContaining('983,404'), findsNothing);
      expect(find.textContaining('Stockfish 19 Full NNUE'), findsNothing);
      expect(find.textContaining('Syzygy'), findsNothing);

      // Switch to Ranks tab cleanly.
      await tester.tap(find.text('الرتب'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('مشاركة بطاقة اللاعب'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Wave 4.3: SessionSummaryDialog renders calmly at 390x844 with zero overflow',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        _wrap(
          prefs,
          const Scaffold(
            body: SessionSummaryDialog(
              titleAr: 'اكتملت الجلسة',
              titleEn: 'Session Complete',
              xpEarned: 25,
              accuracyPct: 85,
            ),
          ),
          isAr: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('اكتملت الجلسة'), findsOneWidget);
      expect(find.text('متابعة التدريب'), findsOneWidget);
      expect(find.textContaining('+25 XP'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('Wave 4.4: AppStrings Arabic contains no ترسانة or Multi-PV jargon', () {
    final s = AppStrings.of(true);
    expect(s.whiteRepertoire, isNot(contains('ترسانة')));
    expect(s.blackRepertoire, isNot(contains('ترسانة')));
    expect(s.addToRepertoire, isNot(contains('ترسان')));
    expect(s.removeFromRepertoire, isNot(contains('ترسان')));
    expect(s.topEngineLines, isNot(contains('Multi-PV')));
  });
}
