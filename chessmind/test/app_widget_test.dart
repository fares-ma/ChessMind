import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/widgets/shell_transitions.dart';
import 'package:chessmind/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      'renders 4-tab shell (Learn, Puzzles, Play, Games) with top Profile icon in Arabic (RTL) and English (LTR) on Phone',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({
      'settings_locale': 'ar',
      'settings_onboarding_done': true,
      'intro_seen_play_v1': true, // skip the one-time Play intro card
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
    await tester.pump(const Duration(milliseconds: 200));

    // 4-tab custom floating glass bottom bar on Phone
    final navBar = find.byType(FloatingGlassNavBar);
    expect(navBar, findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('تعلّم')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('ألغاز')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('العب')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('مباريات')), findsOneWidget);

    // 3 Learn sub-tabs & Snake Path "ابدأ" bubble
    expect(find.text('الأساسيات'), findsOneWidget);
    expect(find.text('الافتتاحيات'), findsOneWidget);
    expect(find.text('نهايات'), findsOneWidget);
    expect(find.text('ابدأ'), findsOneWidget);

    // Navigate through Puzzles, Play, and Games
    await tester.tap(find.descendant(of: navBar, matching: find.text('ألغاز')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('puzzles_start')), findsOneWidget);

    await tester.tap(find.descendant(of: navBar, matching: find.text('العب')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.add_circle_outline_rounded), findsOneWidget);

    await tester.tap(find.descendant(of: navBar, matching: find.text('مباريات')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('games_import_pgn_btn')), findsOneWidget);

    // Return to Learn tab -> Open Account via top Profile avatar icon -> Toggle to English
    await tester.tap(find.descendant(of: navBar, matching: find.text('تعلّم')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byIcon(Icons.person_outline_rounded).first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('اختر اللغة'));
    await tester.pumpAndSettle();

    // Pop back to main shell
    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.descendant(of: navBar, matching: find.text('Learn')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('Puzzles')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('Play')), findsOneWidget);
    expect(find.descendant(of: navBar, matching: find.text('Games')), findsOneWidget);
  });
}
