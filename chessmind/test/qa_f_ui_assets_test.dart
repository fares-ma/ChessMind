// QA-F: Lotus asset import — every piece set, badge and texture resolves.
import 'package:chessground/chessground.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/lotus_celebration.dart';
import 'package:chessmind/features/profile/player_card_view.dart';
import 'package:chessmind/features/profile/ranks_and_badges.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<bool> _exists(String key) async {
  try {
    final data = await rootBundle.load(key);
    return data.lengthInBytes > 0;
  } catch (_) {
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Piece sets', () {
    test('every option exposes all 12 piece kinds', () {
      for (final opt in PieceSetOption.values) {
        expect(opt.assets.length, 12, reason: opt.name);
        for (final kind in PieceKind.values) {
          expect(opt.assets[kind], isNotNull, reason: '${opt.name} $kind');
        }
        // Back-compat: `option.pieceSet.assets` (main.dart, boss board).
        expect(identical(opt.pieceSet.assets, opt.assets), isTrue);
      }
    });

    test('Lotus sets (wood3d, bubblegum) resolve 1x and 2.0x assets', () async {
      final appSets = PieceSetOption.values
          .where((o) => o.pieceSet.isAppAsset)
          .toList();
      expect(
        appSets.map((o) => o.name),
        containsAll(<String>['wood3d', 'bubblegum']),
      );
      for (final opt in appSets) {
        for (final img in opt.assets.values) {
          expect(img.package, isNull);
          expect(await _exists(img.assetName), isTrue, reason: img.assetName);
          final hiRes = img.assetName.replaceFirstMapped(
            RegExp(r'/([wb][KQRBNP]\.webp)$'),
            (m) => '/2.0x/${m[1]}',
          );
          expect(await _exists(hiRes), isTrue, reason: hiRes);
        }
      }
    });

    test('bundled sets reuse chessground assets (incl. Lotus RhosGFX)', () {
      expect(PieceSetOption.rhosgfx.pieceSet.builtin, PieceSet.rhosgfx);
      for (final opt in PieceSetOption.values.where((o) => !o.pieceSet.isAppAsset)) {
        expect(opt.assets, same(opt.pieceSet.builtin!.assets), reason: opt.name);
      }
    });

    test('appended options keep persisted indices stable', () {
      expect(PieceSetOption.chessnut.index, 0);
      expect(PieceSetOption.maestro.index, 5);
      expect(BoardThemeOption.walnut.index, 0);
      expect(BoardThemeOption.marble.index, 5);
    });
  });

  group('Board palettes', () {
    test('Lotus palettes exist and every wire name round-trips', () {
      expect(
        BoardThemeOption.values.map((o) => o.name),
        containsAll(<String>['lotus', 'coral', 'purple', 'maple']),
      );
      final wires = <String>{};
      for (final opt in BoardThemeOption.values) {
        expect(wires.add(opt.wireName), isTrue, reason: 'unique ${opt.wireName}');
        expect(BoardThemeOption.fromWire(opt.wireName), opt);
        expect(BoardThemeOption.fromWire(opt.name.toUpperCase()), opt);
      }
    });

    test('legacy server values still parse', () {
      expect(BoardThemeOption.fromWire('classic_green'), BoardThemeOption.green);
      expect(BoardThemeOption.fromWire('classic_wood'), BoardThemeOption.brown);
      expect(BoardThemeOption.fromWire('walnut_ivory'), BoardThemeOption.walnut);
      expect(BoardThemeOption.fromWire('wood2'), BoardThemeOption.walnut);
      expect(BoardThemeOption.fromWire('ocean_blue'), BoardThemeOption.blue);
      expect(BoardThemeOption.fromWire('royal_obsidian'), isNull);
      expect(BoardThemeOption.fromWire(null), isNull);
    });
  });

  group('Badges, celebrations and player card art', () {
    test('every rank has active + inactive Lotus shield art', () async {
      for (final rank in kChessRanks) {
        for (final active in [true, false]) {
          final key = rank.badgeAsset(active: active);
          expect(await _exists(key), isTrue, reason: key);
        }
      }
    });

    test('every achievement maps to existing badge art', () async {
      for (final a in kChessAchievements) {
        expect(await _exists(a.artAsset), isTrue, reason: '${a.id} ${a.artAsset}');
      }
    });

    test('celebration badges and player-card textures exist', () async {
      for (final kind in LotusCelebrationKind.values) {
        final key = LotusCelebrationToast.defaultBadgeAsset(kind);
        expect(await _exists(key), isTrue, reason: key);
      }
      for (final rarity in const [
        'base',
        'bronze',
        'silver',
        'gold',
        'blooming',
        'prismatic',
      ]) {
        final key = playerCardTextureFor(rarity);
        expect(await _exists(key), isTrue, reason: key);
      }
      for (final tab in const ['learn_solid', 'play_solid', 'games_solid']) {
        final key = 'assets/icons/tab_bar/$tab.svg';
        expect(await _exists(key), isTrue, reason: key);
      }
    });
  });
}
