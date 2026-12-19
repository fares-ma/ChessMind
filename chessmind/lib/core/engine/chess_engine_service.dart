import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_edition.dart';
import '../native/chessmind_rust_bridge.dart';
import '../network/chessmind_api_client.dart';
import '../platform/platform_compat.dart';
import '../storage/app_storage.dart';
import 'nnue_asset_loader.dart';
import 'stockfish_bridge.dart';

class EngineEvaluation {
  const EngineEvaluation({
    this.centipawns,
    this.mateIn,
    this.bestMoveUci,
    this.pv = const [],
    this.depth = 0,
  });

  /// Score from White's perspective (+ favors White, - favors Black).
  final int? centipawns;

  /// Mate distance from White's perspective (+ White mates, - Black mates).
  final int? mateIn;
  final String? bestMoveUci;
  final List<String> pv;
  final int depth;

  /// Score converted to a clamped centipawn equivalent for win probability math.
  int effectiveCentipawns() {
    if (mateIn != null) {
      if (mateIn == 0) return centipawns ?? 0;
      return mateIn! > 0 ? 10000 - (mateIn!.abs() * 10) : -10000 + (mateIn!.abs() * 10);
    }
    return centipawns ?? 0;
  }

  double whiteWinProbability() {
    final cp = effectiveCentipawns().clamp(-1500, 1500);
    return 1.0 / (1.0 + math.exp(-0.00368208 * cp));
  }
}

class EnginePvLine {
  const EnginePvLine({
    required this.rank,
    this.centipawns,
    this.mateIn,
    required this.pv,
    this.depth = 0,
  });

  final int rank;

  /// Score from White's perspective (+ favors White, - favors Black).
  final int? centipawns;

  /// Mate distance from White's perspective (+ White mates, - Black mates).
  final int? mateIn;
  final List<String> pv;
  final int depth;

  /// Score converted to a clamped centipawn equivalent for comparison.
  int effectiveCentipawns() {
    if (mateIn != null) {
      if (mateIn == 0) return centipawns ?? 0;
      return mateIn! > 0
          ? 10000 - (mateIn!.abs() * 10)
          : -10000 + (mateIn!.abs() * 10);
    }
    return centipawns ?? 0;
  }

  /// Human-readable signed pawn or mate score from White's perspective.
  String scoreLabel() {
    if (mateIn != null) {
      if (mateIn == 0) return '#';
      return mateIn! > 0 ? '+M$mateIn' : '-M${mateIn!.abs()}';
    }
    final pawns = (centipawns ?? 0) / 100.0;
    final formatted = pawns.abs().toStringAsFixed(1);
    if (formatted == '0.0') return '0.0';
    return pawns > 0 ? '+$formatted' : '-$formatted';
  }
}

class BotLevel {
  const BotLevel({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.descAr,
    required this.descEn,
    required this.elo,
    required this.stockfishSkill,
    required this.depth,
    required this.moveTimeMs,
    this.limitStrength = false,
  });

  final String id;
  final String nameAr;
  final String nameEn;
  final String descAr;
  final String descEn;
  final int elo;
  final int stockfishSkill;
  final int depth;
  final int moveTimeMs;
  final bool limitStrength;

  String name(bool isArabic) => isArabic ? nameAr : nameEn;
  String desc(bool isArabic) => isArabic ? descAr : descEn;
}

const kBotLevels = <BotLevel>[
  BotLevel(
    id: 'bot_600',
    nameAr: 'نادر المبتدئ',
    nameEn: 'Nader (Novice)',
    descAr: 'يلعب نقلات بسيطة ويقع في أخطاء شائعة',
    descEn: 'Friendly beginner who makes occasional tactical slips',
    elo: 600,
    stockfishSkill: 0,
    depth: 2,
    moveTimeMs: 120,
  ),
  BotLevel(
    id: 'bot_850',
    nameAr: 'سارة المتدربة',
    nameEn: 'Sara (Casual)',
    descAr: 'تلتقط القطع المعلقة لكنها تخطئ في التكتيك المركب',
    descEn: 'Spots basic captures but misses deeper combinations',
    elo: 850,
    stockfishSkill: 2,
    depth: 3,
    moveTimeMs: 160,
  ),
  BotLevel(
    id: 'bot_1100',
    nameAr: 'كريم النادي',
    nameEn: 'Karim (Club)',
    descAr: 'لعب متوازن في الافتتاح وتكتيكات متوسطة',
    descEn: 'Solid opening fundamentals and medium tactics',
    elo: 1100,
    stockfishSkill: 5,
    depth: 5,
    moveTimeMs: 220,
  ),
  BotLevel(
    id: 'bot_1350',
    nameAr: 'ليلى التكتيكية',
    nameEn: 'Layla (Tactician)',
    descAr: 'تبحث عن الشوكات والتثبيتات باستمرار',
    descEn: 'Sharp tactical eye for forks, pins, and skewers',
    elo: 1350,
    stockfishSkill: 8,
    depth: 7,
    moveTimeMs: 300,
    limitStrength: true,
  ),
  BotLevel(
    id: 'bot_1600',
    nameAr: 'طارق الاستراتيجي',
    nameEn: 'Tarek (Strategist)',
    descAr: 'تخطيط قوي في وسط الدور وضغط متواصل',
    descEn: 'Strong middlegame planning and positional pressure',
    elo: 1600,
    stockfishSkill: 11,
    depth: 9,
    moveTimeMs: 420,
    limitStrength: true,
  ),
  BotLevel(
    id: 'bot_1900',
    nameAr: 'ياسمين الأستاذة',
    nameEn: 'Yasmin (Master)',
    descAr: 'تحدٍ عالٍ مع دقة ممتازة في النهايات',
    descEn: 'Tough master-level play and crisp endgame technique',
    elo: 1900,
    stockfishSkill: 14,
    depth: 11,
    moveTimeMs: 600,
    limitStrength: true,
  ),
  BotLevel(
    id: 'bot_2200',
    nameAr: 'الأستاذ الكبير (GM)',
    nameEn: 'Grandmaster',
    descAr: 'حسابات عميقة ودفاع صلب جداً',
    descEn: 'Deep calculation and formidable defensive resilience',
    elo: 2200,
    stockfishSkill: 20,
    depth: 13,
    moveTimeMs: 850,
    limitStrength: true,
  ),
  BotLevel(
    id: 'bot_max',
    nameAr: 'Stockfish الكامل',
    nameEn: 'Stockfish Max',
    descAr: 'أقصى قوة تحليلية للمحرك',
    descEn: 'Unrestricted Stockfish 19 NNUE strength',
    elo: 2850,
    stockfishSkill: 20,
    depth: 15,
    moveTimeMs: 1100,
  ),
];

enum EnginePriority { high, normal, background }

class _EngineQueueItem {
  _EngineQueueItem({
    required this.priority,
    required this.seq,
    required this.run,
  });

  final EnginePriority priority;
  final int seq;
  final Future<void> Function() run;
}

/// Serialized engine scheduler that guarantees [EnginePriority.high] tasks
/// (foreground bot replies and user hints) run ahead of [EnginePriority.background]
/// tasks (auto game analysis / blunder extraction).
@visibleForTesting
class EnginePriorityQueue {
  final List<_EngineQueueItem> _pending = <_EngineQueueItem>[];
  bool _running = false;
  int _seqCounter = 0;
  Completer<void>? _idleCompleter;

  int get pendingCount => _pending.length;

  Future<void> get idle => _running
      ? (_idleCompleter ??= Completer<void>()).future
      : Future<void>.value();

  Future<T> enqueue<T>(
    Future<T> Function() task, {
    EnginePriority priority = EnginePriority.normal,
  }) {
    final completer = Completer<T>();
    _pending.add(
      _EngineQueueItem(
        priority: priority,
        seq: _seqCounter++,
        run: () async {
          try {
            completer.complete(await task());
          } catch (e, st) {
            completer.completeError(e, st);
          }
        },
      ),
    );
    _pending.sort((a, b) {
      final pCmp = a.priority.index.compareTo(b.priority.index);
      if (pCmp != 0) return pCmp;
      return a.seq.compareTo(b.seq);
    });
    if (!_running) {
      _drain();
    }
    return completer.future;
  }

  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    try {
      while (_pending.isNotEmpty) {
        final next = _pending.removeAt(0);
        await next.run();
      }
    } finally {
      _running = false;
      final c = _idleCompleter;
      _idleCompleter = null;
      if (c != null && !c.isCompleted) {
        c.complete();
      }
    }
  }
}

abstract class ChessEngineService {
  String get engineDisplayName;
  bool get isNativeStockfish;

  void warmUp() {}

  Future<void> initialize();

