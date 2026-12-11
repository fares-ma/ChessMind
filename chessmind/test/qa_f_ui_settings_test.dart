// QA-F: piece-set / board-palette selection persists, syncs and is pickable
// from the visual board-style picker.
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/features/settings/board_style_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> containerWith(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('Lotus piece set + board palette survive a restart', () async {
    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
    final prefs = await SharedPreferences.getInstance();
    final first = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    first.read(settingsProvider.notifier)
      ..setPieceSet(PieceSetOption.wood3d)
      ..setBoardTheme(BoardThemeOption.coral);
    expect(first.read(settingsProvider).pieceSet, PieceSetOption.wood3d);
    first.dispose();

    final second = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(second.dispose);
    final s = second.read(settingsProvider);
    expect(s.pieceSet, PieceSetOption.wood3d);
    expect(s.boardTheme, BoardThemeOption.coral);
    expect(prefs.getInt('settings_piece'), PieceSetOption.wood3d.index);
    expect(prefs.getInt('settings_board'), BoardThemeOption.coral.index);
  });

  test('every option round-trips through prefs indices', () async {
    for (final p in PieceSetOption.values) {
      final c = await containerWith({'settings_piece': p.index});
      expect(c.read(settingsProvider).pieceSet, p);
    }
    for (final b in BoardThemeOption.values) {
      final c = await containerWith({'settings_board': b.index});
      expect(c.read(settingsProvider).boardTheme, b);
    }
  });

  test('out-of-range stored index falls back safely (downgrade safety)', () async {
    final c = await containerWith({'settings_piece': 999, 'settings_board': -4});
    final s = c.read(settingsProvider);
    expect(s.pieceSet, PieceSetOption.values.last);
    expect(s.boardTheme, BoardThemeOption.values.first);
  });

  test('sync wire names parse for new sets and palettes', () {
    expect(
      SettingsNotifier.parsePieceSetWireForTest('bubblegum'),
      PieceSetOption.bubblegum,
    );
    expect(
      SettingsNotifier.parsePieceSetWireForTest(' Wood3D '),
      PieceSetOption.wood3d,
    );
    expect(SettingsNotifier.parsePieceSetWireForTest('nope'), isNull);
    expect(
      SettingsNotifier.parseBoardThemeWireForTest('lotus_sand'),
      BoardThemeOption.lotus,
    );
    expect(
      SettingsNotifier.parseBoardThemeWireForTest('coral'),
      BoardThemeOption.coral,
    );
    expect(
      SettingsNotifier.parseBoardThemeWireForTest('classic_green'),
      BoardThemeOption.green,
    );
  });

  testWidgets('BoardStylePicker shows previews and reports taps', (tester) async {
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    PieceSetOption? pickedSet;
    BoardThemeOption? pickedBoard;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(isArabic: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.3),
          ),
          child: child!,
        ),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: BoardStylePicker(
                isArabic: true,
                boardTheme: BoardThemeOption.walnut,
                pieceSet: PieceSetOption.chessnut,
                onBoardTheme: (b) => pickedBoard = b,
                onPieceSet: (p) => pickedSet = p,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Selected tiles expose selected semantics; all tiles are >= 44 dp.
    final woodTile = find.bySemanticsLabel('خشب ثلاثي الأبعاد');
    expect(woodTile, findsOneWidget);
    expect(tester.getSize(woodTile).height, greaterThanOrEqualTo(44));
    expect(tester.getSize(woodTile).width, greaterThanOrEqualTo(44));

    await tester.ensureVisible(woodTile);
    await tester.tap(woodTile);
    expect(pickedSet, PieceSetOption.wood3d);

    final coral = find.bySemanticsLabel('مرجاني');
    await tester.ensureVisible(coral);
    await tester.tap(coral);
    expect(pickedBoard, BoardThemeOption.coral);
    semantics.dispose();
  });
}
