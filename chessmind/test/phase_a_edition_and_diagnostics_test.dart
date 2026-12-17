import 'package:chessmind/core/config/app_edition.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/services/app_update_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/features/settings/app_diagnostics_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase A — Unified Full Edition, Update Checker & Diagnostics', () {
    test('AppEditionConfig.parse always resolves to unified Full edition', () {
      expect(AppEditionConfig.parse('lite'), AppEdition.full);
      expect(AppEditionConfig.parse('LITE'), AppEdition.full);
      expect(AppEditionConfig.parse('full'), AppEdition.full);
      expect(AppEditionConfig.parse(''), AppEdition.full);
      expect(AppEditionConfig.parse('unknown'), AppEdition.full);
      expect(AppEditionConfig.isFull, isTrue);
      expect(AppEditionConfig.isLite, isFalse);
      expect(AppEditionConfig.bundleBigNnue, isTrue);
    });

    test('AppUpdateService.parseReleaseJson resolves unified full release & external URLs', () {
      const sampleJson = '''
{
  "version": "9.1.0",
  "version_code": 19,
  "updated_at": "2026-12-13",
  "notes_ar": "تحديث تجريبي",
  "notes_en": "Test update",
  "editions": {
    "full": {
      "filename": "ChessMind-v9.1.0-arm64.apk",
      "size_mb": "179.9",
      "download_path": "https://github.com/fares-ma/ChessMind/releases/download/v9.1.0/ChessMind-v9.1.0-arm64.apk"
    }
  }
}
''';

      final fullUpd = AppUpdateService.parseReleaseJson(
        sampleJson,
        baseUrl: 'https://chess.digitbox.tech/',
        edition: AppEdition.full,
        currentVersionCode: 18,
      );
      expect(fullUpd, isNotNull);
      expect(fullUpd!.hasUpdate, isTrue);
      expect(fullUpd.editionSlug, 'full');
      expect(
        fullUpd.downloadUrl,
        'https://github.com/fares-ma/ChessMind/releases/download/v9.1.0/ChessMind-v9.1.0-arm64.apk',
      );
      expect(fullUpd.sizeMb, '179.9');

      final currentUpd = AppUpdateService.parseReleaseJson(
        sampleJson,
        baseUrl: 'https://chess.digitbox.tech',
        currentVersionCode: 19,
      );
      expect(currentUpd, isNotNull);
      expect(currentUpd!.hasUpdate, isFalse);
      expect(currentUpd.filename, 'ChessMind-v9.1.0-arm64.apk');
    });

    testWidgets('AppDiagnosticsScreen renders cleanly in AR RTL and EN LTR at 393x852', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      for (final locale in ['en', 'ar']) {
        SharedPreferences.setMockInitialValues({'settings_locale': locale});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              chessEngineProvider.overrideWithValue(LocalDartEngineService()),
            ],
            child: MaterialApp(
              theme: AppTheme.light(isArabic: locale == 'ar'),
              home: Directionality(
                textDirection:
                    locale == 'ar' ? TextDirection.rtl : TextDirection.ltr,
                child: const AppDiagnosticsScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.text(locale == 'ar' ? 'صحة التطبيق والتحديثات' : 'App Health & Updates'),
          findsOneWidget,
        );
        final fullBadge = find.text('Full');
        await tester.scrollUntilVisible(
          fullBadge,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(fullBadge, findsOneWidget);
        expect(
          find.byKey(const ValueKey('diagnostics_download_nnue_btn')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    });
  });
}