  Future<void> reload() async {}

  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  });

  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int multiPv = 3,
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  });

  Future<String?> chooseBotMove(
    String fen,
    BotLevel bot, {
    bool isChess960 = false,
  });

  Future<void> dispose();
}

extension ChessEnginePriorityExt on ChessEngineService {
  Future<EngineEvaluation> evaluateWithPriority(
    String fen, {
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
    EnginePriority priority = EnginePriority.normal,
  }) {
    final self = this;
    if (self is StockfishEngineService) {
      return self.evaluatePrioritized(
        fen,
        depth: depth,
        moveTimeMs: moveTimeMs,
        isChess960: isChess960,
        priority: priority,
      );
    }
    if (self is HybridChessEngineService) {
      return self.evaluatePrioritized(
        fen,
        depth: depth,
        moveTimeMs: moveTimeMs,
        isChess960: isChess960,
        priority: priority,
      );
    }
    return evaluate(
      fen,
      depth: depth,
      moveTimeMs: moveTimeMs,
      isChess960: isChess960,
    );
  }

  Future<List<EnginePvLine>> evaluateMultiPvWithPriority(
    String fen, {
    int multiPv = 3,
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
    EnginePriority priority = EnginePriority.normal,
  }) {
    final self = this;
    if (self is StockfishEngineService) {
      return self.evaluateMultiPvPrioritized(
        fen,
        multiPv: multiPv,
        depth: depth,
        moveTimeMs: moveTimeMs,
        isChess960: isChess960,
        priority: priority,
      );
    }
    if (self is HybridChessEngineService) {
      return self.evaluateMultiPvPrioritized(
        fen,
        multiPv: multiPv,
        depth: depth,
        moveTimeMs: moveTimeMs,
        isChess960: isChess960,
        priority: priority,
      );
    }
    return evaluateMultiPv(
      fen,
      multiPv: multiPv,
      depth: depth,
      moveTimeMs: moveTimeMs,
      isChess960: isChess960,
    );
  }
}

void _putLru<T>(
  LinkedHashMap<String, T> cache,
  String key,
  T value, {
  int maxEntries = 512,
}) {
  cache.remove(key);
  cache[key] = value;
  if (cache.length > maxEntries) {
    cache.remove(cache.keys.first);
  }
}

/// Samples a human-like move from top Multi-PV lines using Elo-calibrated Boltzmann Softmax.
String? _selectHumanBoltzmannMove(
  List<EnginePvLine> lines,
  Side sideToMove,
  BotLevel bot,
) {
  final candidates = <({String uci, int sideCp})>[];
  for (final line in lines) {
    if (line.pv.isEmpty) continue;
    final whiteCp = line.effectiveCentipawns();
    final sideCp = sideToMove == Side.white ? whiteCp : -whiteCp;
    candidates.add((uci: line.pv.first, sideCp: sideCp));
  }
  if (candidates.isEmpty) return null;

  var bestSideCp = candidates.first.sideCp;
  for (final c in candidates) {
    if (c.sideCp > bestSideCp) {
      bestSideCp = c.sideCp;
    }
  }

  final filtered = candidates.where((c) {
    if (bot.elo >= 1100 && (bestSideCp - c.sideCp) > 350) {
      return false;
    }
    return true;
  }).toList(growable: false);

  if (filtered.isEmpty) return candidates.first.uci;
  if (filtered.length == 1) return filtered.first.uci;

  final temperature = math.max(18.0, (2050 - bot.elo) * 0.11);
  final weights = <double>[];
  var totalWeight = 0.0;
  for (final c in filtered) {
    final delta = (bestSideCp - c.sideCp).toDouble();
    final w = math.exp((-delta / temperature).clamp(-50.0, 0.0));
    weights.add(w);
    totalWeight += w;
  }

  if (totalWeight <= 0) {
    return filtered.first.uci;
  }

  var r = math.Random().nextDouble() * totalWeight;
  for (var i = 0; i < filtered.length; i++) {
    r -= weights[i];
    if (r <= 0) {
      return filtered[i].uci;
    }
  }
  return filtered.last.uci;
}

/// Pure Dart Alpha-Beta + Transposition Table + Iterative Deepening + Killers
/// + MVV-LVA + Quiescence engine (32-bit safe for Native, JS & Wasm).
class LocalDartEngineService implements ChessEngineService {
  static const int _maxCacheEntries = 512;
  static const int _ttSize = 32768; // 2^15
  static const int _ttMask = _ttSize - 1;
  static const int _ttExact = 0;
  static const int _ttLower = 1;
  static const int _ttUpper = 2;
  static const int _maxKillerPlies = 16;

  final LinkedHashMap<String, EngineEvaluation> _evalCache =
      LinkedHashMap<String, EngineEvaluation>();
  final LinkedHashMap<String, List<EnginePvLine>> _multiPvCache =
      LinkedHashMap<String, List<EnginePvLine>>();

  @visibleForTesting
  int get cacheSize => _evalCache.length;

  @visibleForTesting
  int get multiPvCacheSize => _multiPvCache.length;

  @override
  String get engineDisplayName => 'Dart Engine';

  @override
  bool get isNativeStockfish => false;

  @override
  void warmUp() {}

  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 3,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async {
    final key = '$fen|d$depth|t${moveTimeMs ?? 0}|960=$isChess960';
    final cached = _evalCache.remove(key);
    if (cached != null) {
      _evalCache[key] = cached;
      return cached;
    }
    final cappedDepth = depth.clamp(1, 6);
    final result = kIsWeb
        ? _searchBest(
            fen,
            cappedDepth,
            randomFactor: 0,
            moveTimeMs: moveTimeMs,
            isChess960: isChess960,
          )
        : await runCompute(
            () => _searchBest(
              fen,
              cappedDepth,
              randomFactor: 0,
              moveTimeMs: moveTimeMs,
              isChess960: isChess960,
            ),
          );
    _putLru(_evalCache, key, result, maxEntries: _maxCacheEntries);
    return result;
  }

  @override
  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int multiPv = 3,
    int depth = 3,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async {
    final clampedMultiPv = multiPv.clamp(1, 5);
    final key = '$fen|mpv$clampedMultiPv|d$depth|t${moveTimeMs ?? 0}|960=$isChess960';
    final cached = _multiPvCache.remove(key);
    if (cached != null) {
      _multiPvCache[key] = cached;
      return cached;
    }
    final cappedDepth = depth.clamp(1, 6);
    final result = kIsWeb
        ? _searchMultiPv(
            fen,
            cappedDepth,
            clampedMultiPv,
            moveTimeMs: moveTimeMs,
            isChess960: isChess960,
          )
        : await runCompute(
            () => _searchMultiPv(
              fen,
              cappedDepth,
              clampedMultiPv,
              moveTimeMs: moveTimeMs,
              isChess960: isChess960,
            ),
          );
    _putLru(_multiPvCache, key, result, maxEntries: _maxCacheEntries);
    return result;
  }

  @override
  Future<String?> chooseBotMove(
    String fen,
    BotLevel bot, {
    bool isChess960 = false,
  }) async {
    final searchDepth = (bot.elo >= 1600) ? 4 : (bot.elo >= 1000 ? 3 : 2);
    if (bot.elo < 2000) {
      final lines = await evaluateMultiPv(
        fen,
        multiPv: 4,
        depth: searchDepth,
        moveTimeMs: bot.moveTimeMs.clamp(25, 90),
        isChess960: isChess960,
      );
      if (lines.isEmpty) return null;
      final Position pos = Chess.fromSetup(Setup.parseFen(fen));
      return _selectHumanBoltzmannMove(lines, pos.turn, bot);
    }
    final eval = await evaluate(
      fen,
      depth: searchDepth,
      moveTimeMs: bot.moveTimeMs.clamp(40, 120),
      isChess960: isChess960,
    );
    return eval.bestMoveUci;
  }

  @override
  Future<void> reload() async {}

  @override
  Future<void> dispose() async {
    _evalCache.clear();
    _multiPvCache.clear();
  }

