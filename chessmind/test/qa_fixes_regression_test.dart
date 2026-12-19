import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/features/account/guided_coach_plan.dart';
import 'package:chessmind/features/account/player_calibration_service.dart';
import 'package:chessmind/features/auth/onboarding_and_auth_screen.dart';
import 'package:chessmind/features/profile/ranks_and_badges.dart';
import 'package:chessmind/features/review/online_import_service.dart';
import 'package:chessmind/features/train/mistake_flashcards_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('OnlineImportService.cleanOpeningName strips Chess.com move slugs', () {
    expect(
      OnlineImportService.cleanOpeningName(
        'Indian-Game-London-System-...7.c3-O-O-8.Bd3-cxd4',
      ),
      'Indian Game London System',
    );
    expect(
      OnlineImportService.cleanOpeningName(
        'Kings-Indian-Attack-Yugoslav-Variation-...7.Qe1-e5-8.e4-dxe4-9.dxe4',
      ),
      'Kings Indian Attack Yugoslav Variation',
    );
    expect(
      OnlineImportService.cleanOpeningName(
        'Sicilian-Defense-Open-Classical-Variation-with-6.Bg5',
      ),
      'Sicilian Defense Open Classical Variation',
    );
  });

  test('Elo-aware rank floor prevents calibrated GMs from showing Starter', () {
    expect(effectiveRankXp(xp: 0, calibratedElo: null), 0);
    expect(rankForXp(effectiveRankXp(xp: 0, calibratedElo: null)).id, 'starter');

    expect(rankForXp(effectiveRankXp(xp: 0, calibratedElo: 2838)).id, 'legend');
    expect(
      rankForXp(effectiveRankXp(xp: 0, calibratedElo: 2672)).id,
      'grandmaster',
    );
    expect(rankForXp(effectiveRankXp(xp: 0, calibratedElo: 2150)).id, 'master');
    expect(rankForXp(effectiveRankXp(xp: 120, calibratedElo: 1200)).id,
        'apprentice');
  });

  test('SyncedGamesSummary.winRate uses decided games consistently', () {
    SavedGame game(String id, String result) => SavedGame(
          id: id,
          title: 'anishgiri vs opp',
          white: 'anishgiri',
          black: 'opp',
          result: result,
          pgn: '[ECOUrl "https://www.chess.com/openings/Indian-Game-London-System-...7.c3-O-O"]\n1. d4 d5 $result',
          playedAtIso: '2026-12-01T10:00:00.000Z',
          mode: 'chesscom',
          moveCount: 20,
        );

    final games = [
      for (var i = 0; i < 35; i++) game('w$i', '1-0'),
      for (var i = 0; i < 4; i++) game('d$i', '1/2-1/2'),
      for (var i = 0; i < 10; i++) game('l$i', '0-1'),
      game('ongoing', '*'),
    ];
    final summary = PlayerCalibrationService.analyzeSavedGames(
      games,
      usernames: {'anishgiri'},
    );
    expect(summary, isNotNull);
    expect(summary!.winRate, 71); // 35 / 49 = 71.4% -> 71%
    expect(summary.strongestOpening?.name, 'Indian Game London System');
  });

  test('PlayerGuidedPlan uses natural Arabic pluralization', () {
    final stats = UserStats(
      xp: 0,
      puzzleElo: 2672,
      placementEstimatedElo: 2672,
      savedGames: [
        SavedGame(
          id: 'g1',
          title: 'p vs o',
          white: 'p',
          black: 'o',
          result: '1-0',
          pgn: '[Opening "Italian Game"]\n1. e4 e5 1-0',
          playedAtIso: '2026-12-01T10:00:00.000Z',
          mode: 'chesscom',
          moveCount: 15,
        ),
        SavedGame(
          id: 'g2',
          title: 'o vs p',
          white: 'o',
          black: 'p',
          result: '1-0',
          pgn: '[Opening "Sicilian Defense"]\n1. e4 c5 1-0',
          playedAtIso: '2026-12-01T11:00:00.000Z',
          mode: 'chesscom',
          moveCount: 15,
        ),
      ],
      mistakeCards: {
        for (var i = 0; i < 5; i++)
          'k$i': PersonalMistakeCard(
            id: 'k$i',
            sourceTitle: 'p vs o',
            fen: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
            bestMoveUci: 'e7e5',
            playedUci: 'g8h6',
            playedSan: 'Nh6',
            bestSan: 'e5',
            explanationAr: 'القطع المعلقة',
            explanationEn: 'Hanging pieces',
            centipawnLoss: 250,
            bucket: MistakeBucket.mistake,
            addedAtIso: '2026-12-01T10:00:00.000Z',
            updatedAtIso: '2026-12-01T10:00:00.000Z',
          ),
      },
    );

    const settings = AppSettings(chessComUsername: 'p');
    final plan = PlayerGuidedPlan.build(
      stats: stats,
      settings: settings,
      digest: null,
      doneStepIdsToday: const {},
    );
    final joined = [
      ...plan.strengths(true),
      ...plan.weaknesses(true),
      ...plan.steps.map((s) => s.titleAr),
    ].join('\n');
    expect(joined, isNot(contains('1 مباريات')));
    expect(joined, isNot(contains('5 خطأ')));
    expect(joined, contains('5 أخطاء'));
  });

  test('openingCategoryLabel isolates LTR chess notation in Arabic', () {
    final openAr = openingCategoryLabel('open', true);
    expect(openAr, contains('\u2066(1.e4 e5)\u2069'));
  });

  test('StockfishEngineService reports Full NNUE pre-init when bundled', () {
    final engine = StockfishEngineService();
    expect(engine.engineDisplayName, 'Stockfish 19 Full NNUE');
  });

  testWidgets(
      'Onboarding reveal hides optional email button when already registered',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({
      'settings_locale': 'en',
      'settings_onboarding_done': false,
      'settings_account_type': 'registered',
      'settings_account_email': 'qa@chessmind.dev',
    });
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(home: OnboardingScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Tap "Skip & start without linking" to reach Step 3 Start Choice
    final skipNoAccount = find.byKey(const ValueKey('onboarding_skip_no_account'));
    if (skipNoAccount.evaluate().isNotEmpty) {
      await tester.ensureVisible(skipNoAccount);
      await tester.tap(skipNoAccount);
      await tester.pumpAndSettle();
    }
    final pickLevel = find.byKey(const ValueKey('onboarding_path_pick_level'));
    await tester.ensureVisible(pickLevel);
    await tester.tap(pickLevel);
    await tester.pumpAndSettle();
    final level800 = find.byKey(const ValueKey('self_level_800'));
    await tester.ensureVisible(level800);
    await tester.tap(level800);
    await tester.pumpAndSettle();

    expect(find.text('Your Personalized Path is Ready.'), findsOneWidget);
    expect(
      find.text('Or save progress across devices with Email (optional)'),
      findsNothing,
    );
  });
}
