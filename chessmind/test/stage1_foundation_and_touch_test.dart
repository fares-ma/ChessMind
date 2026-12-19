import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/router/shell_nav_state.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/chess_board_wrapper.dart';
import 'package:chessmind/core/widgets/lotus_components.dart';
import 'package:chessmind/data/openings_data.dart';
import 'package:chessmind/features/openings/openings_controller.dart';
import 'package:chessmind/features/openings/openings_screen.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/review_screen.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _host(
  SharedPreferences prefs,
  Widget child, {
  bool isAr = true,
  bool dark = false,
  List<Override> overrides = const [],
}) {
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      ...overrides,
    ],
    child: MaterialApp(
      locale: Locale(isAr ? 'ar' : 'en'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.light(isArabic: isAr),
      darkTheme: AppTheme.dark(isArabic: isAr),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: child,
    ),
  );
}

GameReviewReport _sampleReportWithMistake() {
  final start = Chess.initial;
  final m1 = start.parseSan('e4')!;
  final p1 = start.play(m1);
  final m2 = p1.parseSan('e5')!;
  final p2 = p1.play(m2);
  final m3 = p2.parseSan('Qh5')!;
  final p3 = p2.play(m3);
  final m4 = p3.parseSan('Ke7')!;
  final p4 = p3.play(m4);

  return GameReviewReport(
    whiteName: 'Player',
    blackName: 'Opponent',
    result: '1-0',
    initialFen: start.fen,
    whiteAccuracy: 92.0,
    blackAccuracy: 38.0,
    initialEval: const EngineEvaluation(centipawns: 20, bestMoveUci: 'e2e4', depth: 10),
    moves: [
      AnalyzedMove(
        ply: 1,
        moverSide: Side.white,
        san: 'e4',
        uci: m1.uci,
        move: m1,
        fenBefore: start.fen,
        fenAfter: p1.fen,
        evalBefore: const EngineEvaluation(centipawns: 20, bestMoveUci: 'e2e4', depth: 10),
        evalAfter: const EngineEvaluation(centipawns: 25, bestMoveUci: 'e7e5', depth: 10),
        bestMoveUci: 'e2e4',
        centipawnLoss: 0,
        classification: MoveClassification.book,
      ),
      AnalyzedMove(
        ply: 2,
        moverSide: Side.black,
        san: 'e5',
        uci: m2.uci,
        move: m2,
        fenBefore: p1.fen,
        fenAfter: p2.fen,
        evalBefore: const EngineEvaluation(centipawns: 25, bestMoveUci: 'e7e5', depth: 10),
        evalAfter: const EngineEvaluation(centipawns: 20, bestMoveUci: 'g1f3', depth: 10),
        bestMoveUci: 'e7e5',
        centipawnLoss: 0,
        classification: MoveClassification.book,
      ),
      AnalyzedMove(
        ply: 3,
        moverSide: Side.white,
        san: 'Qh5',
        uci: m3.uci,
        move: m3,
        fenBefore: p2.fen,
        fenAfter: p3.fen,
        evalBefore: const EngineEvaluation(centipawns: 20, bestMoveUci: 'g1f3', depth: 10),
        evalAfter: const EngineEvaluation(centipawns: -10, bestMoveUci: 'b8c6', depth: 10),
        bestMoveUci: 'g1f3',
        centipawnLoss: 30,
        classification: MoveClassification.good,
      ),
      AnalyzedMove(
        ply: 4,
        moverSide: Side.black,
        san: 'Ke7',
        uci: m4.uci,
        move: m4,
        fenBefore: p3.fen,
        fenAfter: p4.fen,
        evalBefore: const EngineEvaluation(centipawns: -10, bestMoveUci: 'b8c6', depth: 10),
        evalAfter: const EngineEvaluation(centipawns: 650, bestMoveUci: 'h5e5', depth: 10),
        bestMoveUci: 'b8c6',
        centipawnLoss: 660,
        classification: MoveClassification.blunder,
      ),
    ],
  );
}

class _FixedReviewController extends ReviewController {
  _FixedReviewController(this._initial);
  final ReviewState _initial;

  @override
  ReviewState build() => _initial;
}

