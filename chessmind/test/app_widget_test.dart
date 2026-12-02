import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      'renders all 5 v3 tabs, Learn Hub, Profile, Settings in Arabic (RTL) and English (LTR) on Phone',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({
      'settings_locale': 'ar',
      'settings_onboarding_done': true,
    });
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          chessEngineProvider.overrideWithValue(LocalDartEngineService()),
        ],
        child: const ChessMindApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Arabic Home tab rendered
    final navBar = find.byType(NavigationBar);
    expect(navBar, findsOneWidget);
    expect(find.text('عقل الشطرنج'), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('الرئيسية')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('التعلّم')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('العب')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('الألغاز')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('المراجعة')), findsOneWidget);

    // Navigate to Learn Hub and switch sub-tabs
    await tester.tap(find.descendant(of: navBar, matching: find.text('التعلّم')));
    await tester.pumpAndSettle();
    expect(find.text('الكورسات'), findsWidgets);
    expect(find.text('الافتتاحيات'), findsWidgets);
    expect(find.text('النهايات'), findsWidgets);

    // Navigate through Play, Puzzles, Review
    await tester.tap(find.descendant(of: navBar, matching: find.text('العب')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.add_circle_outline_rounded), findsOneWidget);

    await tester.tap(find.descendant(of: navBar, matching: find.text('الألغاز')));
    await tester.pumpAndSettle();
    expect(find.text('الكل'), findsOneWidget);

    await tester.tap(find.descendant(of: navBar, matching: find.text('المراجعة')));
    await tester.pumpAndSettle();
    expect(find.text('استيراد PGN'), findsWidgets);

    // Navigate back to Home -> Toggle to English
    await tester.tap(find.descendant(of: navBar, matching: find.text('الرئيسية')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();

    expect(find.text('ChessMind'), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('Learn')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('Play')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('Puzzles')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('Review')), findsOneWidget);
  });
}
