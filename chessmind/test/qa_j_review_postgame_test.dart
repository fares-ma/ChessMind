// QA-J review: post-game screen ("After the game"), spaced mistake-card
// scheduling (+1 / +3 / +7 days), mistake-pattern detection minimums and the
// non-farmable XP of "Try again".
import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/coach/coach_text.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/mistake_review_schedule.dart';
import 'package:chessmind/features/review/mistake_why_service.dart';
import 'package:chessmind/features/review/post_game_screen.dart';
import 'package:chessmind/features/review/post_game_service.dart';
import 'package:chessmind/features/review/review_confidence.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

AnalyzedMove _mk(
  String fen,
  String uci, {
  MoveClassification cls = MoveClassification.blunder,
  required int ply,
  String? best,
  List<String> punishPv = const [],
  int? cpBefore = 0,
  int? cpAfter = 0,
  int? mateAfter,
  int cpLoss = 300,
  String? second,
  int? secondGap,
  VerdictConfidence confidence = VerdictConfidence.confident,
}) {
  final pos = Chess.fromSetup(Setup.parseFen(fen));
  final norm = pos.normalizeMove(NormalMove.fromUci(uci));
  final (after, san) = pos.makeSan(norm);
  return AnalyzedMove(
    ply: ply,
    san: san,
    uci: norm.uci,
    move: norm,
    fenBefore: fen,
    fenAfter: after.fen,
    moverSide: pos.turn,
    evalBefore: EngineEvaluation(centipawns: cpBefore, bestMoveUci: best, pv: best == null ? const [] : [best], depth: 12),
    evalAfter: EngineEvaluation(centipawns: cpAfter, mateIn: mateAfter, pv: punishPv, depth: 12),
    bestMoveUci: best,
    centipawnLoss: cpLoss,
    classification: cls,
    secondBestUci: second,
    secondBestGapCp: secondGap,
    confidence: confidence,
  );
}

const _hangFen = 'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
const _forkFen = '4k3/8/8/8/3n4/8/7P/R3K3 w - - 0 1';
const _backFen = '4r1k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1';

GameReviewReport _report({String white = 'You', String black = 'Bot'}) {
  final moves = <AnalyzedMove>[
    _mk(_hangFen, 'f3g5', ply: 5, best: 'f1c4', punishPv: const ['d8g5', 'd2d4', 'g5g6'], cpBefore: 30, cpAfter: -320, cpLoss: 350),
    // Black's own mistake: never in White's top list.
    _mk('rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1', 'f7f6', ply: 6, best: 'e7e5', cpBefore: 30, cpAfter: 400, cpLoss: 370),
    // Withheld (close call): never in the top list.
    _mk('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1', 'b1a3',
        cls: MoveClassification.inaccuracy, ply: 7, best: 'e2e4', cpLoss: 60, confidence: VerdictConfidence.closeCall),
    _mk(_forkFen, 'h2h3', ply: 41, best: 'e1d2', punishPv: const ['d4c2', 'e1d2', 'c2a1', 'h3h4'], cpBefore: -200, cpAfter: -700, cpLoss: 500),
    _mk(_backFen, 'd1d7', ply: 61, best: 'h2h3', punishPv: const ['e8e1'], cpBefore: 0, cpAfter: null, mateAfter: -1, cpLoss: 9000),
    // A small confident inaccuracy: 4th worst, so not in the top 3.
    _mk('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1', 'g2g4',
        cls: MoveClassification.inaccuracy, ply: 1, best: 'e2e4', cpBefore: 30, cpAfter: -60, cpLoss: 90),
  ];
  return GameReviewReport(
    whiteName: white,
    blackName: black,
    result: '0-1',
    initialFen: Chess.initial.fen,
    initialEval: const EngineEvaluation(centipawns: 20, depth: 12),
    moves: moves,
    whiteAccuracy: 60,
    blackAccuracy: 70,
  );
}

class _FakeReview extends ReviewController {
  _FakeReview(this.report);
  final GameReviewReport report;
  @override
  ReviewState build() => ReviewState(pgnInput: '', report: report);
}

