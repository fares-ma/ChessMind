import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/router/shell_nav_state.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/brand_widgets.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/data/lotus_courses_loader.dart';
import 'package:chessmind/features/boss_battles/boss_catalog.dart';
import 'package:chessmind/features/boss_battles/engine/boss_models.dart';
import 'package:chessmind/features/boss_battles/screens/boss_map_screen.dart';
import 'package:chessmind/features/boss_battles/widgets/boss_summary_dialog.dart';
import 'package:chessmind/features/courses/lotus_lesson_player.dart';
import 'package:chessmind/features/endgames/endgames_screen.dart';
import 'package:chessmind/features/play/play_controller.dart';
import 'package:chessmind/features/play/play_screen.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/review_screen.dart';
import 'package:chessmind/features/train/train_home_screen.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopSound extends ChessSoundService {
  @override
  Future<void> play(
    ChessSoundType type, {
    required bool soundEnabled,
    required bool hapticsEnabled,
  }) async {}
}

class _FixedReviewController extends ReviewController {
  _FixedReviewController(this._fixed);
  final ReviewState _fixed;

  @override
  ReviewState build() => _fixed;
}

Widget _wrapAr(
  SharedPreferences prefs,
  Widget child, {
  List<dynamic> extraOverrides = const [],
}) =>
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        soundServiceProvider.overrideWithValue(_NoopSound()),
        chessEngineProvider.overrideWithValue(LocalDartEngineService()),
        ...extraOverrides.cast(),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.light(isArabic: true),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: child,
        ),
      ),
    );

