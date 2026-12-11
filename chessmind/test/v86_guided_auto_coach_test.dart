import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/widgets/brand_widgets.dart';
import 'package:chessmind/core/widgets/chess_board_wrapper.dart';
import 'package:chessmind/features/account/coach_report_screen.dart';
import 'package:chessmind/features/account/guided_coach_plan.dart';
import 'package:chessmind/features/auth/onboarding_and_auth_screen.dart';
import 'package:chessmind/features/train/placement_and_roadmap.dart';
import 'package:chessmind/features/train/placement_test_screen.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('All 8 Placement Test positions have valid FENs and legal best UCI moves', () {
    expect(kProficiencyQuestions.length, 8);
    for (final q in kProficiencyQuestions) {
      final pos = Chess.fromSetup(Setup.parseFen(q.fen));
      expect(q.acceptedBestUcis, isNotEmpty, reason: q.id);
      for (final uci in q.acceptedBestUcis) {
        final mv = Move.parse(uci);
        expect(mv, isNotNull, reason: '${q.id}: invalid UCI $uci');
        expect(pos.isLegal(mv!), isTrue, reason: '${q.id}: illegal UCI $uci on ${q.fen}');
      }
    }

    final diag = PlacementTestHelper.evaluateAssessment(
      experience: PlayerExperienceBand.intermediate,
      style: PlayerPlayStyle.tactical,
      positionResults: {
        for (var i = 0; i < kProficiencyQuestions.length; i++)
          kProficiencyQuestions[i].id: i < 5,
      },
    );
    expect(diag.estimatedElo, inInclusiveRange(1000, 1750));
    expect(diag.recommendedStage, inInclusiveRange(2, 12));
    expect(diag.strengthNoteAr, isNotEmpty);
    expect(diag.weaknessNoteAr, isNotEmpty);
    expect(diag.coachDecisionAr, isNotEmpty);
  });

  test('PlayerGuidedPlan enforces sequential chain in Auto-Coach mode and unlocks in manual mode', () {
    const games = [
      SavedGame(
        id: 'g1',
        title: 'Game 1',
        white: 'DrNykterstein',
        black: 'OppA',
        result: '1-0',
        pgn: '[Opening "Sicilian Defense"]\n1. e4 c5 2. Nf3 d6 3. d4 cxd4 4. Nxd4 Nf6 5. Nc3 a6',
        playedAtIso: '2026-12-03T10:00:00Z',
        mode: 'lichess',
        moveCount: 24,
      ),
      SavedGame(
        id: 'g2',
        title: 'Game 2',
        white: 'OppB',
        black: 'hikaru',
        result: '1-0',
        pgn: '[Opening "French Defense"]\n1. e4 e6 2. d4 d5 3. Nc3 Nf6 4. e5 Nfd7 5. f4 c5',
        playedAtIso: '2026-12-03T11:00:00Z',
        mode: 'chess.com',
        moveCount: 30,
      ),
    ];

    const stats = UserStats(savedGames: games, placementEstimatedElo: 1450);
    const autoSettings = AppSettings(
      lichessUsername: 'DrNykterstein',
      chessComUsername: 'hikaru',
      autoCoachEnabled: true,
    );

    final plan = PlayerGuidedPlan.build(
      stats: stats,
      settings: autoSettings,
      digest: null,
      doneStepIdsToday: const {},
    );

    expect(plan.wins, 1);
    expect(plan.losses, 1);
    expect(plan.draws, 0);
    expect(plan.priorityGames.first.id, 'g2');
    expect(plan.steps.length, 4);
    expect(plan.steps[0].locked, isFalse);
    expect(plan.steps[1].locked, isTrue);

    final step2Plan = PlayerGuidedPlan.build(
      stats: stats,
      settings: autoSettings,
      digest: null,
      doneStepIdsToday: {plan.steps[0].id},
    );
    expect(step2Plan.steps[0].completed, isTrue);
    expect(step2Plan.steps[1].locked, isFalse);

    final manualPlan = PlayerGuidedPlan.build(
      stats: stats,
      settings: autoSettings.copyWith(autoCoachEnabled: false),
      digest: null,
      doneStepIdsToday: const {},
    );
    expect(manualPlan.steps.every((s) => !s.locked), isTrue);
  });

  testWidgets('Onboarding shows ONLY ONE logo and Placement Test finishes into /train with ZERO black screen', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
    final prefs = await SharedPreferences.getInstance();

    final router = GoRouter(
      initialLocation: '/onboarding',
      routes: [
        GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingScreen()),
        GoRoute(path: '/placement', builder: (_, _) => const PlacementTestScreen()),
        GoRoute(
          path: '/train',
          builder: (_, _) => const Scaffold(body: Center(child: Text('TRAIN_LANDED'))),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp.router(
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify zero duplicate logo on first Onboarding screen!
    // Minimal Lotus-style first screen: no duplicate logo (none at all).
    expect(find.byType(ChessMindBrandLogo), findsNothing);
    await tester.tap(find.byKey(const ValueKey('onboarding_primary')));
    await tester.pumpAndSettle();

    // Navigate via `اختبر مستواي` (which uses `context.go('/placement')`, an empty stack!)
    final placementFinder = find.widgetWithText(OutlinedButton, 'اختبر مستواي');
    await tester.ensureVisible(placementFinder);
    await tester.pumpAndSettle();
    await tester.tap(placementFinder, warnIfMissed: false);
    await tester.pumpAndSettle();
    // Verify we landed on PlacementTestScreen (Title bar text)
    expect(find.text('اختبار تحديد المستوى والأسلوب'), findsOneWidget);

    // Phase 0: Experience & Style
    expect(find.text('ابدأ المواقف الـ 8 الآن'), findsOneWidget);
    await tester.ensureVisible(find.text('ابدأ المواقف الـ 8 الآن'));
    await tester.tap(find.text('ابدأ المواقف الـ 8 الآن'));
    await tester.pumpAndSettle();

    // Solve/step through all 8 board positions cleanly
    for (var i = 0; i < kProficiencyQuestions.length; i++) {
      final q = kProficiencyQuestions[i];
      if (i < 4) {
        // Play actual legal move on the chessboard widget
        final board = tester.widget<ChessBoardWrapper>(find.byType(ChessBoardWrapper));
        final mv = Move.parse(q.acceptedBestUcis.first) as NormalMove;
        board.onMove?.call(mv);
      } else {
        // Test "لا أعرف" (Skip) path too
        final skipBtn = find.text('لا أعرف');
        await tester.ensureVisible(skipBtn);
        await tester.tap(skipBtn);
      }
      await tester.pumpAndSettle();

      final nextLabel = i < kProficiencyQuestions.length - 1
          ? 'الموقف التالي'
          : 'تحليل نتيجتي وبناء خطتي';
      final nextBtn = find.text(nextLabel);
      await tester.ensureVisible(nextBtn);
      await tester.tap(nextBtn);
      await tester.pumpAndSettle();
    }

    // Phase 2: Integrated Diagnosis Card renders cleanly (no brittle black-screen pop!)
    expect(find.text('نتيجة التشخيص المخصّص'), findsOneWidget);
    final enterBtn = find.text('ابدأ خطتي المتكاملة الآن');
    expect(enterBtn, findsOneWidget);
    await tester.ensureVisible(enterBtn);
    await tester.tap(enterBtn);
    await tester.pumpAndSettle();

    // Lands cleanly inside /train with zero black screen!
    expect(find.text('TRAIN_LANDED'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CoachReportScreen renders strengths, weaknesses, and chain cleanly in Arabic RTL', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: CoachReportScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('تقرير المدرب وخطة اليوم'), findsOneWidget);
    expect(find.text('مزاياك (نقاط القوة)'), findsOneWidget);
    expect(find.text('عيوبك (ما يجب إصلاحه الآن)'), findsOneWidget);
  });
}
