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

  group('Phase A — Full/Lite Edition, Update Checker & Diagnostics', () {
    test('AppEditionConfig.parse resolves lite vs full safely', () {
      expect(AppEditionConfig.parse('lite'), AppEdition.lite);
      expect(AppEditionConfig.parse('LITE'), AppEdition.lite);
      expect(AppEditionConfig.parse('full'), AppEdition.full);
      expect(AppEditionConfig.parse(''), AppEdition.full);
      expect(AppEditionConfig.parse('unknown'), AppEdition.full);
    });

    test('AppUpdateService.parseReleaseJson matches edition and version_code', () {
      const sampleJson = '''
{
  "version": "8.8.0",
  "version_code": 16,
  "updated_at": "2026-12-08",
  "notes_ar": "تحديث تجريبي",
  "notes_en": "Test update",
  "editions": {
    "full": {
      "filename": "ChessMind-v8.8-Full-arm64.apk",
      "size_mb": "142.3",
      "download_path": "/download/chessmind-full.apk"
    },
    "lite": {
      "filename": "ChessMind-v8.8-Lite.apk",
      "size_mb": "48.1",
      "download_path": "/download/chessmind-lite.apk"
    }
  }
}
''';

      final fullUpd = AppUpdateService.parseReleaseJson(
        sampleJson,
        baseUrl: 'https://chess.digitbox.tech/',
        edition: AppEdition.full,
        currentVersionCode: 15,
      );
      expect(fullUpd, isNotNull);
      expect(fullUpd!.hasUpdate, isTrue);
      expect(fullUpd.editionSlug, 'full');
      expect(
        fullUpd.downloadUrl,
        'https://chess.digitbox.tech/download/chessmind-full.apk',
      );
      expect(fullUpd.sizeMb, '142.3');

      final liteCurrent = AppUpdateService.parseReleaseJson(
        sampleJson,
        baseUrl: 'https://chess.digitbox.tech',
        edition: AppEdition.lite,
        currentVersionCode: 16,
      );
      expect(liteCurrent, isNotNull);
      expect(liteCurrent!.hasUpdate, isFalse);
      expect(liteCurrent.editionSlug, 'lite');
      expect(
        liteCurrent.downloadUrl,
        'https://chess.digitbox.tech/download/chessmind-lite.apk',
      );
      expect(liteCurrent.filename, 'ChessMind-v8.8-Lite.apk');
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
      }
    });
  });
}
