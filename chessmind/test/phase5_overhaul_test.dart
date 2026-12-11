import 'dart:io';

import 'package:chessmind/core/motion/app_motion.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/shell_transitions.dart';
import 'package:chessmind/features/boss_battles/engine/boss_engine_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 5 overhaul invariants', () {
    test('BossEngineClient.supportsCurrentBossAbi validates seed parity', () {
      expect(BossEngineClient.supportsCurrentBossAbi(null), isFalse);
      expect(
        BossEngineClient.supportsCurrentBossAbi({'error': 'stale abi'}),
        isFalse,
      );
      expect(
        BossEngineClient.supportsCurrentBossAbi({
          'state': {'stage': 'hex_king', 'turn': 'w'},
        }),
        isFalse,
      );
      expect(
        BossEngineClient.supportsCurrentBossAbi({
          'state': {'stage': 'hex_king', 'seed': 42},
        }),
        isTrue,
      );
    });

    test('WCAG contrast and Inter variable FontVariation weights', () {
      final adjustedOrange = AppColors.ensureForegroundContrast(
        AppAccentTheme.lotusOrange.primaryDark,
        AppColors.lightSurface,
        minRatio: 4.5,
      );
      expect(
        AppColors.contrast(adjustedOrange, AppColors.lightSurface),
        greaterThanOrEqualTo(4.5),
      );

      for (final theme in [
        AppTheme.light(accent: AppAccentTheme.lotusOrange, isArabic: false),
        AppTheme.dark(accent: AppAccentTheme.appleObsidian, isArabic: false),
      ]) {
        final headline = theme.textTheme.headlineSmall;
        final title = theme.textTheme.titleMedium;
        final body = theme.textTheme.bodyMedium;
        expect(headline?.fontVariations, isNotNull);
        expect(headline!.fontVariations!.first.axis, 'wght');
        expect(headline.fontVariations!.first.value, greaterThanOrEqualTo(700));
        expect(title?.fontVariations?.first.axis, 'wght');
        expect(body?.fontVariations?.first.axis, 'wght');
      }
    });

    testWidgets('FloatingGlassNavBar renders 4 tabs at 360px with zero overflow',
        (tester) async {
      var selected = 0;
      const items = [
        FloatingNavTabItem(
          label: 'تعلّم',
          icon: Icons.school_outlined,
          selectedIcon: Icons.school_rounded,
        ),
        FloatingNavTabItem(
          label: 'ألغاز',
          icon: Icons.extension_outlined,
          selectedIcon: Icons.extension_rounded,
        ),
        FloatingNavTabItem(
          label: 'العب',
          icon: Icons.sports_esports_outlined,
          selectedIcon: Icons.sports_esports_rounded,
        ),
        FloatingNavTabItem(
          label: 'مباريات',
          icon: Icons.analytics_outlined,
          selectedIcon: Icons.analytics_rounded,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(isArabic: true),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(360, 740)),
              child: Scaffold(
                bottomNavigationBar: FloatingGlassNavBar(
                  items: items,
                  selectedIndex: selected,
                  onSelected: (i) => selected = i,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      for (final item in items) {
        expect(find.text(item.label), findsOneWidget);
      }
      await tester.tap(find.text('العب'));
      await tester.pumpAndSettle();
      expect(selected, 2);
    });

    testWidgets('AppMotion respects reduced motion and StaggeredEntrance renders',
        (tester) async {
      var reducedBySetting = false;
      var reducedByMediaQuery = false;

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Builder(
              builder: (context) {
                reducedBySetting =
                    AppMotion.reduce(context, settingReduce: true);
                reducedByMediaQuery = AppMotion.reduce(context);
                return const StaggeredEntrance(
                  index: 3,
                  child: Text('Ready'),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();

      expect(reducedBySetting, isTrue);
      expect(reducedByMediaQuery, isTrue);
      expect(find.text('Ready'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('Android ProGuard keeps RoomDatabase/WorkManager/Startup constructors',
        () {
      final rules = File('android/app/proguard-rules.pro').readAsStringSync();
      expect(rules, contains('extends androidx.room.RoomDatabase'));
      expect(rules, contains('<init>();'));
      expect(rules, contains('WorkDatabase_Impl'));
      expect(rules, contains('androidx.startup.Initializer'));
    });
  });
}