void main() {
  test('1.1 Per-branch shellNavBranchMapProvider isolates branch 1 & 3 from 0 & 2', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final mapNotifier = container.read(shellNavBranchMapProvider.notifier);
    final hiddenNotifier = container.read(shellNavHiddenProvider.notifier);

    expect(container.read(shellNavHiddenProvider), isFalse);
    hiddenNotifier.setHidden(true, branch: 1);
    hiddenNotifier.setHidden(true, branch: 3);

    final map = container.read(shellNavBranchMapProvider);
    expect(map[0], isFalse);
    expect(map[1], isTrue);
    expect(map[2], isFalse);
    expect(map[3], isTrue);
    // Aggregate stays backwards-compatible.
    expect(container.read(shellNavHiddenProvider), isTrue);

    mapNotifier.clearBranch(1);
    expect(container.read(shellNavBranchMapProvider)[1], isFalse);
    expect(container.read(shellNavBranchMapProvider)[3], isTrue);

    mapNotifier.resetAll();
    expect(container.read(shellNavHiddenProvider), isFalse);
  });

  testWidgets('1.1 OpeningsScreen(autoStartWhenIdle: true) renders Back button & auto-starts', (tester) async {
    SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      _host(
        prefs,
        const OpeningsScreen(autoStartWhenIdle: true),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final backBtn = find.byKey(const ValueKey('openings_back_btn'));
    expect(backBtn, findsOneWidget);
    final backSize = tester.getSize(backBtn);
    expect(backSize.width, greaterThanOrEqualTo(48.0));
    expect(backSize.height, greaterThanOrEqualTo(48.0));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(OpeningsScreen)),
    );
    final oState = container.read(openingsControllerProvider);
    expect(oState.repertoireLines.isEmpty || oState.flashStatus != FlashStatus.idle, isTrue);
    expect(kOpeningLines, isNotEmpty);
  });

  testWidgets('1.2 LotusFixedCueSlot keeps board Y-offset constant (0.0px shift)', (tester) async {
    const boardKey = ValueKey('fixed_slot_board');
    final cueText = ValueNotifier<String>('Short cue.');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              ValueListenableBuilder<String>(
                valueListenable: cueText,
                builder: (_, text, _) => LotusFixedCueSlot(
                  child: LotusExplanationBar(
                    key: ValueKey(text),
                    text: text,
                  ),
                ),
              ),
              Container(
                key: boardKey,
                width: 300,
                height: 300,
                color: Colors.brown,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final yShort = tester.getTopLeft(find.byKey(boardKey)).dy;

    cueText.value =
        'This is a much longer multi-line coaching explanation that spans several lines and must never push the chessboard down vertically.';
    await tester.pumpAndSettle();
    final yLong = tester.getTopLeft(find.byKey(boardKey)).dy;

    expect((yLong - yShort).abs(), equals(0.0));
  });

  testWidgets(
    '1.2 ReviewScreen horizontal swipe scrub + portrait retry mistakes button + tablet board > 700px',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();
      final report = _sampleReportWithMistake();
      final initial = ReviewState(
        pgnInput: '1. e4 e5 2. Qh5 Ke7',
        report: report,
        selectedPly: 1,
        orientation: Side.white,
      );

      await tester.pumpWidget(
        _host(
          prefs,
          const ReviewScreen(),
          isAr: true,
          overrides: [
            reviewControllerProvider.overrideWith(() => _FixedReviewController(initial)),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Portrait retry mistakes button is exposed when mistakes exist.
      final retryBtn = find.byKey(const ValueKey('review_retry_mistakes_portrait_btn'));
      expect(retryBtn, findsOneWidget);
      expect(tester.getSize(retryBtn).height, greaterThanOrEqualTo(48.0));

      // Board is spacious (> 700px) on 800x1280 portrait tablet.
      final boardFinder = find.byType(ChessBoardWrapper);
      if (boardFinder.evaluate().isNotEmpty) {
        expect(tester.getSize(boardFinder.first).width, greaterThan(700.0));
      }

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ReviewScreen)),
      );
      // Horizontal swipe on coach card advances in RTL when dragging right (+dx).
      await tester.drag(
        find.byKey(const ValueKey('review_coach_swipe_card')),
        const Offset(80, 0),
      );
      await tester.pump();
      expect(container.read(reviewControllerProvider).selectedPly, equals(2));

      // Horizontal drag on eval chart scrubs smoothly to a different ply.
      final chartFinder = find.byKey(const ValueKey('review_eval_chart_scrub'));
      expect(chartFinder, findsOneWidget);
      final chartBox = tester.getRect(chartFinder);
      await tester.dragFrom(chartBox.centerLeft + const Offset(10, 0), Offset(chartBox.width - 20, 0));
      await tester.pump();
      expect(container.read(reviewControllerProvider).selectedPly, greaterThanOrEqualTo(3));
    },
  );

  test('1.3 Calm daily-driver fresh defaults', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    final settings = container.read(settingsProvider);
    expect(settings.voiceAutoRead, isFalse);
    expect(settings.voiceCoachEnabled, isFalse);
    expect(settings.showEvalBarInPlay, isFalse);
    expect(settings.playMode, equals('match'));
    expect(settings.themeMode, equals(ThemeMode.system));
    expect(settings.soundEnabled, isTrue);

    const ctorDefaults = AppSettings();
    expect(ctorDefaults.voiceAutoRead, isFalse);
    expect(ctorDefaults.voiceCoachEnabled, isFalse);
    expect(ctorDefaults.showEvalBarInPlay, isFalse);
    expect(ctorDefaults.playMode, equals('match'));
  });

  test('1.5 WCAG AA (>= 4.5:1) contrast for lotusAtelier & MoveClassification badges/text', () {
    final dark = AppTheme.dark(accent: AppAccentTheme.lotusAtelier);
    final light = AppTheme.light(accent: AppAccentTheme.lotusAtelier);

    expect(
      AppColors.contrast(dark.colorScheme.primary, dark.colorScheme.onPrimary),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      AppColors.contrast(light.colorScheme.primary, light.colorScheme.onPrimary),
      greaterThanOrEqualTo(4.5),
    );

    for (final cls in MoveClassification.values) {
      expect(
        AppColors.contrast(cls.color, Colors.white),
        greaterThanOrEqualTo(4.5),
        reason: 'White glyph on ${cls.name} badge must be >= 4.5:1',
      );
      expect(
        AppColors.contrast(cls.textColor(true), AppColors.darkSurface),
        greaterThanOrEqualTo(4.5),
        reason: '${cls.name}.textColor(true) on darkSurface must be >= 4.5:1',
      );
      expect(
        AppColors.contrast(cls.textColor(false), AppColors.lightSurface),
        greaterThanOrEqualTo(4.5),
        reason: '${cls.name}.textColor(false) on lightSurface must be >= 4.5:1',
      );
    }
  });
}
