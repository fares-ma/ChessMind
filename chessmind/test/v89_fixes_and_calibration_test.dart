import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/brand_widgets.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/move_explainer_service.dart';
import 'package:chessmind/features/train/placement_and_roadmap.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('v8.9 Fixes — Blue Default Theme, Full-Bg Logo, Beginner Elo & Review', () {
    test('Default accent theme is Blue (appleObsidian) and new user starts at Elo 200', () async {
      expect(const AppSettings().accentTheme, AppAccentTheme.appleObsidian);
      expect(const UserStats().puzzleElo, 200);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      expect(container.read(settingsProvider).accentTheme, AppAccentTheme.appleObsidian);
      expect(container.read(userStatsProvider).puzzleElo, 200);
    });

    testWidgets('ChessMindBrandLogo renders full gradient background behind transparent knight for non-classic options', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'settings_app_icon': AppIconOption.blue.index,
      });
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            home: Scaffold(
              body: Center(child: ChessMindBrandLogo(size: 48)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final containerFinder = find.descendant(
        of: find.byType(ChessMindBrandLogo),
        matching: find.byType(Container),
      );
      expect(containerFinder, findsOneWidget);
      final box = tester.widget<Container>(containerFinder).decoration as BoxDecoration;
      expect(box.gradient, isA<LinearGradient>());
      expect((box.gradient as LinearGradient).colors.first, AppIconOption.blue.primary);
      expect(find.byType(SvgPicture), findsOneWidget);
    });

    test('Placement 0/8 gives beginner rating <= 350 (100 for brand new) with honest diagnosis', () {
      final zeroResults = {
        for (final q in kProficiencyQuestions) q.id: false,
      };
      final brandNew = PlacementTestHelper.evaluateAssessment(
        experience: PlayerExperienceBand.absoluteBeginner,
        style: PlayerPlayStyle.balanced,
        positionResults: zeroResults,
      );
      expect(brandNew.estimatedElo, 100);
      expect(brandNew.recommendedStage, 1);
      expect(brandNew.strengthNoteEn.toLowerCase(), isNot(contains('best natural instinct')));

      final casualZero = PlacementTestHelper.evaluateAssessment(
        experience: PlayerExperienceBand.casual,
        style: PlayerPlayStyle.balanced,
        positionResults: zeroResults,
      );
      expect(casualZero.estimatedElo, lessThanOrEqualTo(350));
      expect(casualZero.recommendedStage, 1);
    });

    test('GameReviewService performance Elo scales monotonically and Arabic SAN moves are BiDi-isolated', () {
      final lowElo = GameReviewService.estimatePerformanceElo(
        accuracy: 42.0,
        blunders: 4,
        mistakes: 3,
      );
      final highElo = GameReviewService.estimatePerformanceElo(
        accuracy: 95.0,
        blunders: 0,
        mistakes: 0,
      );
      expect(lowElo, inInclusiveRange(100, 700));
      expect(highElo, greaterThan(1800));

      final mv = Move.parse('g1f3')!;
      final posAfter = Chess.initial.playUnchecked(mv);
      final analyzed = AnalyzedMove(
        ply: 1,
        san: 'Nf3',
        uci: 'g1f3',
        move: mv,
        fenBefore: Chess.initial.fen,
        fenAfter: posAfter.fen,
        moverSide: Side.white,
        evalBefore: const EngineEvaluation(centipawns: 20, bestMoveUci: 'g1f3'),
        evalAfter: const EngineEvaluation(centipawns: 25),
        bestMoveUci: 'g1f3',
        centipawnLoss: 0,
        classification: MoveClassification.best,
      );
      final arExplain = MoveExplainerService.explain(analyzed, isArabic: true);
      expect(arExplain, contains('\u2066Nf3\u2069'));
    });
  });
}