  /// Fast 32-bit FNV-1a hash on fen4 (strictly 32-bit safe for JS/Wasm).
  static int _hashFen4(String fen) {
    final parts = fen.split(' ');
    final limit = parts.length >= 4
        ? parts[0].length + parts[1].length + parts[2].length + parts[3].length + 3
        : fen.length;
    final end = limit < fen.length ? limit : fen.length;
    var h = 0x811c9dc5;
    for (var i = 0; i < end; i++) {
      h = (h ^ fen.codeUnitAt(i)) & 0xffffffff;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h;
  }

  static List<EnginePvLine> _searchMultiPv(
    String fen,
    int depth,
    int multiPv, {
    int? moveTimeMs,
    bool isChess960 = false,
  }) {
    final Position pos = Chess.fromSetup(Setup.parseFen(fen));
    if (pos.isGameOver) {
      return const [];
    }

    final moves = _orderedMoves(pos);
    if (moves.isEmpty) {
      return const [];
    }

    final ctx = _LocalSearchContext(
      deadlineMs: moveTimeMs != null && moveTimeMs > 0 ? moveTimeMs : null,
    );
    final whiteTurn = pos.turn == Side.white;
    var completedDepth = 0;
    var lastScored = <({Move move, int sideScore})>[];
    var ordering = List<Move>.of(moves);

    for (var d = 1; d <= depth; d++) {
      ctx.allowAbort = d > 3;
      if (d > 3 && ctx.isTimeUp()) break;
      final iterScored = <({Move move, int sideScore})>[];
      var aborted = false;
      for (final move in ordering) {
        final next = pos.playUnchecked(move);
        final sideScore = -_negamax(next, d - 1, -100000, 100000, 1, ctx);
        if (d > 3 && ctx.aborted) {
          aborted = true;
          break;
        }
        iterScored.add((move: move, sideScore: sideScore));
      }
      if (aborted) break;
      iterScored.sort((a, b) => b.sideScore.compareTo(a.sideScore));
      lastScored = iterScored;
      ordering = iterScored.map((e) => e.move).toList(growable: false);
      completedDepth = d;
    }

    if (lastScored.isEmpty) return const [];
    final count = math.min(multiPv, lastScored.length);
    final lines = <EnginePvLine>[];
    for (var i = 0; i < count; i++) {
      final entry = lastScored[i];
      final whiteScore = whiteTurn ? entry.sideScore : -entry.sideScore;
      int? mateIn;
      int? cp = whiteScore;
      if (whiteScore.abs() > 25000) {
        final plies = (30000 - whiteScore.abs()).clamp(1, 99);
        final fullMoves = (plies + 1) ~/ 2;
        mateIn = whiteScore > 0 ? fullMoves : -fullMoves;
        cp = null;
      }
      final normMove = entry.move is NormalMove
          ? pos.normalizeMove(entry.move as NormalMove)
          : entry.move;
      final outUci = canonicalEngineUci(
        pos,
        normMove,
        isChess960: isChess960,
      );
      lines.add(
        EnginePvLine(
          rank: i + 1,
          centipawns: cp,
          mateIn: mateIn,
          pv: [outUci],
          depth: completedDepth,
        ),
      );
    }
    return List<EnginePvLine>.unmodifiable(lines);
  }

  static EngineEvaluation _searchBest(
    String fen,
    int depth, {
    required int randomFactor,
    int? moveTimeMs,
    bool isChess960 = false,
  }) {
    final pos = Chess.fromSetup(Setup.parseFen(fen));
    if (pos.isGameOver) {
      if (pos.isCheckmate) {
        return EngineEvaluation(
          centipawns: pos.turn == Side.black ? 10000 : -10000,
          mateIn: null,
          depth: depth,
        );
      }
      return EngineEvaluation(centipawns: 0, depth: depth);
    }

    final baseMoves = _orderedMoves(pos);
    if (baseMoves.isEmpty) {
      return EngineEvaluation(centipawns: 0, depth: depth);
    }

    final ctx = _LocalSearchContext(
      deadlineMs: moveTimeMs != null && moveTimeMs > 0 ? moveTimeMs : null,
    );
    final rng = math.Random();
    final whiteTurn = pos.turn == Side.white;
    var bestMove = baseMoves.first;
    var bestSideScore = -100000;
    var completedDepth = 0;
    var ordering = List<Move>.of(baseMoves);

    for (var d = 1; d <= depth; d++) {
      ctx.allowAbort = d > 3;
      if (d > 3 && ctx.isTimeUp()) break;
      var alpha = -100000;
      const beta = 100000;
      var iterBestScore = -100000;
      var iterBestMove = ordering.first;
      final iterScored = <({Move move, int score})>[];
      var aborted = false;

      for (final move in ordering) {
        final next = pos.playUnchecked(move);
        final score = -_negamax(next, d - 1, -beta, -alpha, 1, ctx);
        if (d > 3 && ctx.aborted) {
          aborted = true;
          break;
        }
        final jitter = randomFactor > 0
            ? rng.nextInt(randomFactor) - (randomFactor ~/ 2)
            : 0;
        final adjusted = score + jitter;
        iterScored.add((move: move, score: adjusted));
        if (adjusted > iterBestScore) {
          iterBestScore = adjusted;
          iterBestMove = move;
        }
        if (score > alpha) {
          alpha = score;
        }
      }
      if (aborted) break;
      iterScored.sort((a, b) => b.score.compareTo(a.score));
      bestMove = iterBestMove;
      bestSideScore = iterBestScore;
      ordering = iterScored.map((e) => e.move).toList(growable: false);
      completedDepth = d;
    }

    final bestWhiteCp = whiteTurn ? bestSideScore : -bestSideScore;
    int? mateIn;
    int? cp = bestWhiteCp;
    if (bestWhiteCp.abs() > 25000) {
      final plies = (30000 - bestWhiteCp.abs()).clamp(1, 99);
      final fullMoves = (plies + 1) ~/ 2;
      mateIn = bestWhiteCp > 0 ? fullMoves : -fullMoves;
      cp = null;
    }

    final normBest = bestMove is NormalMove
        ? pos.normalizeMove(bestMove)
        : bestMove;
    final outUci = canonicalEngineUci(
      pos,
      normBest,
      isChess960: isChess960,
    );
    return EngineEvaluation(
      centipawns: cp,
      mateIn: mateIn,
      bestMoveUci: outUci,
      pv: [outUci],
      depth: completedDepth,
    );
  }

  static int _negamax(
    Position pos,
    int depth,
    int alpha,
    int beta,
    int ply,
    _LocalSearchContext ctx,
  ) {
    if (ctx.tick()) return 0;
    if (pos.isCheckmate) {
      return -30000 + ply;
    }
    if (pos.isGameOver) {
      return 0;
    }
    if (depth <= 0) {
      return _quiescence(pos, alpha, beta, 0, ctx);
    }

    final origAlpha = alpha;
    final hash = _hashFen4(pos.fen);
    final slot = hash & _ttMask;
    final ttHit = ctx.ttHash[slot] == hash;
    final ttBestUci = ttHit ? ctx.ttMove[slot] : null;
    if (ttHit && ctx.ttDepth[slot] >= depth) {
      final ttScore = ctx.ttScore[slot];
      final flag = ctx.ttFlag[slot];
      if (flag == _ttExact) {
        return ttScore;
      } else if (flag == _ttLower) {
        if (ttScore > alpha) alpha = ttScore;
      } else if (flag == _ttUpper) {
        if (ttScore < beta) beta = ttScore;
      }
      if (alpha >= beta) return ttScore;
    }

    final killers = ply < _maxKillerPlies ? ctx.killers[ply] : null;
    final moves = _orderedMoves(
      pos,
      ttBestUci: ttBestUci,
      killer1: killers?[0],
      killer2: killers?[1],
    );
    var best = -100000;
    String? bestUci;
    for (final move in moves) {
      final next = pos.playUnchecked(move);
      final score = -_negamax(next, depth - 1, -beta, -alpha, ply + 1, ctx);
      if (ctx.aborted) return 0;
      if (score > best) {
        best = score;
        bestUci = move.uci;
      }
      if (best > alpha) alpha = best;
      if (alpha >= beta) {
        if (ply < _maxKillerPlies && move is NormalMove) {
          final isCapture = pos.board.pieceAt(move.to) != null;
          if (!isCapture) {
            final row = ctx.killers[ply];
            if (row[0] != move.uci) {
              row[1] = row[0];
              row[0] = move.uci;
            }
          }
        }
        break;
      }
    }

    ctx.ttHash[slot] = hash;
    ctx.ttDepth[slot] = depth;
    ctx.ttScore[slot] = best;
    ctx.ttMove[slot] = bestUci;
    ctx.ttFlag[slot] = best <= origAlpha
        ? _ttUpper
        : (best >= beta ? _ttLower : _ttExact);
    return best;
  }

  static int _quiescence(
    Position pos,
    int alpha,
    int beta,
    int qDepth,
    _LocalSearchContext ctx,
  ) {
    if (ctx.tick()) return 0;
    if (pos.isCheckmate) {
      return -30000 + 50 + qDepth;
    }
    if (pos.isGameOver) {
      return 0;
    }
    final inCheck = pos.isCheck;
    final standPat = inCheck ? -100000 : _staticEvaluateSide(pos);
    if (!inCheck && standPat >= beta) return standPat;
    var best = standPat;
    if (!inCheck && best > alpha) alpha = best;
    if (qDepth >= 2) return inCheck ? _staticEvaluateSide(pos) : best;

    final moves = _orderedMoves(pos, capturesOnly: !inCheck);
    for (final move in moves) {
      final next = pos.playUnchecked(move);
      final score = -_quiescence(next, -beta, -alpha, qDepth + 1, ctx);
      if (ctx.aborted) return 0;
      if (score >= beta) return score;
      if (score > best) best = score;
      if (score > alpha) alpha = score;
    }
    return best;
  }

  static List<Move> _orderedMoves(
    Position pos, {
    bool capturesOnly = false,
    String? ttBestUci,
    String? killer1,
    String? killer2,
  }) {
    final scored = <({Move move, int priority})>[];
    for (final entry in pos.legalMoves.entries) {
      final from = entry.key;
      final attacker = pos.board.roleAt(from);
      for (final to in entry.value.squares) {
        final victimPiece = pos.board.pieceAt(to);
        final victim = (victimPiece != null && victimPiece.color != pos.turn)
            ? victimPiece.role
            : null;
        if (capturesOnly && victim == null) continue;
        var priority = 0;
        if (victim != null) {
          priority += 1000 + _roleValue(victim) * 10 - _roleValue(attacker ?? Role.pawn);
        }
        final isPawnPromo =
            attacker == Role.pawn && (to.rank == Rank.eighth || to.rank == Rank.first);
        if (isPawnPromo) {
          final qMove = NormalMove(from: from, to: to, promotion: Role.queen);
          final qUci = qMove.uci;
          final bonus = qUci == ttBestUci
              ? 10000
              : (qUci == killer1 ? 900 : (qUci == killer2 ? 800 : 0));
          scored.add((move: qMove, priority: priority + 900 + bonus));
          if (!capturesOnly) {
            final nMove = NormalMove(from: from, to: to, promotion: Role.knight);
            final nUci = nMove.uci;
            final nBonus = nUci == ttBestUci ? 10000 : 0;
            scored.add((move: nMove, priority: priority + 300 + nBonus));
          }
        } else {
          final nMove = NormalMove(from: from, to: to);
          final uci = nMove.uci;
          if (uci == ttBestUci) {
            priority += 10000;
          } else if (victim == null) {
            if (uci == killer1) {
              priority += 900;
            } else if (uci == killer2) {
              priority += 800;
            }
          }
          scored.add((move: nMove, priority: priority));
        }
      }
    }
    scored.sort((a, b) => b.priority.compareTo(a.priority));
    return scored.map((e) => e.move).toList(growable: false);
  }

  static int _staticEvaluateSide(Position pos) {
    var whiteScore = 0;
    for (final entry in pos.board.pieces) {
      final sq = entry.$1;
      final piece = entry.$2;
      final val = _roleValue(piece.role) + _pstBonus(piece, sq);
      if (piece.color == Side.white) {
        whiteScore += val;
      } else {
        whiteScore -= val;
      }
    }
    return pos.turn == Side.white ? whiteScore : -whiteScore;
  }

  static int _roleValue(Role role) {
    switch (role) {
      case Role.pawn:
        return 100;
      case Role.knight:
        return 320;
      case Role.bishop:
        return 330;
      case Role.rook:
        return 500;
      case Role.queen:
        return 900;
      case Role.king:
        return 20000;
    }
  }

  static int _pstBonus(Piece piece, Square sq) {
    final rankIdx = piece.color == Side.white ? sq.rank.value : 7 - sq.rank.value;
    final fileIdx = sq.file.value;
    final centerDist = (3.5 - fileIdx).abs() + (3.5 - rankIdx).abs();
    switch (piece.role) {
      case Role.pawn:
        return rankIdx * 8 + ((fileIdx >= 2 && fileIdx <= 5) ? 10 : 0);
      case Role.knight:
        return ((7 - centerDist) * 7).round();
      case Role.bishop:
        return ((7 - centerDist) * 4).round();
      case Role.rook:
        return rankIdx == 6 ? 20 : (fileIdx == 3 || fileIdx == 4 ? 8 : 0);
      case Role.queen:
        return ((7 - centerDist) * 2).round();
      case Role.king:
        return rankIdx == 0 ? 15 : -10;
    }
  }
}

class _LocalSearchContext {
  _LocalSearchContext({required this.deadlineMs})
      : _stopwatch = deadlineMs != null ? (Stopwatch()..start()) : null;