/// Shallow fake engine: its re-checks prove nothing, so verdicts stay.
class _FakeEngine implements ChessEngineService {
  @override
  String get engineDisplayName => 'fake';
  @override
  bool get isNativeStockfish => false;
  @override
  void warmUp() {}
  @override
  Future<void> initialize() async {}
  @override
  Future<void> reload() async {}
  @override
  Future<EngineEvaluation> evaluate(String fen, {int depth = 10, int? moveTimeMs, bool isChess960 = false}) async =>
      const EngineEvaluation(centipawns: 0, depth: 3);
  @override
  Future<List<EnginePvLine>> evaluateMultiPv(String fen,
          {int multiPv = 3, int depth = 10, int? moveTimeMs, bool isChess960 = false}) async =>
      const [];
  @override
  Future<String?> chooseBotMove(String fen, BotLevel bot, {bool isChess960 = false}) async => null;
  @override
  Future<void> dispose() async {}
}

class _NoopSound extends ChessSoundService {
  @override
  Future<void> play(ChessSoundType type, {required bool soundEnabled, required bool hapticsEnabled}) async {}
}

GamePatternRecord _rec(String key, Map<MistakeTag, int> tags) =>
    GamePatternRecord(gameKey: key, dayIso: '2026-12-01', errors: tags.values.fold(0, (a, b) => a + b), tags: tags);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Spaced review schedule (+1 / +3 / +7 days)', () {
    final d0 = DateTime(2026, 12, 11, 21, 30);
    DateTime day(int n) => DateTime(2026, 12, 11 + n, 9);

    test('first result → due tomorrow; then +3, +7, then graduated', () {
      var s = MistakeReviewScheduler.record(null, solvedCleanly: true, now: d0);
      expect(s.dueDay, '2026-12-12');
      expect(s.step, 0);
      // Practising again before the due day changes nothing.
      expect(identical(MistakeReviewScheduler.record(s, solvedCleanly: true, now: d0), s), isTrue);
      expect(MistakeReviewScheduler.isDue(s, d0), isFalse);
      expect(MistakeReviewScheduler.isDue(s, day(1)), isTrue);
      s = MistakeReviewScheduler.record(s, solvedCleanly: true, now: day(1));
      expect(s.dueDay, '2026-12-15', reason: '+3 days');
      expect(MistakeReviewScheduler.isDue(s, day(3)), isFalse);
      s = MistakeReviewScheduler.record(s, solvedCleanly: true, now: day(4));
      expect(s.dueDay, '2026-12-22', reason: '+7 days');
      s = MistakeReviewScheduler.record(s, solvedCleanly: true, now: day(11));
      expect(s.graduated, isTrue);
      expect(MistakeReviewScheduler.isDue(s, day(40)), isFalse);
    });

    test('a failed due review restarts at +1 day', () {
      var s = MistakeReviewScheduler.record(null, solvedCleanly: true, now: d0);
      s = MistakeReviewScheduler.record(s, solvedCleanly: true, now: day(1));
      s = MistakeReviewScheduler.record(s, solvedCleanly: false, now: day(4));
      expect(s.step, 0);
      expect(s.dueDay, '2026-12-16');
    });

    test('a late review still counts and schedules from the review day', () {
      var s = MistakeReviewScheduler.record(null, solvedCleanly: true, now: d0);
      s = MistakeReviewScheduler.record(s, solvedCleanly: true, now: day(5));
      expect(s.dueDay, '2026-12-19');
    });

    test('store persists under its own SharedPreferences key', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
      addTearDown(c.dispose);
      c.read(mistakeScheduleProvider.notifier).record('k1', solvedCleanly: true, now: d0);
      expect(prefs.getString(MistakeScheduleStore.storageKey), contains('2026-12-12'));
      final c2 = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
      addTearDown(c2.dispose);
      expect(c2.read(mistakeScheduleProvider)['k1']!.dueDay, '2026-12-12');
      expect(c2.read(mistakeScheduleProvider.notifier).dueKeys(day(1)), {'k1'});
      expect(c2.read(mistakeScheduleProvider.notifier).dueKeys(d0), isEmpty);
    });
  });

  group('Try again → mistake card + schedule, XP not farmable', () {
    test('creates the card once, schedules +1 day, XP at most once per day', () async {
      SharedPreferences.setMockInitialValues({'settings_locale': 'ar', 'settings_coach_egyptian': true});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        soundServiceProvider.overrideWithValue(_NoopSound()),
      ]);
      addTearDown(c.dispose);
      final report = _report();
      final m = report.moves.first;
      final xp0 = c.read(userStatsProvider).xp;
      final now = DateTime(2026, 12, 11, 12);

      final recorded = <String>{};
      final s1 = PostGameService.recordTryAgain(c.read,
          report: report, move: m, clean: true, recorded: recorded, now: now)!;
      expect(s1.dueDay, '2026-12-12');
      final cards = c.read(userStatsProvider).mistakeCards;
      expect(cards.length, 1);
      final card = cards.values.single;
      expect(card.bestSan, 'Bc4');
      expect(card.explanationAr, contains('غلطة كبيرة'), reason: 'Egyptian register');
      expect(card.explanationEn, contains('Qxg5'));
      expect(card.repetitions, 1);
      final xp1 = c.read(userStatsProvider).xp;
      expect(xp1, greaterThan(xp0));

      // Same visit: solving again records nothing.
      PostGameService.recordTryAgain(c.read, report: report, move: m, clean: true, recorded: recorded, now: now);
      expect(c.read(userStatsProvider).xp, xp1);
      expect(c.read(userStatsProvider).mistakeCards.values.single.repetitions, 1);

      // New visit, same day: no XP, schedule unchanged (not due yet), card kept.
      final s2 = PostGameService.recordTryAgain(c.read,
          report: report, move: m, clean: true, recorded: <String>{}, now: now.add(const Duration(hours: 2)))!;
      expect(c.read(userStatsProvider).xp, xp1);
      expect(s2.dueDay, '2026-12-12');
      expect(c.read(userStatsProvider).mistakeCards.length, 1);
    });
  });

  group('Mistake pattern detection', () {
    test('minimum 3 games, and the tag must appear in at least 2 of them', () {
      expect(MistakePatternDetector.kMinGames, 3);
      expect(MistakePatternDetector.kMinGamesWithTag, 2);
      final two = [
        _rec('a', {MistakeTag.hangingPiece: 2}),
        _rec('b', {MistakeTag.hangingPiece: 1}),
      ];
      expect(MistakePatternDetector.detect(two), isNull, reason: 'only 2 games');
      final spread = [
        _rec('a', {MistakeTag.hangingPiece: 1}),
        _rec('b', {MistakeTag.fork: 1}),
        _rec('c', {MistakeTag.endgame: 1}),
      ];
      expect(MistakePatternDetector.detect(spread), isNull, reason: 'no repeated tag');
      final repeated = [
        _rec('a', {MistakeTag.hangingPiece: 3}),
        _rec('b', {MistakeTag.fork: 1}),
        _rec('c', {MistakeTag.hangingPiece: 1}),
        _rec('d', const {}),
        _rec('e', {MistakeTag.hangingPiece: 1, MistakeTag.fork: 1}),
      ];
      final p = MistakePatternDetector.detect(repeated)!;
      expect(p.tag, MistakeTag.hangingPiece);
      expect(p.gamesWithTag, 3);
      expect(p.totalGames, 5);
      expect(p.percent, 60);
      expect(PostGameText.patternSentence(p, CoachRegister.egyptian),
          'أكتر غلطة عندك: قطع من غير حماية (60% من ماتشاتك).');
      expect(PostGameText.patternSentence(p, CoachRegister.fusha),
          'أكثر أخطائك تكرارًا: ترك قطع بلا حماية (60% من مبارياتك).');
      expect(PostGameText.patternSentence(p, CoachRegister.english),
          'Your most frequent mistake: leaving pieces undefended (in 60% of your games).');
    });

    test('ties go to the more serious tag; window keeps the last 30 games', () {
      final tie = [
        _rec('a', {MistakeTag.hangingPiece: 1, MistakeTag.backRank: 1}),
        _rec('b', {MistakeTag.hangingPiece: 1, MistakeTag.backRank: 1}),
        _rec('c', const {}),
      ];
      expect(MistakePatternDetector.detect(tie)!.tag, MistakeTag.backRank);
      final many = [
        for (var i = 0; i < 40; i++) _rec('g$i', i < 10 ? {MistakeTag.fork: 1} : const {}),
      ];
      expect(MistakePatternDetector.detect(many), isNull, reason: 'old forks fell out of the window');
    });

    test('tags of a game come from the engine facts of confident errors only', () {
      final tags = PostGameService.tagsOfGame(_report(), Side.white);
      expect(tags[MistakeTag.hangingPiece], 1);
      expect(tags[MistakeTag.fork], 1);
      expect(tags[MistakeTag.backRank], 1);
      expect(tags.values.fold<int>(0, (a, b) => a + b), 3,
          reason: 'withheld / untagged / opponent moves add nothing');
      expect(MistakeTag.hangingPiece.puzzleTheme, 'hangingPiece');
      expect(MistakeTag.backRank.puzzleTheme, 'backRankMate');
      expect(PostGameText.themeTitle('fork', CoachRegister.english), 'Fork');
    });

    test('store: re-reviewing a game replaces it (no double count, no stale tags)', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
      addTearDown(c.dispose);
      final store = c.read(mistakePatternStoreProvider.notifier);
      store.upsert(_rec('g1', {MistakeTag.hangingPiece: 1}));
      store.mergeTags('g1', {MistakeTag.fork: 1});
      expect(c.read(mistakePatternStoreProvider).single.tags,
          {MistakeTag.hangingPiece: 1, MistakeTag.fork: 1});
      store.upsert(_rec('g1', {MistakeTag.hangingPiece: 1}));
      final list = c.read(mistakePatternStoreProvider);
      expect(list.length, 1);
      expect(list.single.tags, {MistakeTag.hangingPiece: 1});
      store.mergeTags('missing', {MistakeTag.fork: 1});
      expect(c.read(mistakePatternStoreProvider).length, 1);
    });
  });

  group('Post-game selection', () {
    test('top 3 = worst confident errors of the player, in game order', () {
      final top = PostGameService.topMistakes(_report(), Side.white);
      expect(top.map((m) => m.ply), [5, 41, 61]);
      expect(PostGameService.topMistakes(_report(), Side.black).map((m) => m.ply), [6]);
    });

    test('the player side comes from "You" or the linked handles', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
      addTearDown(c.dispose);
      final s = c.read(settingsProvider);
      expect(PostGameService.resolveUserSide(_report(), s), Side.white);
      expect(PostGameService.resolveUserSide(_report(white: 'Bot', black: 'You'), s), Side.black);
      expect(PostGameService.resolveUserSide(_report(white: 'Carlsen', black: 'Nepo'), s), isNull);
    });

    test('accepted answers: best move, a close 2nd line, or any mate — never the game move', () {
      final m = _mk(_hangFen, 'f3g5', ply: 5, best: 'f1c4', second: 'b1c3', secondGap: 40);
      expect(PostGameService.isAcceptedAnswer(m, 'f1c4'), isTrue);
      expect(PostGameService.isAcceptedAnswer(m, 'b1c3'), isTrue);
      expect(PostGameService.isAcceptedAnswer(m, 'f3g5'), isFalse);
      expect(PostGameService.isAcceptedAnswer(m, 'a2a3'), isFalse);
      final far = _mk(_hangFen, 'f3g5', ply: 5, best: 'f1c4', second: 'b1c3', secondGap: 120);
      expect(PostGameService.isAcceptedAnswer(far, 'b1c3'), isFalse);
      final mate = _mk('6k1/5ppp/8/8/8/8/8/3R2K1 w - - 0 1', 'g1f1', ply: 9, best: 'd1d8');
      expect(PostGameService.isAcceptedAnswer(mate, 'd1d8'), isTrue);
    });

    test('game key is stable and move-order sensitive', () {
      expect(PostGameService.gameKey(_report()), PostGameService.gameKey(_report()));
      final other = _report();
      final swapped = GameReviewReport(
        whiteName: other.whiteName,
        blackName: other.blackName,
        result: other.result,
        initialFen: other.initialFen,
        initialEval: other.initialEval,
        moves: other.moves.reversed.toList(),
        whiteAccuracy: 0,
        blackAccuracy: 0,
      );
      expect(PostGameService.gameKey(swapped), isNot(PostGameService.gameKey(other)));
    });
  });

  group('Post-game screen', () {
    Future<void> pump(WidgetTester tester, Map<String, Object> prefsInit) async {
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues(prefsInit);
      final prefs = await SharedPreferences.getInstance();
      final isAr = prefsInit['settings_locale'] == 'ar';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            soundServiceProvider.overrideWithValue(_NoopSound()),
            chessEngineProvider.overrideWithValue(_FakeEngine()),
            reviewControllerProvider.overrideWith(() => _FakeReview(_report())),
          ],
          child: MaterialApp(
            home: Directionality(
              textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
              child: const PostGameScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('English: top 3 with explanation, Try again, pattern minimum, plan', (tester) async {
      await pump(tester, {'settings_locale': 'en'});
      expect(find.text('After the game'), findsOneWidget);
      expect(find.text('Your top 3 mistakes'), findsOneWidget);
      expect(find.byKey(const ValueKey('pg-try-5')), findsOneWidget);
      expect(find.byKey(const ValueKey('pg-try-41')), findsOneWidget);
      expect(find.byKey(const ValueKey('pg-try-61')), findsOneWidget);
      expect(find.byKey(const ValueKey('pg-try-1')), findsNothing);
      final ex = tester.widget<Text>(find.byKey(const ValueKey('pg-explain-5'))).data!;
      expect(ex, contains('The reply Qxg5 takes your knight on g5 for free'));
      expect(find.byKey(const ValueKey('post-game-pattern-min')), findsOneWidget);
      expect(find.textContaining('at least 3 of your reviewed games'), findsOneWidget);
      // No pattern yet → the plan says it is based on this game only.
      final plan = tester.widget<Text>(find.byKey(const ValueKey('post-game-plan-puzzles'))).data!;
      expect(plan, contains('From this game only:'));
      expect(plan, contains('Solve 5 "Back-Rank Mate" puzzles today.'));

      // Minimal UI: one action per mistake, no extra buttons or badges.
      expect(find.text('Show me why'), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(CircleAvatar), findsNothing);
      expect(find.text('Open puzzles'), findsOneWidget);
    });

    testWidgets('Egyptian Arabic with a detected pattern', (tester) async {
      await pump(tester, {
        'settings_locale': 'ar',
        'settings_coach_egyptian': true,
        MistakePatternStore.storageKey:
            '[{"k":"a","d":"2026-12-01","e":1,"t":{"hangingPiece":1}},'
                '{"k":"b","d":"2026-12-02","e":1,"t":{"hangingPiece":2}},'
                '{"k":"c","d":"2026-12-03","e":0,"t":{}},'
                '{"k":"d","d":"2026-12-04","e":1,"t":{"fork":1}},'
                '{"k":"e","d":"2026-12-05","e":1,"t":{"hangingPiece":1}}]',
      });
      expect(find.text('بعد الماتش'), findsOneWidget);
      expect(find.text('أهم 3 غلطات'), findsOneWidget);
      expect(find.text('جرّب تاني'), findsNWidgets(3));
      final pattern = tester.widget<Text>(find.byKey(const ValueKey('post-game-pattern'))).data!;
      expect(pattern, 'أكتر غلطة عندك: قطع من غير حماية (60% من ماتشاتك).');
      final plan = tester.widget<Text>(find.byKey(const ValueKey('post-game-plan-puzzles'))).data!;
      expect(plan, contains('حل 5 ألغاز من نوع'));
      expect(plan, isNot(contains('من الماتش ده بس')));
      final ex = tester.widget<Text>(find.byKey(const ValueKey('pg-explain-5'))).data!;
      expect(ex, contains('ببلاش'));
    });

    testWidgets('Fusha Arabic labels', (tester) async {
      await pump(tester, {'settings_locale': 'ar', 'settings_coach_egyptian': false});
      expect(find.text('بعد المباراة'), findsOneWidget);
      expect(find.text('أهم 3 أخطاء'), findsOneWidget);
      expect(find.text('حاول مرة أخرى'), findsNWidgets(3));
      expect(find.text('أرني السبب'), findsNothing);
    });
  });
}
