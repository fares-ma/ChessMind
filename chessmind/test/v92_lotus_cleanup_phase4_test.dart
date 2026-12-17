import 'dart:convert';
import 'dart:io';

import 'package:chessmind/core/platform/platform_compat.dart';
import 'package:chessmind/core/services/app_icon_service.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 4 — Google Play Lotus Cleanup', () {
    test('zero files under assets/ contain lotus in filename or decoded text', () {
      final assetsDir = Directory('assets');
      expect(assetsDir.existsSync(), isTrue);

      for (final entity in assetsDir.listSync(recursive: true)) {
        if (entity is! File) continue;
        final lowerName = entity.uri.pathSegments.last.toLowerCase();
        expect(
          lowerName,
          isNot(contains('lotus')),
          reason: 'Asset filename still mentions lotus: ${entity.path}',
        );

        final pathLower = entity.path.toLowerCase();
        if (pathLower.endsWith('.gz')) {
          final text = utf8.decode(
            gzipDecodeBytes(entity.readAsBytesSync()),
            allowMalformed: true,
          );
          expect(
            text.toLowerCase(),
            isNot(contains('lotus')),
            reason: 'Compressed asset content still mentions lotus: ${entity.path}',
          );
        } else if (pathLower.endsWith('.json') || pathLower.endsWith('.md')) {
          final text = entity.readAsStringSync();
          expect(
            text.toLowerCase(),
            isNot(contains('lotus')),
            reason: 'Text asset still mentions lotus: ${entity.path}',
          );
        }
      }
    });

    test('Android manifest & MainActivity register MainActivityAliasWarm with zero Lotus strings', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final mainActivity =
          File('android/app/src/main/kotlin/com/chessmind/chessmind/MainActivity.kt')
              .readAsStringSync();

      expect(manifest.toLowerCase(), isNot(contains('lotus')));
      expect(mainActivity.toLowerCase(), isNot(contains('lotus')));
      expect(manifest, contains('.MainActivityAliasWarm'));
      expect(manifest, contains('@mipmap/ic_launcher_warm'));
      expect(mainActivity, contains('.MainActivityAliasWarm'));
      expect(
        File('android/app/src/main/res/drawable/ic_launcher_bg_warm.xml').existsSync(),
        isTrue,
      );
      expect(
        File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher_warm.xml')
            .readAsStringSync(),
        contains('@drawable/ic_launcher_bg_warm'),
      );
    });

    test('BoardThemeOption.fromWire & AppIconOption keep clean names + legacy compatibility', () {
      expect(BoardThemeOption.lotus.wireName, 'warm_sand');
      expect(BoardThemeOption.fromWire('warm_sand'), BoardThemeOption.lotus);
      expect(BoardThemeOption.fromWire('lotus_sand'), BoardThemeOption.lotus);
      expect(BoardThemeOption.fromWire('lotus'), BoardThemeOption.lotus);
      expect(AppIconOption.lotus.androidAlias, '.MainActivityAliasWarm');
      expect(AppIconService.iosAlternateName(AppIconOption.lotus), 'AppIconWarm');
    });

    test('all 204 drills from endgames_pro.json.gz retain playout behavior', () {
      final drills = decodeEndgamesGz(
        File('assets/data/endgames_pro.json.gz').readAsBytesSync(),
      );
      expect(drills.length, 204);
      for (final d in drills) {
        expect(d.source, 'chessmind_endgames');
        expect(d.id, startsWith('cm_endgame_'));
        expect(d.isLotusPlayout, isTrue, reason: d.id);
      }
    });
  });
}
