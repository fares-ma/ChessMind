import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/features/openings/openings_controller.dart';
import 'package:chessmind/features/openings/openings_screen.dart';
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

Future<void> _pump(WidgetTester tester, String locale, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'settings_locale': locale});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        soundServiceProvider.overrideWithValue(_NoopSoundService()),
        openingEngineEvalProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        home: Directionality(
          textDirection: locale == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          child: const OpeningsScreen(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final locale in const ['ar', 'en']) {
    final isAr = locale == 'ar';
    for (final size in const [Size(420, 900), Size(1280, 860)]) {
      testWidgets('openings training UI ($locale, ${size.width.toInt()}px)', (tester) async {
        await _pump(tester, locale, size);

        // Course tab: rank card, crushing + from-games tiles, crushing filter.
        await tester.tap(find.text(isAr ? 'الدورة' : 'Course'));
        await tester.pumpAndSettle();
        expect(find.textContaining(isAr ? 'رتبة الافتتاحيات' : 'Opening rank'), findsOneWidget);
        expect(find.byKey(const ValueKey('openings_crushing_tile')), findsOneWidget);
        expect(find.byKey(const ValueKey('openings_from_games_tile')), findsOneWidget);
        expect(find.textContaining(isAr ? 'تعلّم خطوطاً جديدة' : 'Learn new lines'), findsOneWidget);

        await tester.dragUntilVisible(
          find.byKey(const ValueKey('openings_crushing_filter')),
          find.byType(ListView).first,
          const Offset(0, -250),
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('openings_crushing_filter')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('openings_crushing_filter')));
        await tester.pumpAndSettle();
        final empty = find.textContaining(isAr ? 'لا توجد خطوط ساحقة' : 'No crushing lines');
        await tester.dragUntilVisible(empty, find.byType(ListView).first, const Offset(0, -250));
        expect(empty, findsOneWidget, reason: 'real filter: starter repertoire has no crushing line');
        await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
        await tester.pumpAndSettle();

        // Crushing lines sheet.
        await tester.tap(find.byKey(const ValueKey('openings_crushing_tile')));
        await tester.pumpAndSettle();
        expect(find.text(isAr ? 'خطوط ساحقة' : 'Crushing lines'), findsOneWidget);
        expect(find.text(isAr ? 'كش مات ليغال' : "Legal's Mate"), findsOneWidget);
        await tester.tap(find.text(isAr ? 'تعلّم وأضف لافتتاحياتي' : 'Learn & add').first);
        await tester.pumpAndSettle();
        // Learning the first crushing line starts immediately (guided step).
        expect(find.textContaining(isAr ? 'الخطوة 1/4' : 'step 1/4'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('openings_drill_lines_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('openings_end_session')));
        await tester.pumpAndSettle();
        expect(find.text(isAr ? 'اختر جلستك' : 'Choose your session'), findsOneWidget);

        // From-games sheet (no games -> import prompt).
        await tester.tap(find.text(isAr ? 'الدورة' : 'Course'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('openings_from_games_tile')));
        await tester.pumpAndSettle();
        expect(find.text(isAr ? 'افتتاحياتي من مبارياتي' : 'My repertoire from my games'), findsWidgets);
        expect(find.text(isAr ? 'استيراد مبارياتي' : 'Import my games'), findsOneWidget);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // Drill tab: session chooser with NEW/TRAINED counts, then a learn session.
        await tester.tap(find.text(isAr ? 'تمرين' : 'Drill'));
        await tester.pumpAndSettle();
        expect(find.text(isAr ? 'جديد 7' : 'NEW 7'), findsOneWidget);
        expect(find.text(isAr ? 'مُتدرَّب 0' : 'TRAINED 0'), findsOneWidget);
        await tester.tap(find.text(isAr ? 'ابدأ جلسة الفلاش' : 'Start Flash Session'));
        await tester.pumpAndSettle();
        expect(find.textContaining(isAr ? 'الخطوة 1/4' : 'step 1/4'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
