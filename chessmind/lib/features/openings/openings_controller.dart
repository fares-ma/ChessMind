import 'dart:convert';
import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../data/binary_opening_book.dart';
import '../../data/eco_database_loader.dart';
import '../../data/opening_stats_loader.dart';
import '../../data/openings_data.dart';
import '../train/mistake_flashcards_service.dart';
import 'dynamic_opening_course_service.dart';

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
    required this.flashQueue,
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
  });

  final int activeSubTab;
  final Position explorerPos;
  final List<String> explorerMovesUci;
  final List<String> explorerMovesSan;
  final Side orientation;
  final Move? explorerLastMove;
  final List<String> repertoireIds;
  final List<OpeningLine> customLines;
  final Map<String, FlashCardProgress> sm2Cards;
  final List<OpeningLine> flashQueue;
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

  List<OpeningLine> get allDueCards {
    final now = DateTime.now();
    return repertoireLines.where((line) {
      final card = sm2Cards[line.id];
      return card == null || card.isDue(now);
    }).toList();
  }

  int get dueCount => allDueCards.length;

  OpeningLine? get currentFlashCard {
    if (flashQueue.isEmpty ||
        flashIndex < 0 ||
        flashIndex >= flashQueue.length) {
      return null;
    }
    return flashQueue[flashIndex];
  }

  Set<Shape> get flashShapes {
    final card = currentFlashCard;
    if (card == null ||
        flashStatus == FlashStatus.completed ||
        flashHintStep == 0 ||
        flashCursor >= card.movesUci.length) {
      return const {};
    }
    final expected = Move.parse(card.movesUci[flashCursor]);
    if (expected is! NormalMove) return const {};
    if (flashHintStep == 1) {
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

  Map<Square, Annotation> get flashAnnotations {
    if (flashLastMove is! NormalMove) return const {};
    final dest = (flashLastMove as NormalMove).to;
    if (flashStatus == FlashStatus.completed) {
      return {
        dest: const Annotation(symbol: '✓', color: AppColors.emerald),
      };
    }
    if (flashStatus == FlashStatus.wrong) {
      return {
        dest: const Annotation(symbol: '✗', color: AppColors.coral),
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
    List<OpeningLine>? flashQueue,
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
  }) => OpeningsState(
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
        flashQueue: flashQueue ?? this.flashQueue,
        flashIndex: flashIndex ?? this.flashIndex,
        flashPos: flashPos ?? this.flashPos,
        flashCursor: flashCursor ?? this.flashCursor,
        flashStatus: flashStatus ?? this.flashStatus,
        flashHintStep: flashHintStep ?? this.flashHintStep,
        flashMistakes: flashMistakes ?? this.flashMistakes,
        flashLastMove: clearFlashLastMove
            ? null
            : (flashLastMove ?? this.flashLastMove),
        lastSm2IntervalDays: clearLastInterval
            ? null
            : (lastSm2IntervalDays ?? this.lastSm2IntervalDays),
        ecoDatabase: ecoDb ?? ecoDatabase,
        preferredMoves: preferredMoves ?? this.preferredMoves,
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
  static String _toStandardUci(Position pos, Move move) {
    if (move is! NormalMove) return move.uci;
    final fromRole = pos.board.roleAt(move.from);
    final toPiece = pos.board.pieceAt(move.to);
    if (fromRole == Role.king &&
        move.from.rank == move.to.rank &&
        toPiece?.role == Role.rook &&
        toPiece?.color == pos.turn) {
      final destFile = move.to.file.value > move.from.file.value
          ? File.g
          : File.c;
      final destSq = Square.fromCoords(destFile, move.from.rank);
      return NormalMove(from: move.from, to: destSq).uci;
    }
    return move.uci;
  }

  @override
  OpeningsState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final initialEcoDb =
        ref.read(ecoDatabaseProvider).value ?? EcoDatabase.fallback;

    ref.listen<AsyncValue<EcoDatabase>>(ecoDatabaseProvider, (prev, next) {
      final loaded = next.value;
      if (loaded == null || identical(loaded, state.ecoDb)) return;
      state = state.copyWith(ecoDb: loaded);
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

    return OpeningsState(
      activeSubTab: 0,
      explorerPos: Chess.initial,
      explorerMovesUci: const [],
      explorerMovesSan: const [],
      orientation: Side.white,
      explorerLastMove: null,
      repertoireIds: repertoireIds,
      customLines: customLines,
      sm2Cards: sm2Cards,
      flashQueue: const [],
      flashIndex: 0,
      flashPos: Chess.initial,
      flashCursor: 0,
      flashStatus: FlashStatus.idle,
      flashHintStep: 0,
      flashMistakes: 0,
      flashLastMove: null,
      ecoDatabase: initialEcoDb,
      preferredMoves: preferredMoves,
    );
  }

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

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
    onExplorerBoardMove(parsed, explicitStandardUci: uci);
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
          : 'خط مخصص محفوظ في ترسانتك الشخصية.',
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
    state = state.copyWith(
      customLines: nextCustom,
      repertoireIds: nextRep,
      sm2Cards: nextCards,
    );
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
    if (generated.isEmpty) return 0;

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
  // FLASH MODE (SM-2)
  // =========================================================================

  void startFlashSession({bool practiceAll = false}) {
    final queue = practiceAll
        ? List<OpeningLine>.from(state.repertoireLines)
        : List<OpeningLine>.from(state.allDueCards);
    if (queue.isEmpty) {
      state = state.copyWith(
        activeSubTab: 2,
        flashQueue: const [],
        flashIndex: 0,
        flashPos: Chess.initial,
        flashCursor: 0,
        flashStatus: FlashStatus.idle,
        flashHintStep: 0,
        flashMistakes: 0,
        clearFlashLastMove: true,
        clearLastInterval: true,
      );
      return;
    }
    state = _loadFlashCard(
      base: state.copyWith(activeSubTab: 2),
      queue: queue,
      index: 0,
    );
  }

  OpeningsState _loadFlashCard({
    required OpeningsState base,
    required List<OpeningLine> queue,
    required int index,
  }) {
    final card = queue[index];
    Position pos = Chess.initial;
    var cursor = 0;
    Move? lastMove;

    // Auto-play opponent moves from the start so it is the player's turn.
    while (cursor < card.movesUci.length && pos.turn != card.side) {
      final parsed = Move.parse(card.movesUci[cursor]);
      if (parsed == null || !pos.isLegal(parsed)) break;
      final norm = _norm(pos, parsed);
      pos = pos.playUnchecked(norm);
      lastMove = norm;
      cursor++;
    }

    return base.copyWith(
      flashQueue: queue,
      flashIndex: index,
      flashPos: pos,
      flashCursor: cursor,
      flashStatus: cursor >= card.movesUci.length
          ? FlashStatus.completed
          : FlashStatus.playing,
      flashHintStep: 0,
      flashMistakes: 0,
      flashLastMove: lastMove,
      clearFlashLastMove: lastMove == null,
      clearLastInterval: true,
    );
  }

  void showFlashHint() {
    if (state.flashStatus == FlashStatus.completed ||
        state.flashStatus == FlashStatus.idle) {
      return;
    }
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
          ChessSoundType.hint,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
    final nextHint = (state.flashHintStep + 1).clamp(1, 2);
    state = state.copyWith(flashHintStep: nextHint);
  }

  void retryFlashCard() {
    if (state.flashQueue.isEmpty) return;
    state = _loadFlashCard(
      base: state,
      queue: state.flashQueue,
      index: state.flashIndex,
    );
  }

  void nextFlashCard() {
    if (state.flashQueue.isEmpty) return;
    final nextIdx = state.flashIndex + 1;
    if (nextIdx >= state.flashQueue.length) {
      // Session finished; return to idle summary.
      state = state.copyWith(
        flashQueue: const [],
        flashIndex: 0,
        flashPos: Chess.initial,
        flashCursor: 0,
        flashStatus: FlashStatus.idle,
        flashHintStep: 0,
        flashMistakes: 0,
        clearFlashLastMove: true,
        clearLastInterval: true,
      );
      return;
    }
    state = _loadFlashCard(
      base: state,
      queue: state.flashQueue,
      index: nextIdx,
    );
  }

  Future<void> onFlashUserMove(Move move) async {
    final card = state.currentFlashCard;
    if (card == null) return;
    if (state.flashStatus != FlashStatus.playing &&
        state.flashStatus != FlashStatus.wrong) {
      return;
    }
    if (state.flashPos.turn != card.side) return;
    if (!state.flashPos.isLegal(move)) return;
    if (state.flashCursor >= card.movesUci.length) return;

    final playedNorm = _norm(state.flashPos, move);
    final expectedRaw = Move.parse(card.movesUci[state.flashCursor]);
    final expectedNorm =
        expectedRaw != null ? _norm(state.flashPos, expectedRaw) : null;

    final isCorrect =
        expectedNorm != null && playedNorm.uci == expectedNorm.uci;

    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);

    if (!isCorrect) {
      sound.play(
        ChessSoundType.wrong,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      if (expectedNorm != null) {
        final (_, playedSan) = state.flashPos.makeSan(playedNorm);
        final (_, bestSan) = state.flashPos.makeSan(expectedNorm);
        final nowIso = DateTime.now().toUtc().toIso8601String();
        final fenNow = state.flashPos.fen;
        final key = '${fenNow.trim()}|${expectedNorm.uci.toLowerCase()}';
        ref.read(userStatsProvider.notifier).upsertMistakeCard(
              PersonalMistakeCard(
                id: key,
                sourceTitle: card.name(settings.isArabic),
                fen: fenNow,
                bestMoveUci: expectedNorm.uci,
                playedUci: playedNorm.uci,
                playedSan: playedSan,
                bestSan: bestSan,
                explanationAr:
                    'في ${card.nameAr}: النقلة الصحيحة في ترسانتك هي $bestSan بدلاً من $playedSan.',
                explanationEn:
                    'In ${card.nameEn}: the repertoire move is $bestSan instead of $playedSan.',
                centipawnLoss: 150,
                bucket: MistakeBucket.mistake,
                addedAtIso: nowIso,
                updatedAtIso: nowIso,
              ),
            );
      }
      state = state.copyWith(
        flashStatus: FlashStatus.wrong,
        flashMistakes: state.flashMistakes + 1,
        flashLastMove: playedNorm,
      );
      return;
    }

    // Correct user move
    Position nextPos = state.flashPos.playUnchecked(playedNorm);
    var nextCursor = state.flashCursor + 1;
    Move lastMove = playedNorm;

    if (nextCursor >= card.movesUci.length) {
      _completeFlashCard(
        card: card,
        finalPos: nextPos,
        cursor: nextCursor,
        lastMove: lastMove,
      );
      return;
    }

    // Update UI immediately with user's move, then auto-play opponent move(s).
    _playMoveSound(state.flashPos, playedNorm, nextPos);
    state = state.copyWith(
      flashPos: nextPos,
      flashCursor: nextCursor,
      flashStatus: FlashStatus.playing,
      flashHintStep: 0,
      flashLastMove: lastMove,
    );

    final targetId = card.id;
    final targetIndex = state.flashIndex;
    await Future<void>.delayed(const Duration(milliseconds: 280));
    if (state.currentFlashCard?.id != targetId ||
        state.flashIndex != targetIndex ||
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
      _completeFlashCard(
        card: card,
        finalPos: nextPos,
        cursor: nextCursor,
        lastMove: lastMove,
      );
      return;
    }

    state = state.copyWith(
      flashPos: nextPos,
      flashCursor: nextCursor,
      flashStatus: FlashStatus.playing,
      flashLastMove: lastMove,
    );
  }

  void _completeFlashCard({
    required OpeningLine card,
    required Position finalPos,
    required int cursor,
    required Move lastMove,
  }) {
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);
    sound.play(
      ChessSoundType.correct,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );

    final int quality;
    if (state.flashMistakes == 0 && state.flashHintStep == 0) {
      quality = 5;
    } else if (state.flashMistakes == 0) {
      quality = 4;
    } else if (state.flashMistakes == 1) {
      quality = 3;
    } else if (state.flashMistakes == 2) {
      quality = 2;
    } else {
      quality = 1;
    }

    final existing = state.sm2Cards[card.id] ?? FlashCardProgress(lineId: card.id);
    final updated = applySm2Review(existing, quality, DateTime.now());
    final nextCards = Map<String, FlashCardProgress>.from(state.sm2Cards)
      ..[card.id] = updated;

    _saveSm2Cards(nextCards);
    ref
        .read(userStatsProvider.notifier)
        .recordFlashReview(success: quality >= 3);

    state = state.copyWith(
      flashPos: finalPos,
      flashCursor: cursor,
      flashStatus: FlashStatus.completed,
      flashHintStep: 0,
      flashLastMove: lastMove,
      sm2Cards: nextCards,
      lastSm2IntervalDays: updated.intervalDays,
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
