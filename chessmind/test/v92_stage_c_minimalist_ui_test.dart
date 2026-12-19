import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/chess_board_wrapper.dart';
import 'package:chessmind/core/widgets/shell_transitions.dart';
import 'package:chessmind/features/play/play_screen.dart';
import 'package:chessmind/features/settings/settings_screen.dart';
import 'package:chessmind/features/train/train_home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stage C — Royal Slate & Emerald Theme & Nav Bar', () {
    test('Royal Slate & Emerald palette tokens and curated themes match spec', () {
      expect(AppColors.lightBg, const Color(0xFFF7F6F3));
      expect(AppColors.darkBg, const Color(0xFF0D1117));
      expect(AppColors.emerald, const Color(0xFF0F8A65));
      expect(AppColors.emeraldNeon, const Color(0xFF0F8A65));
      expect(AppAccentTheme.curated.length, 3);
      expect(const AppSettings().accentTheme, AppAccentTheme.lotusAtelier);
    });

    testWidgets(
      'Flat hairline FloatingGlassNavBar renders 4 tabs with zero BackdropFilter at 360x800 AR & EN',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        for (final isAr in [true, false]) {
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(isAr ? 'ar' : 'en'),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: AppTheme.light(
                accent: AppAccentTheme.lotusAtelier,
                isArabic: isAr,
              ),
              home: Scaffold(
                body: const SizedBox.expand(),
                bottomNavigationBar: FloatingGlassNavBar(
                  items: [
                    FloatingNavTabItem(
                      label: isAr ? 'تعلّم' : 'Learn',
                      icon: Icons.school_outlined,
                      selectedIcon: Icons.school_rounded,
                    ),
                    FloatingNavTabItem(
                      label: isAr ? 'ألغاز' : 'Puzzles',
                      icon: Icons.extension_outlined,
                      selectedIcon: Icons.extension_rounded,
                    ),
                    FloatingNavTabItem(
                      label: isAr ? 'العب' : 'Play',
                      icon: Icons.sports_esports_outlined,
                      selectedIcon: Icons.sports_esports_rounded,
                    ),
                    FloatingNavTabItem(
                      label: isAr ? 'مباريات' : 'Games',
                      icon: Icons.analytics_outlined,
                      selectedIcon: Icons.analytics_rounded,
                    ),
                  ],
                  selectedIndex: 0,
                  onSelected: (_) {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byType(BackdropFilter), findsNothing);
        }
      },
    );
  });

  group('Stage C — Zero Blocking Intro Walls & Board Isolation', () {
    testWidgets(
      'TrainHomeScreen opens Openings & Endgames paths with zero LotusIntroGate wall',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              chessEngineProvider.overrideWithValue(LocalDartEngineService()),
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
              home: const TrainHomeScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));

        // Switch to Openings subtab
        await tester.tap(find.text('الافتتاحيات'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey('lotus_intro_card')), findsNothing);
        expect(find.byKey(const ValueKey('openings_visual_add_card')), findsOneWidget);

        // Switch to Endgames subtab
        await tester.tap(find.text('نهايات'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey('lotus_intro_card')), findsNothing);
        expect(find.byKey(const ValueKey('train_browse_endgames_chip')), findsNothing);
        expect(find.byKey(const ValueKey('train_review_endgames_chip')), findsNothing);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('endgames_too_easy_skip')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const ValueKey('endgames_too_easy_skip')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PlayScreen opens straight on ChessBoardWrapper + quiet mode switcher in AR & EN',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        for (final loc in ['ar', 'en']) {
          SharedPreferences.setMockInitialValues({'settings_locale': loc});
          final prefs = await SharedPreferences.getInstance();

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sharedPreferencesProvider.overrideWithValue(prefs),
                chessEngineProvider.overrideWithValue(LocalDartEngineService()),
              ],
              child: MaterialApp(
                locale: Locale(loc),
                supportedLocales: const [Locale('ar'), Locale('en')],
                localizationsDelegates: const [
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                theme: AppTheme.light(isArabic: loc == 'ar'),
                home: const PlayScreen(),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 250));

          expect(tester.takeException(), isNull);
          expect(find.byKey(const ValueKey('lotus_intro_card')), findsNothing);
          expect(find.byType(ChessBoardWrapper), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(ChessBoardWrapper),
              matching: find.byType(RepaintBoundary),
            ),
            findsWidgets,
          );
          expect(find.byKey(const ValueKey('play_mode_switcher')), findsOneWidget);
        }
      },
    );
  });

  group('Stage C — Pruned Minimalist Settings', () {
    testWidgets(
      'SettingsScreen collapses Advanced options by default and reveals clean labels on tap',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({'settings_locale': 'en'});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              chessEngineProvider.overrideWithValue(LocalDartEngineService()),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: AppTheme.light(isArabic: false),
              home: const SettingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.textContaining('Qwen'), findsNothing);
        expect(find.text('Auto-Pilot Guided Coach'), findsNothing);

        final advTile = find.byKey(const ValueKey('settings_advanced_tile'));
        await tester.scrollUntilVisible(
          advTile,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(advTile, findsOneWidget);

        await tester.tap(advTile);
        await tester.pumpAndSettle();

        expect(find.text('Cloud AI Coach'), findsOneWidget);
        expect(find.text('Auto-Pilot Guided Coach'), findsOneWidget);
        expect(find.textContaining('Qwen'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