  final int? deadlineMs;
  final Stopwatch? _stopwatch;
  int nodes = 0;
  bool allowAbort = true;
  bool aborted = false;

  final List<int> ttHash = List<int>.filled(LocalDartEngineService._ttSize, 0);
  final List<int> ttDepth = List<int>.filled(LocalDartEngineService._ttSize, -1);
  final List<int> ttScore = List<int>.filled(LocalDartEngineService._ttSize, 0);
  final List<int> ttFlag = List<int>.filled(LocalDartEngineService._ttSize, 0);
  final List<String?> ttMove =
      List<String?>.filled(LocalDartEngineService._ttSize, null);
  final List<List<String?>> killers = List<List<String?>>.generate(
    LocalDartEngineService._maxKillerPlies,
    (_) => List<String?>.filled(2, null),
  );

  bool isTimeUp() {
    final sw = _stopwatch;
    final limit = deadlineMs;
    if (sw == null || limit == null) return false;
    return sw.elapsedMilliseconds >= limit;
  }

  bool tick() {
    if (!allowAbort) {
      nodes++;
      return false;
    }
    if (aborted) return true;
    nodes++;
    if ((nodes & 255) == 0 && isTimeUp()) {
      aborted = true;
      return true;
    }
    return false;
  }
}

/// Native Stockfish 19 NNUE engine via `multistockfish` with automatic recovery
/// and automatic fallback to `LocalDartEngineService`.
class StockfishEngineService implements ChessEngineService {
  static const int _maxCacheEntries = 512;
  static const Duration _recoveryCooldown = Duration(seconds: 8);
  static const int _maxAutoRecoveries = 3;

  Stockfish? _stockfish;
  final LocalDartEngineService _fallback = LocalDartEngineService();
  final LinkedHashMap<String, EngineEvaluation> _evalCache =
      LinkedHashMap<String, EngineEvaluation>();
  final LinkedHashMap<String, List<EnginePvLine>> _multiPvCache =
      LinkedHashMap<String, List<EnginePvLine>>();
  Future<void>? _initFuture;
  bool _useFallback = false;
  bool _isFullBigNnue = false;
  DateTime? _nativeFailedAt;
  int _nativeFailureCount = 0;
  final EnginePriorityQueue _queue = EnginePriorityQueue();

  int? _lastSkillLevel;
  bool? _lastLimitStrength;
  int? _lastElo;
  int? _lastMultiPv;
  bool? _lastChess960;

  @visibleForTesting
  int get cacheSize => _evalCache.length;

  @visibleForTesting
  int get multiPvCacheSize => _multiPvCache.length;

  /// True when Stockfish 19 is actively running with the full Big NNUE network
  /// (`nn-1a298aa575a0.nnue`, ~3600+ Elo) rather than the Light fallback.
  bool get isFullBigNnue => _isFullBigNnue && isNativeStockfish;

  @override
  String get engineDisplayName {
    if (_useFallback) return _fallback.engineDisplayName;
    if (_isFullBigNnue || (_stockfish == null && AppEditionConfig.bundleBigNnue)) {
      return 'Stockfish 19 Full NNUE';
    }
    return 'Stockfish 19 NNUE (Light)';
  }

  @override
  bool get isNativeStockfish => !_useFallback && _stockfish != null;

  @override
  void warmUp() {
    initialize().ignore();
  }

  @override
  Future<void> initialize() {
    if (_useFallback &&
        !kIsWeb &&
        (isAndroidPlatform || isIosPlatform) &&
        _nativeFailureCount < _maxAutoRecoveries &&
        _nativeFailedAt != null &&
        DateTime.now().difference(_nativeFailedAt!) >= _recoveryCooldown) {
      _useFallback = false;
      _initFuture = null;
    }
    return _initFuture ??= _doInitialize();
  }

  @override
  Future<void> reload() async {
    try {
      await _queue.idle;
    } catch (_) {}
    await _markNativeFailedAndDispose();
    _useFallback = false;
    _nativeFailureCount = 0;
    _nativeFailedAt = null;
    _initFuture = null;
    _evalCache.clear();
    _multiPvCache.clear();
    await initialize();
  }

  Future<void> _markNativeFailedAndDispose() async {
    _useFallback = true;
    _isFullBigNnue = false;
    _nativeFailedAt = DateTime.now();
    _nativeFailureCount++;
    _lastSkillLevel = null;
    _lastLimitStrength = null;
    _lastElo = null;
    _lastMultiPv = null;
    _lastChess960 = null;
    final sf = _stockfish;
    _stockfish = null;
    if (sf != null) {
      try {
        await sf.dispose();
      } catch (_) {}
    }
  }