void main() {
  testWidgets(
    'Wave 3.1: Foundations shows all node titles, section tooltips, single skip button; Endgames hides chips & playout button',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(_wrapAr(prefs, const TrainHomeScreen()));
      await tester.pump(const Duration(milliseconds: 300));

      // Foundations rank progress card tooltips now say Section, not Rank.
      expect(find.byTooltip('القسم السابق'), findsOneWidget);
      expect(find.byTooltip('القسم التالي'), findsOneWidget);
      expect(find.byTooltip('الرتبة السابقة'), findsNothing);
      expect(find.byTooltip('الرتبة التالية'), findsNothing);

      // Duplicate bottom Previous / Next buttons are gone, skip button stays.
      expect(find.widgetWithText(OutlinedButton, 'القسم السابق'), findsNothing);
      expect(find.byKey(const ValueKey('foundations_too_easy_skip')), findsOneWidget);

      // Switch to Endgames sub-tab: clean path with all node labels visible.
      await tester.tap(find.text('نهايات'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const ValueKey('train_browse_endgames_chip')), findsNothing);
      expect(find.byKey(const ValueKey('train_review_endgames_chip')), findsNothing);
      expect(find.text('تدريب الاستكمال + السبب'), findsNothing);

      // Multiple endgame nodes show their titles (not just the single active node).
      final firstCat = kEndgameCategories.first;
      final drills = kEndgameDrills.where((d) => d.category == firstCat).toList();
      expect(drills.length, greaterThanOrEqualTo(2));
      expect(find.text(drills[0].title(true)), findsOneWidget);
      expect(find.text(drills[1].title(true)), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('endgames_too_easy_skip')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('endgames_too_easy_skip')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Wave 3.2A: LotusLessonPlayer local mute, no More menu, no snippetTypeLabel, hides Next on unsolved interactive step, 4-option MCQ scrolls',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({
        'settings_locale': 'ar',
        'settings_voice_coach': true,
        'settings_voice_auto_read': true,
      });
      final prefs = await SharedPreferences.getInstance();

      const interactiveLesson = LotusCourseLesson(
        id: 'w3_test_interactive',
        chapterId: 'ch1',
        sectionTitle: 'sec1',
        name: 'test',
        titleEn: 'Test Lesson',
        titleAr: 'درس تجريبي',
        xpReward: 10,
        snippets: [
          LotusCourseSnippet(
            type: LotusSnippetType.moveToPlay,
            fen: kInitialFEN,
            commentEn: 'Play e4',
            commentAr: 'العب e4',
            movesUci: ['e2e4'],
            arrows: {},
            circles: {},
          ),
        ],
      );
      const chapter = LotusCourseChapter(
        chapterId: 'ch1',
        order: 1,
        titleEn: 'Ch',
        titleAr: 'فصل',
        sections: [
          LotusCourseSection(
            sectionTitle: 'sec1',
            displayTitleEn: 'Sec',
            displayTitleAr: 'قسم',
            introductionEn: '',
            introductionAr: '',
            lessons: [interactiveLesson],
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapAr(
          prefs,
          const LotusLessonPlayerPage(
            chapter: chapter,
            lesson: interactiveLesson,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // No AppBar PopupMenuButton and no snippet type clutter label.
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      expect(find.text('نفّذ النقلة'), findsNothing);
      expect(find.text('شرح تفاعلي'), findsNothing);
      expect(find.text('موقف مفتاحي'), findsNothing);

      // Next is hidden while interactive step is unsolved.
      expect(find.text('التالي'), findsNothing);
      expect(find.text('إنهاء الدرس'), findsNothing);

      // Speaker button toggles locally without mutating global settings.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(LotusLessonPlayerPage)),
      );
      container.read(settingsProvider.notifier).setVoiceCoachEnabled(true);
      container.read(settingsProvider.notifier).setVoiceAutoRead(true);
      await tester.pump();
      expect(container.read(settingsProvider).voiceCoachEnabled, isTrue);
      expect(container.read(settingsProvider).voiceAutoRead, isTrue);
      await tester.tap(find.byKey(const ValueKey('lesson_narration_toggle')));
      await tester.pump();
      expect(container.read(settingsProvider).voiceCoachEnabled, isTrue);
      expect(container.read(settingsProvider).voiceAutoRead, isTrue);

      // 4-option MCQ scrolls cleanly at 390x844 with zero overflow.
      const mcqLesson = LotusCourseLesson(
        id: 'w3_test_mcq',
        chapterId: 'ch1',
        sectionTitle: 'sec1',
        name: 'mcq',
        titleEn: 'MCQ',
        titleAr: 'سؤال',
        xpReward: 10,
        snippets: [
          LotusCourseSnippet(
            type: LotusSnippetType.lesson,
            fen: kInitialFEN,
            commentEn: 'Pick best opening move',
            commentAr: 'اختر أفضل نقلة افتتاحية',
            movesUci: [],
            arrows: {},
            circles: {},
            quiz: LotusCourseQuiz(
              optionsEn: ['e4', 'd4', 'Nf3', 'c4'],
              optionsAr: ['الخيار الأول', 'الخيار الثاني', 'الخيار الثالث', 'الخيار الرابع'],
              correctOptionIndex: 0,
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        _wrapAr(
          prefs,
          const LotusLessonPlayerPage(
            chapter: chapter,
            lesson: mcqLesson,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(SingleChildScrollView), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Wave 3.2B: EndgamePlayScreen hides tip by default and has no PopupMenu/Playout',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();
      final drill = kEndgameDrills.first;

      await tester.pumpWidget(
        _wrapAr(prefs, EndgamePlayScreen(drill: drill)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PopupMenuButton<String>), findsNothing);
      expect(find.text('العب الموقف حتى النهاية'), findsNothing);
      expect(find.textContaining(drill.tipText(true)), findsNothing);

      await tester.tap(find.byKey(const ValueKey('endgame_tip_toggle')));
      await tester.pumpAndSettle();
      expect(find.textContaining(drill.tipText(true)), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Wave 3.3: PlayController picks friendly bot and caps at 2200; PlayScreen hides switcher during match and removes duplicate sparkle',
    (tester) async {
      // Uncalibrated user gets friendly 850 bot.
      expect(
        PlayController.defaultBotForStats(const UserStats()).elo,
        850,
      );
      // High Elo user caps at 2200 (never auto-selects 2850 max engine).
      expect(
        PlayController.defaultBotForStats(
          const UserStats(placementEstimatedElo: 3000),
        ).elo,
        2200,
      );

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(_wrapAr(prefs, const PlayScreen()));
      await tester.pump(const Duration(milliseconds: 250));

      // No duplicate sparkle icon in AppBar.
      expect(find.byIcon(Icons.auto_awesome_outlined), findsNothing);
      // Pre-game shows the quiet mode switcher.
      expect(find.byKey(const ValueKey('play_mode_switcher')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Wave 3.4: BossMapScreen drops ability tag pills and BossSummaryDialog has 1 primary CTA + secondary row',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(_wrapAr(prefs, const BossMapScreen()));
      await tester.pumpAndSettle();

      final firstStageTags = BossCatalog.stages.first.abilityTags(true);
      for (final tag in firstStageTags) {
        expect(find.text(tag), findsNothing);
      }

      await tester.pumpWidget(
        _wrapAr(
          prefs,
          BossSummaryDialog(
            stage: BossCatalog.byId(BossStageId.hexKing),
            difficulty: BossDifficulty.easy,
            outcome: BossOutcome.whiteWin,
            outcomeReason: 'checkmate',
            turns: 12,
            captures: 4,
            abilitiesUsed: 1,
            rewardResult: const BossRewardResult(
              xpAwarded: 100,
              isNewStar: true,
              unlockedNextStageId: 'alien_pawn',
              totalStars: 1,
            ),
            isArabic: true,
            onRematch: () {},
            onBackToMap: () {},
            onNextStage: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.text('المرحلة التالية'), findsOneWidget);
      expect(find.text('إعادة'), findsOneWidget);
      expect(find.text('العودة للخريطة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Wave 3.5a: Games Hub has + import and no duplicate analytics cards',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(_wrapAr(prefs, const ReviewScreen()));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('games_import_pgn_btn')), findsOneWidget);
      expect(find.text('أقوى وأضعف افتتاحياتك'), findsNothing);
      expect(find.text('تحليل المباراة وأبرز الأرقام'), findsNothing);
      expect(find.text('ملخّص مبارياتك الأونلاين'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Wave 3.5b: active ReviewScreen keeps board, 48px chart, Next Mistake, coach card',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();

      // Active game review state with 1 mistake.
      final p0 = Chess.initial;
      const m1 = NormalMove(from: Square.e2, to: Square.e4);
      final p1 = p0.play(m1);
      final report = GameReviewReport(
        whiteName: 'You',
        blackName: 'Bot',
        result: '1-0',
        initialFen: p0.fen,
        initialEval: const EngineEvaluation(centipawns: 20, depth: 8),
        whiteAccuracy: 82,
        blackAccuracy: 74,
        moves: [
          AnalyzedMove(
            ply: 1,
            san: 'e4',
            uci: 'e2e4',
            move: m1,
            fenBefore: p0.fen,
            fenAfter: p1.fen,
            moverSide: Side.white,
            evalBefore: const EngineEvaluation(centipawns: 20, depth: 8),
            evalAfter: const EngineEvaluation(centipawns: -180, depth: 8),
            bestMoveUci: 'd2d4',
            centipawnLoss: 200,
            classification: MoveClassification.mistake,
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapAr(
          prefs,
          const ReviewScreen(),
          extraOverrides: [
            reviewControllerProvider.overrideWith(
              () => _FixedReviewController(
                ReviewState(
                  pgnInput: '1. e4',
                  report: report,
                  selectedPly: 1,
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('review_next_mistake_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('review-explanation')), findsOneWidget);
      expect(find.text('بعد الماتش'), findsNothing);
      expect(find.text('اسأل المدرب عن هذه النقلة'), findsNothing);
      expect(find.text('تفاصيل متقدمة (للمتعمقين)'), findsNothing);
      expect(find.text('مختبر FEN'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Wave 3.5c: ReviewScreen hides shell nav and formats ? opponent as الخصم; LotusPathMascot & BossMapScreen are matte with no neon/radial glow',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'settings_locale': 'ar'});
      final prefs = await SharedPreferences.getInstance();

      // 1. LotusPathMascot has no circular glowing border/container.
      await tester.pumpWidget(
        _wrapAr(
          prefs,
          const Scaffold(
            body: LotusPathMascot(accentColor: AppColors.emerald, size: 88),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(LotusPathMascot),
          matching: find.byType(Container),
        ),
        findsNothing,
      );

      // 2. BossMapScreen cards have no RadialGradient or LinearGradient glow.
      await tester.pumpWidget(_wrapAr(prefs, const BossMapScreen()));
      await tester.pumpAndSettle();
      final gradients = tester.widgetList<Container>(find.byType(Container)).where(
        (c) {
          final d = c.decoration;
          return d is BoxDecoration &&
              (d.gradient is RadialGradient || d.gradient is LinearGradient);
        },
      );
      expect(gradients, isEmpty);

      // 3. ReviewScreen hides shell nav and replaces '?' opponent with 'الخصم'.
      final p0 = Chess.initial;
      const m1 = NormalMove(from: Square.e2, to: Square.e4);
      final p1 = p0.play(m1);
      final report = GameReviewReport(
        whiteName: 'You',
        blackName: '?',
        result: '1-0',
        initialFen: p0.fen,
        initialEval: const EngineEvaluation(centipawns: 20, depth: 8),
        whiteAccuracy: 90,
        blackAccuracy: 70,
        moves: [
          AnalyzedMove(
            ply: 1,
            san: 'e4',
            uci: 'e2e4',
            move: m1,
            fenBefore: p0.fen,
            fenAfter: p1.fen,
            moverSide: Side.white,
            evalBefore: const EngineEvaluation(centipawns: 20, depth: 8),
            evalAfter: const EngineEvaluation(centipawns: 20, depth: 8),
            bestMoveUci: 'e2e4',
            centipawnLoss: 0,
            classification: MoveClassification.best,
          ),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          soundServiceProvider.overrideWithValue(_NoopSound()),
          chessEngineProvider.overrideWithValue(LocalDartEngineService()),
          reviewControllerProvider.overrideWith(
            () => _FixedReviewController(
              ReviewState(
                pgnInput: '1. e4',
                report: report,
                selectedPly: 1,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: AppTheme.light(isArabic: true),
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: ReviewScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(shellNavHiddenProvider), isTrue);
      expect(find.text('ضد الخصم'), findsOneWidget);
      expect(find.text('ضد ?'), findsNothing);

      // Disposing ReviewScreen restores shell nav cleanly.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(container.read(shellNavHiddenProvider), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
