import 'dart:convert';
import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/coach/refutation.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/storage/opening_training_store.dart';
import '../../core/theme/app_theme.dart';
import '../../data/binary_opening_book.dart';
import '../../data/eco_database_loader.dart';
import '../../data/opening_stats_loader.dart';
import '../../data/openings_data.dart';
import '../account/guided_coach_plan.dart';
import '../train/mistake_flashcards_service.dart';
import 'dynamic_opening_course_service.dart';
import 'training/flash_session.dart';
import 'training/move_judge.dart';
import 'training/opening_rank_service.dart';
import 'training/position_deck.dart';
import 'training/repertoire_from_games.dart';

enum FlashStatus { idle, playing, wrong, completed }

class FlashCardProgress {
  const FlashCardProgress({
    required this.lineId,
    this.repetitions = 0,
    this.intervalDays = 0,
    this.easeFactor = 2.5,
    this.dueAtIso = '',
    this.totalReviews = 0,
    this.correctReviews = 0,
  });

  final String lineId;
  final int repetitions;
  final int intervalDays;
  final double easeFactor;
  final String dueAtIso;
  final int totalReviews;
  final int correctReviews;

  double get masteryPct {
    if (totalReviews <= 0) return 0.0;
    final accuracy = correctReviews / totalReviews;
    final repScore = repetitions.clamp(0, 5) / 5.0;
    return ((accuracy * 0.65 + repScore * 0.35) * 100.0).clamp(0.0, 100.0);
  }

  bool isDue(DateTime now) {
    if (dueAtIso.isEmpty) return true;
    final parsed = DateTime.tryParse(dueAtIso);
    if (parsed == null) return true;
    return !parsed.isAfter(now);
  }

  FlashCardProgress copyWith({
    String? lineId,
    int? repetitions,
    int? intervalDays,
    double? easeFactor,
    String? dueAtIso,
    int? totalReviews,
    int? correctReviews,
  }) => FlashCardProgress(
        lineId: lineId ?? this.lineId,
        repetitions: repetitions ?? this.repetitions,
        intervalDays: intervalDays ?? this.intervalDays,
        easeFactor: easeFactor ?? this.easeFactor,
        dueAtIso: dueAtIso ?? this.dueAtIso,
        totalReviews: totalReviews ?? this.totalReviews,
        correctReviews: correctReviews ?? this.correctReviews,
      );

  Map<String, dynamic> toJson() => {
        'lineId': lineId,
        'repetitions': repetitions,
        'intervalDays': intervalDays,
        'easeFactor': easeFactor,
        'dueAtIso': dueAtIso,
        'totalReviews': totalReviews,
        'correctReviews': correctReviews,
      };

  factory FlashCardProgress.fromJson(Map<String, dynamic> json) =>
      FlashCardProgress(
        lineId: json['lineId'] as String? ?? '',
        repetitions: json['repetitions'] as int? ?? 0,
        intervalDays: json['intervalDays'] as int? ?? 0,
        easeFactor: (json['easeFactor'] as num?)?.toDouble() ?? 2.5,
        dueAtIso: json['dueAtIso'] as String? ?? '',
        totalReviews: json['totalReviews'] as int? ?? 0,
        correctReviews: json['correctReviews'] as int? ?? 0,
      );
}

/// Pure SM-2 spaced repetition update helper.
///
/// Quality ranges from 0..5:
/// - `quality >= 3`: increments repetitions (`1 -> 6 -> round(interval * EF)`).
/// - `quality < 3`: resets repetitions to `0` and `intervalDays` to `1`.
FlashCardProgress applySm2Review(
  FlashCardProgress current,
  int quality,
  DateTime now,
) {
  final q = quality.clamp(0, 5);
  final totalReviews = current.totalReviews + 1;

  late final int nextReps;
  late final int nextInterval;
  late final int correctReviews;

  if (q >= 3) {
    correctReviews = current.correctReviews + 1;
    nextReps = current.repetitions + 1;
    if (current.repetitions == 0) {
      nextInterval = 1;
    } else if (current.repetitions == 1) {
      nextInterval = 6;
    } else {
      nextInterval = (current.intervalDays * current.easeFactor)
          .round()
          .clamp(1, 365);
    }
  } else {
    correctReviews = current.correctReviews;
    nextReps = 0;
    nextInterval = 1;
  }

  final diff = 5 - q;
  final rawEf = current.easeFactor + (0.1 - diff * (0.08 + diff * 0.02));
  final nextEf = math.max(1.3, rawEf);
  final dueAt = now.toUtc().add(Duration(days: nextInterval));

  return FlashCardProgress(
    lineId: current.lineId,
    repetitions: nextReps,
    intervalDays: nextInterval,
    easeFactor: nextEf,
    dueAtIso: dueAt.toIso8601String(),
    totalReviews: totalReviews,
    correctReviews: correctReviews,
  );
}

/// Optional engine probe used to grade non-book moves: returns the engine's
/// best move and a White-perspective centipawn score for [fen].
typedef OpeningEvalFn = Future<({String? bestUci, int cpWhite})?> Function(
  String fen,
);

/// Engine probe for opening drills. Tests override it with `null` (book-only
/// grading) or a fake.
final openingEngineEvalProvider = Provider<OpeningEvalFn?>((ref) {
  return (String fen) async {
    try {
      final engine = ref.read(chessEngineProvider);
      final ev = await engine
          .evaluate(fen, depth: 10)
          .timeout(const Duration(seconds: 4));
      return (bestUci: ev.bestMoveUci, cpWhite: ev.effectiveCentipawns());
    } catch (_) {
      return null;
    }
  };
});

/// Max learned lines drilled in one rehearse session.
const int kRehearseLinesCap = 20;

class OpeningsState {
  const OpeningsState({
    required this.activeSubTab,
    required this.explorerPos,
    required this.explorerMovesUci,
    required this.explorerMovesSan,
    required this.orientation,
    required this.explorerLastMove,
    required this.repertoireIds,
    required this.customLines,
    required this.sm2Cards,
    required this.flashItems,
    required this.flashIndex,
    required this.flashPos,
    required this.flashCursor,
    required this.flashStatus,
    required this.flashHintStep,
    required this.flashMistakes,
    required this.flashLastMove,
    this.lastSm2IntervalDays,
    this.ecoDatabase,
    this.preferredMoves = const {},
    this.deck = PositionDeck.empty,
    this.learned = const {},
    this.learnPhase = LearnPhase.guided,
    this.learnMissed = const <int>{},
    this.learnFixQueue = const <int>[],
    this.lastVerdict,
    this.sessionMode = OpeningSessionMode.rehearse,
    this.lastSummary,
    this.newLinesCap = 3,
    this.rankTestCorrect = 0,
    this.rankTestAnswered = 0,
    this.rankTestPassedRank = 0,
    this.rankXpAwarded = 0,
    this.rankTestLastFail,
    this.judging = false,
    this.sessionPositions = 0,
    this.sessionCorrect = 0,
    this.sessionMistakes = 0,
    this.sessionAlternatives = 0,
    this.sessionNewLearned = 0,
    this.lastItemRequeued = false,
  });

  final int activeSubTab;
  final Position explorerPos;
  final List<String> explorerMovesUci;
  final List<String> explorerMovesSan;
  final Side orientation;
  final Move? explorerLastMove;
  final List<String> repertoireIds;
  final List<OpeningLine> customLines;

  /// Legacy per-line SM-2 cards. Kept as a line-level mirror of the position
  /// deck so cloud sync (`learned_lines`) and other screens keep working.
  final Map<String, FlashCardProgress> sm2Cards;
  final List<FlashItem> flashItems;
  final int flashIndex;
  final Position flashPos;
  final int flashCursor;
  final FlashStatus flashStatus;
  final int flashHintStep;
  final int flashMistakes;
  final Move? flashLastMove;
  final int? lastSm2IntervalDays;
  final EcoDatabase? ecoDatabase;
  final Map<String, String> preferredMoves;

  /// Per-position flash deck (keyed by fen4).
  final PositionDeck deck;

  /// lineId -> ISO time the learn phase was completed.
  final Map<String, String> learned;
  final LearnPhase learnPhase;

  /// Plies missed during the unguided / replay passes of the learn phase.
  final Set<int> learnMissed;
  final List<int> learnFixQueue;
  final MoveVerdict? lastVerdict;
  final OpeningSessionMode sessionMode;
  final OpeningSessionSummary? lastSummary;
  final int newLinesCap;
  final int rankTestCorrect;
  final int rankTestAnswered;
  final int rankTestPassedRank;
  final int rankXpAwarded;
  final DateTime? rankTestLastFail;
  final bool judging;
  final int sessionPositions;
  final int sessionCorrect;
  final int sessionMistakes;
  final int sessionAlternatives;
  final int sessionNewLearned;
  final bool lastItemRequeued;

  EcoDatabase get ecoDb => ecoDatabase ?? EcoDatabase.fallback;

  List<OpeningLine> get allLines => [...ecoDb.allLines, ...customLines];

  List<OpeningLine> get repertoireLines {
    if (repertoireIds.isEmpty) return const [];
    final wanted = repertoireIds.toSet();
    final byId = <String, OpeningLine>{};
    for (final line in customLines) {
      if (wanted.contains(line.id)) byId[line.id] = line;
    }
    for (final line in ecoDb.allLines) {
      if (wanted.contains(line.id)) byId[line.id] = line;
    }
    return repertoireIds.map((id) => byId[id]).whereType<OpeningLine>().toList();
  }

  bool isInRepertoire(String id) => repertoireIds.contains(id);

  bool isLearned(String id) => learned.containsKey(id);