  Future<void> _doInitialize() async {
    if (kIsWeb || (!isAndroidPlatform && !isIosPlatform)) {
      _useFallback = true;
      return;
    }
    try {
      // Adaptive multi-core governor: uses 2 threads + 32 MB Hash on modern
      // 6+ core phones/tablets (leaving 4+ cores free for locked 60fps UI),
      // and stays on 1 thread + 24 MB Hash on smaller 2-4 core tablets.
      final sfThreads = processorCount >= 6 ? 2 : 1;
      final sfHashMb = processorCount >= 6 ? 32 : 24;

      // 1) Load Big NNUE when bundled OR previously downloaded on disk (including Lite add-on).
      Stockfish? sf;
      var bigLoaded = false;
      final nnuePath = await NnueAssetLoader.ensureBigNnuePath(
        fileName: Stockfish.latestNNUE,
      );
      if (nnuePath != null) {
        try {
          final bigSf = await Stockfish.create(
            flavor: StockfishFlavor.latestNoNNUE,
            nnuePath: nnuePath,
          );
          bigSf.stdin = 'setoption name Threads value $sfThreads';
          bigSf.stdin = 'setoption name Hash value $sfHashMb';
          bigSf.stdin = 'ucinewgame';
          final ready = await _sendAndWait(
            'isready',
            'readyok',
            timeout: const Duration(seconds: 6),
            target: bigSf,
          );
          if (ready) {
            sf = bigSf;
            bigLoaded = true;
          } else {
            try {
              await bigSf.dispose();
            } catch (_) {}
          }
        } catch (e) {
          debugPrint(
            'StockfishEngineService: Big NNUE failed ($e), falling back to Light NNUE',
          );
        }
      }

      // 2) Seamless fallback: Stockfish 19 Light NNUE (~3150 Elo) for low-RAM devices.
      if (sf == null) {
        final lightSf = await Stockfish.create(flavor: StockfishFlavor.light);
        lightSf.stdin = 'setoption name Threads value $sfThreads';
        lightSf.stdin = 'setoption name Hash value $sfHashMb';
        lightSf.stdin = 'ucinewgame';
        final ready = await _sendAndWait(
          'isready',
          'readyok',
          timeout: const Duration(seconds: 4),
          target: lightSf,
        );
        if (!ready) {
          try {
            await lightSf.dispose();
          } catch (_) {}
          await _markNativeFailedAndDispose();
          return;
        }
        sf = lightSf;
        bigLoaded = false;
      }

      _stockfish = sf;
      _isFullBigNnue = bigLoaded;
      _nativeFailureCount = 0;
      _nativeFailedAt = null;
    } catch (_) {
      await _markNativeFailedAndDispose();
    }
  }

  void _configureFullStrength(Stockfish sf) {
    if (_lastSkillLevel != 20) {
      sf.stdin = 'setoption name Skill Level value 20';
      _lastSkillLevel = 20;
    }
    if (_lastLimitStrength != false) {
      sf.stdin = 'setoption name UCI_LimitStrength value false';
      _lastLimitStrength = false;
    }
  }

  void _configureMultiPv(Stockfish sf, int multiPv) {
    if (_lastMultiPv != multiPv) {
      sf.stdin = 'setoption name MultiPV value $multiPv';
      _lastMultiPv = multiPv;
    }
  }

  Future<void> _configureChess960(Stockfish sf, bool isChess960) async {
    if (_lastChess960 != isChess960) {
      sf.stdin = 'setoption name UCI_Chess960 value $isChess960';
      sf.stdin = 'ucinewgame';
      _lastChess960 = isChess960;
      await _sendAndWait(
        'isready',
        'readyok',
        timeout: const Duration(seconds: 2),
        target: sf,
      );
    }
  }

  Future<T> _enqueue<T>(
    Future<T> Function() task, {
    EnginePriority priority = EnginePriority.normal,
  }) =>
      _queue.enqueue(task, priority: priority);

