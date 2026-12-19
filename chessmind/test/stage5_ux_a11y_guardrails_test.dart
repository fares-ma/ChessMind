import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/theme/app_theme.dart';
import 'package:chessmind/core/widgets/chess_board_wrapper.dart';
import 'package:chessmind/core/widgets/lotus_components.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/features/account/account_hub_screen.dart';
import 'package:chessmind/features/boss_battles/screens/boss_map_screen.dart';
import 'package:chessmind/features/endgames/endgames_screen.dart';
import 'package:chessmind/features/openings/openings_controller.dart';
import 'package:chessmind/features/openings/openings_screen.dart';
import 'package:chessmind/features/play/play_screen.dart';
import 'package:chessmind/features/puzzles/puzzles_controller.dart';
import 'package:chessmind/features/puzzles/puzzles_screen.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/review_screen.dart';
import 'package:chessmind/features/train/train_home_screen.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopSoundService extends ChessSoundService {
  @override
  Future<void> play(
    ChessSoundType type, {
    required bool soundEnabled,
    required bool hapticsEnabled,
  }) async {}
}

class _FakeEngine implements ChessEngineService {
  @override
  String get engineDisplayName => 'fake-stage5';
  @override
  bool get isNativeStockfish => false;
  @override
  void warmUp() {}
  @override
  Future<void> initialize() async {}
  @override
  Future<void> reload() async {}

  @override
  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async {
    return const EngineEvaluation(
      centipawns: -140,
      bestMoveUci: 'e7e5',
      pv: ['e7e5'],
      depth: 10,
    );
  }

  @override
  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int multiPv = 3,
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async =>
      const [];

  @override
  Future<String?> chooseBotMove(
    String fen,
    BotLevel bot, {
    bool isChess960 = false,
  }) async =>
      'e7e5';

  @override
  Future<void> dispose() async {}
}

class _FixedReviewController extends ReviewController {
  _FixedReviewController(this._preset);
  final ReviewState _preset;

  @override
  ReviewState build() => _preset;
}

GameReviewReport _buildSampleReport() {
  const line = [
    'e2e4',
    'e7e5',
    'g1f3',
    'b8c6',
    'f1b5',
    'a7a6',
    'b5a4',
    'g8f6',
  ];
  const classes = [
    MoveClassification.book,
    MoveClassification.book,
    MoveClassification.best,
    MoveClassification.good,
    MoveClassification.inaccuracy,
    MoveClassification.mistake,
    MoveClassification.great,
    MoveClassification.blunder,
  ];
  const losses = [0, 0, 0, 15, 70, 140, 0, 320];

  Position pos = Chess.initial;
  final moves = <AnalyzedMove>[];
  for (var i = 0; i < line.length; i++) {
    final mv = Move.parse(line[i])!;
    final fenBefore = pos.fen;
    final played = pos.makeSan(mv);
    final after = played.$1;
    final san = played.$2;
    moves.add(
      AnalyzedMove(
        ply: i + 1,
        san: san,
        uci: mv.uci,
        move: mv,
        fenBefore: fenBefore,
        fenAfter: after.fen,
        moverSide: pos.turn,
        evalBefore: EngineEvaluation(centipawns: 20 + i * 5),
        evalAfter: EngineEvaluation(centipawns: 20 - losses[i]),
        bestMoveUci: mv.uci,
        centipawnLoss: losses[i],
        classification: classes[i],
      ),
    );
    pos = after;
  }

  return GameReviewReport(
    whiteName: 'You',
    blackName: 'Bot',
    result: '1-0',
    initialFen: kInitialFEN,
    initialEval: const EngineEvaluation(centipawns: 20),
    moves: moves,
    whiteAccuracy: 82.0,
    blackAccuracy: 64.0,
    firstTheoryDeviationPly: 5,
  );
}

