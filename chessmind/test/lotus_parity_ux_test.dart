import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/widgets/mini_chess_board.dart';
import 'package:chessmind/core/widgets/responsive_layout.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/features/openings/pro_opening_picker_sheet.dart';
import 'package:chessmind/features/puzzles/puzzles_screen.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('ResponsiveLayout.boardSizeFor uses tablet ceiling on portrait tablets', () {
    const phone = BoxConstraints(maxWidth: 390, maxHeight: 844);
    const portraitTablet = BoxConstraints(maxWidth: 800, maxHeight: 1280);

    final phoneSize = ResponsiveLayout.boardSizeFor(
      phone,
      maxPhoneSize: 480,
      maxTabletSize: 740,
    );
    final tabletSize = ResponsiveLayout.boardSizeFor(
      portraitTablet,
      maxPhoneSize: 480,
      maxTabletSize: 740,
    );

    expect(phoneSize, lessThanOrEqualTo(480));
    expect(tabletSize, greaterThanOrEqualTo(700));
  });

  test('Wrong puzzle attempt never triggers daily streak activity', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(userStatsProvider.notifier);
    notifier.recordPuzzleResult(
      puzzleId: 'p_wrong',
      puzzleRating: 800,
      solvedCleanly: false,
    );

    final afterWrong = container.read(userStatsProvider);
    expect(afterWrong.streakScore, 0);
    expect(afterWrong.trainedDates, isEmpty);
    expect(afterWrong.puzzlesSolvedIds, isEmpty);

    notifier.recordPuzzleResult(
      puzzleId: 'p_clean',
      puzzleRating: 800,
      solvedCleanly: true,
    );
    final afterClean = container.read(userStatsProvider);
    expect(afterClean.streakScore, 1);
    expect(afterClean.puzzlesSolvedIds, contains('p_clean'));
  });

  test('recommendOpeningsForUser does not mislabel A11 English as 1.e4 Caro-Kann', () {
    const a11English = OpeningLine(
      id: 'a11_eng',
      eco: 'A11',
      nameAr: 'الافتتاح الإنجليزي: نظام كارو-كان الدفاعي',
      nameEn: 'English Opening: Caro-Kann Defensive System',
      side: Side.black,
      category: 'flank',
      movesUci: ['c2c4', 'c7c6'],
      movesSan: ['c4', 'c6'],
      ideaAr: '',
      ideaEn: '',
      keyTrapAr: '',
      keyTrapEn: '',
    );

    const b12Caro = OpeningLine(
      id: 'b12_caro',
      eco: 'B12',
      nameAr: 'دفاع كارو-كان',
      nameEn: 'Caro-Kann Defense',
      side: Side.black,
      category: 'semiOpen',
      movesUci: ['e2e4', 'c7c6'],
      movesSan: ['e4', 'c6'],
      ideaAr: '',
      ideaEn: '',
      keyTrapAr: '',
      keyTrapEn: '',
    );

    final recs = recommendOpeningsForUser(
      userElo: 900,
      allLines: const [a11English, b12Caro],
      repertoireIds: const {},
      learnedIds: const {},
    );

    final a11Rec = recs.firstWhere((r) => r.line.id == 'a11_eng');
    final b12Rec = recs.firstWhere((r) => r.line.id == 'b12_caro');
    expect(a11Rec.reasonAr, isNot(contains('1.e4')));
    expect(b12Rec.reasonAr, contains('1.e4'));
  });

  testWidgets('MiniChessBoard renders full 8x8 and cropped 5x5 tactical diagrams', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              MiniChessBoard(
                fen: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
                size: 120,
                highlightedSquares: {Square.e2, Square.e4},
              ),
              MiniChessBoard(
                fen: '4r1k1/8/3N4/7r/8/8/8/8 w - - 0 1',
                size: 120,
                minFile: 2,
                maxFile: 7,
                minRank: 3,
                maxRank: 7,
                arrows: [
                  MiniBoardArrow(from: Square.d6, to: Square.e8),
                  MiniBoardArrow(from: Square.d6, to: Square.f7),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(MiniChessBoard), findsNWidgets(2));
  });

  testWidgets('PuzzlesScreen home renders visual motif diagrams without overflow on phone & tablet',
      (tester) async {
    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
    final prefs = await SharedPreferences.getInstance();

    for (final size in const [Size(390, 844), Size(800, 1280)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: PuzzlesScreen(inShell: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MiniChessBoard), findsWidgets);
      expect(find.byKey(const ValueKey('puzzles_start')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    tester.view.reset();
  });
}