  Future<bool> _sendAndWait(
    String command,
    String prefix, {
    required Duration timeout,
    Stockfish? target,
  }) async {
    final sf = target ?? _stockfish;
    if (sf == null) return false;
    final completer = Completer<bool>();
    late StreamSubscription<String> sub;
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) {
        sub.cancel();
        completer.complete(false);
      }
    });
    sub = sf.stdout.listen(
      (line) {
        if (line.startsWith(prefix) && !completer.isCompleted) {
          timer.cancel();
          sub.cancel();
          completer.complete(true);
        }
      },
      onError: (_) {
        if (!completer.isCompleted) {
          timer.cancel();
          sub.cancel();
          completer.complete(false);
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          timer.cancel();
          completer.complete(false);
        }
      },
    );
    try {
      sf.stdin = command;
    } catch (_) {
      timer.cancel();
      await sub.cancel();
      if (!completer.isCompleted) completer.complete(false);
    }
    return completer.future;
  }

  /// Sends `stop` and synchronizes via `isready`/`readyok` so no stale
  /// `bestmove` leaks into the next queued search. Falls back if wedged.
  Future<void> _syncAfterStop(Stockfish sf) async {
    try {
      sf.stdin = 'stop';
    } catch (_) {
      await _markNativeFailedAndDispose();
      return;
    }
    final synced = await _sendAndWait(
      'isready',
      'readyok',
      timeout: const Duration(milliseconds: 1500),
      target: sf,
    );
    if (!synced) {
      await _markNativeFailedAndDispose();
    }
  }

  static EngineEvaluation? _terminalEval(Position pos) {
    if (!pos.isGameOver) return null;
    if (pos.isCheckmate) {
      return EngineEvaluation(
        centipawns: pos.turn == Side.black ? 10000 : -10000,
        mateIn: null,
        depth: 99,
      );
    }
    return const EngineEvaluation(centipawns: 0, depth: 99);
  }

  @override
  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 13,
    int? moveTimeMs,
    bool isChess960 = false,
  }) =>
      evaluatePrioritized(
        fen,
        depth: depth,
        moveTimeMs: moveTimeMs,
        isChess960: isChess960,
        priority: EnginePriority.normal,
      );

  Future<EngineEvaluation> evaluatePrioritized(
    String fen, {
    int depth = 13,
    int? moveTimeMs,
    bool isChess960 = false,
    EnginePriority priority = EnginePriority.normal,
  }) async {
    final Position pos = Chess.fromSetup(Setup.parseFen(fen));
    final terminal = _terminalEval(pos);
    if (terminal != null) return terminal;

    final key = '$fen|d$depth|t${moveTimeMs ?? 0}|960=$isChess960';
    final cached = _evalCache.remove(key);
    if (cached != null) {
      _evalCache[key] = cached;
      return cached;
    }

    await initialize();
    if (_useFallback || _stockfish == null) {
      final res = await _fallback.evaluate(
        fen,
        depth: depth,
        moveTimeMs: moveTimeMs,
        isChess960: isChess960,
      );
      if (res.depth > 0 || res.bestMoveUci != null || res.centipawns != null || res.mateIn != null) {
        _putLru(_evalCache, key, res, maxEntries: _maxCacheEntries);
      }
      return res;
    }
    final res = await _enqueue(() async {
      final cachedInner = _evalCache.remove(key);
      if (cachedInner != null) {
        _evalCache[key] = cachedInner;
        return cachedInner;
      }
      final sf = _stockfish;
      if (_useFallback || sf == null || sf.state.value != StockfishState.ready) {
        return _fallback.evaluate(
          fen,
          depth: depth,
          moveTimeMs: moveTimeMs,
          isChess960: isChess960,
        );
      }
      try {
        _configureFullStrength(sf);
        _configureMultiPv(sf, 1);
        await _configureChess960(sf, isChess960);
        sf.stdin = 'position fen $fen';
        final goCmd = moveTimeMs != null
            ? 'go depth $depth movetime $moveTimeMs'
            : 'go depth $depth';
        return await _runGo(
          sf,
          goCmd,
          sideToMove: pos.turn,
          timeoutMs: (moveTimeMs ?? 3500) + 3000,
        );
      } catch (_) {
        await _markNativeFailedAndDispose();
        return _fallback.evaluate(
          fen,
          depth: depth,
          moveTimeMs: moveTimeMs,
          isChess960: isChess960,
        );
      }
    }, priority: priority);
    if (res.depth > 0 || res.bestMoveUci != null || res.centipawns != null || res.mateIn != null) {
      _putLru(_evalCache, key, res, maxEntries: _maxCacheEntries);
    }
    return res;
  }

  @override
  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int multiPv = 3,
    int depth = 12,
    int? moveTimeMs,
    bool isChess960 = false,
  }) =>
      evaluateMultiPvPrioritized(
        fen,
        multiPv: multiPv,
        depth: depth,
        moveTimeMs: moveTimeMs,
        isChess960: isChess960,
        priority: EnginePriority.normal,
      );

  Future<List<EnginePvLine>> evaluateMultiPvPrioritized(
    String fen, {
    int multiPv = 3,
    int depth = 12,
    int? moveTimeMs,
    bool isChess960 = false,
    EnginePriority priority = EnginePriority.normal,
  }) async {
    final Position pos = Chess.fromSetup(Setup.parseFen(fen));
    if (pos.isGameOver) {
      return const [];
    }

    final clampedMultiPv = multiPv.clamp(1, 5);
    final key = '$fen|mpv$clampedMultiPv|d$depth|t${moveTimeMs ?? 0}|960=$isChess960';
    final cached = _multiPvCache.remove(key);
    if (cached != null) {
      _multiPvCache[key] = cached;
      return cached;
    }

    await initialize();
    if (_useFallback || _stockfish == null) {
      final res = await _fallback.evaluateMultiPv(
        fen,
        multiPv: clampedMultiPv,
        depth: depth,
        moveTimeMs: moveTimeMs,
        isChess960: isChess960,
      );
      if (res.isNotEmpty) {
        _putLru(_multiPvCache, key, res, maxEntries: _maxCacheEntries);
      }
      return res;
    }
    final res = await _enqueue(() async {
      final cachedInner = _multiPvCache.remove(key);
      if (cachedInner != null) {
        _multiPvCache[key] = cachedInner;
        return cachedInner;
      }
      final sf = _stockfish;
      if (_useFallback || sf == null || sf.state.value != StockfishState.ready) {
        return _fallback.evaluateMultiPv(
          fen,
          multiPv: clampedMultiPv,
          depth: depth,
          moveTimeMs: moveTimeMs,
          isChess960: isChess960,
        );
      }
      try {
        _configureFullStrength(sf);
        _configureMultiPv(sf, clampedMultiPv);
        await _configureChess960(sf, isChess960);
        sf.stdin = 'position fen $fen';
        final goCmd = moveTimeMs != null
            ? 'go depth $depth movetime $moveTimeMs'
            : 'go depth $depth';
        return await _runGoMultiPv(
          sf,
          goCmd,
          sideToMove: pos.turn,
          multiPv: clampedMultiPv,
          timeoutMs: (moveTimeMs ?? 3500) + 3000,
        );
      } catch (_) {
        await _markNativeFailedAndDispose();
        return _fallback.evaluateMultiPv(
          fen,
          multiPv: clampedMultiPv,
          depth: depth,
          moveTimeMs: moveTimeMs,
          isChess960: isChess960,
        );
      }
    }, priority: priority);
    if (res.isNotEmpty) {
      _putLru(_multiPvCache, key, res, maxEntries: _maxCacheEntries);
    }
    return res;
  }

  @override
  Future<String?> chooseBotMove(
    String fen,
    BotLevel bot, {
    bool isChess960 = false,
  }) async {
    final Position pos = Chess.fromSetup(Setup.parseFen(fen));
    if (pos.isGameOver) return null;

    await initialize();
    if (_useFallback || _stockfish == null) {
      return _fallback.chooseBotMove(fen, bot, isChess960: isChess960);
    }
    if (bot.elo < 1320) {
      final lines = await evaluateMultiPvPrioritized(
        fen,
        multiPv: 5,
        depth: bot.depth.clamp(2, 6),
        moveTimeMs: bot.moveTimeMs,
        isChess960: isChess960,
        priority: EnginePriority.high,
      );
      if (lines.isEmpty) {
        return _fallback.chooseBotMove(fen, bot, isChess960: isChess960);
      }
      return _selectHumanBoltzmannMove(lines, pos.turn, bot);
    }
    return _enqueue(() async {
      final sf = _stockfish;
      if (_useFallback || sf == null || sf.state.value != StockfishState.ready) {
        return _fallback.chooseBotMove(fen, bot, isChess960: isChess960);
      }
      try {
        final useLimit = bot.limitStrength && bot.elo < 2850;
        final targetSkill = useLimit ? 20 : bot.stockfishSkill;
        if (_lastSkillLevel != targetSkill) {
          sf.stdin = 'setoption name Skill Level value $targetSkill';
          _lastSkillLevel = targetSkill;
        }
        if (_lastLimitStrength != useLimit) {
          sf.stdin = 'setoption name UCI_LimitStrength value $useLimit';
          _lastLimitStrength = useLimit;
        }
        if (useLimit) {
          final targetElo = bot.elo.clamp(1320, 2850);
          if (_lastElo != targetElo) {
            sf.stdin = 'setoption name UCI_Elo value $targetElo';
            _lastElo = targetElo;
          }
        }
        _configureMultiPv(sf, 1);
        await _configureChess960(sf, isChess960);
        sf.stdin = 'position fen $fen';
        final goCmd = 'go depth ${bot.depth} movetime ${bot.moveTimeMs}';
        final res = await _runGo(
          sf,
          goCmd,
          sideToMove: pos.turn,
          timeoutMs: bot.moveTimeMs + 3000,
        );
        return res.bestMoveUci;
      } catch (_) {
        await _markNativeFailedAndDispose();
        return _fallback.chooseBotMove(fen, bot, isChess960: isChess960);
      }
    }, priority: EnginePriority.high);
  }

  Future<List<EnginePvLine>> _runGoMultiPv(
    Stockfish sf,
    String goCmd, {
    required Side sideToMove,
    required int multiPv,
    required int timeoutMs,
  }) async {
    final completer = Completer<List<EnginePvLine>>();
    final byDepth = <int, Map<int, EnginePvLine>>{};
    final exactFlags = <int, Set<int>>{};

    List<EnginePvLine> buildResult({String? bestMoveFallback}) {
      if (byDepth.isEmpty) {
        if (bestMoveFallback != null) {
          return List<EnginePvLine>.unmodifiable([
            EnginePvLine(
              rank: 1,
              centipawns: 0,
              pv: [bestMoveFallback],
              depth: 0,
            ),
          ]);
        }
        return const [];
      }

      final depthsDesc = byDepth.keys.toList()..sort((a, b) => b.compareTo(a));
      var chosenDepth = depthsDesc.first;
      for (final d in depthsDesc) {
        if (byDepth[d]!.length >= multiPv) {
          chosenDepth = d;
          break;
        }
      }
      if (byDepth[chosenDepth]!.length < multiPv) {
        for (final d in depthsDesc) {
          if (byDepth[d]!.length > byDepth[chosenDepth]!.length) {
            chosenDepth = d;
          }
        }
      }

      final entries = byDepth[chosenDepth]!.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      final result = <EnginePvLine>[];
      final limit = math.min(multiPv, entries.length);
      for (var i = 0; i < limit; i++) {
        final line = entries[i].value;
        result.add(
          EnginePvLine(
            rank: i + 1,
            centipawns: line.centipawns,
            mateIn: line.mateIn,
            pv: line.pv,
            depth: line.depth,
          ),
        );
      }
      return List<EnginePvLine>.unmodifiable(result);
    }

    late StreamSubscription<String> sub;
    var timedOut = false;
    var streamFailed = false;
    final timer = Timer(Duration(milliseconds: timeoutMs), () {
      if (!completer.isCompleted) {
        timedOut = true;
        sub.cancel();
        completer.complete(buildResult());
      }
    });

    sub = sf.stdout.listen(
      (line) {
        if (line.startsWith('info ') && line.contains(' score ')) {
          final parsed = _parseMultiPvInfoLine(line, sideToMove);
          if (parsed != null) {
            final d = parsed.depth;
            final alreadyExact = exactFlags[d]?.contains(parsed.rank) ?? false;
            if (!parsed.isBound || !alreadyExact) {
              (byDepth[d] ??= <int, EnginePvLine>{})[parsed.rank] = parsed.line;
              if (!parsed.isBound) {
                (exactFlags[d] ??= <int>{}).add(parsed.rank);
              }
            }
          }
        } else if (line.startsWith('bestmove ')) {
          timer.cancel();
          sub.cancel();
          final parts = line.split(RegExp(r'\s+'));
          final moveToken = parts.length >= 2 ? parts[1] : null;
          final best =
              (moveToken != null && moveToken != '(none)') ? moveToken : null;
          if (!completer.isCompleted) {
            completer.complete(buildResult(bestMoveFallback: best));
          }
        }
      },
      onError: (_) {
        streamFailed = true;
        if (!completer.isCompleted) {
          timer.cancel();
          sub.cancel();
          completer.completeError(StateError('Stockfish stdout stream error'));
        }
      },
      onDone: () {
        streamFailed = true;
        if (!completer.isCompleted) {
          timer.cancel();
          completer.completeError(StateError('Stockfish stdout closed'));
        }
      },
    );

    try {
      sf.stdin = goCmd;
    } catch (e, st) {
      timer.cancel();
      await sub.cancel();
      if (!completer.isCompleted) completer.completeError(e, st);
    }

    final result = await completer.future;
    if (timedOut && !streamFailed) {
      await _syncAfterStop(sf);
    }
    return result;
  }

  ({int depth, int rank, EnginePvLine line, bool isBound})? _parseMultiPvInfoLine(
    String line,
    Side sideToMove,
  ) {
    final tokens = line.split(RegExp(r'\s+'));
    var depth = 0;
    var rank = 1;
    int? cp;
    int? mate;
    var isBound = false;
    var pv = const <String>[];

    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (t == 'depth' && i + 1 < tokens.length) {
        depth = int.tryParse(tokens[i + 1]) ?? depth;
      } else if (t == 'multipv' && i + 1 < tokens.length) {
        rank = int.tryParse(tokens[i + 1]) ?? rank;
      } else if (t == 'score' && i + 2 < tokens.length) {
        final kind = tokens[i + 1];
        final rawVal = int.tryParse(tokens[i + 2]);
        if (rawVal != null) {
          final signed = sideToMove == Side.white ? rawVal : -rawVal;
          if (kind == 'cp') {
            cp = signed;
            mate = null;
          } else if (kind == 'mate') {
            if (rawVal == 0) {
              mate = null;
              cp = sideToMove == Side.white ? -10000 : 10000;
            } else {
              mate = signed;
              cp = null;
            }
          }
        }
        if (i + 3 < tokens.length &&
            (tokens[i + 3] == 'lowerbound' || tokens[i + 3] == 'upperbound')) {
          isBound = true;
        }
      } else if (t == 'pv' && i + 1 < tokens.length) {
        pv = tokens.sublist(i + 1);
        break;
      }
    }

    if ((cp == null && mate == null) || pv.isEmpty) {
      return null;
    }

    return (
      depth: depth,
      rank: rank,
      isBound: isBound,
      line: EnginePvLine(
        rank: rank,
        centipawns: cp,
        mateIn: mate,
        pv: pv,
        depth: depth,
      ),
    );
  }

  Future<EngineEvaluation> _runGo(
    Stockfish sf,
    String goCmd, {
    required Side sideToMove,
    required int timeoutMs,
  }) async {
    final completer = Completer<EngineEvaluation>();
    int? latestCp;
    int? latestMate;
    int latestDepth = 0;
    bool latestExact = false;
    List<String> latestPv = const [];

    late StreamSubscription<String> sub;
    var timedOut = false;
    var streamFailed = false;
    final timer = Timer(Duration(milliseconds: timeoutMs), () {
      if (!completer.isCompleted) {
        timedOut = true;
        sub.cancel();
        completer.complete(
          EngineEvaluation(
            centipawns: latestCp,
            mateIn: latestMate,
            bestMoveUci: latestPv.isNotEmpty ? latestPv.first : null,
            pv: latestPv,
            depth: latestDepth,
          ),
        );
      }
    });

    sub = sf.stdout.listen(
      (line) {
        if (line.startsWith('info ') && line.contains(' score ')) {
          final parsed = _parseInfoLine(line, sideToMove);
          if (parsed.eval.depth > latestDepth ||
              (parsed.eval.depth == latestDepth && (!parsed.isBound || !latestExact))) {
            latestDepth = parsed.eval.depth;
            latestExact = !parsed.isBound;
            latestCp = parsed.eval.centipawns;
            latestMate = parsed.eval.mateIn;
            if (parsed.eval.pv.isNotEmpty) latestPv = parsed.eval.pv;
          }
        } else if (line.startsWith('bestmove ')) {
          timer.cancel();
          sub.cancel();
          final parts = line.split(RegExp(r'\s+'));
          final moveToken = parts.length >= 2 ? parts[1] : null;
          final best =
              (moveToken != null && moveToken != '(none)') ? moveToken : null;
          if (!completer.isCompleted) {
            completer.complete(
              EngineEvaluation(
                centipawns: latestCp,
                mateIn: latestMate,
                bestMoveUci:
                    best ?? (latestPv.isNotEmpty ? latestPv.first : null),
                pv: latestPv,
                depth: latestDepth,
              ),
            );
          }
        }
      },
      onError: (_) {
        streamFailed = true;
        if (!completer.isCompleted) {
          timer.cancel();
          sub.cancel();
          completer.completeError(StateError('Stockfish stdout stream error'));
        }
      },
      onDone: () {
        streamFailed = true;
        if (!completer.isCompleted) {
          timer.cancel();
          completer.completeError(StateError('Stockfish stdout closed'));
        }
      },
    );

    try {
      sf.stdin = goCmd;
    } catch (e, st) {
      timer.cancel();
      await sub.cancel();
      if (!completer.isCompleted) completer.completeError(e, st);
    }

    final result = await completer.future;
    if (timedOut && !streamFailed) {
      await _syncAfterStop(sf);
    }
    return result;
  }

  ({EngineEvaluation eval, bool isBound}) _parseInfoLine(String line, Side sideToMove) {
    final tokens = line.split(RegExp(r'\s+'));
    var depth = 0;
    int? cp;
    int? mate;
    var isBound = false;
    var pv = const <String>[];

    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (t == 'depth' && i + 1 < tokens.length) {
        depth = int.tryParse(tokens[i + 1]) ?? depth;
      } else if (t == 'score' && i + 2 < tokens.length) {
        final kind = tokens[i + 1];
        final rawVal = int.tryParse(tokens[i + 2]);
        if (rawVal != null) {
          // UCI reports score from side-to-move's perspective -> normalize to White.
          final signed = sideToMove == Side.white ? rawVal : -rawVal;
          if (kind == 'cp') {
            cp = signed;
            mate = null;
          } else if (kind == 'mate') {
            if (rawVal == 0) {
              mate = null;
              cp = sideToMove == Side.white ? -10000 : 10000;
            } else {
              mate = signed;
              cp = null;
            }
          }
        }
        if (i + 3 < tokens.length &&
            (tokens[i + 3] == 'lowerbound' || tokens[i + 3] == 'upperbound')) {
          isBound = true;
        }
      } else if (t == 'pv' && i + 1 < tokens.length) {
        pv = tokens.sublist(i + 1);
        break;
      }
    }

    return (
      isBound: isBound,
      eval: EngineEvaluation(
        centipawns: cp,
        mateIn: mate,
        bestMoveUci: pv.isNotEmpty ? pv.first : null,
        pv: pv,
        depth: depth,
      ),
    );
  }

  @override
  Future<void> dispose() async {
    try {
      await _queue.idle;
    } catch (_) {}
    _initFuture = null;
    _evalCache.clear();
    _multiPvCache.clear();
    _lastSkillLevel = null;
    _lastLimitStrength = null;
    _lastElo = null;
    _lastMultiPv = null;
    _lastChess960 = null;
    await _stockfish?.dispose();
    _stockfish = null;
    await _fallback.dispose();
  }
}