  /// Repertoire lines that still need the learn phase (NEW).
  List<OpeningLine> get newLines =>
      repertoireLines.where((l) => !isLearned(l.id)).toList();

  /// Repertoire lines already in the review deck (TRAINED).
  List<OpeningLine> get trainedLines =>
      repertoireLines.where((l) => isLearned(l.id)).toList();

  int lineMastery(OpeningLine line) =>
      isLearned(line.id) ? deck.lineMastery(line) : 0;

  FlashPile linePile(OpeningLine line) =>
      isLearned(line.id) ? deck.linePile(line) : FlashPile.fresh;

  OpeningLine? get detectedOpening =>
      ecoDb.detect(explorerMovesUci, extraLines: customLines);

  List<({String uci, String san, int count, OpeningLine? sample})>
      get ecoCandidateMoves =>
          ecoDb.candidates(explorerMovesUci, extraLines: customLines);

  List<({String uci, String san, List<OpeningLine> matching})>
      get candidateMoves => ecoCandidateMoves
          .map(
            (c) => (
              uci: c.uci,
              san: c.san,
              matching: c.sample != null ? [c.sample!] : const <OpeningLine>[],
            ),
          )
          .toList(growable: false);

  List<OpeningLine> searchCatalog(
    String query, {
    Side? side,
    int limit = 60,
  }) =>
      ecoDb.search(
        query,
        side: side,
        extraLines: customLines,
        limit: limit,
      );

  /// Learned repertoire lines with at least one due position.
  List<OpeningLine> get allDueCards {
    final now = DateTime.now();
    return trainedLines
        .where((line) => deck.duePliesOfLine(line, now).isNotEmpty)
        .toList();
  }

  /// Number of due POSITIONS in the learned repertoire.
  int get dueCount => deck.dueCount(trainedLines, DateTime.now());

  int get dueLinesCount => allDueCards.length;

  /// Lines of the current flash session (compat accessor).
  List<OpeningLine> get flashQueue =>
      [for (final i in flashItems) i.line];

  FlashItem? get currentFlashItem {
    if (flashItems.isEmpty || flashIndex < 0 || flashIndex >= flashItems.length) {
      return null;
    }
    return flashItems[flashIndex];
  }

  OpeningLine? get currentFlashCard => currentFlashItem?.line;

  bool get inSession => currentFlashItem != null && flashStatus != FlashStatus.idle;

  Set<Shape> get flashShapes {
    final item = currentFlashItem;
    final card = item?.line;
    if (item == null || card == null || flashCursor >= card.movesUci.length) {
      return const {};
    }
    final expected = canonicalDisplayNormalMove(
      flashPos,
      Move.parse(card.movesUci[flashCursor]),
    );
    if (expected == null) return const {};
    final arrow = {
      Arrow(color: AppColors.emerald, orig: expected.from, dest: expected.to),
    };
    if (flashStatus == FlashStatus.completed) {
      // After a rank-test miss, show the right answer.
      return item.mode == FlashItemMode.rankTest && lastVerdict != null &&
              !lastVerdict!.isCorrect
          ? arrow
          : const {};
    }
    if (item.mode == FlashItemMode.learn && learnPhase == LearnPhase.guided) {
      return arrow;
    }
    if (item.mode == FlashItemMode.learn &&
        learnPhase == LearnPhase.fixMistakes &&
        flashStatus == FlashStatus.wrong) {
      return arrow;
    }
    if (flashHintStep == 0) return const {};
    if (flashHintStep == 1) {
      return {Circle(color: AppColors.amber, orig: expected.from)};
    }
    return arrow;
  }

  Map<Square, Annotation> get flashAnnotations {
    if (flashLastMove is! NormalMove) return const {};
    final dest = landingSquareOf(flashPos, flashLastMove as NormalMove);
    if (flashStatus == FlashStatus.completed &&
        (lastVerdict == null || lastVerdict!.isCorrect)) {
      return {
        dest: const Annotation(symbol: '✓', color: AppColors.emerald),
      };
    }
    if (flashStatus == FlashStatus.wrong ||
        (flashStatus == FlashStatus.completed && lastVerdict != null)) {
      final alt = lastVerdict?.isAlternative ?? false;
      return {
        dest: Annotation(
          symbol: alt ? '?' : '✗',
          color: alt ? AppColors.amber : AppColors.coral,
        ),
      };
    }
    return const {};
  }

  OpeningsState copyWith({
    int? activeSubTab,
    Position? explorerPos,
    List<String>? explorerMovesUci,
    List<String>? explorerMovesSan,
    Side? orientation,
    Move? explorerLastMove,
    bool clearExplorerLastMove = false,
    List<String>? repertoireIds,
    List<OpeningLine>? customLines,
    Map<String, FlashCardProgress>? sm2Cards,
    List<FlashItem>? flashItems,
    int? flashIndex,
    Position? flashPos,
    int? flashCursor,
    FlashStatus? flashStatus,
    int? flashHintStep,
    int? flashMistakes,
    Move? flashLastMove,
    bool clearFlashLastMove = false,
    int? lastSm2IntervalDays,
    bool clearLastInterval = false,
    EcoDatabase? ecoDb,
    Map<String, String>? preferredMoves,
    PositionDeck? deck,
    Map<String, String>? learned,
    LearnPhase? learnPhase,
    Set<int>? learnMissed,
    List<int>? learnFixQueue,
    MoveVerdict? lastVerdict,
    bool clearVerdict = false,
    OpeningSessionMode? sessionMode,
    OpeningSessionSummary? lastSummary,
    bool clearSummary = false,
    int? newLinesCap,
    int? rankTestCorrect,
    int? rankTestAnswered,
    int? rankTestPassedRank,
    int? rankXpAwarded,
    DateTime? rankTestLastFail,
    bool clearRankTestLastFail = false,
    bool? judging,
    int? sessionPositions,
    int? sessionCorrect,
    int? sessionMistakes,
    int? sessionAlternatives,
    int? sessionNewLearned,
    bool? lastItemRequeued,
  }) =>
      OpeningsState(
        activeSubTab: activeSubTab ?? this.activeSubTab,
        explorerPos: explorerPos ?? this.explorerPos,
        explorerMovesUci: explorerMovesUci ?? this.explorerMovesUci,
        explorerMovesSan: explorerMovesSan ?? this.explorerMovesSan,
        orientation: orientation ?? this.orientation,
        explorerLastMove: clearExplorerLastMove
            ? null
            : (explorerLastMove ?? this.explorerLastMove),
        repertoireIds: repertoireIds ?? this.repertoireIds,
        customLines: customLines ?? this.customLines,
        sm2Cards: sm2Cards ?? this.sm2Cards,
        flashItems: flashItems ?? this.flashItems,
        flashIndex: flashIndex ?? this.flashIndex,
        flashPos: flashPos ?? this.flashPos,
        flashCursor: flashCursor ?? this.flashCursor,
        flashStatus: flashStatus ?? this.flashStatus,
        flashHintStep: flashHintStep ?? this.flashHintStep,
        flashMistakes: flashMistakes ?? this.flashMistakes,
        flashLastMove:
            clearFlashLastMove ? null : (flashLastMove ?? this.flashLastMove),
        lastSm2IntervalDays: clearLastInterval
            ? null
            : (lastSm2IntervalDays ?? this.lastSm2IntervalDays),
        ecoDatabase: ecoDb ?? ecoDatabase,
        preferredMoves: preferredMoves ?? this.preferredMoves,
        deck: deck ?? this.deck,
        learned: learned ?? this.learned,
        learnPhase: learnPhase ?? this.learnPhase,
        learnMissed: learnMissed ?? this.learnMissed,
        learnFixQueue: learnFixQueue ?? this.learnFixQueue,
        lastVerdict: clearVerdict ? null : (lastVerdict ?? this.lastVerdict),
        sessionMode: sessionMode ?? this.sessionMode,
        lastSummary: clearSummary ? null : (lastSummary ?? this.lastSummary),
        newLinesCap: newLinesCap ?? this.newLinesCap,
        rankTestCorrect: rankTestCorrect ?? this.rankTestCorrect,
        rankTestAnswered: rankTestAnswered ?? this.rankTestAnswered,
        rankTestPassedRank: rankTestPassedRank ?? this.rankTestPassedRank,
        rankXpAwarded: rankXpAwarded ?? this.rankXpAwarded,
        rankTestLastFail: clearRankTestLastFail
            ? null
            : (rankTestLastFail ?? this.rankTestLastFail),
        judging: judging ?? this.judging,
        sessionPositions: sessionPositions ?? this.sessionPositions,
        sessionCorrect: sessionCorrect ?? this.sessionCorrect,
        sessionMistakes: sessionMistakes ?? this.sessionMistakes,
        sessionAlternatives: sessionAlternatives ?? this.sessionAlternatives,
        sessionNewLearned: sessionNewLearned ?? this.sessionNewLearned,
        lastItemRequeued: lastItemRequeued ?? this.lastItemRequeued,
      );
}

class OpeningsController extends Notifier<OpeningsState> {
  static const _kRepertoireKey = 'openings_repertoire_ids';
  static const _kSm2CardsKey = 'openings_sm2_cards';
  static const _kCustomLinesKey = 'openings_custom_lines';
  static const _kPreferredMovesKey = 'openings_preferred_moves';

  static Move _norm(Position pos, Move m) =>
      m is NormalMove ? pos.normalizeMove(m) : m;

  /// Converts internal king-takes-rook castling moves to standard UCI (e1g1, e8c8, etc.).
  static String _toStandardUci(Position pos, Move move) =>
      canonicalEngineUci(pos, move);

  bool _disposed = false;

