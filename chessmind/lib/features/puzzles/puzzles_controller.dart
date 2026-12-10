import 'dart:async';

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/platform/platform_compat.dart';
import '../../core/storage/app_storage.dart';
import '../../core/storage/local_chess_db.dart';
import '../../core/theme/app_theme.dart';
import '../../data/puzzles_data.dart';
import '../../data/puzzles_database_loader.dart';
import '../account/guided_coach_plan.dart';

enum PuzzleStatus { playing, wrong, solved, failed }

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

  /// 0 = no hint, 1 = circle on origin square, 2 = arrow to destination.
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

  ChessPuzzle get currentPuzzle => filteredPuzzles[puzzleIndex];

  Set<Shape> get shapes {
    if (status == PuzzleStatus.solved || hintStep == 0) return const {};
    if (moveCursor >= currentPuzzle.movesUci.length) return const {};
    final expected = Move.parse(currentPuzzle.movesUci[moveCursor]);
    if (expected is! NormalMove) return const {};
    if (hintStep == 1) {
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
    final dest = (lastMove as NormalMove).to;
    if (status == PuzzleStatus.solved) {
      return {
        dest: const Annotation(symbol: '✓', color: AppColors.emerald),
      };
    }
    if (status == PuzzleStatus.wrong) {
      return {
        dest: const Annotation(symbol: '✗', color: AppColors.coral),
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
  );
}

class PuzzlesController extends Notifier<PuzzlesState> {
  static const int rushDurationSeconds = 180;
  static const int rushMaxStrikes = 3;

  Timer? _rushTimer;
  bool _disposed = false;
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
    if (_disposed || state.isRushMode || state.isDailyPuzzle) {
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
  }) {
    _puzzleStartedAt = DateTime.now();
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

    return PuzzlesState(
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
    );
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
    final nextSeconds = state.rushSecondsLeft - 1;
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
    );
  }

  void nextPuzzle() {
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
    );
  }

  void previousPuzzle() {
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
    );
  }

  void showHint() {
    if (state.isRushMode || state.status == PuzzleStatus.solved) return;
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);
    sound.play(
      ChessSoundType.hint,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    sound
        .playVoiceClip(
          'puzzle_hint',
          isArabic: settings.isArabic,
          voiceEnabled: settings.voiceCoachEnabled,
        )
        .ignore();
    final nextHint = (state.hintStep + 1).clamp(1, 2);
    state = state.copyWith(hintStep: nextHint, madeMistakeInAttempt: true);
  }

  Future<void> showSolution() async {
    if (state.isRushMode || state.status == PuzzleStatus.solved) return;
    var pos = state.position;
    var cursor = state.moveCursor;
    Move? last = state.lastMove;
    while (cursor < state.currentPuzzle.movesUci.length) {
      final m = Move.parse(state.currentPuzzle.movesUci[cursor]);
      if (m == null || !pos.isLegal(m)) break;
      final norm = _norm(pos, m);
      pos = pos.playUnchecked(norm);
      last = norm;
      cursor++;
    }
    final wasMistakeAlreadyRecorded = state.madeMistakeInAttempt;
    state = state.copyWith(
      position: pos,
      moveCursor: cursor,
      status: PuzzleStatus.solved,
      lastMove: last,
      hintStep: 0,
      madeMistakeInAttempt: true,
    );
    if (!wasMistakeAlreadyRecorded) {
      ref.read(userStatsProvider.notifier).recordPuzzleResult(
        puzzleId: state.currentPuzzle.id,
        puzzleRating: state.currentPuzzle.rating,
        solvedCleanly: false,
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
    if (!state.position.isLegal(move)) return;
    if (state.moveCursor >= state.currentPuzzle.movesUci.length) return;

    final playedNorm = _norm(state.position, move);
    final nextAfterUser = state.position.playUnchecked(playedNorm);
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

      if (!state.madeMistakeInAttempt) {
        state = state.copyWith(madeMistakeInAttempt: true);
        ref.read(userStatsProvider.notifier).recordPuzzleResult(
          puzzleId: state.currentPuzzle.id,
          puzzleRating: state.currentPuzzle.rating,
          solvedCleanly: false,
        );
      }
      if (!settings.puzzleRetryAfterMistake) {
        await showSolution();
        return;
      }
      state = state.copyWith(
        status: PuzzleStatus.wrong,
        madeMistakeInAttempt: true,
        lastMove: playedNorm,
      );
      return;
    }

    // Correct move!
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
        ref.read(userStatsProvider.notifier).recordPuzzleResult(
          puzzleId: state.currentPuzzle.id,
          puzzleRating: state.currentPuzzle.rating,
          solvedCleanly: true,
        );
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
      } else {
        voiceClip = 'puzzle_correct';
      }
      unawaited(
        sound.playVoiceClip(
          voiceClip,
          isArabic: settings.isArabic,
          voiceEnabled: settings.voiceCoachEnabled,
        ),
      );
      state = state.copyWith(
        position: currentPos,
        moveCursor: nextCursor,
        status: PuzzleStatus.solved,
        hintStep: 0,
        lastMove: lastMove,
      );
      _maybeSubmitDailyAttempt(clean);
      return;
    }

    // Advance user move first, then play opponent response after brief pause.
    sound.play(
      ChessSoundType.move,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    state = state.copyWith(
      position: currentPos,
      moveCursor: nextCursor,
      status: PuzzleStatus.playing,
      hintStep: 0,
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
