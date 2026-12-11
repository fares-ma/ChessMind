// QA-K: graded hints (idea → piece → move), graded scoring, wrong-move
// refutation built only from verified facts, and the coach registers
// (Fusha / Egyptian / English).
import 'dart:ui' show Locale;

import 'package:chessground/chessground.dart';
import 'package:chessmind/core/coach/coach_phrases.dart';
import 'package:chessmind/core/coach/coach_text.dart';
import 'package:chessmind/core/coach/graded_hints.dart';
import 'package:chessmind/core/coach/move_facts.dart';
import 'package:chessmind/core/coach/refutation.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/storage/secure_secrets_store.dart';
import 'package:chessmind/data/puzzles_data.dart';
import 'package:chessmind/features/courses/lesson_playout_logic.dart';
import 'package:chessmind/features/endgames/endgames_screen.dart';
import 'package:chessmind/features/puzzles/puzzles_controller.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Deterministic engine: best replies by FEN, fixed score.
class _FakeEngine implements ChessEngineService {
  _FakeEngine(this.replies, {this.whiteCp = -600});

  final Map<String, String> replies;
  final int whiteCp;
  final List<String> asked = [];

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
  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async {
    asked.add(fen);
    return EngineEvaluation(
      centipawns: whiteCp,
      bestMoveUci: replies[fen],
      pv: [?replies[fen]],
      depth: depth,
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
      replies[fen];
  @override
  Future<void> dispose() async {}
}

Position _pos(String fen) => Chess.fromSetup(Setup.parseFen(fen));

const _mateFen =
    'r1bqkbnr/pppp1ppp/2n5/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 3 3';
const _afterSetupFen =
    'r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4';
const _afterWrongFen =
    'r1bqkb1r/pppp1ppp/2n2n2/4Q3/2B1P3/8/PPPP1PPP/RNB1K1NR b KQkq - 0 4';

const _scholarPuzzle = ChessPuzzle(
  id: 'qa_k_scholar',
  fen: _mateFen,
  movesUci: ['g8f6', 'h5f7'],
  theme: 'mateIn1',
  rating: 1500,
  titleAr: 'مات في نقلة',
  titleEn: 'Mate in 1',
  hintAr: '',
  hintEn: '',
  tags: ['mateIn1'],
);

const _fusha = AppSettings();
const _egy = AppSettings(coachEgyptian: true);
const _en = AppSettings(locale: Locale('en'));

/// Arabic text must not contain Latin words; chess notation is allowed only
/// inside the LTR marks produced by `san()` / `xpLabel()`.
bool _isPureArabic(String s) {
  final stripped = s
      .replaceAll(RegExp('\u200E[^\u200E]*\u200E'), '')
      .replaceAll('XP', '');
  return !RegExp(r'[A-Za-z]').hasMatch(stripped);
}

bool _hasArabic(String s) => RegExp(r'[؀-ۿ]').hasMatch(s);

Future<ProviderContainer> _container({
  Map<String, Object> prefs = const {},
  ChessEngineService? engine,
}) async {
  SharedPreferences.setMockInitialValues({
    'settings_sound': false,
    'settings_haptics': false,
    'settings_voice_coach': false,
    'stats_puzzle_elo': 1500,
    ...prefs,
  });
  final sp = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      secureSecretsProvider.overrideWithValue(SecureSecretsStore.inMemory()),
      if (engine != null) chessEngineProvider.overrideWithValue(engine),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('Move facts (dartchess only)', () {
    test('capture, check, mate and undefended flags are exact', () {
      final p = _pos(_afterSetupFen);
      final mate = moveFactsOf(p, Move.parse('h5f7'))!;
      expect(mate.san, 'Qxf7#');
      expect(mate.isMate, isTrue);
      expect(mate.captured, Role.pawn);
      // f7 was defended by the black king.
      expect(mate.capturedWasUndefended, isFalse);

      final free = moveFactsOf(_pos('4k3/8/8/3n4/8/8/8/3RK3 w - - 0 1'),
          Move.parse('d1d5'))!;
      expect(free.captured, Role.knight);
      expect(free.capturedWasUndefended, isTrue);
      expect(moveFactsOf(p, Move.parse('a1a8')), isNull); // illegal
    });

    test('mate-in-one and free-capture searches are exhaustive', () {
      final afterBlunder = _pos('3r2k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1')
          .play(Move.parse('a1a7')!);
      expect(findMateInOne(afterBlunder)?.uci, 'd8d1');
      final hang = _pos('4k3/8/3p4/8/8/5N2/8/4K3 w - - 0 1')
          .play(Move.parse('f3e5')!);
      expect(findFreeCapture(hang)?.uci, 'd6e5');
      expect(findFreeCapture(Chess.initial), isNull);
    });
  });

  group('Graded hint ideas only claim verified facts', () {
    test('a line that ends in mate → mate idea', () {
      final idea = puzzleHintIdea(
        pos: _pos(_afterSetupFen),
        remainingLine: const ['h5f7'],
        tags: const [],
      );
      expect(idea.kind, HintIdeaKind.mateInOne);
    });

    test('a motif tag → theme idea from the vetted catalog', () {
      final idea = puzzleHintIdea(
        pos: Chess.initial,
        remainingLine: const ['e2e4'],
        tags: const ['fork'],
      );
      expect(idea.kind, HintIdeaKind.theme);
      expect(idea.themeId, 'fork');
      expect(idea.line.fusha, contains('الشوكة'));
      expect(idea.line.egy, contains('بتهاجم'));
      expect(idea.line.en, contains('Fork'));
    });

    test('a mate tag whose line does not mate is NOT trusted', () {
      final idea = puzzleHintIdea(
        pos: Chess.initial,
        remainingLine: const ['e2e4'],
        tags: const ['mateIn2'],
      );
      expect(idea.kind, HintIdeaKind.neutral);
    });

    test('position facts: undefended piece, check, neutral', () {
      expect(
        puzzleHintIdea(
          pos: _pos('4k3/8/8/3n4/8/8/8/3RK3 w - - 0 1'),
          remainingLine: const ['d1d5'],
          tags: const [],
        ).kind,
        HintIdeaKind.winsUndefended,
      );
      expect(
        puzzleHintIdea(
          pos: _pos('4k3/8/8/8/8/8/8/R3K3 w - - 0 1'),
          remainingLine: const ['a1a7', 'e8f8', 'e1e2'],
          tags: const [],
        ).kind,
        // Ra7 is quiet and attacks no piece; no tag → neutral prompt.
        HintIdeaKind.neutral,
      );
      expect(
        exerciseHintIdea(
          pos: _pos('4k3/8/8/8/8/8/8/R3K3 w - - 0 1'),
          expected: Move.parse('a1a8'),
        ).kind,
        HintIdeaKind.check,
      );
    });

    test('stage 2 names the piece, stage 3 gives the move', () {
      final pos = _pos(_afterSetupFen);
      final exp = legalNormalMove(pos, Move.parse('h5f7'));
      final idea = puzzleHintIdea(
        pos: pos,
        remainingLine: const ['h5f7'],
        tags: const ['mateIn1'],
      );
      final s2 = hintStageLine(stage: 2, idea: idea, pos: pos, expected: exp);
      expect(s2.fusha, contains('الوزير'));
      expect(s2.en, 'Move the circled queen.');
      final s3 = hintStageLine(stage: 3, idea: idea, pos: pos, expected: exp);
      expect(s3.en, 'The move is Qxf7#.');
      expect(s3.fusha, contains('Qxf7#'));
    });
  });

  group('Scoring is graded and documented', () {
    test('puzzle XP: clean 15, idea 12, piece 9, move 2 (miss)', () {
      expect(HintScoring.puzzleXp(hintStage: 0, wrongMoves: 0), 15);
      expect(HintScoring.puzzleXp(hintStage: 1, wrongMoves: 0), 12);
      expect(HintScoring.puzzleXp(hintStage: 2, wrongMoves: 0), 9);
      expect(HintScoring.puzzleXp(hintStage: 3, wrongMoves: 0), 2);
      expect(HintScoring.puzzleXp(hintStage: 0, wrongMoves: 1), 9);
      expect(HintScoring.puzzleXp(hintStage: 0, wrongMoves: 3), 5);
      expect(HintScoring.puzzleXp(hintStage: 1, wrongMoves: 1), 9);
      expect(
        HintScoring.puzzleXp(hintStage: 0, wrongMoves: 0, revealed: true),
        2,
      );
    });

    test('lesson XP uses the mean step credit with a 20 % floor', () {
      expect(HintScoring.lessonXp(25, const []), 25);
      expect(HintScoring.lessonXp(25, const [0, 0]), 25);
      expect(HintScoring.lessonXp(25, const [1, 0]), 22);
      expect(HintScoring.lessonXp(25, const [3, 3]), 5);
      expect(HintScoring.endgameCountsAsMastered(2), isTrue);
      expect(HintScoring.endgameCountsAsMastered(3), isFalse);
    });
  });

  group('Wrong-move refutation is generated only from facts', () {
    test('an immediate mate is found without any engine', () {
      final fb = analyzeWrongMove(
        _pos('3r2k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1'),
        Move.parse('a1a7')!,
      );
      expect(fb.verdict, WrongMoveVerdict.refuted);
      expect(fb.refutation!.source, RefutationSource.mateSearch);
      expect(fb.line.en, 'After Ra7, your opponent can checkmate at once with Rd1#.');
      expect(fb.line.fusha, contains('كش مات'));
      expect(fb.line.egy, contains('على طول'));
    });

    test('a hanging piece is shown as a free capture', () {
      final fb = analyzeWrongMove(
        _pos('4k3/8/3p4/8/8/5N2/8/4K3 w - - 0 1'),
        Move.parse('f3e5')!,
      );
      expect(fb.refutation!.source, RefutationSource.freeCapture);
      expect(fb.line.en,
          'After Ne5, your opponent can take your knight for free with dxe5 — it is undefended.');
      expect(fb.line.egy, contains('حصانك'));
      expect(fb.line.egy, contains('ببلاش'));
    });

    test('engine says the move is still clearly good → no invented punishment', () {
      final fb = analyzeWrongMove(
        Chess.initial,
        Move.parse('d2d4')!,
        engineReplyUci: 'g8f6',
        moverScoreCp: 320,
      );
      expect(fb.verdict, WrongMoveVerdict.stillGood);
      expect(fb.refutation, isNull);
      expect(fb.line.en, contains("isn't the solution here"));
    });

    test('a quiet engine reply is attributed to the engine', () {
      final fb = analyzeWrongMove(
        Chess.initial,
        Move.parse('e2e4')!,
        engineReplyUci: 'c7c5',
        moverScoreCp: 20,
      );
      expect(fb.refutation!.source, RefutationSource.engine);
      expect(fb.line.en, "After e4, the engine's best reply for your opponent is c5.");
    });

    test('an illegal engine reply is ignored (never shown)', () {
      final fb = analyzeWrongMove(
        Chess.initial,
        Move.parse('e2e4')!,
        engineReplyUci: 'e2e4',
      );
      expect(fb.verdict, WrongMoveVerdict.unknown);
      expect(fb.line.en, "That's not the solution move. Try again.");
    });
  });

  group('Coach registers', () {
    test('coachText picks Fusha / Egyptian / English', () {
      expect(CoachPhrases.wellDone.of(_fusha), 'أحسنت!');
      expect(CoachPhrases.wellDone.of(_egy), 'برافو! كده صح');
      expect(CoachPhrases.wellDone.of(_en), 'Well done!');
      expect(CoachPhrases.tryAgain.of(_egy), 'جرّب تاني');
      expect(coachRegisterOf(_en), CoachRegister.english);
      // Egyptian falls back to Fusha when no colloquial line exists.
      expect(
        const CoachLine(fusha: 'ف', en: 'e').of(_egy),
        'ف',
      );
    });

    test('sample phrases: Egyptian differs from Fusha and nothing mixes languages',
        () {
      final lines = <CoachLine>[
        CoachPhrases.wellDone,
        CoachPhrases.solvedWithHelp,
        CoachPhrases.solutionShown,
        CoachPhrases.notQuite,
        CoachPhrases.tryAgain,
        CoachPhrases.notTheSolution,
        CoachPhrases.checkingReply,
        CoachPhrases.noHint,
        CoachPhrases.playArrowMove,
        CoachPhrases.notKeyMove,
        CoachPhrases.tooManyMoves,
        CoachPhrases.quizWrong,
        CoachPhrases.mistakeInEndgame,
        CoachPhrases.ideaUndefended,
        CoachPhrases.ideaNeutral,
        CoachPhrases.ideaPromotion,
        CoachPhrases.playoutGotMated,
        CoachPhrases.playoutTooSlow,
        CoachPhrases.endgameSolvedWithMoveShown,
        CoachPhrases.aiCoachQuota,
        CoachPhrases.ideaLineMate(3),
        CoachPhrases.ideaRoute(2),
        CoachPhrases.hintPiece(Role.rook),
        CoachPhrases.hintMove('Nf7+'),
        CoachPhrases.refuteCapture('Bd3', 'Bxf6', Role.knight),
        CoachPhrases.refuteCheckAttack('Kd2', 'Nc4+', Role.queen),
        CoachPhrases.refutePromotion('Kd2', 'a1=Q'),
        CoachPhrases.liveAccurate('Nf3'),
        CoachPhrases.liveLostSome('Qh5'),
        CoachPhrases.drawSurvived(25),
      ];
      for (final l in lines) {
        expect(l.egy, isNotNull, reason: l.fusha);
        for (final ar in l.arabicVariants) {
          expect(_isPureArabic(ar), isTrue, reason: ar);
          expect(_hasArabic(ar), isTrue, reason: ar);
        }
        expect(_hasArabic(l.en), isFalse, reason: l.en);
      }
      for (final t in kThemeIdeaEgy.entries) {
        expect(_isPureArabic(t.value), isTrue, reason: t.key);
        expect(themeIdea(t.key).line.en.isNotEmpty, isTrue);
      }
    });

    test('endgame / playout result lines exist in all three registers', () {
      for (final r in PlayoutReason.values) {
        if (r == PlayoutReason.none) continue;
        final l = playoutVerdictLine(r);
        expect(l.egy, isNotNull, reason: r.name);
        expect(l.egy, isNot(l.fusha), reason: r.name);
        expect(_isPureArabic(l.fusha) && _isPureArabic(l.egy!), isTrue);
        expect(_hasArabic(l.en), isFalse);
        // Legacy helper keeps returning the Fusha / English pair.
        expect(playoutVerdictText(r, true), l.fusha);
        expect(playoutVerdictText(r, false), l.en);
      }
    });

    test('Egyptian agreement follows the piece gender (الطابية is feminine)', () {
      expect(CoachPhrases.hintPiece(Role.rook).egy, contains('اللي عليها'));
      expect(CoachPhrases.hintPiece(Role.knight).egy, contains('اللي عليه '));
      expect(
        CoachPhrases.refuteFreeCapture('Rd4', 'Nxd4', Role.rook).egy,
        contains('مش محمية'),
      );
      expect(
        CoachPhrases.refuteFreeCapture('Nd4', 'exd4', Role.knight).egy,
        endsWith('مش محمي.'),
      );
    });

    test('Egyptian piece names are colloquial', () {
      expect(pieceName(Role.rook, CoachRegister.egyptian), 'الطابية');
      expect(pieceName(Role.pawn, CoachRegister.egyptian), 'العسكري');
      expect(pieceName(Role.rook, CoachRegister.fusha), 'الرخ');
      expect(yourPiece(Role.knight, CoachRegister.fusha), 'حصانك');
      expect(enemyPiece(Role.queen, CoachRegister.fusha), 'وزير الخصم');
    });
  });

  group('Puzzles controller: graded hints, scoring, wrong-move replay', () {
    test('three hint stages: idea (text) → piece (circle) → move (arrow)',
        () async {
      final c = await _container();
      final ctrl = c.read(puzzlesControllerProvider.notifier);
      ctrl.openCustomPuzzle(_scholarPuzzle);
      final elo0 = c.read(userStatsProvider).puzzleElo;

      ctrl.showHint();
      var st = c.read(puzzlesControllerProvider);
      expect(st.hintStep, 1);
      expect(st.shapes, isEmpty);
      expect(st.hintIdea.kind, HintIdeaKind.mateInOne);
      final eloAfterMiss = c.read(userStatsProvider).puzzleElo;
      expect(eloAfterMiss, lessThan(elo0)); // rating rule unchanged

      ctrl.showHint();
      st = c.read(puzzlesControllerProvider);
      expect(st.hintStep, 2);
      expect(st.shapes.single, isA<Circle>());

      ctrl.showHint();
      st = c.read(puzzlesControllerProvider);
      expect(st.hintStep, 3);
      expect(st.shapes.single, isA<Arrow>());

      ctrl.showHint(); // no 4th stage
      expect(c.read(puzzlesControllerProvider).hintStep, 3);
      // Rated only once.
      expect(c.read(userStatsProvider).puzzleElo, eloAfterMiss);
    });

    test('XP is graded: idea hint then solve = 12 XP; not farmable by retry',
        () async {
      final c = await _container();
      final ctrl = c.read(puzzlesControllerProvider.notifier);
      ctrl.openCustomPuzzle(_scholarPuzzle);
      final xp0 = c.read(userStatsProvider).xp;
      ctrl.showHint();
      await ctrl.onUserMove(Move.parse('h5f7')!);
      var st = c.read(puzzlesControllerProvider);
      expect(st.status, PuzzleStatus.solved);
      expect(c.read(userStatsProvider).xp - xp0, 12);
      expect(st.xpEarned, 12);

      // Retry and solve cleanly: already rated → nothing more.
      ctrl.retryPuzzle();
      await ctrl.onUserMove(Move.parse('h5f7')!);
      st = c.read(puzzlesControllerProvider);
      expect(st.status, PuzzleStatus.solved);
      expect(c.read(userStatsProvider).xp - xp0, 12);
    });

    test('hint → Retry → clean solve earns only the miss XP', () async {
      final c = await _container();
      final ctrl = c.read(puzzlesControllerProvider.notifier);
      ctrl.openCustomPuzzle(_scholarPuzzle);
      final xp0 = c.read(userStatsProvider).xp;
      ctrl.showHint();
      ctrl.retryPuzzle();
      await ctrl.onUserMove(Move.parse('h5f7')!);
      expect(c.read(userStatsProvider).xp - xp0, HintScoring.puzzleMissXp);
    });

    test('clean solve keeps the full 15 XP and the clean voice cue path',
        () async {
      final c = await _container();
      final ctrl = c.read(puzzlesControllerProvider.notifier);
      ctrl.openCustomPuzzle(_scholarPuzzle);
      final xp0 = c.read(userStatsProvider).xp;
      await ctrl.onUserMove(Move.parse('h5f7')!);
      expect(c.read(userStatsProvider).xp - xp0, 15);
      expect(c.read(puzzlesControllerProvider).madeMistakeInAttempt, isFalse);
    });

    test('wrong move: the refutation is played on the board, then retry',
        () async {
      final engine = _FakeEngine({_afterWrongFen: 'c6e5'});
      final c = await _container(engine: engine);
      final ctrl = c.read(puzzlesControllerProvider.notifier);
      ctrl.openCustomPuzzle(_scholarPuzzle);
      final xp0 = c.read(userStatsProvider).xp;

      await ctrl.onUserMove(Move.parse('h5e5')!);
      var st = c.read(puzzlesControllerProvider);
      expect(st.status, PuzzleStatus.wrong);
      expect(st.wrongState, isNotNull);
      expect(st.wrongState!.isPending, isTrue);
      expect(st.position.fen, _afterWrongFen); // learner sees their move

      await ctrl.pendingRefutation;
      st = c.read(puzzlesControllerProvider);
      final fb = st.wrongState!.feedback!;
      expect(fb.verdict, WrongMoveVerdict.refuted);
      expect(fb.refutation!.reply.san, 'Nxe5');
      expect(st.lastMove?.uci, 'c6e5');
      expect(st.shapes.single, isA<Arrow>());
      expect(fb.line.en,
          'After Qxe5+, your opponent can take your queen for free with Nxe5 — it is undefended.');
      expect(fb.line.of(_egy), contains('وزيرك'));

      // Board is read-only while explaining.
      await ctrl.onUserMove(Move.parse('e8e7')!);
      expect(c.read(puzzlesControllerProvider).status, PuzzleStatus.wrong);

      ctrl.retryAfterWrongMove();
      st = c.read(puzzlesControllerProvider);
      expect(st.status, PuzzleStatus.playing);
      expect(st.position.fen, _afterSetupFen);
      expect(st.wrongState, isNull);

      await ctrl.onUserMove(Move.parse('h5f7')!);
      st = c.read(puzzlesControllerProvider);
      expect(st.status, PuzzleStatus.solved);
      // One wrong move → 2 + round(13 × 0.5) = 9 XP.
      expect(c.read(userStatsProvider).xp - xp0, 9);
    });

    test('engine unavailable: still explains with verified facts only',
        () async {
      final c = await _container(engine: _FakeEngine(const {}));
      final ctrl = c.read(puzzlesControllerProvider.notifier);
      ctrl.openCustomPuzzle(_scholarPuzzle);
      await ctrl.onUserMove(Move.parse('h5e5')!);
      await ctrl.pendingRefutation;
      final fb = c.read(puzzlesControllerProvider).wrongState!.feedback!;
      // Nxe5 wins the undefended queen — found without the engine.
      expect(fb.refutation!.source, RefutationSource.freeCapture);
      expect(fb.refutation!.reply.san, 'Nxe5');
    });

    test('engine says the move still wins → no reply is shown, no punishment',
        () async {
      final engine = _FakeEngine({_afterWrongFen: 'c6e5'}, whiteCp: 450);
      final c = await _container(engine: engine);
      final ctrl = c.read(puzzlesControllerProvider.notifier);
      ctrl.openCustomPuzzle(_scholarPuzzle);
      // Bxf7+ is not the solution (Qxf7#), but the engine rates it +4.5.
      await ctrl.onUserMove(Move.parse('c4f7')!);
      await ctrl.pendingRefutation;
      final st = c.read(puzzlesControllerProvider);
      final fb = st.wrongState!.feedback!;
      expect(fb.verdict, WrongMoveVerdict.stillGood);
      expect(fb.refutation, isNull);
      expect(st.shapes, isEmpty);
      expect(st.lastMove?.uci, 'c4f7'); // only the learner's move is shown
    });

    test('hint while a wrong move is explained restores the position first',
        () async {
      final c = await _container(engine: _FakeEngine({_afterWrongFen: 'c6e5'}));
      final ctrl = c.read(puzzlesControllerProvider.notifier);
      ctrl.openCustomPuzzle(_scholarPuzzle);
      await ctrl.onUserMove(Move.parse('h5e5')!);
      await ctrl.pendingRefutation;
      ctrl.showHint();
      final st = c.read(puzzlesControllerProvider);
      expect(st.status, PuzzleStatus.playing);
      expect(st.position.fen, _afterSetupFen);
      expect(st.hintStep, 1);
    });

    test('puzzle rush keeps its fast strike flow (no refutation replay)',
        () async {
      final engine = _FakeEngine(const {});
      final c = await _container(engine: engine);
      final ctrl = c.read(puzzlesControllerProvider.notifier);
      ctrl.toggleRushMode();
      ctrl.startPuzzleRush();
      final st = c.read(puzzlesControllerProvider);
      final expected = st.currentPuzzle.movesUci[st.moveCursor];
      NormalMove? wrong;
      for (final m in allLegalMoves(st.position)) {
        if (m.uci != expected && !st.position.play(m).isCheckmate) {
          wrong = m;
          break;
        }
      }
      await ctrl.onUserMove(wrong!);
      final after = c.read(puzzlesControllerProvider);
      expect(after.rushStrikesLeft, 2);
      expect(after.wrongState, isNull);
      expect(engine.asked, isEmpty);
      ctrl.stopPuzzleRush();
    });
  });
}