  @override
  OpeningsState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final prefs = ref.watch(sharedPreferencesProvider);
    final store = OpeningTrainingStore(prefs);
    final initialEcoDb =
        ref.read(ecoDatabaseProvider).value ?? EcoDatabase.fallback;

    ref.listen<AsyncValue<EcoDatabase>>(ecoDatabaseProvider, (prev, next) {
      final loaded = next.value;
      if (loaded == null || identical(loaded, state.ecoDb)) return;
      state = state.copyWith(ecoDb: loaded);
      // ECO lines became resolvable: import any SM-2 progress for them.
      _runDeckMigration();
    });

    late final List<String> repertoireIds;
    if (prefs.containsKey(_kRepertoireKey)) {
      repertoireIds = List<String>.from(
        prefs.getStringList(_kRepertoireKey) ?? const [],
      );
    } else {
      repertoireIds = List<String>.from(kStarterRepertoireIds);
      prefs.setStringList(_kRepertoireKey, repertoireIds);
    }

    final customLines = <OpeningLine>[];
    final rawCustom = prefs.getString(_kCustomLinesKey);
    if (rawCustom != null && rawCustom.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCustom) as List<dynamic>;
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            final line = OpeningLine.fromJson(item);
            if (line.id.isNotEmpty && line.movesUci.isNotEmpty) {
              customLines.add(line);
            }
          }
        }
      } catch (_) {}
    }

    final sm2Cards = <String, FlashCardProgress>{};
    final rawCards = prefs.getString(_kSm2CardsKey);
    if (rawCards != null && rawCards.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCards) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is Map<String, dynamic>) {
            sm2Cards[entry.key] = FlashCardProgress.fromJson(
              entry.value as Map<String, dynamic>,
            );
          }
        }
      } catch (_) {}
    }

    final preferredMoves = <String, String>{};
    final rawPreferred = prefs.getString(_kPreferredMovesKey);
    if (rawPreferred != null && rawPreferred.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPreferred) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is String && (entry.value as String).isNotEmpty) {
            preferredMoves[entry.key] = entry.value as String;
          }
        }
      } catch (_) {}
    }

    Future.microtask(() {
      try {
        ref
            .read(userStatsProvider.notifier)
            .setRepertoireLinesCount(repertoireIds.length);
      } catch (_) {}
    });

    final base = OpeningsState(
      activeSubTab: 0,
      explorerPos: Chess.initial,
      explorerMovesUci: const [],
      explorerMovesSan: const [],
      orientation: Side.white,
      explorerLastMove: null,
      repertoireIds: repertoireIds,
      customLines: customLines,
      sm2Cards: sm2Cards,
      flashItems: const [],
      flashIndex: 0,
      flashPos: Chess.initial,
      flashCursor: 0,
      flashStatus: FlashStatus.idle,
      flashHintStep: 0,
      flashMistakes: 0,
      flashLastMove: null,
      ecoDatabase: initialEcoDb,
      preferredMoves: preferredMoves,
      deck: PositionDeck.fromJson(store.readPositionDeck()),
      learned: store.readLearnedLines(),
      newLinesCap: store.newLinesCap,
      rankTestPassedRank: store.rankTestPassedRank,
      rankXpAwarded: store.rankXpAwarded,
      rankTestLastFail: store.rankTestLastFail,
    );
    return _migrated(base, store);
  }

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  OpeningTrainingStore get _store => OpeningTrainingStore(_prefs);

  /// Imports SM-2 line progress into the position deck (idempotent: lines
  /// already learned are skipped). Runs at startup and again once the full
  /// ECO database is loaded or a sync brought new SM-2 rows.
  OpeningsState _migrated(OpeningsState s, OpeningTrainingStore store) {
    if (s.sm2Cards.isEmpty) {
      if (!store.deckMigrated) store.markDeckMigrated();
      return s;
    }
    final byId = <String, OpeningLine>{
      for (final l in s.ecoDb.allLines) l.id: l,
      for (final l in s.customLines) l.id: l,
    };
    final candidates = <OpeningLine>[
      for (final e in s.sm2Cards.entries)
        if (!s.learned.containsKey(e.key) &&
            e.value.totalReviews > 0 &&
            byId[e.key] != null)
          byId[e.key]!,
    ];
    if (candidates.isEmpty) {
      if (!store.deckMigrated) store.markDeckMigrated();
      return s;
    }
    final result = migrateSm2ToPositionDeck(
      sm2: {
        for (final e in s.sm2Cards.entries)
          e.key: (
            repetitions: e.value.repetitions,
            intervalDays: e.value.intervalDays,
            dueAtIso: e.value.dueAtIso,
            totalReviews: e.value.totalReviews,
            correctReviews: e.value.correctReviews,
          ),
      },
      lines: candidates,
      deck: s.deck,
      learned: s.learned,
      now: DateTime.now(),
    );
    if (result.migratedLines > 0) {
      store.writePositionDeck(result.deck.toJson());
      store.writeLearnedLines(result.learned);
    }
    store.markDeckMigrated();
    return s.copyWith(deck: result.deck, learned: result.learned);
  }

  void _runDeckMigration() {
    if (_disposed) return;
    final next = _migrated(state, _store);
    if (!identical(next, state)) state = next;
  }

  void _saveDeck(PositionDeck deck) =>
      _store.writePositionDeck(deck.toJson());

  void _saveLearned(Map<String, String> learned) =>
      _store.writeLearnedLines(learned);


  void setActiveSubTab(int tab) {
    final clamped = tab.clamp(0, 2);
    if (state.activeSubTab == clamped) return;
    state = state.copyWith(activeSubTab: clamped);
  }

  // =========================================================================
  // EXPLORER
  // =========================================================================

  void playExplorerMove(String uci) {
    final parsed = Move.parse(uci);
    if (parsed == null) return;
    final pos = state.explorerPos;
    if (!pos.isLegal(parsed)) return;
    final norm = _norm(pos, parsed);
    onExplorerBoardMove(norm, explicitStandardUci: _toStandardUci(pos, norm));
  }

  void onExplorerBoardMove(Move move, {String? explicitStandardUci}) {
    final pos = state.explorerPos;
    if (!pos.isLegal(move)) return;
    final norm = _norm(pos, move);
    final standardUci = explicitStandardUci ?? _toStandardUci(pos, move);
    final (nextPos, san) = pos.makeSan(norm);

    _playMoveSound(pos, norm, nextPos);

    state = state.copyWith(
      explorerPos: nextPos,
      explorerMovesUci: [...state.explorerMovesUci, standardUci],
      explorerMovesSan: [...state.explorerMovesSan, san],
      explorerLastMove: norm,
    );
  }

  void loadLineInExplorer(OpeningLine line, {bool switchToExplorer = true}) {
    Position pos = Chess.initial;
    final ucis = <String>[];
    final sans = <String>[];
    Move? lastMove;

    for (final uci in line.movesUci) {
      final parsed = Move.parse(uci);
      if (parsed == null || !pos.isLegal(parsed)) break;
      final norm = _norm(pos, parsed);
      final (nextPos, san) = pos.makeSan(norm);
      pos = nextPos;
      ucis.add(uci);
      sans.add(san);
      lastMove = norm;
    }

    state = state.copyWith(
      activeSubTab: switchToExplorer ? 0 : state.activeSubTab,
      explorerPos: pos,
      explorerMovesUci: ucis,
      explorerMovesSan: sans,
      orientation: line.side,
      explorerLastMove: lastMove,
      clearExplorerLastMove: lastMove == null,
    );
  }

  void undoExplorerMove() {
    if (state.explorerMovesUci.isEmpty) return;
    final targetLen = state.explorerMovesUci.length - 1;
    Position pos = Chess.initial;
    final ucis = <String>[];
    final sans = <String>[];
    Move? lastMove;

    for (var i = 0; i < targetLen; i++) {
      final uci = state.explorerMovesUci[i];
      final parsed = Move.parse(uci);
      if (parsed == null || !pos.isLegal(parsed)) break;
      final norm = _norm(pos, parsed);
      final (nextPos, san) = pos.makeSan(norm);
      pos = nextPos;
      ucis.add(uci);
      sans.add(san);
      lastMove = norm;
    }

    state = state.copyWith(
      explorerPos: pos,
      explorerMovesUci: ucis,
      explorerMovesSan: sans,
      explorerLastMove: lastMove,
      clearExplorerLastMove: lastMove == null,
    );
  }

  void resetExplorer() {
    state = state.copyWith(
      explorerPos: Chess.initial,
      explorerMovesUci: const [],
      explorerMovesSan: const [],
      clearExplorerLastMove: true,
    );
  }

  void flipExplorer() {
    state = state.copyWith(
      orientation: state.orientation == Side.white ? Side.black : Side.white,
    );
  }

  // =========================================================================
  // REPERTOIRE
  // =========================================================================

  void toggleRepertoire(String id) {
    final next = List<String>.from(state.repertoireIds);
    if (next.contains(id)) {
      next.remove(id);
    } else {
      next.add(id);
    }
    state = state.copyWith(repertoireIds: next);
    _prefs.setStringList(_kRepertoireKey, next);
    ref.read(userStatsProvider.notifier).setRepertoireLinesCount(next.length);
  }

  bool addCustomLine({
    required String nameEn,
    String? nameAr,
    required Side side,
    required List<String> movesUci,
    String eco = 'CUS',
    String? ideaEn,
    String? ideaAr,
  }) {
    if (movesUci.isEmpty || nameEn.trim().isEmpty) return false;
    Position pos = Chess.initial;
    final cleanUci = <String>[];
    final sans = <String>[];
    for (final uci in movesUci) {
      final m = Move.parse(uci);
      if (m == null || !pos.isLegal(m)) return false;
      cleanUci.add(_toStandardUci(pos, m));
      final norm = _norm(pos, m);
      final (nextPos, san) = pos.makeSan(norm);
      pos = nextPos;
      sans.add(san);
    }

    final id = 'custom_${DateTime.now().microsecondsSinceEpoch}';
    final trimmedEn = nameEn.trim();
    final trimmedAr = (nameAr != null && nameAr.trim().isNotEmpty)
        ? nameAr.trim()
        : trimmedEn;

    final line = OpeningLine(
      id: id,
      eco: eco.trim().isEmpty ? 'CUS' : eco.trim().toUpperCase(),
      nameAr: trimmedAr,
      nameEn: trimmedEn,
      side: side,
      category: 'custom',
      movesUci: cleanUci,
      movesSan: sans,
      ideaAr: (ideaAr != null && ideaAr.trim().isNotEmpty)
          ? ideaAr.trim()
          : 'خط مخصص محفوظ في افتتاحياتك الشخصية.',
      ideaEn: (ideaEn != null && ideaEn.trim().isNotEmpty)
          ? ideaEn.trim()
          : 'Custom repertoire line saved for spaced-repetition training.',
      keyTrapAr: 'راجع هذه النقلات في وضع الفلاش لتثبيت الترتيب الصحيح.',
      keyTrapEn: 'Drill this line in Flash Mode to build instant move recall.',
      difficulty: 2,
      isCustom: true,
    );

    final nextCustom = [...state.customLines, line];
    final nextRep = [...state.repertoireIds, id];
    state = state.copyWith(
      customLines: nextCustom,
      repertoireIds: nextRep,
    );
    _prefs.setString(
      _kCustomLinesKey,
      jsonEncode(nextCustom.map((e) => e.toJson()).toList()),
    );
    _prefs.setStringList(_kRepertoireKey, nextRep);
    ref.read(userStatsProvider.notifier).setRepertoireLinesCount(nextRep.length);
    return true;
  }

  void deleteCustomLine(String id) {
    final nextCustom = state.customLines.where((l) => l.id != id).toList();
    final nextRep = state.repertoireIds.where((rid) => rid != id).toList();
    final nextCards = Map<String, FlashCardProgress>.from(state.sm2Cards)
      ..remove(id);
    final nextLearned = Map<String, String>.from(state.learned)..remove(id);
    state = state.copyWith(
      customLines: nextCustom,
      repertoireIds: nextRep,
      sm2Cards: nextCards,
      learned: nextLearned,
    );
    _saveLearned(nextLearned);
    _prefs.setString(
      _kCustomLinesKey,
      jsonEncode(nextCustom.map((e) => e.toJson()).toList()),
    );
    _prefs.setStringList(_kRepertoireKey, nextRep);
    _saveSm2Cards(nextCards);
    ref.read(userStatsProvider.notifier).setRepertoireLinesCount(nextRep.length);
  }

  String? preferredMoveForFen(String fen) =>
      state.preferredMoves[BinaryOpeningBook.normalizeFen4(fen)];

  void setPreferredMove(String fen, String uci) {
    final fen4 = BinaryOpeningBook.normalizeFen4(fen);
    final cleanUci = uci.trim().toLowerCase();
    if (fen4.isEmpty || cleanUci.isEmpty) return;
    final updated = Map<String, String>.from(state.preferredMoves)
      ..[fen4] = cleanUci;
    state = state.copyWith(preferredMoves: updated);
    _prefs.setString(_kPreferredMovesKey, jsonEncode(updated));
  }

  void clearPreferredMove(String fen) {
    final fen4 = BinaryOpeningBook.normalizeFen4(fen);
    if (!state.preferredMoves.containsKey(fen4)) return;
    final updated = Map<String, String>.from(state.preferredMoves)..remove(fen4);
    state = state.copyWith(preferredMoves: updated);
    _prefs.setString(_kPreferredMovesKey, jsonEncode(updated));
  }

  /// Generates up to [targetLines] practical training lines from ChessMind's
  /// offline opening book for the current Explorer line / side / rating band
  /// and saves non-duplicate branches into the user's repertoire.
  Future<int> generateDynamicCourse({
    required String titleEn,
    String? titleAr,
    required String eco,
    required Side side,
    required List<String> seedMovesUci,
    OpeningRatingBand band = OpeningRatingBand.all,
    int targetLines = 30,
  }) async {
    final generated = await DynamicOpeningCourseGenerator.generate(
      titleEn: titleEn,
      titleAr: titleAr,
      eco: eco,
      seedMovesUci: seedMovesUci,
      playerSide: side,
      band: band,
      targetLines: targetLines,
      preferredMovesByFen4: state.preferredMoves,
      fallbackDb: ref.read(openingStatsDatabaseProvider).value,
    );
    if (_disposed || generated.isEmpty) return 0;

    final existingSignatures = <String>{
      for (final l in state.allLines) '${l.side.name}|${l.movesUci.join(' ')}',
    };

    final added = <OpeningLine>[];
    for (final line in generated) {
      final sig = '${line.side.name}|${line.movesUci.join(' ')}';
      if (existingSignatures.add(sig)) {
        added.add(line);
      }
    }
    if (added.isEmpty) return 0;

    final nextCustom = [...state.customLines, ...added];
    final nextRep = [...state.repertoireIds, for (final l in added) l.id];
    state = state.copyWith(
      customLines: nextCustom,
      repertoireIds: nextRep,
    );
    _prefs.setString(
      _kCustomLinesKey,
      jsonEncode(nextCustom.map((e) => e.toJson()).toList()),
    );
    _prefs.setStringList(_kRepertoireKey, nextRep);
    ref.read(userStatsProvider.notifier).setRepertoireLinesCount(nextRep.length);
    return added.length;
  }

  // =========================================================================
  // TRAINING: learn phase + per-position flash deck + rank test
  // =========================================================================

  /// Positions (fen4) already graded in the current session: a position
  /// shared by several lines is graded once, and retries never re-grade.
  final Set<String> _gradedThisSession = <String>{};

  /// Positions where the user needed a hint / played an alternative in the
  /// current card (graded as "unsure" instead of "correct").
  final Set<String> _hintedInCard = <String>{};
  final Set<String> _altInCard = <String>{};
  bool _cardHadMistake = false;
  bool _cardGraded = false;

  /// Mastery (0–10) per touched line at session start.
  final Map<String, int> _masteryBefore = <String, int>{};
  final Set<String> _touchedLines = <String>{};

  void setNewLinesCap(int cap) {
    final c = cap.clamp(1, 10);
    _store.setNewLinesCap(c);
    state = state.copyWith(newLinesCap: c);
  }

  void dismissSessionSummary() {
    if (state.lastSummary == null) return;
    state = state.copyWith(clearSummary: true);
  }

  /// Compatibility entry point: rehearse due positions, or (when nothing is
  /// due) discover new lines. `practiceAll` rehearses every learned line
  /// (only due positions are graded); with nothing learned yet it starts the
  /// learn phase instead of testing unseen lines.
  void startFlashSession({bool practiceAll = false}) {
    if (practiceAll && state.trainedLines.isNotEmpty) {
      startSession(OpeningSessionMode.rehearse, includeNotDue: true);
    } else if (state.dueCount > 0 || state.newLines.isEmpty) {
      startSession(OpeningSessionMode.rehearse);
    } else {
      startSession(OpeningSessionMode.discover);
    }
  }

  final Set<int> _fixMistakeRetried = <int>{};
  final Set<int> _replayMissed = <int>{};
  final Map<String, int> _reviewRequeueCount = <String, int>{};
  final Set<int> _reviewMissedPlies = <int>{};

  void _resetSessionTracking() {
    _gradedThisSession.clear();
    _masteryBefore.clear();
    _touchedLines.clear();
    _reviewRequeueCount.clear();
  }

  /// Starts a session. Rehearse = learned lines with due positions (capped);
  /// discover = up to [newCap] never-learned repertoire lines.
  void startSession(
    OpeningSessionMode mode, {
    int? newCap,
    bool includeNotDue = false,
  }) {
    _resetSessionTracking();
    final now = DateTime.now();
    final items = <FlashItem>[];
    if (mode == OpeningSessionMode.discover) {
      final cap = (newCap ?? state.newLinesCap).clamp(1, 10);
      for (final l in state.newLines.take(cap)) {
        items.add(FlashItem(line: l, mode: FlashItemMode.learn));
      }
    } else if (mode == OpeningSessionMode.rehearse) {
      final lines = includeNotDue ? state.trainedLines : state.allDueCards;
      final withDue = [
        for (final l in lines)
          (line: l, due: state.deck.nextDueOfLine(l) ?? now),
      ]..sort((a, b) => a.due.compareTo(b.due));
      for (final e in withDue.take(kRehearseLinesCap)) {
        items.add(FlashItem(line: e.line, mode: FlashItemMode.review));
      }
    }
    _beginItems(mode, items, practice: includeNotDue);
  }

  /// Learn a single line now (used from the repertoire list and crushing
  /// lines). Already-learned lines are rehearsed instead.
  void startLearnLine(OpeningLine line) {
    _resetSessionTracking();
    final mode =
        state.isLearned(line.id) ? FlashItemMode.review : FlashItemMode.learn;
    _beginItems(
      mode == FlashItemMode.learn
          ? OpeningSessionMode.discover
          : OpeningSessionMode.rehearse,
      [FlashItem(line: line, mode: mode)],
      practice: mode == FlashItemMode.review,
    );
  }

  bool _practiceAll = false;

  void _beginItems(
    OpeningSessionMode mode,
    List<FlashItem> items, {
    bool practice = false,
  }) {
    _practiceAll = practice;
    for (final i in items) {
      _masteryBefore[i.line.id] = state.lineMastery(i.line);
    }
    final base = state.copyWith(
      activeSubTab: 2,
      sessionMode: mode,
      clearSummary: true,
      sessionPositions: 0,
      sessionCorrect: 0,
      sessionMistakes: 0,
      sessionAlternatives: 0,
      sessionNewLearned: 0,
      rankTestCorrect: 0,
      rankTestAnswered: 0,
    );
    if (items.isEmpty) {
      state = base.copyWith(
        flashItems: const [],
        flashIndex: 0,
        flashPos: Chess.initial,
        flashCursor: 0,
        flashStatus: FlashStatus.idle,
        flashHintStep: 0,
        flashMistakes: 0,
        clearFlashLastMove: true,
        clearLastInterval: true,
        clearVerdict: true,
      );
      return;
    }
    state = _loadItem(base: base, items: items, index: 0);
  }

  /// Rank test: up to 50 learned positions, weakest first. Blocked for 24h
  /// after a failed attempt.
  bool get canStartRankTest {
    final fail = state.rankTestLastFail;
    if (fail != null &&
        DateTime.now().toUtc().difference(fail.toUtc()) < kRankTestFailCooldown) {
      return false;
    }
    return rankTestPool().length >= kRankTestMinPositions;
  }

  List<RankTestItem> rankTestPool() => sampleRankTestPositions(
        learnedLines: state.trainedLines,
        deck: state.deck,
        random: math.Random(7),
      );

  OverallOpeningRank get openingRanks =>
      computeOpeningRanks(repertoire: state.trainedLines, deck: state.deck);

  void startRankTest({math.Random? random}) {
    if (!canStartRankTest) return;
    _resetSessionTracking();
    final byId = {for (final l in state.trainedLines) l.id: l};
    final sample = sampleRankTestPositions(
      learnedLines: state.trainedLines,
      deck: state.deck,
      random: random,
    );
    final items = <FlashItem>[
      for (final s in sample)
        if (byId[s.lineId] != null)
          FlashItem(
            line: byId[s.lineId]!,
            mode: FlashItemMode.rankTest,
            startPly: s.ply,
            fen: s.fen,
          ),
    ];
    _beginItems(OpeningSessionMode.rankTest, items);
  }

  OpeningsState _loadItem({
    required OpeningsState base,
    required List<FlashItem> items,
    required int index,
  }) {
    final item = items[index];
    _hintedInCard.clear();
    _altInCard.clear();
    _fixMistakeRetried.clear();
    _replayMissed.clear();
    _reviewMissedPlies.clear();
    _cardHadMistake = false;
    _cardGraded = false;
    _touchedLines.add(item.line.id);
    _masteryBefore.putIfAbsent(item.line.id, () => base.lineMastery(item.line));

    var startPly = 0;
    if (item.mode == FlashItemMode.review) {
      if (item.isRequeued) {
        startPly = item.startPly;
      } else {
        final now = DateTime.now();
        final due = base.deck
            .unlockedDuePliesOfLine(item.line, now)
            .where((p) => !_isGradedPly(item.line, p))
            .toList();
        if (due.isNotEmpty) startPly = due.first;
      }
    } else if (item.mode == FlashItemMode.rankTest) {
      startPly = item.startPly;
    }

    final (pos, cursor, lastMove) = _replayTo(item.line, startPly);
    return base.copyWith(
      flashItems: items,
      flashIndex: index,
      flashPos: pos,
      flashCursor: cursor,
      flashStatus: cursor >= item.line.movesUci.length
          ? FlashStatus.completed
          : FlashStatus.playing,
      flashHintStep: 0,
      flashMistakes: 0,
      flashLastMove: lastMove,
      clearFlashLastMove: lastMove == null,
      clearLastInterval: true,
      clearVerdict: true,
      learnPhase: LearnPhase.guided,
      learnMissed: const <int>{},
      learnFixQueue: const <int>[],
      judging: false,
      lastItemRequeued: false,
    );
  }

  bool _isGradedPly(OpeningLine line, int ply) {
    for (final p in userPositionsOfLine(line)) {
      if (p.ply == ply) return _gradedThisSession.contains(p.fen4);
    }
    return false;
  }

  /// Replays [line] up to [ply] (and any opponent moves after it) so it is
  /// the user's turn.
  (Position, int, Move?) _replayTo(OpeningLine line, int ply) {
    Position pos = Chess.initial;
    var cursor = 0;
    Move? lastMove;
    while (cursor < line.movesUci.length &&
        (cursor < ply || pos.turn != line.side)) {
      final parsed = Move.parse(line.movesUci[cursor]);
      if (parsed == null || !pos.isLegal(parsed)) break;
      final norm = _norm(pos, parsed);
      pos = pos.playUnchecked(norm);
      lastMove = norm;
      cursor++;
    }
    return (pos, cursor, lastMove);
  }

  void showFlashHint() {
    if (state.flashStatus == FlashStatus.completed ||
        state.flashStatus == FlashStatus.idle) {
      return;
    }
    final item = state.currentFlashItem;
    if (item == null) return;
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
          ChessSoundType.hint,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
    _hintedInCard.add(BinaryOpeningBook.normalizeFen4(state.flashPos.fen));
    var nextMissed = state.learnMissed;
    if (item.mode == FlashItemMode.learn) {
      switch (state.learnPhase) {
        case LearnPhase.guided:
          break;
        case LearnPhase.unguided:
          nextMissed = {...nextMissed, state.flashCursor};
        case LearnPhase.fixMistakes:
          _fixMistakeRetried.add(state.flashCursor);
        case LearnPhase.replay:
          nextMissed = {...nextMissed, state.flashCursor};
          _replayMissed.add(state.flashCursor);
      }
    } else if (item.mode == FlashItemMode.review) {
      _reviewMissedPlies.add(state.flashCursor);
    }
    final nextHint = (state.flashHintStep + 1).clamp(1, 2);
    state = state.copyWith(flashHintStep: nextHint, learnMissed: nextMissed);
  }

  void retryFlashCard() {
    if (state.flashItems.isEmpty) return;
    final idx = state.flashIndex;
    final item = state.currentFlashItem;
    // Retrying a learn item restarts its current phase from the beginning.
    if (item != null && item.mode == FlashItemMode.learn) {
      final phase = state.learnPhase;
      final missed = state.learnMissed;
      final fix = state.learnFixQueue;
      var next = _loadItem(base: state, items: state.flashItems, index: idx);
      next = next.copyWith(
        learnPhase: phase,
        learnMissed: missed,
        learnFixQueue: fix,
      );
      if (phase == LearnPhase.fixMistakes && fix.isNotEmpty) {
        final (pos, cursor, last) = _replayTo(item.line, fix.first);
        next = next.copyWith(
          flashPos: pos,
          flashCursor: cursor,
          flashLastMove: last,
          clearFlashLastMove: last == null,
        );
      }
      state = next;
      return;
    }
    state = _loadItem(base: state, items: state.flashItems, index: idx);
  }

  void nextFlashCard() {
    if (state.flashItems.isEmpty) return;
    var nextIdx = state.flashIndex + 1;
    // Skip review items whose due positions were all graded via other lines,
    // except re-queued mistake/hinted items that must be drilled cleanly.
    while (nextIdx < state.flashItems.length) {
      final it = state.flashItems[nextIdx];
      if (it.mode != FlashItemMode.review || _practiceAll || it.isRequeued) {
        break;
      }
      final pending = state.deck
          .unlockedDuePliesOfLine(it.line, DateTime.now())
          .where((p) => !_isGradedPly(it.line, p));
      if (pending.isNotEmpty) break;
      nextIdx++;
    }
    if (nextIdx >= state.flashItems.length) {
      endSession();
      return;
    }
    state = _loadItem(base: state, items: state.flashItems, index: nextIdx);
  }

  /// Ends the session (early or at the end) and builds the summary.
  void endSession() {
    final s = state;
    var before = 0;
    var after = 0;
    final byId = {for (final i in s.flashItems) i.line.id: i.line};
    for (final id in _touchedLines) {
      final line = byId[id];
      if (line == null) continue;
      before += _masteryBefore[id] ?? 0;
      after += s.lineMastery(line);
    }
    DateTime? nextDue;
    for (final l in s.trainedLines) {
      final d = s.deck.nextDueOfLine(l);
      if (d != null && (nextDue == null || d.isBefore(nextDue))) nextDue = d;
    }

    var rtPassed = false;
    var rtXp = 0;
    var rtRank = 0;
    var passedRank = s.rankTestPassedRank;
    var awarded = s.rankXpAwarded;
    DateTime? lastFail = s.rankTestLastFail;
    if (s.sessionMode == OpeningSessionMode.rankTest && s.rankTestAnswered > 0) {
      final total = s.flashItems.length;
      // Unanswered positions count as misses (no early-exit pass).
      rtPassed = rankTestPassed(s.rankTestCorrect, total);
      if (rtPassed) {
        rtRank = computeOpeningRanks(
          repertoire: s.trainedLines,
          deck: s.deck,
        ).rank;
        rtXp = rankTestXpFor(rank: rtRank, alreadyAwardedRank: awarded);
        if (rtXp > 0) {
          ref.read(userStatsProvider.notifier).addXp(rtXp);
          awarded = rtRank;
          _store.setRankXpAwarded(awarded);
        }
        if (rtRank > passedRank) {
          passedRank = rtRank;
          _store.setRankTestPassedRank(passedRank);
        }
        lastFail = null;
        _store.setRankTestLastFail(null);
      } else {
        lastFail = DateTime.now().toUtc();
        _store.setRankTestLastFail(lastFail);
      }
    }

    final summary = OpeningSessionSummary(
      mode: s.sessionMode,
      newLinesLearned: s.sessionNewLearned,
      linesTrained: _touchedLines.length,
      positionsReviewed: s.sessionPositions,
      correct: s.sessionCorrect,
      alternatives: s.sessionAlternatives,
      mistakes: s.sessionMistakes,
      masteryBefore: before,
      masteryAfter: after,
      nextDueAt: nextDue,
      rankTestTotal:
          s.sessionMode == OpeningSessionMode.rankTest ? s.flashItems.length : 0,
      rankTestCorrect: s.rankTestCorrect,
      rankTestPassed: rtPassed,
      rankTestXp: rtXp,
      rankTestRank: rtRank,
    );
    final hadActivity = _touchedLines.isNotEmpty;
    _resetSessionTracking();
    state = s.copyWith(
      flashItems: const [],
      flashIndex: 0,
      flashPos: Chess.initial,
      flashCursor: 0,
      flashStatus: FlashStatus.idle,
      flashHintStep: 0,
      flashMistakes: 0,
      clearFlashLastMove: true,
      clearLastInterval: true,
      clearVerdict: true,
      lastSummary: hadActivity ? summary : null,
      clearSummary: !hadActivity,
      rankTestPassedRank: passedRank,
      rankXpAwarded: awarded,
      rankTestLastFail: lastFail,
      clearRankTestLastFail: lastFail == null,
      judging: false,
    );
  }

  /// Fen4 -> repertoire moves of OTHER lines (same side) at that position.
  Set<String> _otherRepertoireMoves(OpeningLine current, String fen4) {
    final out = <String>{};
    for (final l in state.repertoireLines) {
      if (l.id == current.id || l.side != current.side) continue;
      for (final p in userPositionsOfLine(l)) {
        if (p.fen4 == fen4) out.add(p.expectedUci);
      }
    }
    return out;
  }

  Future<MoveVerdict> _judge(
    OpeningLine line,
    Position pos,
    int cursor,
    String playedUci,
  ) async {
    final expected = line.movesUci[cursor];
    // Fast path: the line's own move needs no book/engine lookup at all.
    if (isSameMove(pos, playedUci, expected)) {
      return judgeOpeningMove(
        pos: pos,
        expectedUci: expected,
        playedUci: playedUci,
      );
    }
    final fen4 = BinaryOpeningBook.normalizeFen4(pos.fen);
    final prefix = line.movesUci.take(cursor).toList(growable: false);
    List<OpeningMoveStat> book = const [];
    try {
      final db = ref.read(openingStatsDatabaseProvider).value ??
          OpeningStatsDatabase.starterFallback;
      book = (await db.statsForPrefixAsync(prefix, fen: pos.fen))?.moves ??
          const [];
    } catch (_) {}
    final eco = <String>{
      for (final c in state.ecoDb.candidates(prefix)) c.uci,
    };
    final repMoves = _otherRepertoireMoves(line, fen4);
    var verdict = judgeOpeningMove(
      pos: pos,
      expectedUci: expected,
      playedUci: playedUci,
      repertoireMoves: repMoves,
      bookMoves: book,
      ecoMoves: eco,
    );
    if (verdict.kind != MoveVerdictKind.mistake) return verdict;

    // Not a book move: ask the engine (if available) for the real cost.
    final probe = ref.read(openingEngineEvalProvider);
    if (probe == null) return verdict;
    try {
      final parsed = Move.parse(playedUci);
      if (parsed == null) return verdict;
      final after = pos.playUnchecked(_norm(pos, parsed));
      final results = await Future.wait([probe(pos.fen), probe(after.fen)]);
      final atRoot = results[0];
      final atPlayed = results[1];
      if (atRoot == null || atPlayed == null) return verdict;
      final loss = cpLossFromEvals(
        mover: pos.turn,
        evalAfterExpectedWhite: atRoot.cpWhite,
        evalAfterPlayedWhite: atPlayed.cpWhite,
      );
      verdict = judgeOpeningMove(
        pos: pos,
        expectedUci: expected,
        playedUci: playedUci,
        repertoireMoves: repMoves,
        bookMoves: book,
        ecoMoves: eco,
        engineBestUci: atRoot.bestUci,
        engineCpLoss: loss,
      );
      if (verdict.kind == MoveVerdictKind.mistake) {
        final playedNorm = _norm(pos, parsed);
        if (playedNorm is NormalMove) {
          final moverScoreCp = pos.turn == Side.white
              ? atPlayed.cpWhite
              : -atPlayed.cpWhite;
          final fb = analyzeWrongMove(
            pos,
            playedNorm,
            engineReplyUci: atPlayed.bestUci,
            moverScoreCp: moverScoreCp,
          );
          final replyMove = fb.refutation?.reply.move;
          verdict = verdict.withRefutation(
            replyUci: replyMove?.uci ?? atPlayed.bestUci,
            reasonAr: fb.line.fusha,
            reasonEn: fb.line.en,
          );
        }
      }
    } catch (_) {}
    return verdict;
  }

  /// Marks a matching position card in the repertoire deck due immediately so
  /// it surfaces automatically in the next opening rehearsal (Closed-Loop Trainer).
  bool markPositionDueForFen4(String fen4, {DateTime? now}) {
    final existing = state.deck[fen4];
    if (existing == null) return false;
    final dueIso = (now ?? DateTime.now()).toUtc().toIso8601String();
    final updated = existing.copyWith(
      dueAtIso: dueIso,
      lastResult: PositionAnswer.mistake,
      level: math.min(existing.level, 1).clamp(1, ConfidenceLadder.maxLevel),
      updatedAtIso: dueIso,
    );
    final nextDeck = state.deck.put(updated);
    _saveDeck(nextDeck);
    state = state.copyWith(deck: nextDeck);
    return true;
  }

  /// Applies one answer to the position deck (once per session per position).
  void _grade(String fen4, PositionAnswer answer) {
    if (_gradedThisSession.contains(fen4)) return;
    final card = state.deck[fen4];
    if (card == null) return;
    _gradedThisSession.add(fen4);
    _cardGraded = true;
    final updated = card.answer(answer, DateTime.now());
    final deck = state.deck.put(updated);
    _saveDeck(deck);
    state = state.copyWith(
      deck: deck,
      sessionPositions: state.sessionPositions + 1,
      sessionCorrect: state.sessionCorrect +
          (answer == PositionAnswer.correct ? 1 : 0),
      sessionMistakes: state.sessionMistakes +
          (answer == PositionAnswer.mistake ? 1 : 0),
    );
  }

  Future<void> onFlashUserMove(Move move) async {
    final item = state.currentFlashItem;
    final card = item?.line;
    if (item == null || card == null) return;
    if (state.judging) return;
    if (state.flashStatus != FlashStatus.playing &&
        state.flashStatus != FlashStatus.wrong) {
      return;
    }
    if (state.flashPos.turn != card.side) return;
    if (!state.flashPos.isLegal(move)) return;
    if (state.flashCursor >= card.movesUci.length) return;

    final pos = state.flashPos;
    final cursor = state.flashCursor;
    final index = state.flashIndex;
    final playedNorm = _norm(pos, move);
    final playedUci = _toStandardUci(pos, playedNorm);
    final fen4 = BinaryOpeningBook.normalizeFen4(pos.fen);

    state = state.copyWith(judging: true);
    final MoveVerdict verdict;
    try {
      verdict = await _judge(card, pos, cursor, playedUci);
    } catch (_) {
      if (!_disposed) {
        state = state.copyWith(judging: false);
      }
      return;
    }
    if (_disposed) return;
    if (state.flashIndex != index ||
        state.flashCursor != cursor ||
        state.currentFlashCard?.id != card.id ||
        state.flashPos.fen != pos.fen) {
      state = state.copyWith(judging: false);
      return;
    }

    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);

    // ------------------------------------------------------------- RANK TEST
    if (item.mode == FlashItemMode.rankTest) {
      final ok = verdict.isCorrect;
      sound.play(
        ok ? ChessSoundType.correct : ChessSoundType.wrong,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      _grade(
        fen4,
        ok
            ? (_hintedInCard.contains(fen4)
                ? PositionAnswer.hinted
                : PositionAnswer.correct)
            : (verdict.isAlternative
                ? PositionAnswer.alternative
                : PositionAnswer.mistake),
      );
      final countsCorrect = ok && !_hintedInCard.contains(fen4);
      state = state.copyWith(
        judging: false,
        flashStatus: FlashStatus.completed,
        flashLastMove: playedNorm,
        flashPos: ok ? pos.playUnchecked(playedNorm) : pos,
        lastVerdict: verdict,
        rankTestAnswered: state.rankTestAnswered + 1,
        rankTestCorrect: state.rankTestCorrect + (countsCorrect ? 1 : 0),
        sessionAlternatives:
            state.sessionAlternatives + (verdict.isAlternative ? 1 : 0),
      );
      return;
    }

    if (!verdict.isCorrect) {
      sound.play(
        ChessSoundType.wrong,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      var missed = state.learnMissed;
      if (item.mode == FlashItemMode.learn) {
        if (state.learnPhase == LearnPhase.unguided) {
          missed = {...missed, cursor};
        } else if (state.learnPhase == LearnPhase.fixMistakes) {
          _fixMistakeRetried.add(cursor);
        } else if (state.learnPhase == LearnPhase.replay) {
          missed = {...missed, cursor};
          _replayMissed.add(cursor);
        }
      }
      if (item.mode == FlashItemMode.review) {
        if (verdict.isAlternative) {
          _altInCard.add(fen4);
        } else {
          _cardHadMistake = true;
          _reviewMissedPlies.add(cursor);
          _grade(fen4, PositionAnswer.mistake);
          _recordMistakeCard(card, pos, playedNorm, cursor, verdict);
        }
      }
      state = state.copyWith(
        judging: false,
        flashStatus: FlashStatus.wrong,
        flashMistakes:
            state.flashMistakes + (verdict.isAlternative ? 0 : 1),
        flashLastMove: playedNorm,
        lastVerdict: verdict,
        learnMissed: missed,
        sessionAlternatives:
            state.sessionAlternatives + (verdict.isAlternative ? 1 : 0),
      );
      return;
    }

    // Correct move.
    if (item.mode == FlashItemMode.review) {
      final answer = _hintedInCard.contains(fen4)
          ? PositionAnswer.hinted
          : (_altInCard.contains(fen4)
              ? PositionAnswer.alternative
              : PositionAnswer.correct);
      final card0 = state.deck[fen4];
      final canGrade = card0 != null && (card0.isDue(DateTime.now()) || answer != PositionAnswer.correct);
      if (canGrade) _grade(fen4, answer);
    }

    // Fix-mistakes step: one position at a time; re-append positions retried
    // with an error or hint so mastery is proved cleanly before full replay.
    if (item.mode == FlashItemMode.learn &&
        state.learnPhase == LearnPhase.fixMistakes) {
      final queue = [...state.learnFixQueue]..remove(cursor);
      if (_fixMistakeRetried.remove(cursor)) {
        queue.add(cursor);
      }
      _playMoveSound(pos, playedNorm, pos.playUnchecked(playedNorm));
      if (queue.isNotEmpty) {
        final (p2, c2, last2) = _replayTo(card, queue.first);
        state = state.copyWith(
          judging: false,
          learnFixQueue: queue,
          flashPos: p2,
          flashCursor: c2,
          flashLastMove: last2,
          clearFlashLastMove: last2 == null,
          flashStatus: FlashStatus.playing,
          flashHintStep: 0,
          clearVerdict: true,
        );
      } else {
        _startLearnPhase(card, LearnPhase.replay);
      }
      return;
    }

    Position nextPos = pos.playUnchecked(playedNorm);
    var nextCursor = cursor + 1;
    Move lastMove = playedNorm;

    if (nextCursor >= card.movesUci.length) {
      state = state.copyWith(judging: false, lastVerdict: verdict);
      _onLineEnd(card: card, finalPos: nextPos, cursor: nextCursor, lastMove: lastMove);
      return;
    }

    _playMoveSound(pos, playedNorm, nextPos);
    state = state.copyWith(
      judging: false,
      flashPos: nextPos,
      flashCursor: nextCursor,
      flashStatus: FlashStatus.playing,
      flashHintStep: 0,
      flashLastMove: lastMove,
      lastVerdict: verdict,
    );

    final targetId = card.id;
    await Future<void>.delayed(const Duration(milliseconds: 280));
    if (_disposed ||
        state.currentFlashCard?.id != targetId ||
        state.flashIndex != index ||
        state.flashCursor != nextCursor) {
      return;
    }

    while (nextCursor < card.movesUci.length && nextPos.turn != card.side) {
      final oppRaw = Move.parse(card.movesUci[nextCursor]);
      if (oppRaw == null || !nextPos.isLegal(oppRaw)) break;
      final oppNorm = _norm(nextPos, oppRaw);
      final prev = nextPos;
      nextPos = nextPos.playUnchecked(oppNorm);
      _playMoveSound(prev, oppNorm, nextPos);
      lastMove = oppNorm;
      nextCursor++;
    }

    if (nextCursor >= card.movesUci.length) {
      _onLineEnd(card: card, finalPos: nextPos, cursor: nextCursor, lastMove: lastMove);
      return;
    }

    state = state.copyWith(
      flashPos: nextPos,
      flashCursor: nextCursor,
      flashStatus: FlashStatus.playing,
      flashLastMove: lastMove,
      clearVerdict: true,
    );
  }

  void _startLearnPhase(OpeningLine line, LearnPhase phase) {
    _fixMistakeRetried.clear();
    if (phase == LearnPhase.replay) {
      _replayMissed.clear();
    }
    final (pos, cursor, last) = _replayTo(line, 0);
    state = state.copyWith(
      judging: false,
      learnPhase: phase,
      flashPos: pos,
      flashCursor: cursor,
      flashLastMove: last,
      clearFlashLastMove: last == null,
      flashStatus: FlashStatus.playing,
      flashHintStep: 0,
      clearVerdict: true,
    );
  }

  void _onLineEnd({
    required OpeningLine card,
    required Position finalPos,
    required int cursor,
    required Move lastMove,
  }) {
    final item = state.currentFlashItem;
    if (item == null) return;
    if (item.mode == FlashItemMode.learn) {
      switch (state.learnPhase) {
        case LearnPhase.guided:
          _startLearnPhase(card, LearnPhase.unguided);
          return;
        case LearnPhase.unguided:
          if (state.learnMissed.isNotEmpty) {
            final queue = state.learnMissed.toList()..sort();
            final (pos, c, last) = _replayTo(card, queue.first);
            state = state.copyWith(
              learnPhase: LearnPhase.fixMistakes,
              learnFixQueue: queue,
              flashPos: pos,
              flashCursor: c,
              flashLastMove: last,
              clearFlashLastMove: last == null,
              flashStatus: FlashStatus.playing,
              flashHintStep: 0,
              clearVerdict: true,
            );
          } else {
            _completeLearning(card, finalPos, cursor, lastMove);
          }
          return;
        case LearnPhase.fixMistakes:
          _startLearnPhase(card, LearnPhase.replay);
          return;
        case LearnPhase.replay:
          if (_replayMissed.isNotEmpty) {
            final queue = _replayMissed.toList()..sort();
            _replayMissed.clear();
            _fixMistakeRetried.clear();
            final (pos, c, last) = _replayTo(card, queue.first);
            state = state.copyWith(
              learnPhase: LearnPhase.fixMistakes,
              learnFixQueue: queue,
              flashPos: pos,
              flashCursor: c,
              flashLastMove: last,
              clearFlashLastMove: last == null,
              flashStatus: FlashStatus.playing,
              flashHintStep: 0,
              clearVerdict: true,
            );
            return;
          }
          _completeLearning(card, finalPos, cursor, lastMove);
          return;
      }
    }
    _completeReview(card, finalPos, cursor, lastMove);
  }

  void _completeLearning(
    OpeningLine card,
    Position finalPos,
    int cursor,
    Move lastMove,
  ) {
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
          ChessSoundType.correct,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
    final now = DateTime.now();
    final deck = state.deck.seedLearnedLine(
      card,
      now,
      missedPlies: state.learnMissed,
    );
    final learned = {
      ...state.learned,
      card.id: now.toUtc().toIso8601String(),
    };
    _saveDeck(deck);
    _saveLearned(learned);
    final firstTime = !state.learned.containsKey(card.id);
    state = state.copyWith(
      deck: deck,
      learned: learned,
      flashPos: finalPos,
      flashCursor: cursor,
      flashStatus: FlashStatus.completed,
      flashHintStep: 0,
      flashLastMove: lastMove,
      sessionNewLearned: state.sessionNewLearned + (firstTime ? 1 : 0),
      lastSm2IntervalDays: 0,
    );
    _mirrorLineToSm2(card, success: true);
    if (firstTime) {
      ref.read(userStatsProvider.notifier).recordFlashReview(success: true);
    }
  }

  void _completeReview(
    OpeningLine card,
    Position finalPos,
    int cursor,
    Move lastMove,
  ) {
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
          ChessSoundType.correct,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
    final success = !_cardHadMistake;
    if (_cardGraded) {
      _mirrorLineToSm2(card, success: success);
      ref.read(userStatsProvider.notifier).recordFlashReview(success: success);
    }
    if (success) {
      ref.read(guidedChainProgressProvider.notifier).markDone('weak_opening');
    }
    final next = state.deck.nextDueOfLine(card);
    final needsRetry = _cardHadMistake || _hintedInCard.isNotEmpty;
    var nextItems = state.flashItems;
    var requeued = false;
    if (needsRetry && (_reviewRequeueCount[card.id] ?? 0) < 3) {
      _reviewRequeueCount[card.id] = (_reviewRequeueCount[card.id] ?? 0) + 1;
      final firstMissed = _reviewMissedPlies.isEmpty
          ? 0
          : (_reviewMissedPlies.toList()..sort()).first;
      nextItems = [
        ...nextItems,
        FlashItem(
          line: card,
          mode: FlashItemMode.review,
          startPly: firstMissed,
          isRequeued: true,
        ),
      ];
      requeued = true;
    }
    state = state.copyWith(
      flashItems: nextItems,
      lastItemRequeued: requeued,
      flashPos: finalPos,
      flashCursor: cursor,
      flashStatus: FlashStatus.completed,
      flashHintStep: 0,
      flashLastMove: lastMove,
      lastSm2IntervalDays: next == null
          ? null
          : math.max(
              0,
              (next.difference(DateTime.now().toUtc()).inHours / 24.0).round(),
            ),
    );
  }

  /// Keeps the legacy per-line SM-2 card in sync with the line's positions
  /// (cloud sync and other screens still read it).
  void _mirrorLineToSm2(OpeningLine line, {required bool success}) {
    final cards = state.deck.cardsOfLine(line);
    if (cards.isEmpty) return;
    var minLevel = ConfidenceLadder.maxLevel;
    DateTime? due;
    var anyMistake = false;
    for (final c in cards) {
      minLevel = math.min(minLevel, c.level);
      final d = c.dueAt;
      if (d != null && (due == null || d.isBefore(due))) due = d;
      if (c.pile == FlashPile.mistake) anyMistake = true;
    }
    final existing =
        state.sm2Cards[line.id] ?? FlashCardProgress(lineId: line.id);
    final updated = existing.copyWith(
      repetitions: anyMistake ? 0 : minLevel,
      intervalDays: ConfidenceLadder.intervalFor(minLevel).inDays,
      dueAtIso: (due ?? DateTime.now().toUtc()).toIso8601String(),
      totalReviews: existing.totalReviews + 1,
      correctReviews: existing.correctReviews + (success ? 1 : 0),
    );
    final next = Map<String, FlashCardProgress>.from(state.sm2Cards)
      ..[line.id] = updated;
    _saveSm2Cards(next);
    state = state.copyWith(sm2Cards: next);
  }

  void _recordMistakeCard(
    OpeningLine card,
    Position pos,
    Move playedNorm,
    int cursor,
    MoveVerdict verdict,
  ) {
    final expectedRaw = Move.parse(card.movesUci[cursor]);
    if (expectedRaw == null || !pos.isLegal(expectedRaw)) return;
    final expectedNorm = _norm(pos, expectedRaw);
    final canonBest = canonicalEngineUci(pos, expectedNorm);
    final canonPlayed = canonicalEngineUci(pos, playedNorm);
    final settings = ref.read(settingsProvider);
    final (_, playedSan) = pos.makeSan(playedNorm);
    final (_, bestSan) = pos.makeSan(expectedNorm);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final fenNow = pos.fen;
    final key = '${fenNow.trim()}|${canonBest.toLowerCase()}';
    ref.read(userStatsProvider.notifier).upsertMistakeCard(
          PersonalMistakeCard(
            id: key,
            sourceTitle: card.name(settings.isArabic),
            fen: fenNow,
            bestMoveUci: canonBest,
            playedUci: canonPlayed,
            playedSan: playedSan,
            bestSan: bestSan,
            explanationAr:
                'في ${card.nameAr}: النقلة الصحيحة في افتتاحياتك هي $bestSan بدلاً من $playedSan.',
            explanationEn:
                'In ${card.nameEn}: the repertoire move is $bestSan instead of $playedSan.',
            // Real cost from the engine / opening book when available.
            centipawnLoss: verdict.cpLoss ?? 100,
            bucket: MistakeBucket.mistake,
            addedAtIso: nowIso,
            updatedAtIso: nowIso,
          ),
        );
  }

  /// After a book / recommended / engine move: adopt it as the repertoire
  /// move. The current line is replaced by a catalogue line (or a new custom
  /// line) that follows the played move; shared earlier positions keep their
  /// progress, and the new line goes through the learn phase.
  OpeningLine? switchToPlayedMove() {
    final item = state.currentFlashItem;
    final verdict = state.lastVerdict;
    if (item == null || verdict == null || !verdict.canSwitchLine) return null;
    final line = item.line;
    final cursor = state.flashCursor;
    final prefix = [...line.movesUci.take(cursor), verdict.playedUci];

    OpeningLine? target;
    for (final l in state.allLines) {
      if (l.side != line.side || l.movesUci.length < prefix.length) continue;
      var ok = true;
      for (var i = 0; i < prefix.length; i++) {
        if (l.movesUci[i] != prefix[i]) {
          ok = false;
          break;
        }
      }
      if (!ok) continue;
      if (target == null || l.movesUci.length > target.movesUci.length) {
        target = l;
      }
    }
    if (target == null) {
      final ext = _extendWithBook(prefix, line.side);
      final san = sanForUci(ext);
      if (san == null) return null;
      target = OpeningLine(
        id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
        eco: line.eco,
        nameAr: line.nameAr,
        nameEn: line.nameEn,
        side: line.side,
        category: 'custom',
        movesUci: ext,
        movesSan: san,
        ideaAr: line.ideaAr,
        ideaEn: line.ideaEn,
        keyTrapAr: line.keyTrapAr,
        keyTrapEn: line.keyTrapEn,
        difficulty: line.difficulty,
        isCustom: true,
      );
      final nextCustom = [...state.customLines, target];
      state = state.copyWith(customLines: nextCustom);
      _prefs.setString(
        _kCustomLinesKey,
        jsonEncode(nextCustom.map((e) => e.toJson()).toList()),
      );
    }
    final nextRep = [
      for (final id in state.repertoireIds)
        if (id != line.id) id,
      if (!state.repertoireIds.contains(target.id)) target.id,
    ];
    state = state.copyWith(repertoireIds: nextRep);
    _prefs.setStringList(_kRepertoireKey, nextRep);
    ref.read(userStatsProvider.notifier).setRepertoireLinesCount(nextRep.length);
    setPreferredMove(state.flashPos.fen, verdict.playedUci);

    // Continue the session with the new line.
    final items = [...state.flashItems];
    items[state.flashIndex] = FlashItem(
      line: target,
      mode: state.isLearned(target.id)
          ? FlashItemMode.review
          : FlashItemMode.learn,
    );
    _masteryBefore.putIfAbsent(target.id, () => state.lineMastery(target!));
    state = _loadItem(base: state, items: items, index: state.flashIndex);
    return target;
  }

  /// Extends [prefix] with the most played book replies until it ends on a
  /// move of [side] (at most 4 extra plies).
  List<String> _extendWithBook(List<String> prefix, Side side) {
    final out = [...prefix];
    try {
      final db = ref.read(openingStatsDatabaseProvider).value ??
          OpeningStatsDatabase.starterFallback;
      for (var i = 0; i < 4; i++) {
        final lastMover = (out.length - 1).isEven ? Side.white : Side.black;
        if (lastMover == side && i > 0) break;
        final stats = db.statsForPrefix(out);
        if (stats == null || stats.moves.isEmpty) break;
        final candidate = [...out, stats.moves.first.uci];
        if (sanForUci(candidate) == null) break;
        out.add(stats.moves.first.uci);
      }
    } catch (_) {}
    // Always end on the user's own move.
    while (out.length > prefix.length) {
      final lastMover = (out.length - 1).isEven ? Side.white : Side.black;
      if (lastMover == side) break;
      out.removeLast();
    }
    return out;
  }

  /// Adds a line (crushing line, suggestion from games…) to the repertoire.
  /// Returns the id in the repertoire, reusing an identical existing line.
  String addLineToRepertoire(OpeningLine line) {
    final sig = '${line.side.name}|${line.movesUci.join(' ')}';
    OpeningLine? existing;
    for (final l in state.allLines) {
      if ('${l.side.name}|${l.movesUci.join(' ')}' == sig) {
        existing = l;
        break;
      }
    }
    var custom = state.customLines;
    final target = existing ?? line;
    if (existing == null) {
      custom = [...custom, line];
      _prefs.setString(
        _kCustomLinesKey,
        jsonEncode(custom.map((e) => e.toJson()).toList()),
      );
    }
    var rep = state.repertoireIds;
    if (!rep.contains(target.id)) {
      rep = [...rep, target.id];
      _prefs.setStringList(_kRepertoireKey, rep);
      ref.read(userStatsProvider.notifier).setRepertoireLinesCount(rep.length);
    }
    state = state.copyWith(customLines: custom, repertoireIds: rep);
    return target.id;
  }

  /// Builds a custom line from raw UCI moves (used by "from my games").
  OpeningLine? buildPersonalLine({
    required List<String> movesUci,
    required Side side,
    required String nameEn,
    required String nameAr,
    String eco = 'PRS',
    String ideaEn = '',
    String ideaAr = '',
  }) {
    final san = sanForUci(movesUci);
    if (san == null || movesUci.isEmpty) return null;
    final hash = BinaryOpeningBook.fnv1a64('${side.name}|${movesUci.join(' ')}')
        .toUnsigned(32)
        .toRadixString(16);
    return OpeningLine(
      id: 'mygames_${side.name}_$hash',
      eco: eco.isEmpty ? 'PRS' : eco,
      nameAr: nameAr,
      nameEn: nameEn,
      side: side,
      category: 'personal',
      movesUci: movesUci,
      movesSan: san,
      ideaAr: ideaAr.isEmpty ? 'خط مبني من مبارياتك.' : ideaAr,
      ideaEn: ideaEn.isEmpty ? 'Line built from your own games.' : ideaEn,
      keyTrapAr: 'تعلّم الخط ثم راجعه بالفلاش حتى يصبح تلقائياً.',
      keyTrapEn: 'Learn the line, then drill it in flash mode until it is automatic.',
      difficulty: 2,
      isCustom: true,
    );
  }

  void _saveSm2Cards(Map<String, FlashCardProgress> cards) {
    final map = {for (final e in cards.entries) e.key: e.value.toJson()};
    _prefs.setString(_kSm2CardsKey, jsonEncode(map));
  }

  void _playMoveSound(Position before, Move norm, Position after) {
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);
    if (after.isCheck) {
      sound.play(
        ChessSoundType.check,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      return;
    }
    if (norm is NormalMove &&
        before.board.roleAt(norm.from) == Role.king &&
        (norm.from.file.value - norm.to.file.value).abs() > 1) {
      sound.play(
        ChessSoundType.castle,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      return;
    }
    final isCapture =
        norm is NormalMove && before.board.pieceAt(norm.to) != null;
    sound.play(
      isCapture ? ChessSoundType.capture : ChessSoundType.move,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
  }
}

final openingsControllerProvider =
    NotifierProvider<OpeningsController, OpeningsState>(OpeningsController.new);
