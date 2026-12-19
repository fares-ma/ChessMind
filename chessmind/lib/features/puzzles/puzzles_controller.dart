import 'dart:async';
import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/calibration/continuous_calibration_service.dart';
import '../../core/coach/graded_hints.dart';
import '../../core/coach/impulse_detector_service.dart';
import '../../core/coach/move_facts.dart';
import '../../core/coach/refutation.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/platform/platform_compat.dart';
import '../../core/storage/app_storage.dart';
import '../../core/storage/local_chess_db.dart';
import '../../core/theme/app_theme.dart';
import '../../data/puzzles_data.dart';
import '../../data/puzzles_database_loader.dart';
import '../account/guided_coach_plan.dart';
import 'puzzle_progress_store.dart';

final puzzleAutoAdvanceProvider = Provider<bool>((ref) => !isFlutterTestEnv);

final puzzleAutoAdvanceDelayProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 900),
);

final puzzleStuckAssistDelayProvider = Provider<Duration?>(
  (ref) => isFlutterTestEnv ? null : const Duration(seconds: 45),
);

enum PuzzleStatus { playing, wrong, solved, failed }

/// A wrong move being explained on the board (non-rush puzzles).
class PuzzleWrongState {
  const PuzzleWrongState({
    required this.before,
    required this.lastMoveBefore,
    required this.wrongMove,
    this.feedback,
  });

  /// Position the learner moved from (restored by "Try again").
  final Position before;
  final Move? lastMoveBefore;
  final NormalMove wrongMove;

  /// Null while the refutation is being computed.
  final WrongMoveFeedback? feedback;

  bool get isPending => feedback == null;

  PuzzleWrongState withFeedback(WrongMoveFeedback f) => PuzzleWrongState(
        before: before,
        lastMoveBefore: lastMoveBefore,
        wrongMove: wrongMove,
        feedback: f,
      );
}

class PuzzlesState {
  const PuzzlesState({
    required this.selectedTheme,
    this.selectedBracketId,
    required this.filteredPuzzles,
    required this.puzzleIndex,
    required this.position,
    required this.playerSide,
    required this.moveCursor,
    required this.status,
    required this.hintStep,
    required this.lastMove,
    required this.madeMistakeInAttempt,
    this.totalDbCount = 144,
    this.nearMyElo = true,
    this.isRushMode = false,
    this.rushActive = false,
    this.rushGameOver = false,
    this.rushScore = 0,
    this.rushStrikesLeft = 3,
    this.rushSecondsLeft = 180,
    this.isDailyPuzzle = false,
    this.dailyStats,
    this.ratingDelta,
    this.solutionRevealed = false,
    this.weaknessThemes = const [],
    this.attemptHintStage = 0,
    this.wrongMoves = 0,
    this.attemptsOnCurrentPly = 0,
    this.stuckAssistSquare,
    this.wrongState,
    this.xpEarned,
  });

  final String? selectedTheme;
  final String? selectedBracketId;
  final List<ChessPuzzle> filteredPuzzles;
  final int puzzleIndex;
  final Position position;
  final Side playerSide;

  /// Index into `currentPuzzle.movesUci` for the next expected move.
  final int moveCursor;
  final PuzzleStatus status;

  /// Graded hint for the current move: 0 = none, 1 = the idea (text),
  /// 2 = the piece to move (circle), 3 = the move (arrow).
  final int hintStep;
  final Move? lastMove;
  final bool madeMistakeInAttempt;
  final int totalDbCount;

  final bool nearMyElo;
  final bool isRushMode;
  final bool rushActive;
  final bool rushGameOver;
  final int rushScore;
  final int rushStrikesLeft;
  final int rushSecondsLeft;
  final bool isDailyPuzzle;
  final ApiDailyStats? dailyStats;

  /// Puzzle-rating change caused by the current puzzle (null until rated).
  final int? ratingDelta;

  /// True when the line was auto-played via "Solution" (not solved by the user).
  final bool solutionRevealed;

  /// Non-empty while a Weakness Radar session (mixed weakest themes) runs.
  final List<String> weaknessThemes;

  bool get isWeaknessSession => weaknessThemes.isNotEmpty;

  /// Highest hint stage used in this attempt (scoring, see [HintScoring]).
  final int attemptHintStage;

  /// Wrong moves played in this attempt.
  final int wrongMoves;

  /// Wrong moves played on the current ply (resets on ply advance / new puzzle).
  final int attemptsOnCurrentPly;

  /// Subtle matte amber origin square illuminated automatically when stuck.
  final Square? stuckAssistSquare;

  /// Wrong-move explanation shown on the board (null otherwise).
  final PuzzleWrongState? wrongState;

  /// XP this attempt earned (null until something was awarded).
  final int? xpEarned;

  /// The expected next move of the learner (null when the line is over).
  NormalMove? get expectedMove {
    if (moveCursor >= currentPuzzle.movesUci.length) return null;
    final pos = wrongState?.before ?? position;
    return legalNormalMove(pos, Move.parse(currentPuzzle.movesUci[moveCursor]));
  }

  /// Stage-1 idea for the current move (verified facts / theme tag).
  HintIdea get hintIdea {
    final pos = wrongState?.before ?? position;
    final line = moveCursor < currentPuzzle.movesUci.length
        ? currentPuzzle.movesUci.sublist(moveCursor)
        : const <String>[];
    return puzzleHintIdea(
      pos: pos,
      remainingLine: line,
      tags: currentPuzzle.effectiveTags,
    );
  }

  /// Hide the motif name until solved when the learner did not pick the theme
  /// (mixed / daily / weakness sessions) — the title would spoil the tactic.
  bool get hideMotifTitle =>
      (selectedTheme == null || isWeaknessSession) &&
      status != PuzzleStatus.solved;

  ChessPuzzle get currentPuzzle => filteredPuzzles[puzzleIndex];

  Set<Shape> get shapes {
    final refutation = wrongState?.feedback?.refutation;
    if (status == PuzzleStatus.wrong && refutation != null) {
      final m = refutation.reply.move;
      return {Arrow(color: AppColors.coral, orig: m.from, dest: m.to)};
    }
    if (status == PuzzleStatus.playing &&
        hintStep == 0 &&
        stuckAssistSquare != null) {
      return {
        Circle(
          color: AppColors.amber.withValues(alpha: 0.72),
          orig: stuckAssistSquare!,
        ),
      };
    }
    if (status != PuzzleStatus.playing || hintStep < 2) return const {};
    final pos = wrongState?.before ?? position;
    final expected = canonicalDisplayNormalMove(pos, expectedMove);
    if (expected == null) return const {};
    if (hintStep == 2) {
      return {Circle(color: AppColors.amber, orig: expected.from)};
    }
    return {
      Arrow(
        color: AppColors.emerald,
        orig: expected.from,
        dest: expected.to,
      ),
    };
  }