/// 100% Local-First Autonomous Engine: executes natively on-device via
/// `StockfishEngineService` (`libmultistockfish_light.so` + Rust O(1) Zobrist cache)
/// with zero server dependency by default, while supporting optional remote offload
/// only when `useCloudServer` is explicitly enabled in Advanced Settings.
class HybridChessEngineService implements ChessEngineService {
  HybridChessEngineService(
    this._local,
    this._apiClient, {
    bool Function()? isCloudServerEnabled,
  }) : _isCloudServerEnabled = isCloudServerEnabled ?? (() => false);

  final StockfishEngineService _local;
  final ChessMindApiClient _apiClient;
  final bool Function() _isCloudServerEnabled;

  bool get _canUseRemote =>
      _isCloudServerEnabled() &&
      _apiClient.isConfigured &&
      !_apiClient.isInOfflineCooldown;

  @override
  String get engineDisplayName =>
      _isCloudServerEnabled() &&
              _apiClient.isConfigured &&
              _apiClient.lastServerReachable
          ? 'Stockfish 17 Cloud'
          : _local.engineDisplayName;

  @override
  bool get isNativeStockfish => _local.isNativeStockfish;

  @override
  void warmUp() => _local.warmUp();

  @override
  Future<void> initialize() => _local.initialize();