Future<SharedPreferences> _createPrefs({bool isAr = true}) async {
  SharedPreferences.setMockInitialValues({
    'settings_locale': isAr ? 'ar' : 'en',
    'settings_sound': false,
    'settings_haptics': false,
    'settings_onboarding_done': true,
  });
  return SharedPreferences.getInstance();
}

Future<void> _withSemantics(
  WidgetTester tester,
  Future<void> Function() body,
) async {
  final SemanticsHandle handle = tester.ensureSemantics();
  try {
    await body();
  } finally {
    handle.dispose();
  }
}

Widget _buildHost({
  required SharedPreferences prefs,
  required Widget child,
  required Size size,
  bool isAr = true,
  bool isDark = true,
  double textScale = 1.5,
  List<Override> overrides = const [],
}) {
  final locale = Locale(isAr ? 'ar' : 'en');
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      chessEngineProvider.overrideWithValue(_FakeEngine()),
      soundServiceProvider.overrideWithValue(_NoopSoundService()),
      ...overrides,
    ],
    child: MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.light(isArabic: isAr),
      darkTheme: AppTheme.dark(isArabic: isAr),
      themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, widget) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Directionality(
          textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
          child: widget!,
        ),
      ),
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpViewport(
    WidgetTester tester, {
    required SharedPreferences prefs,
    required Widget child,
    required Size size,
    bool isAr = true,
    bool isDark = true,
    double textScale = 1.5,
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(
      _buildHost(
        prefs: prefs,
        child: child,
        size: size,
        isAr: isAr,
        isDark: isDark,
        textScale: textScale,
        overrides: overrides,
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
  }

  group('5.1.1 TrainHomeScreen UX & A11y guardrails', () {
    testWidgets(
      '390x844, 800x1280, 1280x800 at 1.5x Dark+Light & AR+EN: 0 overflow + labeledTapTargetGuideline',
      (tester) async {
        addTearDown(tester.view.reset);
        await _withSemantics(tester, () async {
          final cases = <(Size, bool, bool)>[
            (const Size(390, 844), true, true),
            (const Size(390, 844), false, false),
            (const Size(800, 1280), true, false),
            (const Size(800, 1280), false, true),
            (const Size(1280, 800), true, true),
            (const Size(1280, 800), false, false),
          ];

          for (final (size, isDark, isAr) in cases) {
            final prefs = await _createPrefs(isAr: isAr);
            await pumpViewport(
              tester,
              prefs: prefs,
              child: const TrainHomeScreen(),
              size: size,
              isAr: isAr,
              isDark: isDark,
            );
            final label = '${size.width}x${size.height} dark=$isDark ar=$isAr';
            expect(tester.takeException(), isNull, reason: 'Exception on $label');
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          }
        });
      },
    );
  });

  group('5.1.2 PuzzlesScreen UX & A11y guardrails', () {
    testWidgets(
      'Puzzles Home 390x844 & 800x1280 at 1.5x: 0 overflow + labeled + androidTapTarget',
      (tester) async {
        addTearDown(tester.view.reset);
        await _withSemantics(tester, () async {
          for (final size in const [Size(390, 844), Size(800, 1280)]) {
            final prefs = await _createPrefs(isAr: true);
            await pumpViewport(
              tester,
              prefs: prefs,
              child: const PuzzlesScreen(inShell: true),
              size: size,
            );
            final label = 'PuzzlesHome ${size.width}x${size.height}';
            expect(tester.takeException(), isNull, reason: 'Exception on $label');
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          }
        });
      },
    );

    testWidgets(
      'Puzzles Active Board 390x844 & 800x1280 at 1.5x: 0 overflow, 0.0px Y-shift, labeled + androidTapTarget',
      (tester) async {
        addTearDown(tester.view.reset);
        await _withSemantics(tester, () async {
          for (final size in const [Size(390, 844), Size(800, 1280)]) {
            final prefs = await _createPrefs(isAr: true);
            await pumpViewport(
              tester,
              prefs: prefs,
              child: const PuzzlesScreen(inShell: true),
              size: size,
            );

            final startBtn = find.byKey(const ValueKey('puzzles_start'));
            await tester.ensureVisible(startBtn);
            await tester.tap(startBtn);
            await tester.pump(const Duration(milliseconds: 350));
            await tester.pump(const Duration(milliseconds: 350));

            final label = 'PuzzlesActive ${size.width}x${size.height}';
            expect(tester.takeException(), isNull, reason: 'Exception on $label');

            final boardFinder = find.byType(ChessBoardWrapper);
            expect(boardFinder, findsOneWidget, reason: 'Board missing on $label');
            final yBefore = tester.getTopLeft(boardFinder.first).dy;

            final container = ProviderScope.containerOf(
              tester.element(find.byType(PuzzlesScreen)),
            );
            container.read(puzzlesControllerProvider.notifier).showHint();
            await tester.pump(const Duration(milliseconds: 250));
            final yHint1 = tester.getTopLeft(boardFinder.first).dy;

            container.read(puzzlesControllerProvider.notifier).showHint();
            await tester.pump(const Duration(milliseconds: 250));
            final yHint2 = tester.getTopLeft(boardFinder.first).dy;

            expect((yHint1 - yBefore).abs(), equals(0.0),
                reason: 'Board shifted on hint 1 in $label');
            expect((yHint2 - yBefore).abs(), equals(0.0),
                reason: 'Board shifted on hint 2 in $label');

            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          }
        });
      },
    );
  });

  group('5.1.3 PlayScreen UX & A11y guardrails', () {
    testWidgets(
      '390x844 & 800x1280 Dark+Light at 1.5x: 0 overflow, calm match default, labeledTapTargetGuideline',
      (tester) async {
        addTearDown(tester.view.reset);
        await _withSemantics(tester, () async {
          for (final size in const [Size(390, 844), Size(800, 1280)]) {
            for (final isDark in const [true, false]) {
              final prefs = await _createPrefs(isAr: true);
              await pumpViewport(
                tester,
                prefs: prefs,
                child: const PlayScreen(),
                size: size,
                isDark: isDark,
              );
              final label = 'Play ${size.width}x${size.height} dark=$isDark';
              expect(tester.takeException(), isNull, reason: 'Exception on $label');

              final container = ProviderScope.containerOf(
                tester.element(find.byType(PlayScreen)),
              );
              expect(
                container.read(settingsProvider).showEvalBarInPlay,
                isFalse,
                reason: 'Match mode default must hide eval bar on $label',
              );

              await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            }
          }
        });
      },
    );
  });

  group('5.1.4 ReviewScreen UX & A11y guardrails', () {
    testWidgets(
      'Hub 390x844 & 800x1280 at 1.5x: 0 overflow + labeledTapTargetGuideline',
      (tester) async {
        addTearDown(tester.view.reset);
        await _withSemantics(tester, () async {
          for (final size in const [Size(390, 844), Size(800, 1280)]) {
            final prefs = await _createPrefs(isAr: true);
            await pumpViewport(
              tester,
              prefs: prefs,
              child: const ReviewScreen(),
              size: size,
            );
            final label = 'ReviewHub ${size.width}x${size.height}';
            expect(tester.takeException(), isNull, reason: 'Exception on $label');
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          }
        });
      },
    );

    testWidgets(
      'Active Review + Story Mode + What-If at 390x844 & 800x1280, 1.5x: 0 overflow, textContrast + labeled',
      (tester) async {
        addTearDown(tester.view.reset);
        await _withSemantics(tester, () async {
          for (final size in const [Size(390, 844), Size(800, 1280)]) {
            final prefs = await _createPrefs(isAr: true);
            final report = _buildSampleReport();
            await pumpViewport(
              tester,
              prefs: prefs,
              child: const ReviewScreen(),
              size: size,
              overrides: [
                reviewControllerProvider.overrideWith(
                  () => _FixedReviewController(
                    ReviewState(
                      pgnInput: '',
                      report: report,
                      selectedPly: 6,
                      orientation: Side.white,
                    ),
                  ),
                ),
              ],
            );

            final label = 'ReviewActive ${size.width}x${size.height}';
            expect(tester.takeException(), isNull, reason: 'Exception on $label');
            await expectLater(tester, meetsGuideline(textContrastGuideline));
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

            // Enter Story Mode.
            final storyBtn = find.byKey(const ValueKey('review_story_mode_btn'));
            await tester.ensureVisible(storyBtn);
            await tester.tap(storyBtn);
            await tester.pump(const Duration(milliseconds: 300));
            expect(find.byKey(const ValueKey('story_mode_card')), findsOneWidget);
            expect(tester.takeException(), isNull,
                reason: 'Exception in Story Mode on $label');
            await expectLater(tester, meetsGuideline(textContrastGuideline));

            // Exit Story Mode back to Review before testing inline What-If.
            final exitStoryBtn = find.descendant(
              of: find.byKey(const ValueKey('story_mode_card')),
              matching: find.text('العودة للمراجعة'),
            );
            await tester.ensureVisible(exitStoryBtn);
            await tester.tap(exitStoryBtn);
            await tester.pump(const Duration(milliseconds: 250));

            // Enter What-If branch on board.
            final board = tester.widget<ChessBoardWrapper>(
              find.byType(ChessBoardWrapper).first,
            );
            final legalMoves = board.gameData.validMoves;
            final fromSq = legalMoves.keys.first;
            final toSq = legalMoves[fromSq]!.first;
            board.onMove!(NormalMove(from: fromSq, to: toSq));
            await tester.pump(const Duration(milliseconds: 300));
            expect(
              find.byKey(const ValueKey('what_if_return_btn')),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull,
                reason: 'Exception in What-If on $label');
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          }
        });
      },
    );
  });

  group('5.1.5 BossMapScreen & AccountHubScreen UX & A11y guardrails', () {
    testWidgets(
      'BossMapScreen 390x844 & 800x1280 Dark+Light AR RTL at 1.5x: 0 overflow, contrast, tap target, label, matte shield card',
      (tester) async {
        addTearDown(tester.view.reset);
        await _withSemantics(tester, () async {
          for (final size in const [Size(390, 844), Size(800, 1280)]) {
            for (final isDark in const [true, false]) {
              final prefs = await _createPrefs(isAr: true);
              await pumpViewport(
                tester,
                prefs: prefs,
                child: const BossMapScreen(),
                size: size,
                isDark: isDark,
              );
              final label = 'BossMap ${size.width}x${size.height} dark=$isDark';
              expect(tester.takeException(), isNull, reason: 'Exception on $label');

              final weeklyCard = find.byKey(const ValueKey('nemesis_boss_weekly_card'));
              expect(weeklyCard, findsOneWidget);
              expect(
                find.descendant(
                  of: weeklyCard,
                  matching: find.byIcon(Icons.shield_rounded),
                ),
                findsOneWidget,
              );

              await expectLater(tester, meetsGuideline(textContrastGuideline));
              await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
              await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
            }
          }
        });
      },
    );

    testWidgets(
      'AccountHubScreen (Ranks & Settings) 390x844 & 800x1280 Dark+Light AR RTL at 1.5x: 0 overflow, contrast, tap target, label',
      (tester) async {
        addTearDown(tester.view.reset);
        await _withSemantics(tester, () async {
          for (final size in const [Size(390, 844), Size(800, 1280)]) {
            for (final isDark in const [true, false]) {
              for (final tab in const [0, 1]) {
                final prefs = await _createPrefs(isAr: true);
                await pumpViewport(
                  tester,
                  prefs: prefs,
                  child: AccountHubScreen(initialTab: tab),
                  size: size,
                  isDark: isDark,
                );
                final label =
                    'AccountHub tab=$tab ${size.width}x${size.height} dark=$isDark';
                expect(tester.takeException(), isNull, reason: 'Exception on $label');

                await expectLater(tester, meetsGuideline(textContrastGuideline));
                await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
                await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
              }
            }
          }
        });
      },
    );
  });

  group('5.1.6 EndgamePlayScreen & OpeningsScreen UX & A11y guardrails', () {
    testWidgets(
      'EndgamePlayScreen 390x844 & 800x1280 at 1.5x: 0 overflow & 0.0px board Y-shift across cue state changes',
      (tester) async {
        addTearDown(tester.view.reset);

        for (final size in const [Size(390, 844), Size(800, 1280)]) {
          final prefs = await _createPrefs(isAr: true);
          await pumpViewport(
            tester,
            prefs: prefs,
            child: EndgamePlayScreen(drill: kEndgameDrills.first),
            size: size,
          );
          final label = 'EndgamePlay ${size.width}x${size.height}';
          expect(tester.takeException(), isNull, reason: 'Exception on $label');

          final boardFinder = find.byType(ChessBoardWrapper);
          expect(boardFinder, findsOneWidget, reason: 'Board missing on $label');
          final yBefore = tester.getTopLeft(boardFinder.first).dy;

          final hintFinder = find.byIcon(Icons.lightbulb_outline_rounded);
          if (hintFinder.evaluate().isNotEmpty) {
            await tester.ensureVisible(hintFinder.first);
            await tester.tap(hintFinder.first);
            await tester.pump(const Duration(milliseconds: 250));
            final yHint1 = tester.getTopLeft(boardFinder.first).dy;
            expect((yHint1 - yBefore).abs(), equals(0.0),
                reason: 'Board shifted on endgame hint 1 in $label');

            await tester.tap(hintFinder.first);
            await tester.pump(const Duration(milliseconds: 250));
            final yHint2 = tester.getTopLeft(boardFinder.first).dy;
            expect((yHint2 - yBefore).abs(), equals(0.0),
                reason: 'Board shifted on endgame hint 2 in $label');
          } else {
            expect(find.byType(LotusFixedCueSlot), findsWidgets,
                reason: 'Expected LotusFixedCueSlot on $label');
          }
          expect(tester.takeException(), isNull,
              reason: 'Exception after hint on $label');
        }
      },
    );

    testWidgets(
      'OpeningsScreen 390x844 & 800x1280 at 1.5x: 0 overflow & 0.0px board Y-shift across cue state changes',
      (tester) async {
        addTearDown(tester.view.reset);

        for (final size in const [Size(390, 844), Size(800, 1280)]) {
          final prefs = await _createPrefs(isAr: true);
          await pumpViewport(
            tester,
            prefs: prefs,
            child: const OpeningsScreen(autoStartWhenIdle: true),
            size: size,
          );
          final label = 'Openings ${size.width}x${size.height}';
          expect(tester.takeException(), isNull, reason: 'Exception on $label');

          final boardFinder = find.byType(ChessBoardWrapper);
          if (boardFinder.evaluate().isNotEmpty) {
            final yBefore = tester.getTopLeft(boardFinder.first).dy;
            final container = ProviderScope.containerOf(
              tester.element(find.byType(OpeningsScreen)),
            );
            final oState = container.read(openingsControllerProvider);
            if (oState.repertoireLines.isNotEmpty) {
              container
                  .read(openingsControllerProvider.notifier)
                  .startFlashSession();
              await tester.pump(const Duration(milliseconds: 250));
              final yAfter = tester.getTopLeft(boardFinder.first).dy;
              expect((yAfter - yBefore).abs(), equals(0.0),
                  reason: 'Board shifted on opening cue change in $label');
            }
          }
          expect(tester.takeException(), isNull,
              reason: 'Exception after cue change on $label');
        }
      },
    );
  });
}