  Map<Square, Annotation> get annotations {
    if (lastMove is! NormalMove) return const {};
    final dest = landingSquareOf(position, lastMove as NormalMove);
    if (status == PuzzleStatus.solved) {
      return {
        dest: const Annotation(symbol: '✓', color: AppColors.emerald),
      };
    }
    if (status == PuzzleStatus.wrong) {
      final ws = wrongState;
      // Once the refutation is on the board the arrow tells the story.
      if (ws != null && ws.feedback?.refutation != null) return const {};
      final sq = ws?.wrongMove.to ?? dest;
      return {
        sq: const Annotation(symbol: '✗', color: AppColors.coral),
      };
    }
    return const {};
  }

  PuzzlesState copyWith({
    String? selectedTheme,
    bool clearTheme = false,
    String? selectedBracketId,
    bool clearBracket = false,
    List<ChessPuzzle>? filteredPuzzles,
    int? puzzleIndex,
    Position? position,
    Side? playerSide,
    int? moveCursor,
    PuzzleStatus? status,
    int? hintStep,
    Move? lastMove,
    bool? madeMistakeInAttempt,
    int? totalDbCount,
    bool? nearMyElo,
    bool? isRushMode,
    bool? rushActive,
    bool? rushGameOver,
    int? rushScore,
    int? rushStrikesLeft,
    int? rushSecondsLeft,
    bool? isDailyPuzzle,
    ApiDailyStats? dailyStats,
    bool clearDailyStats = false,
    int? ratingDelta,
    bool? solutionRevealed,
    List<String>? weaknessThemes,
    int? attemptHintStage,
    int? wrongMoves,
    int? attemptsOnCurrentPly,
    Square? stuckAssistSquare,
    bool clearStuckAssist = false,
    PuzzleWrongState? wrongState,
    bool clearWrongState = false,
    int? xpEarned,
  }) => PuzzlesState(
    selectedTheme: clearTheme ? null : (selectedTheme ?? this.selectedTheme),
    selectedBracketId: clearBracket
        ? null
        : (selectedBracketId ?? this.selectedBracketId),
    filteredPuzzles: filteredPuzzles ?? this.filteredPuzzles,
    puzzleIndex: puzzleIndex ?? this.puzzleIndex,
    position: position ?? this.position,
    playerSide: playerSide ?? this.playerSide,
    moveCursor: moveCursor ?? this.moveCursor,
    status: status ?? this.status,
    hintStep: hintStep ?? this.hintStep,
    lastMove: lastMove ?? this.lastMove,
    madeMistakeInAttempt: madeMistakeInAttempt ?? this.madeMistakeInAttempt,
    totalDbCount: totalDbCount ?? this.totalDbCount,
    nearMyElo: nearMyElo ?? this.nearMyElo,
    isRushMode: isRushMode ?? this.isRushMode,
    rushActive: rushActive ?? this.rushActive,
    rushGameOver: rushGameOver ?? this.rushGameOver,
    rushScore: rushScore ?? this.rushScore,
    rushStrikesLeft: rushStrikesLeft ?? this.rushStrikesLeft,
    rushSecondsLeft: rushSecondsLeft ?? this.rushSecondsLeft,
    isDailyPuzzle: isDailyPuzzle ?? this.isDailyPuzzle,
    dailyStats: clearDailyStats ? null : (dailyStats ?? this.dailyStats),
    ratingDelta: ratingDelta ?? this.ratingDelta,
    solutionRevealed: solutionRevealed ?? this.solutionRevealed,
    weaknessThemes: weaknessThemes ?? this.weaknessThemes,
    attemptHintStage: attemptHintStage ?? this.attemptHintStage,
    wrongMoves: wrongMoves ?? this.wrongMoves,
    attemptsOnCurrentPly: attemptsOnCurrentPly ?? this.attemptsOnCurrentPly,
    stuckAssistSquare: clearStuckAssist
        ? null
        : (stuckAssistSquare ?? this.stuckAssistSquare),
    wrongState: clearWrongState ? null : (wrongState ?? this.wrongState),
    xpEarned: xpEarned ?? this.xpEarned,
  );
}

class PuzzlesController extends Notifier<PuzzlesState> {
  static const int rushDurationSeconds = 180;
  static const int rushMaxStrikes = 3;

  Timer? _rushTimer;
  Timer? _autoAdvanceTimer;
  Timer? _stuckTimer;
  final Stopwatch _rushClock = Stopwatch();
  bool _disposed = false;
  int _normalPuzzlesSinceSrs = 0;
  int _batchPuzzleCount = 0;
  int _batchCleanCount = 0;

  /// Puzzles whose result already affected the rating — persisted, so neither
  /// fail → Retry → clean solve nor fail → restart app → solve can farm
  /// Elo/XP, and a puzzle is never penalised twice.
  static const String _kRatedPuzzleIdsKey = 'puzzles_rated_attempt_ids';
  static const int _maxPersistedRatedIds = 5000;
  Set<String>? _ratedPuzzleIdsCache;

  Set<String> _ratedPuzzleIds() {
    final cached = _ratedPuzzleIdsCache;
    if (cached != null) return cached;
    final stored = ref
            .read(sharedPreferencesProvider)
            .getStringList(_kRatedPuzzleIdsKey) ??
        const <String>[];
    return _ratedPuzzleIdsCache = <String>{...stored};
  }

  /// Puzzle whose rated miss was recorded in the *current* attempt: only it
  /// may receive the graded-hint XP bonus when the learner then solves it
  /// (cleared on every new attempt, so hint → Retry → solve earns nothing).
  String? _helpedBonusPuzzleId;

  /// Increments on every new attempt / wrong move (stale async guards).
  int _attemptToken = 0;
  DateTime _lastMovePromptAt = DateTime.now();
  Future<void>? _pendingRefutation;

  /// Completes when the current wrong-move refutation is on the board.
  Future<void> get pendingRefutation => _pendingRefutation ?? Future.value();

  void _recordPuzzleResultOnce({required bool solvedCleanly}) {
    final puzzle = state.currentPuzzle;
    final rated = _ratedPuzzleIds();
    if (!rated.add(puzzle.id)) return;
    if (!solvedCleanly) _helpedBonusPuzzleId = puzzle.id;
    final xpBefore = ref.read(userStatsProvider).xp;
    final ids = rated.toList(growable: false);
    ref.read(sharedPreferencesProvider).setStringList(
          _kRatedPuzzleIdsKey,
          ids.length > _maxPersistedRatedIds
              ? ids.sublist(ids.length - _maxPersistedRatedIds)
              : ids,
        );
    final before = ref.read(userStatsProvider).puzzleElo;
    ref.read(userStatsProvider.notifier).recordPuzzleResult(
          puzzleId: puzzle.id,
          puzzleRating: puzzle.rating,
          solvedCleanly: solvedCleanly,
        );
    final delta = ref.read(userStatsProvider).puzzleElo - before;
    final xpDelta = ref.read(userStatsProvider).xp - xpBefore;
    ref
        .read(puzzleThemeStatsProvider.notifier)
        .recordPuzzle(puzzle, solvedCleanly: solvedCleanly);
    ref
        .read(userStatsProvider.notifier)
        .recordPuzzleSrsOutcome(puzzle.id, solvedCleanly: solvedCleanly);
    _batchPuzzleCount++;
    if (solvedCleanly) _batchCleanCount++;
    if (_batchPuzzleCount >= 5) {
      final accuracy = _batchCleanCount / _batchPuzzleCount;
      _batchPuzzleCount = 0;
      _batchCleanCount = 0;
      ref
          .read(continuousCalibrationServiceProvider)
          .onPuzzleBatchCompleted(batchSize: 5, accuracy: accuracy);
    }
    state = state.copyWith(ratingDelta: delta, xpEarned: xpDelta);
  }