  @override
  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 13,
    int? moveTimeMs,
    bool isChess960 = false,
  }) =>
      evaluatePrioritized(
        fen,
        depth: depth,
        moveTimeMs: moveTimeMs,
        isChess960: isChess960,
        priority: EnginePriority.normal,
      );

  Future<EngineEvaluation> evaluatePrioritized(
    String fen, {
    int depth = 13,
    int? moveTimeMs,
    bool isChess960 = false,
    EnginePriority priority = EnginePriority.normal,
  }) async {
    // 1) Native Rust O(1) persistent position cache (<0.02ms, zero Dart GC!)
    if (!isChess960) {
      final rustHit = ChessMindRustBridge.instance.getCachedEval(fen);
      if (rustHit != null && rustHit.depth >= depth) {
        return EngineEvaluation(
          centipawns: rustHit.evalCp,
          mateIn: rustHit.mateIn,
          bestMoveUci: rustHit.bestMove.isEmpty ? null : rustHit.bestMove,
          pv: rustHit.pv,
          depth: rustHit.depth,
        );
      }
    }
    // 2) Optional remote server only when explicitly enabled by user
    if (_canUseRemote && !isChess960) {
      final res = await _apiClient.analyzePosition(
        fen,
        depth: depth.clamp(1, 18),
        movetimeMs: (moveTimeMs ?? 900).clamp(50, 5000),
        multiPv: 1,
      );
      if (res.success && res.data != null && res.data!.bestMoveUci != null) {
        final d = res.data!;
        ChessMindRustBridge.instance.putCachedEval(
          fen,
          evalCp: d.evalCp,
          mateIn: d.mateIn,
          bestMove: d.bestMoveUci!,
          pv: d.pv,
          depth: d.depth,
        );
        return EngineEvaluation(
          centipawns: d.evalCp,
          mateIn: d.mateIn,
          bestMoveUci: d.bestMoveUci,
          pv: d.pv,
          depth: d.depth,
        );
      }
    }
    // 3) Full-speed local native Stockfish NNUE + Rust cache write
    final localRes = await _local.evaluatePrioritized(
      fen,
      depth: depth.clamp(1, 16),
      moveTimeMs: moveTimeMs?.clamp(50, 3500),
      isChess960: isChess960,
      priority: priority,
    );
    if (!isChess960 && localRes.bestMoveUci != null) {
      ChessMindRustBridge.instance.putCachedEval(
        fen,
        evalCp: localRes.centipawns,
        mateIn: localRes.mateIn,
        bestMove: localRes.bestMoveUci!,
        pv: localRes.pv,
        depth: localRes.depth,
      );
    }
    return localRes;
  }

  @override
  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int multiPv = 3,
    int depth = 12,
    int? moveTimeMs,
    bool isChess960 = false,
  }) =>
      evaluateMultiPvPrioritized(
        fen,
        multiPv: multiPv,
        depth: depth,
        moveTimeMs: moveTimeMs,
        isChess960: isChess960,
        priority: EnginePriority.normal,
      );

  Future<List<EnginePvLine>> evaluateMultiPvPrioritized(
    String fen, {
    int multiPv = 3,
    int depth = 12,
    int? moveTimeMs,
    bool isChess960 = false,
    EnginePriority priority = EnginePriority.normal,
  }) async {
    if (_canUseRemote && !isChess960) {
      final res = await _apiClient.analyzePosition(
        fen,
        depth: depth.clamp(1, 18),
        movetimeMs: (moveTimeMs ?? 1200).clamp(50, 5000),
        multiPv: multiPv.clamp(1, 5),
      );
      if (res.success && res.data != null && res.data!.lines.isNotEmpty) {
        return res.data!.lines
            .map(
              (l) => EnginePvLine(
                rank: l.rank,
                centipawns: l.evalCp,
                mateIn: l.mateIn,
                pv: l.pv,
                depth: l.depth,
              ),
            )
            .toList(growable: false);
      }
    }
    return _local.evaluateMultiPvPrioritized(
      fen,
      multiPv: multiPv,
      depth: depth,
      moveTimeMs: moveTimeMs,
      isChess960: isChess960,
      priority: priority,
    );
  }

  @override
  Future<String?> chooseBotMove(
    String fen,
    BotLevel bot, {
    bool isChess960 = false,
  }) async {
    if (_canUseRemote && !isChess960) {
      final res = await _apiClient.chooseBotMove(
        fen,
        elo: bot.elo,
        movetimeMs: bot.moveTimeMs.clamp(50, 3000),
      );
      if (res.success && res.data != null && res.data!.moveUci.isNotEmpty) {
        // Never trust a remote move blindly: a misbehaving server/engine must
        // not stall the game with an illegal reply.
        final uci = res.data!.moveUci.trim();
        final mv = Move.parse(uci);
        try {
          final pos = Chess.fromSetup(Setup.parseFen(fen));
          if (mv != null && pos.isLegal(mv)) return uci;
        } catch (_) {}
      }
    }
    return _local.chooseBotMove(fen, bot, isChess960: isChess960);
  }

  @override
  Future<void> dispose() => _local.dispose();

  @override
  Future<void> reload() => _local.reload();
}

/// Converts king-onto-own-rook castling UCI emitted by `dartchess`
/// (`e1h1`, `e1a1`, `e8h8`, `e8a8`) into standard UCI (`e1g1`, `e1c1`, `e8g8`, `e8c8`)
/// for Stockfish / `BinaryOpeningBook` comparisons when [isChess960] is `false`.
String canonicalEngineUci(
  Position pos,
  Move move, {
  bool isChess960 = false,
}) {
  if (!isChess960 && move is NormalMove && pos.board.roleAt(move.from) == Role.king) {
    final target = pos.board.pieceAt(move.to);
    if (target != null && target.color == pos.turn && target.role == Role.rook) {
      if (move.from == Square.e1 && move.to == Square.h1) return 'e1g1';
      if (move.from == Square.e1 && move.to == Square.a1) return 'e1c1';
      if (move.from == Square.e8 && move.to == Square.h8) return 'e8g8';
      if (move.from == Square.e8 && move.to == Square.a8) return 'e8c8';
    }
  }
  return move.uci;
}

/// Converts a legal/normalized `Move` on [pos] into the `NormalMove` whose `to`
/// square matches the visual destination on the board (mapping standard Chess
/// king-onto-rook castling `e1h1`/`e1a1`/`e8h8`/`e8a8` to `g1`/`c1`/`g8`/`c8`).
NormalMove? canonicalDisplayNormalMove(
  Position pos,
  Move? move, {
  bool isChess960 = false,
}) {
  if (move is! NormalMove) return null;
  if (!isChess960 && pos.board.roleAt(move.from) == Role.king) {
    final target = pos.board.pieceAt(move.to);
    final isKingRook =
        target != null && target.color == pos.turn && target.role == Role.rook;
    if (isKingRook ||
        ((move.from == Square.e1 || move.from == Square.e8) &&
            (move.to == Square.h1 ||
                move.to == Square.a1 ||
                move.to == Square.h8 ||
                move.to == Square.a8))) {
      final ks = move.to.file > move.from.file;
      return NormalMove(
        from: move.from,
        to: Square.fromCoords(ks ? File.g : File.c, move.from.rank),
      );
    }
  }
  return move;
}

/// Visual destination square on [posAfter] for a played [NormalMove], mapping
/// `e1h1`/`e1a1`/`e8h8`/`e8a8` king-onto-rook castling to `g1`/`c1`/`g8`/`c8`.
Square landingSquareOf(Position posAfter, NormalMove move) {
  if ((move.from == Square.e1 || move.from == Square.e8) &&
      (move.to == Square.h1 ||
          move.to == Square.a1 ||
          move.to == Square.h8 ||
          move.to == Square.a8)) {
    final ks = move.to.file > move.from.file;
    final kingDest = Square.fromCoords(ks ? File.g : File.c, move.from.rank);
    if (posAfter.board.roleAt(kingDest) == Role.king) {
      return kingDest;
    }
  }
  return move.to;
}

String? _normalizeMoveForCompare(
  Position pos,
  String? uci, {
  bool isChess960 = false,
}) {
  final raw = uci?.trim().toLowerCase();
  if (raw == null || raw.isEmpty) return null;
  final mv = Move.parse(raw);
  if (mv == null) return raw;
  final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
  return canonicalEngineUci(pos, norm, isChess960: isChess960).toLowerCase();
}

/// Compares two UCI moves on [pos] identically across standard (`e1g1`) and
/// king-onto-rook (`e1h1` / Chess960) castling notations.
bool isSameMove(
  Position pos,
  String? uciA,
  String? uciB, {
  bool isChess960 = false,
}) {
  final a = _normalizeMoveForCompare(pos, uciA, isChess960: isChess960);
  final b = _normalizeMoveForCompare(pos, uciB, isChess960: isChess960);
  if (a == null || b == null) return false;
  return a == b;
}

final chessEngineProvider = Provider<ChessEngineService>((ref) {
  final local = StockfishEngineService();
  final apiClient = ref.watch(chessMindApiClientProvider);
  final engine = HybridChessEngineService(
    local,
    apiClient,
    isCloudServerEnabled: () => ref.read(settingsProvider).useCloudServer,
  );
  ref.onDispose(engine.dispose);
  return engine;
});