  /// Graded XP for a helped solve of a puzzle first rated in this attempt.
  void _awardHelpedSolveBonus() {
    final puzzle = state.currentPuzzle;
    if (_helpedBonusPuzzleId != puzzle.id || state.solutionRevealed) return;
    _helpedBonusPuzzleId = null;
    final bonus = HintScoring.puzzleHelpedSolveBonus(
      hintStage: state.attemptHintStage,
      wrongMoves: state.wrongMoves,
    );
    if (bonus <= 0) return;
    ref.read(userStatsProvider.notifier).addXp(bonus, countActivity: false);
    state = state.copyWith(xpEarned: (state.xpEarned ?? 0) + bonus);
  }
  int _shardLoadToken = 0;
  DateTime _puzzleStartedAt = DateTime.now();
  PuzzlesDatabase _activeDb = PuzzlesDatabase.fallback;

  static Move _norm(Position pos, Move m) =>
      m is NormalMove ? pos.normalizeMove(m) : m;

  @override
  PuzzlesState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _cancelRushTimer();
      cancelAutoAdvance();
      _cancelStuckTimer();
    });

    final asyncDb = ref.read(puzzlesDatabaseProvider);
    _activeDb = asyncDb.value ?? PuzzlesDatabase.fallback;

    ref.listen<AsyncValue<PuzzlesDatabase>>(puzzlesDatabaseProvider, (
      prev,
      next,
    ) {
      final loaded = next.value;
      if (loaded == null || identical(loaded, _activeDb)) return;
      _activeDb = loaded;
      _onDatabaseLoaded();
    });

    final initialList = _buildFilteredList(
      null,
      bracketId: null,
      nearMyElo: true,
    );
    return _initPuzzle(
      selectedTheme: null,
      selectedBracketId: null,
      list: initialList,
      index: 0,
      nearMyElo: true,
    );
  }

  void _cancelRushTimer() {
    _rushTimer?.cancel();
    _rushTimer = null;
  }

  /// Cancels any pending auto-advance timer (safe to call from UI taps).
  void cancelAutoAdvance() {
    _autoAdvanceTimer?.cancel();
    _autoAdvanceTimer = null;
  }

  void _cancelStuckTimer() {
    _stuckTimer?.cancel();
    _stuckTimer = null;
  }

  void _scheduleAutoAdvance() {
    cancelAutoAdvance();
    if (_disposed ||
        state.isDailyPuzzle ||
        state.isRushMode ||
        !ref.read(puzzleAutoAdvanceProvider)) {
      return;
    }
    final delay = ref.read(puzzleAutoAdvanceDelayProvider);
    final solvedPuzzleId = state.currentPuzzle.id;
    _autoAdvanceTimer = Timer(delay, () {
      _autoAdvanceTimer = null;
      if (_disposed ||
          state.status != PuzzleStatus.solved ||
          state.currentPuzzle.id != solvedPuzzleId ||
          state.isDailyPuzzle ||
          state.isRushMode) {
        return;
      }
      nextPuzzle();
    });
  }

  void _scheduleStuckTimer() {
    _cancelStuckTimer();
    if (_disposed || state.isRushMode || state.status != PuzzleStatus.playing) {
      return;
    }
    final delay = ref.read(puzzleStuckAssistDelayProvider);
    if (delay == null) return;
    final token = _attemptToken;
    final puzzleId = state.currentPuzzle.id;
    final cursor = state.moveCursor;
    _stuckTimer = Timer(delay, () {
      _stuckTimer = null;
      if (_disposed ||
          token != _attemptToken ||
          state.currentPuzzle.id != puzzleId ||
          state.moveCursor != cursor ||
          state.status != PuzzleStatus.playing ||
          state.hintStep > 0 ||
          state.isRushMode) {
        return;
      }
      _activateStuckAssist();
    });
  }

  void _activateStuckAssist() {
    if (state.status != PuzzleStatus.playing || state.hintStep > 0) return;
    final pos = state.wrongState?.before ?? state.position;
    final expected = canonicalDisplayNormalMove(pos, state.expectedMove);
    if (expected == null) return;
    state = state.copyWith(stuckAssistSquare: expected.from);
  }

  /// Seamlessly swaps in the full 3,430+ puzzle database without interrupting
  /// an in-progress puzzle attempt or active Puzzle Rush run.
  void _onDatabaseLoaded() {
    if (_disposed) return;
    final current = state.currentPuzzle;

    if (state.isRushMode) {
      final rushList = _sortedRushPuzzles();
      if (state.rushActive) {
        final seen = state.filteredPuzzles
            .take(state.puzzleIndex + 1)
            .toList(growable: false);
        final seenIds = seen.map((p) => p.id).toSet();
        final merged = <ChessPuzzle>[
          ...seen,
          ...rushList.where((p) => !seenIds.contains(p.id)),
        ];
        state = state.copyWith(
          filteredPuzzles: merged,
          totalDbCount: _activeDb.totalAvailableCount,
        );
      } else {
        final idx = rushList.indexWhere((p) => p.id == current.id);
        if (idx >= 0) {
          state = state.copyWith(
            filteredPuzzles: rushList,
            puzzleIndex: idx,
            totalDbCount: _activeDb.totalAvailableCount,
          );
        } else {
          state = state.copyWith(
            filteredPuzzles: <ChessPuzzle>[current, ...rushList],
            puzzleIndex: 0,
            totalDbCount: _activeDb.totalAvailableCount,
          );
        }
      }
      return;
    }

    final newList = _buildFilteredList(
      state.selectedTheme,
      bracketId: state.selectedBracketId,
      nearMyElo: state.nearMyElo,
    );
    final idx = newList.indexWhere((p) => p.id == current.id);
    if (idx >= 0) {
      state = state.copyWith(
        filteredPuzzles: newList,
        puzzleIndex: idx,
        totalDbCount: _activeDb.totalAvailableCount,
      );
    } else {
      state = state.copyWith(
        filteredPuzzles: <ChessPuzzle>[current, ...newList],
        puzzleIndex: 0,
        totalDbCount: _activeDb.totalAvailableCount,
      );
    }
    _scheduleThemeShardUpgrade(state.selectedTheme);
  }

  void _scheduleThemeShardUpgrade(String? theme) {
    if (_disposed ||
        state.isRushMode ||
        state.isDailyPuzzle ||
        state.isWeaknessSession) {
      return;
    }
    final token = ++_shardLoadToken;
    final bracketId = state.selectedBracketId;
    final nearMyElo = state.nearMyElo;
    final bracket = _findBracket(bracketId);
    final userStats = ref.read(userStatsProvider);
    final userElo = userStats.puzzleElo;
    final queryMin = bracket?.min ?? (nearMyElo ? (userElo - 300).clamp(400, 2600) : null);
    final queryMax = bracket?.max ?? (nearMyElo ? (userElo + 300).clamp(700, 3000) : null);

    _activeDb
        .queryAsync(
          theme: theme,
          minElo: queryMin,
          maxElo: queryMax,
          excludeIds: userStats.puzzlesSolvedIds,
          randomize: true,
        )
        .then((shardMatches) {
      if (_disposed || token != _shardLoadToken) return;
      if (state.selectedTheme != theme ||
          state.selectedBracketId != bracketId ||
          state.nearMyElo != nearMyElo ||
          state.isRushMode ||
          state.isDailyPuzzle ||
          state.isWeaknessSession ||
          state.status != PuzzleStatus.playing ||
          state.madeMistakeInAttempt ||
          state.hintStep > 0 ||
          state.moveCursor > 1) {
        return;
      }

      var matches = shardMatches;
      if (matches.isEmpty && bracket != null) {
        matches = _activeDb.query(theme: theme);
      }
      if (nearMyElo && matches.isNotEmpty) {
        final eloFiltered = matches
            .where((p) => (p.rating - userElo).abs() <= 300)
            .toList(growable: false);
        if (eloFiltered.isNotEmpty) matches = eloFiltered;
      }
      if (matches.isEmpty) {
        return;
      }

      final current = state.currentPuzzle;
      final idx = matches.indexWhere((p) => p.id == current.id);
      if (idx >= 0) {
        state = state.copyWith(
          filteredPuzzles: matches,
          puzzleIndex: idx,
          totalDbCount: _activeDb.totalAvailableCount,
        );
      } else if (state.puzzleIndex == 0 &&
          !state.madeMistakeInAttempt &&
          state.hintStep == 0) {
        state = _initPuzzle(
          selectedTheme: theme,
          selectedBracketId: bracketId,
          list: matches,
          index: 0,
          nearMyElo: nearMyElo,
        );
      } else {
        state = state.copyWith(
          filteredPuzzles: <ChessPuzzle>[current, ...matches],
          puzzleIndex: 0,
          totalDbCount: _activeDb.totalAvailableCount,
        );
      }
    });
  }

  List<ChessPuzzle> _sortedRushPuzzles() {
    final sorted = List<ChessPuzzle>.of(_activeDb.allPuzzles)
      ..sort((a, b) => a.rating.compareTo(b.rating));
    return sorted;
  }

  ({String id, int min, int max, String label})? _findBracket(
    String? bracketId,
  ) {
    if (bracketId == null) return null;
    for (final b in kRatingBrackets) {
      if (b.id == bracketId) return b;
    }
    return null;
  }

  List<ChessPuzzle> _buildFilteredList(
    String? theme, {
    required String? bracketId,
    required bool nearMyElo,
  }) {
    final bracket = _findBracket(bracketId);
    var matches = _activeDb.query(
      theme: theme,
      minElo: bracket?.min,
      maxElo: bracket?.max,
    );

    if (matches.isEmpty && bracket != null) {
      matches = _activeDb.query(theme: theme);
    }
    if (matches.isEmpty) {
      matches = _activeDb.allPuzzles;
    }

    if (!nearMyElo) return matches;

    final userElo = ref.read(userStatsProvider).puzzleElo;
    final eloFiltered = matches
        .where((p) => (p.rating - userElo).abs() <= 300)
        .toList(growable: false);
    return eloFiltered.isEmpty ? matches : eloFiltered;
  }

  PuzzlesState _initPuzzle({
    required String? selectedTheme,
    required String? selectedBracketId,
    required List<ChessPuzzle> list,
    required int index,
    bool nearMyElo = false,
    bool isRushMode = false,
    bool rushActive = false,
    bool rushGameOver = false,
    int rushScore = 0,
    int rushStrikesLeft = rushMaxStrikes,
    int rushSecondsLeft = rushDurationSeconds,
    bool isDailyPuzzle = false,
    List<String> weaknessThemes = const [],
  }) {
    _puzzleStartedAt = DateTime.now();
    _lastMovePromptAt = DateTime.now();
    _helpedBonusPuzzleId = null;
    _attemptToken++;
    _pendingRefutation = null;
    cancelAutoAdvance();
    _cancelStuckTimer();
    final puzzle = list[index];
    Position pos;
    try {
      pos = Chess.fromSetup(Setup.parseFen(puzzle.fen));
    } catch (_) {
      pos = Chess.initial;
    }
    Move? setupMove;
    var cursor = 0;

    if (puzzle.movesUci.isNotEmpty) {
      final parsed = Move.parse(puzzle.movesUci[0]);
      if (parsed != null && pos.isLegal(parsed)) {
        final norm = _norm(pos, parsed);
        pos = pos.playUnchecked(norm);
        setupMove = norm;
        cursor = 1;
      }
    }

    final nextState = PuzzlesState(
      selectedTheme: selectedTheme,
      selectedBracketId: selectedBracketId,
      filteredPuzzles: list,
      puzzleIndex: index,
      position: pos,
      playerSide: pos.turn,
      moveCursor: cursor,
      status: PuzzleStatus.playing,
      hintStep: 0,
      lastMove: setupMove,
      madeMistakeInAttempt: false,
      totalDbCount: _activeDb.totalAvailableCount,
      nearMyElo: nearMyElo,
      isRushMode: isRushMode,
      rushActive: rushActive,
      rushGameOver: rushGameOver,
      rushScore: rushScore,
      rushStrikesLeft: rushStrikesLeft,
      rushSecondsLeft: rushSecondsLeft,
      isDailyPuzzle: isDailyPuzzle,
      dailyStats: null,
      weaknessThemes: weaknessThemes,
    );
    if (!isRushMode) {
      Future.microtask(() {
        if (!_disposed &&
            state.currentPuzzle.id == puzzle.id &&
            state.status == PuzzleStatus.playing &&
            !state.isRushMode) {
          _scheduleStuckTimer();
        }
      });
    }
    return nextState;
  }

  /// Starts a Weakness Radar session: [puzzles] mixed from [themes] (the
  /// learner's weakest motifs). Motif titles stay hidden until solved.
  void startWeaknessSession(List<ChessPuzzle> puzzles, List<String> themes) {
    if (puzzles.isEmpty) return;
    _cancelRushTimer();
    _shardLoadToken++;
    state = _initPuzzle(
      selectedTheme: null,
      selectedBracketId: null,
      list: puzzles,
      index: 0,
      nearMyElo: false,
      weaknessThemes: List<String>.unmodifiable(themes),
    );
  }

  /// Leaves a Weakness Radar session back to the normal mixed feed.
  void exitWeaknessSession() {
    if (!state.isWeaknessSession) return;
    selectTheme(null);
  }

  void selectTheme(String? theme) {
    _cancelRushTimer();
    final list = _buildFilteredList(
      theme,
      bracketId: state.selectedBracketId,
      nearMyElo: state.nearMyElo,
    );
    state = _initPuzzle(
      selectedTheme: theme,
      selectedBracketId: state.selectedBracketId,
      list: list,
      index: 0,
      nearMyElo: state.nearMyElo,
    );
    _scheduleThemeShardUpgrade(theme);
  }

  void selectRatingBracket(String? bracketId) {
    _cancelRushTimer();
    final nextNear = bracketId != null ? false : state.nearMyElo;
    final list = _buildFilteredList(
      state.selectedTheme,
      bracketId: bracketId,
      nearMyElo: nextNear,
    );
    state = _initPuzzle(
      selectedTheme: state.selectedTheme,
      selectedBracketId: bracketId,
      list: list,
      index: 0,
      nearMyElo: nextNear,
    );
    _scheduleThemeShardUpgrade(state.selectedTheme);
  }

  void toggleNearMyElo() {
    _cancelRushTimer();
    final nextNear = !state.nearMyElo;
    final nextBracket = nextNear ? null : state.selectedBracketId;
    final list = _buildFilteredList(
      state.selectedTheme,
      bracketId: nextBracket,
      nearMyElo: nextNear,
    );
    state = _initPuzzle(
      selectedTheme: state.selectedTheme,
      selectedBracketId: nextBracket,
      list: list,
      index: 0,
      nearMyElo: nextNear,
    );
    _scheduleThemeShardUpgrade(state.selectedTheme);
  }

  void toggleRushMode() {
    if (state.isRushMode) {
      stopPuzzleRush();
      return;
    }
    _cancelRushTimer();
    final rushList = _sortedRushPuzzles();
    state = _initPuzzle(
      selectedTheme: state.selectedTheme,
      selectedBracketId: state.selectedBracketId,
      list: rushList,
      index: 0,
      nearMyElo: state.nearMyElo,
      isRushMode: true,
      rushActive: false,
      rushGameOver: false,
      rushScore: 0,
      rushStrikesLeft: rushMaxStrikes,
      rushSecondsLeft: rushDurationSeconds,
    );
  }

  void startPuzzleRush() {
    _cancelRushTimer();
    final rushList = _sortedRushPuzzles();
    state = _initPuzzle(
      selectedTheme: state.selectedTheme,
      selectedBracketId: state.selectedBracketId,
      list: rushList,
      index: 0,
      nearMyElo: state.nearMyElo,
      isRushMode: true,
      rushActive: true,
      rushGameOver: false,
      rushScore: 0,
      rushStrikesLeft: rushMaxStrikes,
      rushSecondsLeft: rushDurationSeconds,
    );
    _rushClock
      ..reset()
      ..start();
    _rushTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _onRushTick(),
    );
  }

  void stopPuzzleRush() {
    _cancelRushTimer();
    final list = _buildFilteredList(
      state.selectedTheme,
      bracketId: state.selectedBracketId,
      nearMyElo: state.nearMyElo,
    );
    state = _initPuzzle(
      selectedTheme: state.selectedTheme,
      selectedBracketId: state.selectedBracketId,
      list: list,
      index: 0,
      nearMyElo: state.nearMyElo,
      isRushMode: false,
      rushActive: false,
      rushGameOver: false,
      rushScore: 0,
      rushStrikesLeft: rushMaxStrikes,
      rushSecondsLeft: rushDurationSeconds,
    );
  }

  void _onRushTick() {
    if (_disposed ||
        !state.isRushMode ||
        !state.rushActive ||
        state.rushGameOver) {
      _cancelRushTimer();
      return;
    }
    // Wall-clock catch-up: browsers throttle timers in background tabs, so a
    // pure tick count would let a hidden Rush run far longer than 3 minutes.
    final byClock = rushDurationSeconds - _rushClock.elapsed.inSeconds;
    final nextSeconds = math.min(state.rushSecondsLeft - 1, byClock);
    if (nextSeconds <= 0) {
      _finishPuzzleRush(secondsLeft: 0);
    } else {
      state = state.copyWith(rushSecondsLeft: nextSeconds);
    }
  }

  void _finishPuzzleRush({
    int? strikesLeft,
    int? secondsLeft,
    Move? lastMove,
  }) {
    _cancelRushTimer();
    ref.read(userStatsProvider.notifier).recordPuzzleRushScore(state.rushScore);
    state = state.copyWith(
      rushActive: false,
      rushGameOver: true,
      rushStrikesLeft: strikesLeft ?? state.rushStrikesLeft,
      rushSecondsLeft: secondsLeft ?? state.rushSecondsLeft,
      status: PuzzleStatus.failed,
      lastMove: lastMove ?? state.lastMove,
    );
  }

  void openPuzzleById(String id) {
    _cancelRushTimer();
    final pool = _activeDb.allPuzzles;
    final idx = pool.indexWhere((p) => p.id == id);
    if (idx >= 0) {
      state = _initPuzzle(
        selectedTheme: null,
        selectedBracketId: null,
        list: pool,
        index: idx,
        nearMyElo: false,
      );
    }
  }

  void openCustomPuzzle(ChessPuzzle puzzle, {bool isDaily = false}) {
    _cancelRushTimer();
    final existingIdx = _activeDb.allPuzzles.indexWhere((p) => p.id == puzzle.id);
    if (existingIdx >= 0 && !isDaily) {
      openPuzzleById(puzzle.id);
      return;
    }
    state = _initPuzzle(
      selectedTheme: null,
      selectedBracketId: null,
      list: <ChessPuzzle>[puzzle, ..._activeDb.allPuzzles],
      index: 0,
      nearMyElo: false,
      isDailyPuzzle: isDaily,
    );
  }

  void setDailyStatsForTest(ApiDailyStats stats) {
    state = state.copyWith(dailyStats: stats);
  }

  void _maybeSubmitDailyAttempt(bool solvedCleanly) {
    if (!state.isDailyPuzzle || isFlutterTestEnv) return;
    if (!ref.read(settingsProvider).useCloudServer) return;
    final api = ref.read(chessMindApiClientProvider);
    if (!api.isConfigured) return;
    final elapsedMs = DateTime.now()
        .difference(_puzzleStartedAt)
        .inMilliseconds
        .clamp(300, 3600000);
    api
        .submitDailyAttempt(
          solved: true,
          timeMs: elapsedMs,
          mistakes: solvedCleanly ? 0 : 1,
        )
        .then((res) {
      if (!_disposed && state.isDailyPuzzle && res.success && res.data != null) {
        state = state.copyWith(dailyStats: res.data);
      }
    }).ignore();
  }

  void retryPuzzle() {
    state = _initPuzzle(
      selectedTheme: state.selectedTheme,
      selectedBracketId: state.selectedBracketId,
      list: state.filteredPuzzles,
      index: state.puzzleIndex,
      nearMyElo: state.nearMyElo,
      isRushMode: state.isRushMode,
      rushActive: state.rushActive,
      rushGameOver: state.rushGameOver,
      rushScore: state.rushScore,
      rushStrikesLeft: state.rushStrikesLeft,
      rushSecondsLeft: state.rushSecondsLeft,
      isDailyPuzzle: state.isDailyPuzzle,
      weaknessThemes: state.weaknessThemes,
    );
  }

  void nextPuzzle() {
    cancelAutoAdvance();
    _cancelStuckTimer();
    if (!state.isRushMode && !state.isDailyPuzzle && !state.isWeaknessSession) {
      if (_normalPuzzlesSinceSrs >= 3) {
        final dueIds = ref.read(userStatsProvider.notifier).duePuzzleSrsIds();
        final currentId = state.currentPuzzle.id;
        String? targetId;
        for (final id in dueIds) {
          if (id != currentId) {
            targetId = id;
            break;
          }
        }
        if (targetId != null) {
          final allIdx =
              _activeDb.allPuzzles.indexWhere((p) => p.id == targetId);
          if (allIdx >= 0) {
            _normalPuzzlesSinceSrs = 0;
            final srsPuzzle = _activeDb.allPuzzles[allIdx];
            final listIdx =
                state.filteredPuzzles.indexWhere((p) => p.id == srsPuzzle.id);
            final list = listIdx >= 0
                ? state.filteredPuzzles
                : <ChessPuzzle>[srsPuzzle, ...state.filteredPuzzles];
            final idx = listIdx >= 0 ? listIdx : 0;
            state = _initPuzzle(
              selectedTheme: state.selectedTheme,
              selectedBracketId: state.selectedBracketId,
              list: list,
              index: idx,
              nearMyElo: state.nearMyElo,
              weaknessThemes: state.weaknessThemes,
            );
            return;
          }
        }
      }
      _normalPuzzlesSinceSrs++;
    }
    final nextIdx = (state.puzzleIndex + 1) % state.filteredPuzzles.length;
    state = _initPuzzle(
      selectedTheme: state.selectedTheme,
      selectedBracketId: state.selectedBracketId,
      list: state.filteredPuzzles,
      index: nextIdx,
      nearMyElo: state.nearMyElo,
      isRushMode: state.isRushMode,
      rushActive: state.rushActive,
      rushGameOver: state.rushGameOver,
      rushScore: state.rushScore,
      rushStrikesLeft: state.rushStrikesLeft,
      rushSecondsLeft: state.rushSecondsLeft,
      weaknessThemes: state.weaknessThemes,
    );
  }

  void previousPuzzle() {
    cancelAutoAdvance();
    _cancelStuckTimer();
    final prevIdx =
        (state.puzzleIndex - 1 + state.filteredPuzzles.length) %
        state.filteredPuzzles.length;
    state = _initPuzzle(
      selectedTheme: state.selectedTheme,
      selectedBracketId: state.selectedBracketId,
      list: state.filteredPuzzles,
      index: prevIdx,
      nearMyElo: state.nearMyElo,
      isRushMode: state.isRushMode,
      rushActive: state.rushActive,
      rushGameOver: state.rushGameOver,
      rushScore: state.rushScore,
      rushStrikesLeft: state.rushStrikesLeft,
      rushSecondsLeft: state.rushSecondsLeft,
      weaknessThemes: state.weaknessThemes,
    );
  }

  /// Graded hint: 1 = the idea, 2 = the piece, 3 = the move.
  void showHint() {
    if (state.isRushMode ||
        state.status == PuzzleStatus.solved ||
        state.status == PuzzleStatus.failed) {
      return;
    }
    if (state.status == PuzzleStatus.wrong) retryAfterWrongMove();
    if (state.hintStep >= kMaxHintStage) return;
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);
    sound.play(
      ChessSoundType.hint,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    final nextHint = state.hintStep + 1;
    if (nextHint == 1) {
      // Generic "look at checks, captures and threats" cue — true for every
      // idea text, so it never contradicts what is shown.
      sound
          .playVoiceClip(
            'puzzle_hint',
            isArabic: settings.isArabic,
            voiceEnabled: settings.voiceCoachEnabled,
          )
          .ignore();
    }
    // Taking a hint before finding the solution counts as a rated miss
    // (rating rule unchanged); the XP is graded on solve.
    if (!state.madeMistakeInAttempt) {
      _recordPuzzleResultOnce(solvedCleanly: false);
    }
    cancelAutoAdvance();
    _cancelStuckTimer();
    state = state.copyWith(
      hintStep: nextHint,
      attemptHintStage: math.max(state.attemptHintStage, nextHint),
      madeMistakeInAttempt: true,
      clearStuckAssist: true,
    );
  }

  /// Leaves the wrong-move explanation and restores the position the learner
  /// moved from, so they can try again (light penalty: the attempt already
  /// counts as a miss for the rating; XP is graded).
  void retryAfterWrongMove() {
    final ws = state.wrongState;
    if (state.status != PuzzleStatus.wrong || ws == null) return;
    _attemptToken++;
    _pendingRefutation = null;
    Square? stuckSq = state.stuckAssistSquare;
    if (state.attemptsOnCurrentPly >= 2 && state.hintStep == 0) {
      final expected = canonicalDisplayNormalMove(ws.before, state.expectedMove);
      if (expected != null) stuckSq = expected.from;
    }
    state = state.copyWith(
      position: ws.before,
      lastMove: ws.lastMoveBefore,
      status: PuzzleStatus.playing,
      stuckAssistSquare: stuckSq,
      clearWrongState: true,
    );
    if (stuckSq == null && state.hintStep == 0) {
      _scheduleStuckTimer();
    }
  }

  /// Computes the opponent's refutation of [wrong] (facts + engine reply)
  /// and plays it on the board.
  Future<void> _explainWrongMove(
    Position before,
    NormalMove wrong,
    int token,
  ) async {
    final after = before.play(wrong);
    final started = DateTime.now();
    String? replyUci;
    int? moverScore;
    if (!after.isGameOver) {
      try {
        final engine = ref.read(chessEngineProvider);
        final ev = await engine
            .evaluate(
              after.fen,
              depth: engine.isNativeStockfish ? 12 : 8,
              moveTimeMs: engine.isNativeStockfish ? 350 : 600,
            )
            .timeout(const Duration(seconds: 6));
        replyUci = ev.bestMoveUci ?? (ev.pv.isNotEmpty ? ev.pv.first : null);
        moverScore = moverScoreFromWhiteView(
          mover: before.turn,
          centipawns: ev.centipawns,
          mateIn: ev.mateIn,
        );
      } catch (_) {
        // No engine: the verified facts below still apply.
      }
    }
    final feedback = analyzeWrongMove(
      before,
      wrong,
      engineReplyUci: replyUci,
      moverScoreCp: moverScore,
    );
    // Let the learner see their own move before the reply animates in.
    final elapsed = DateTime.now().difference(started);
    const minShow = Duration(milliseconds: 450);
    if (elapsed < minShow) await Future<void>.delayed(minShow - elapsed);
    if (_disposed || !ref.mounted || token != _attemptToken) return;
    final ws = state.wrongState;
    if (ws == null || state.status != PuzzleStatus.wrong) {
      return;
    }
    final reply = feedback.refutation?.reply;
    if (reply != null) {
      final settings = ref.read(settingsProvider);
      ref.read(soundServiceProvider).play(
            reply.isCapture
                ? ChessSoundType.capture
                : (reply.givesCheck ? ChessSoundType.check : ChessSoundType.move),
            soundEnabled: settings.soundEnabled,
            hapticsEnabled: settings.hapticsEnabled,
          );
    }
    state = state.copyWith(
      wrongState: ws.withFeedback(feedback),
      position: reply?.after,
      lastMove: reply?.move,
    );
  }

  Future<void> showSolution() async {
    if (state.isRushMode ||
        state.status == PuzzleStatus.solved ||
        state.solutionRevealed) {
      return;
    }
    if (state.status == PuzzleStatus.wrong) retryAfterWrongMove();
    _helpedBonusPuzzleId = null;
    final token = ++_attemptToken;
    final targetId = state.currentPuzzle.id;
    final wasMistakeAlreadyRecorded = state.madeMistakeInAttempt;
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);

    state = state.copyWith(
      hintStep: 0,
      madeMistakeInAttempt: true,
      solutionRevealed: true,
    );
    if (!wasMistakeAlreadyRecorded) {
      _recordPuzzleResultOnce(solvedCleanly: false);
    }
    if (state.isDailyPuzzle) {
      ref.read(dailyPuzzleProgressProvider.notifier).markDone(
            targetId,
            solvedCleanly: false,
            revealed: true,
          );
    }

    var pos = state.position;
    var cursor = state.moveCursor;
    final moves = state.currentPuzzle.movesUci;
    if (cursor >= moves.length) {
      state = state.copyWith(status: PuzzleStatus.solved);
      return;
    }

    while (cursor < moves.length) {
      if (_disposed ||
          token != _attemptToken ||
          state.currentPuzzle.id != targetId) {
        return;
      }
      final m = Move.parse(moves[cursor]);
      if (m == null || !pos.isLegal(m)) {
        state = state.copyWith(
          position: pos,
          moveCursor: cursor,
          status: PuzzleStatus.solved,
        );
        return;
      }
      final norm = _norm(pos, m);
      pos = pos.playUnchecked(norm);
      cursor++;
      final isLast = cursor >= moves.length || pos.isCheckmate;
      sound.play(
        pos.isCheck ? ChessSoundType.check : ChessSoundType.move,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      state = state.copyWith(
        position: pos,
        moveCursor: cursor,
        lastMove: norm,
        status: isLast ? PuzzleStatus.solved : PuzzleStatus.playing,
      );
      if (isLast) return;
      await Future<void>.delayed(
        Duration(milliseconds: isFlutterTestEnv ? 1 : 520),
      );
    }
  }

  Future<void> onUserMove(Move move) async {
    if (state.isRushMode && (!state.rushActive || state.rushGameOver)) {
      return;
    }
    if (state.status != PuzzleStatus.playing &&
        state.status != PuzzleStatus.wrong) {
      return;
    }
    // While a wrong move is being explained the board is read-only; "Try
    // again" restores the position.
    if (state.wrongState != null) return;
    if (!state.position.isLegal(move)) return;
    if (state.moveCursor >= state.currentPuzzle.movesUci.length) return;

    final playedNorm = _norm(state.position, move);
    final nextAfterUser = state.position.playUnchecked(playedNorm);
    final moveThinkDuration = DateTime.now().difference(_lastMovePromptAt);
    _lastMovePromptAt = DateTime.now();
    final expectedRaw = Move.parse(
      state.currentPuzzle.movesUci[state.moveCursor],
    );
    final expectedNorm =
        expectedRaw != null ? _norm(state.position, expectedRaw) : null;

    // Accept exact expected move OR any alternative instant checkmate on any ply!
    final isCorrect =
        (expectedNorm != null && playedNorm.uci == expectedNorm.uci) ||
        nextAfterUser.isCheckmate;

    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);

    if (!isCorrect) {
      ref.read(impulseSessionProvider.notifier).recordMove(
            thinkTime: moveThinkDuration,
            wasMistake: true,
            smartBrakeEnabled: settings.smartBrakeEnabled,
          );
      sound.play(
        ChessSoundType.wrong,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      unawaited(
        sound.playVoiceClip(
          'puzzle_retry',
          isArabic: settings.isArabic,
          voiceEnabled: settings.voiceCoachEnabled,
        ),
      );

      if (state.isRushMode) {
        final nextStrikes = state.rushStrikesLeft - 1;
        if (nextStrikes <= 0) {
          _finishPuzzleRush(strikesLeft: 0, lastMove: playedNorm);
          return;
        }
        state = state.copyWith(
          status: PuzzleStatus.wrong,
          madeMistakeInAttempt: true,
          lastMove: playedNorm,
          rushStrikesLeft: nextStrikes,
        );
        return;
      }

      cancelAutoAdvance();
      _cancelStuckTimer();
      final nextPlyAttempts = state.attemptsOnCurrentPly + 1;
      if (!state.madeMistakeInAttempt) {
        state = state.copyWith(madeMistakeInAttempt: true);
        _recordPuzzleResultOnce(solvedCleanly: false);
      }
      state = state.copyWith(
        wrongMoves: state.wrongMoves + 1,
        attemptsOnCurrentPly: nextPlyAttempts,
      );
      if (!settings.puzzleRetryAfterMistake) {
        await showSolution();
        return;
      }
      final wrongNorm = playedNorm is NormalMove ? playedNorm : null;
      if (wrongNorm == null) {
        state = state.copyWith(
          status: PuzzleStatus.wrong,
          madeMistakeInAttempt: true,
          lastMove: playedNorm,
        );
        return;
      }
      // Show the learner's move, then the opponent's refutation.
      final before = state.position;
      state = state.copyWith(
        status: PuzzleStatus.wrong,
        madeMistakeInAttempt: true,
        position: nextAfterUser,
        lastMove: playedNorm,
        wrongState: PuzzleWrongState(
          before: before,
          lastMoveBefore: state.lastMove,
          wrongMove: wrongNorm,
        ),
      );
      _pendingRefutation = _explainWrongMove(before, wrongNorm, ++_attemptToken);
      return;
    }

    // Correct move!
    ref.read(impulseSessionProvider.notifier).recordMove(
          thinkTime: moveThinkDuration,
          wasMistake: false,
          smartBrakeEnabled: settings.smartBrakeEnabled,
        );
    var nextCursor = state.moveCursor + 1;
    var currentPos = nextAfterUser;
    Move lastMove = playedNorm;

    if (nextCursor >= state.currentPuzzle.movesUci.length ||
        currentPos.isCheckmate) {
      sound.play(
        ChessSoundType.correct,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );

      if (state.isRushMode) {
        final nextScore = state.rushScore + 1;
        final nextIdx = (state.puzzleIndex + 1) % state.filteredPuzzles.length;
        state = _initPuzzle(
          selectedTheme: state.selectedTheme,
          selectedBracketId: state.selectedBracketId,
          list: state.filteredPuzzles,
          index: nextIdx,
          nearMyElo: state.nearMyElo,
          isRushMode: true,
          rushActive: true,
          rushGameOver: false,
          rushScore: nextScore,
          rushStrikesLeft: state.rushStrikesLeft,
          rushSecondsLeft: state.rushSecondsLeft,
        );
        return;
      }

      final clean = !state.madeMistakeInAttempt;
      if (clean) {
        _recordPuzzleResultOnce(solvedCleanly: true);
      } else {
        _awardHelpedSolveBonus();
      }
      ref.read(guidedChainProgressProvider.notifier).markDone('tactical_drills');
      final updatedStreak = ref.read(userStatsProvider).puzzleStreak;
      final String voiceClip;
      if (state.isDailyPuzzle) {
        voiceClip = 'daily_complete';
      } else if (clean && updatedStreak == 10) {
        voiceClip = 'streak_10';
      } else if (clean && updatedStreak == 5) {
        voiceClip = 'streak_5';
      } else if (clean && updatedStreak > 0 && updatedStreak % 3 == 0) {
        voiceClip = 'streak_up';
      } else if (clean) {
        voiceClip = 'puzzle_correct';
      } else {
        // The bundled "puzzle_correct" clip says it was solved cleanly —
        // never play it after hints or a wrong move.
        voiceClip = '';
      }
      if (voiceClip.isNotEmpty) {
        unawaited(
          sound.playVoiceClip(
            voiceClip,
            isArabic: settings.isArabic,
            voiceEnabled: settings.voiceCoachEnabled,
          ),
        );
      }
      state = state.copyWith(
        position: currentPos,
        moveCursor: nextCursor,
        status: PuzzleStatus.solved,
        hintStep: 0,
        attemptsOnCurrentPly: 0,
        clearStuckAssist: true,
        lastMove: lastMove,
      );
      _cancelStuckTimer();
      if (state.isDailyPuzzle) {
        ref.read(dailyPuzzleProgressProvider.notifier).markDone(
              state.currentPuzzle.id,
              solvedCleanly: clean,
            );
      }
      _maybeSubmitDailyAttempt(clean);
      if (clean && !state.isDailyPuzzle && !state.isRushMode) {
        _scheduleAutoAdvance();
      }
      return;
    }

    // Advance user move first, then play opponent response after brief pause.
    sound.play(
      ChessSoundType.move,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    _cancelStuckTimer();
    state = state.copyWith(
      position: currentPos,
      moveCursor: nextCursor,
      status: PuzzleStatus.playing,
      hintStep: 0,
      attemptsOnCurrentPly: 0,
      clearStuckAssist: true,
      lastMove: lastMove,
    );

    final targetPuzzleId = state.currentPuzzle.id;
    final wasRush = state.isRushMode;
    await Future<void>.delayed(
      Duration(milliseconds: wasRush ? 220 : 380),
    );
    if (_disposed ||
        state.currentPuzzle.id != targetPuzzleId ||
        state.moveCursor != nextCursor ||
        state.isRushMode != wasRush ||
        (wasRush && (!state.rushActive || state.rushGameOver))) {
      return;
    }

    final oppRaw = Move.parse(state.currentPuzzle.movesUci[nextCursor]);
    if (oppRaw != null && currentPos.isLegal(oppRaw)) {
      final oppNorm = _norm(currentPos, oppRaw);
      currentPos = currentPos.playUnchecked(oppNorm);
      nextCursor++;
      lastMove = oppNorm;
      sound.play(
        ChessSoundType.move,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      state = state.copyWith(
        position: currentPos,
        moveCursor: nextCursor,
        lastMove: lastMove,
      );
      _lastMovePromptAt = DateTime.now();
      _scheduleStuckTimer();
    } else {
      // Malformed/illegal opponent reply in dataset — conclude puzzle cleanly.
      state = state.copyWith(
        position: currentPos,
        moveCursor: nextCursor,
        status: PuzzleStatus.solved,
        lastMove: lastMove,
      );
    }
  }

  /// Refreshes the puzzle deck directly from the 181,309-puzzle local SQLite
  /// library (`LocalChessDb`) in 100% Local Mode, or from optional cloud server
  /// when `useCloudServer` is explicitly enabled.
  Future<void> refreshFromServer({String? theme, int? minElo, int? maxElo}) async {
    if (state.isRushMode && state.rushActive) return;
    final useCloud = ref.read(settingsProvider).useCloudServer;
    if (!useCloud) {
      final localItems = await LocalChessDb.instance.queryPuzzles(
        theme: theme ?? state.selectedTheme,
        minElo: minElo ?? 400,
        maxElo: maxElo ?? 3000,
        limit: 40,
      );
      if (_disposed || (state.isRushMode && state.rushActive) || localItems.isEmpty) {
        return;
      }
      final totalLocal = await LocalChessDb.instance.totalPuzzlesCount();
      if (_disposed || (state.isRushMode && state.rushActive)) return;
      state = _initPuzzle(
        selectedTheme: state.selectedTheme,
        selectedBracketId: state.selectedBracketId,
        list: localItems,
        index: 0,
        nearMyElo: state.nearMyElo,
      ).copyWith(totalDbCount: totalLocal > 0 ? totalLocal : state.totalDbCount);
      return;
    }

    final apiClient = ref.read(chessMindApiClientProvider);
    if (!apiClient.isConfigured) return;
    final res = await apiClient.queryPuzzles(
      theme: theme ?? state.selectedTheme,
      minElo: minElo ?? 400,
      maxElo: maxElo ?? 2800,
      limit: 25,
    );
    if (_disposed ||
        (state.isRushMode && state.rushActive) ||
        !res.success ||
        res.data == null ||
        res.data!.items.isEmpty) {
      return;
    }
    final serverPuzzles = res.data!.items
        .where((it) => it.movesUci.length >= 2)
        .map(
          (it) => ChessPuzzle(
            id: it.id,
            fen: it.fen,
            movesUci: it.movesUci,
            theme: it.themes.isNotEmpty ? it.themes.first : 'tactics',
            rating: it.rating,
            titleAr: 'لغز تكتيكي · ${it.rating}',
            titleEn: 'Tactical Puzzle · ${it.rating}',
            hintAr: 'ابحث عن أقوى نقلة إجبارية في الموقف.',
            hintEn: 'Find the strongest forcing move.',
            tags: it.themes,
          ),
        )
        .toList(growable: false);
    if (serverPuzzles.isEmpty) return;

    state = _initPuzzle(
      selectedTheme: state.selectedTheme,
      selectedBracketId: state.selectedBracketId,
      list: serverPuzzles,
      index: 0,
      nearMyElo: state.nearMyElo,
    ).copyWith(totalDbCount: res.data!.total);
  }
}

final puzzlesControllerProvider =
    NotifierProvider<PuzzlesController, PuzzlesState>(PuzzlesController.new);

class _PuzzlesDirectStartNonceNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void trigger() => state++;
}

final puzzlesDirectStartNonceProvider =
    NotifierProvider<_PuzzlesDirectStartNonceNotifier, int>(
  _PuzzlesDirectStartNonceNotifier.new,
);
