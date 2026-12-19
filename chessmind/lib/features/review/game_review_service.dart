import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/chess_engine_service.dart';
import '../../core/native/chessmind_rust_bridge.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/platform/platform_compat.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../data/binary_opening_book.dart';
import '../../data/eco_database_loader.dart';
import '../../data/openings_data.dart';
import '../../data/sample_games_data.dart';
import '../account/closed_loop_trainer_service.dart';
import '../account/guided_coach_plan.dart';
import '../openings/openings_controller.dart';
import 'review_cache_store.dart';
import 'review_confidence.dart';

/// Lightweight evaluation snapshot captured silently during Play vs Bot for
/// instant 0ms post-game summary construction.
class PlyEvalSnapshot {
  const PlyEvalSnapshot({
    required this.ply,
    required this.evalBefore,
    required this.evalAfter,
    this.secondGapCp,
    this.secondUci,
  });

  final int ply; // 1-based ply index
  final EngineEvaluation evalBefore;
  final EngineEvaluation evalAfter;
  final int? secondGapCp;
  final String? secondUci;
}

enum MoveClassification {
  brilliant('brilliant', '!!', Color(0xFF1D4ED8)),
  great('great', '!', Color(0xFF0369A1)),
  best('best', '★', Color(0xFF15803D)),
  book('book', 'B', Color(0xFFC2410C)),
  good('good', '✓', Color(0xFF2E7D32)),
  inaccuracy('inaccuracy', '?', Color(0xFFB45309)),
  mistake('mistake', '✕', Color(0xFFC2410C)),
  blunder('blunder', '??', Color(0xFFB91C1C));

  const MoveClassification(this.key, this.symbol, this.color);

  final String key;
  final String symbol;
  final Color color;

  Color textColor(bool isDark) => AppColors.ensureForegroundContrast(
        color,
        isDark ? AppColors.darkSurface : AppColors.lightSurface,
      );

  String lotusLabel(bool isArabic) => switch (this) {
    MoveClassification.book => isArabic ? 'نقلة افتتاحية' : 'Book Move',
    MoveClassification.brilliant => isArabic ? 'نقلة عبقرية' : 'Brilliant',
    MoveClassification.great => isArabic ? 'نقلة حاسمة' : 'Great Move',
    MoveClassification.best => isArabic ? 'الأفضل' : 'Best Move',
    MoveClassification.good => isArabic ? 'نقلة جيدة' : 'Good Move',
    MoveClassification.inaccuracy => isArabic ? 'غير دقيقة' : 'Inaccuracy',
    MoveClassification.mistake => isArabic ? 'خطأ' : 'Mistake',
    MoveClassification.blunder => isArabic ? 'خطأ فادح' : 'Blunder',
  };
}

enum GameHighlightKind { onlyMove, turningPoint, decisiveBlunder, checkmateFinish }

class GameHighlight {
  const GameHighlight({
    required this.kind,
    required this.ply,
    required this.san,
    required this.moverSide,
    required this.titleAr,
    required this.titleEn,
    required this.subtitleAr,
    required this.subtitleEn,
  });

  final GameHighlightKind kind;
  final int ply;
  final String san;
  final Side moverSide;
  final String titleAr;
  final String titleEn;
  final String subtitleAr;
  final String subtitleEn;

  String title(bool isArabic) => isArabic ? titleAr : titleEn;
  String subtitle(bool isArabic) => isArabic ? subtitleAr : subtitleEn;
}

enum PostGameBadgeKind {
  giantSlayer,
  sprinter,
  marathon,
  sharpshooter;

  String label(bool isArabic) => switch (this) {
    PostGameBadgeKind.giantSlayer => isArabic ? 'قاتل العمالقة' : 'Giant Slayer',
    PostGameBadgeKind.sprinter => isArabic ? 'حسم سريع' : 'Sprinter',
    PostGameBadgeKind.marathon => isArabic ? 'ماراثون صمود' : 'Marathon',
    PostGameBadgeKind.sharpshooter => isArabic ? 'دقة قناص' : 'Sharpshooter',
  };

  IconData get icon => switch (this) {
    PostGameBadgeKind.giantSlayer => Icons.bolt_rounded,
    PostGameBadgeKind.sprinter => Icons.speed_rounded,
    PostGameBadgeKind.marathon => Icons.timer_rounded,
    PostGameBadgeKind.sharpshooter => Icons.gps_fixed_rounded,
  };

  Color get color => switch (this) {
    PostGameBadgeKind.giantSlayer => AppColors.lotusOrange,
    PostGameBadgeKind.sprinter => AppColors.emerald,
    PostGameBadgeKind.marathon => const Color(0xFF0A84FF),
    PostGameBadgeKind.sharpshooter => AppColors.violet,
  };
}

class LocalOpeningWinRate {
  const LocalOpeningWinRate({
    required this.name,
    required this.games,
    required this.wins,
    required this.draws,
    required this.losses,
  });

  final String name;
  final int games;
  final int wins;
  final int draws;
  final int losses;

  double get winRatePct => games <= 0 ? 0.0 : (wins * 100.0) / games;
  double get scoreRatePct =>
      games <= 0 ? 0.0 : ((wins + 0.5 * draws) * 100.0) / games;
}

class LocalOpeningSummary {
  const LocalOpeningSummary({
    required this.totalGamesAnalyzed,
    required this.strongest,
    this.weakest,
  });

  final int totalGamesAnalyzed;
  final LocalOpeningWinRate strongest;
  final LocalOpeningWinRate? weakest;
}

class LocalOpeningStatsHelper {
  const LocalOpeningStatsHelper._();

  static String _normalizePgnSlug(String urlOrName) {
    final seg = urlOrName.trim().split('/').last;
    return seg
        .replaceAll('-', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static LocalOpeningSummary? summarize(
    List<SavedGame> games, {
    EcoDatabase? ecoDb,
    Set<String> userHandles = const {},
  }) {
    if (games.isEmpty) return null;

    final handles = userHandles
        .map((h) => h.trim().toLowerCase())
        .where((h) => h.isNotEmpty)
        .toSet()
      ..addAll(const {'you', 'player', 'أنت'});

    final buckets = <String, ({int w, int d, int l})>{};

    for (final g in games) {
      if (g.pgn.trim().isEmpty) continue;
      try {
        final parsed = PgnGame.parsePgn(g.pgn);
        var opening = (parsed.headers['Opening'] ?? '').trim();
        if (opening.isEmpty || opening == '?') {
          final ecoUrl = (parsed.headers['ECOUrl'] ?? '').trim();
          if (ecoUrl.isNotEmpty) {
            opening = _normalizePgnSlug(ecoUrl);
          }
        }
        if ((opening.isEmpty || opening == '?') && ecoDb != null) {
          Position pos = PgnGame.startingPosition(parsed.headers);
          final ucis = <String>[];
          for (final node in parsed.moves.mainline()) {
            final mv = pos.parseSan(node.san);
            if (mv == null) break;
            final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
            ucis.add(norm.uci);
            pos = pos.playUnchecked(norm);
            if (ucis.length >= 16) break;
          }
          opening = ecoDb.detect(ucis)?.nameEn ?? '';
        }
        if (opening.isEmpty || opening == '?') continue;

        final wLower = g.white.trim().toLowerCase();
        final bLower = g.black.trim().toLowerCase();
        final isW = handles.contains(wLower);
        final isB = handles.contains(bLower);
        final res = g.result.trim();

        int addW = 0, addD = 0, addL = 0;
        if (res == '1/2-1/2') {
          addD = 1;
        } else if (isB && !isW) {
          if (res == '0-1') {
            addW = 1;
          } else if (res == '1-0') {
            addL = 1;
          } else {
            continue;
          }
        } else {
          if (res == '1-0') {
            addW = 1;
          } else if (res == '0-1') {
            addL = 1;
          } else {
            continue;
          }
        }

        final cur = buckets[opening] ?? (w: 0, d: 0, l: 0);
        buckets[opening] = (
          w: cur.w + addW,
          d: cur.d + addD,
          l: cur.l + addL,
        );
      } catch (_) {}
    }

    if (buckets.isEmpty) return null;

    final list = buckets.entries
        .map(
          (e) => LocalOpeningWinRate(
            name: e.key,
            games: e.value.w + e.value.d + e.value.l,
            wins: e.value.w,
            draws: e.value.d,
            losses: e.value.l,
          ),
        )
        .toList(growable: false);

    list.sort((a, b) {
      final cmp = b.scoreRatePct.compareTo(a.scoreRatePct);
      if (cmp != 0) return cmp;
      return b.games.compareTo(a.games);
    });

    final totalAnalyzed = list.fold<int>(0, (acc, e) => acc + e.games);
    return LocalOpeningSummary(
      totalGamesAnalyzed: totalAnalyzed,
      strongest: list.first,
      weakest: list.length >= 2 ? list.last : null,
    );
  }
}

class AnalyzedMove {
  const AnalyzedMove({
    required this.ply,
    required this.san,
    required this.uci,
    required this.move,
    required this.fenBefore,
    required this.fenAfter,
    required this.moverSide,
    required this.evalBefore,
    required this.evalAfter,
    required this.bestMoveUci,
    required this.centipawnLoss,
    required this.classification,
    this.secondBestGapCp,
    this.isOnlyMove = false,
    this.isUserRepertoireMove = false,
    this.expectedTheorySan,
    this.secondBestUci,
    this.confidence = VerdictConfidence.confident,
  });

  final int ply;
  final String san;
  final String uci;
  final Move move;
  final String fenBefore;
  final String fenAfter;
  final Side moverSide;
  final EngineEvaluation evalBefore;
  final EngineEvaluation evalAfter;
  final String? bestMoveUci;
  final int centipawnLoss;
  final MoveClassification classification;
  final int? secondBestGapCp;
  final bool isOnlyMove;
  final bool isUserRepertoireMove;
  final String? expectedTheorySan;

  /// First move of the engine's second line (multi-PV), when known.
  final String? secondBestUci;

  /// How sure the engine is about [classification] (see
  /// [ReviewConfidence]). Only [VerdictConfidence.confident] verdicts are
  /// shown / narrated as inaccuracy, mistake, blunder or brilliant.
  final VerdictConfidence confidence;

  /// Inaccuracy / mistake / blunder (regardless of confidence).
  bool get isError =>
      classification == MoveClassification.inaccuracy ||
      classification == MoveClassification.mistake ||
      classification == MoveClassification.blunder;

  /// An error verdict the engine is sure of.
  bool get isConfidentError =>
      isError && confidence == VerdictConfidence.confident;

  /// A judged verdict (error or brilliant) replaced by a neutral label.
  bool get verdictWithheld =>
      ReviewConfidence.isJudgement(classification) &&
      confidence != VerdictConfidence.confident;

  /// Mover's win-chance drop in percentage points (0 when it rose).
  double get winDropPct => math.max(
        0.0,
        ReviewConfidence.winPct(evalBefore, moverSide) -
            ReviewConfidence.winPct(evalAfter, moverSide),
      );
}

class GameReviewReport {
  const GameReviewReport({
    required this.whiteName,
    required this.blackName,
    required this.result,
    required this.initialFen,
    required this.initialEval,
    required this.moves,
    required this.whiteAccuracy,
    required this.blackAccuracy,
    this.whiteOpeningAccuracy,
    this.whiteMiddlegameAccuracy,
    this.whiteEndgameAccuracy,
    this.blackOpeningAccuracy,
    this.blackMiddlegameAccuracy,
    this.blackEndgameAccuracy,
    this.estimatedWhiteElo,
    this.estimatedBlackElo,
    this.highlights = const [],
    this.badges = const [],
    this.firstTheoryDeviationPly,
    this.theoryDeviationExpectedSan,
    this.openingName,
  });

  final String whiteName;
  final String blackName;
  final String result;
  final String initialFen;
  final EngineEvaluation initialEval;
  final List<AnalyzedMove> moves;
  final double whiteAccuracy;
  final double blackAccuracy;
  final double? whiteOpeningAccuracy;
  final double? whiteMiddlegameAccuracy;
  final double? whiteEndgameAccuracy;
  final double? blackOpeningAccuracy;
  final double? blackMiddlegameAccuracy;
  final double? blackEndgameAccuracy;
  final int? estimatedWhiteElo;
  final int? estimatedBlackElo;
  final List<GameHighlight> highlights;
  final List<PostGameBadgeKind> badges;
  final int? firstTheoryDeviationPly;
  final String? theoryDeviationExpectedSan;
  final String? openingName;

  int performanceEloFor(Side side) {
    final explicit = side == Side.white ? estimatedWhiteElo : estimatedBlackElo;
    if (explicit != null) return explicit;
    final acc = side == Side.white ? whiteAccuracy : blackAccuracy;
    return GameReviewService.estimatePerformanceElo(
      accuracy: acc,
      blunders: countFor(side, MoveClassification.blunder),
      mistakes: countFor(side, MoveClassification.mistake),
    );
  }

  int countFor(Side side, MoveClassification cls) => moves
      .where(
        (m) =>
            m.moverSide == side &&
            m.classification == cls &&
            !m.verdictWithheld,
      )
      .length;

  /// Judged moves of [side] whose verdict was withheld (close / unsure).
  int withheldCountFor(Side side) =>
      moves.where((m) => m.moverSide == side && m.verdictWithheld).length;
}

class ReviewState {
  const ReviewState({
    required this.pgnInput,
    this.report,
    this.selectedPly = 0,
    this.orientation = Side.white,
    this.isAnalyzing = false,
    this.analyzedCount = 0,
    this.totalPlies = 0,
    this.errorKey,
  });

  final String pgnInput;
  final GameReviewReport? report;
  final int selectedPly;
  final Side orientation;
  final bool isAnalyzing;
  final int analyzedCount;
  final int totalPlies;
  final String? errorKey;

  Position get displayedPosition {
    final rep = report;
    if (rep == null) return Chess.initial;
    if (selectedPly <= 0 || rep.moves.isEmpty) {
      return Chess.fromSetup(Setup.parseFen(rep.initialFen));
    }
    final idx = (selectedPly - 1).clamp(0, rep.moves.length - 1);
    return Chess.fromSetup(Setup.parseFen(rep.moves[idx].fenAfter));
  }

  AnalyzedMove? get currentMove {
    final rep = report;
    if (rep == null || selectedPly <= 0 || selectedPly > rep.moves.length) {
      return null;
    }
    return rep.moves[selectedPly - 1];
  }

  EngineEvaluation get currentEval {
    final rep = report;
    if (rep == null) return const EngineEvaluation(centipawns: 20);
    if (selectedPly <= 0 || rep.moves.isEmpty) return rep.initialEval;
    return rep.moves[(selectedPly - 1).clamp(0, rep.moves.length - 1)].evalAfter;
  }

  ReviewState copyWith({
    String? pgnInput,
    GameReviewReport? report,
    int? selectedPly,
    Side? orientation,
    bool? isAnalyzing,
    int? analyzedCount,
    int? totalPlies,
    String? errorKey,
    bool clearError = false,
  }) => ReviewState(
    pgnInput: pgnInput ?? this.pgnInput,
    report: report ?? this.report,
    selectedPly: selectedPly ?? this.selectedPly,
    orientation: orientation ?? this.orientation,
    isAnalyzing: isAnalyzing ?? this.isAnalyzing,
    analyzedCount: analyzedCount ?? this.analyzedCount,
    totalPlies: totalPlies ?? this.totalPlies,
    errorKey: clearError ? null : (errorKey ?? this.errorKey),
  );
}

class GameReviewService {
  static String normalizeFen4(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    if (parts.length < 4) return fen.trim();
    return '${parts[0]} ${parts[1]} ${parts[2]} ${parts[3]}';
  }

  static Map<String, Map<String, String>> buildRepertoireLookup(
    Iterable<OpeningLine> lines,
  ) {
    final map = <String, Map<String, String>>{};
    for (final line in lines) {
      try {
        Position pos = Chess.initial;
        for (final rawUci in line.movesUci) {
          final mv = Move.parse(rawUci);
          if (mv == null || !pos.isLegal(mv)) break;
          final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
          final key = normalizeFen4(pos.fen);
          final (nextPos, san) = pos.makeSan(norm);
          map.putIfAbsent(key, () => <String, String>{})[norm.uci] = san;
          pos = nextPos;
        }
      } catch (_) {}
    }
    return map;
  }

  static double _winPct(EngineEvaluation eval, Side side) {
    final wProb = eval.whiteWinProbability();
    return side == Side.white ? wProb * 100.0 : (1.0 - wProb) * 100.0;
  }

  static double _moveAccuracyFromWinDrop(double winDrop) {
    final clamped = math.max(0.0, winDrop);
    return (103.1668 * math.exp(-0.04354 * clamped) - 3.1669).clamp(0.0, 100.0);
  }

  static int estimatePerformanceElo({
    required double accuracy,
    required int blunders,
    required int mistakes,
  }) {
    final acc = accuracy.clamp(0.0, 100.0);
    // Calibrated curve: 50% -> ~650, 70% -> ~1150, 82% -> ~1500, 92% -> ~1950, 98% -> ~2400.
    final raw = (250 + math.pow(acc / 100.0, 1.85) * 2250).round();
    final penalty = blunders * 140 + mistakes * 60;
    return (raw - penalty).clamp(100, 2600);
  }

  static int _pieceValue(Role role) => switch (role) {
        Role.pawn => 1,
        Role.knight => 3,
        Role.bishop => 3,
        Role.rook => 5,
        Role.queen => 9,
        Role.king => 0,
      };

  /// True when [move] offers material: after it, the moved piece can be won
  /// for at least 2 pawns net (it is attacked and undefended, or attacked by a
  /// cheaper piece), minus whatever it captured. Recaptures and ordinary
  /// "only moves" are not sacrifices.
  static bool isMaterialSacrifice(Position before, Move move) {
    if (move is! NormalMove) return false;
    final mover = before.board.pieceAt(move.from);
    if (mover == null ||
        mover.role == Role.pawn ||
        mover.role == Role.king) {
      return false;
    }
    final captured = before.board.pieceAt(move.to);
    final after = before.playUnchecked(move);
    final landedValue = _pieceValue(move.promotion ?? mover.role);
    final gain = captured == null ? 0 : _pieceValue(captured.role);
    final attackers = after.board.attacksTo(move.to, after.turn);
    if (attackers.isEmpty) return false;
    final defenders = after.board.attacksTo(move.to, before.turn);
    var cheapestAttacker = 100;
    for (final sq in attackers.squares) {
      final r = after.board.roleAt(sq);
      if (r == null) continue;
      final v = r == Role.king ? 100 : _pieceValue(r);
      if (v < cheapestAttacker) cheapestAttacker = v;
    }
    // Undefended: the whole piece hangs (even to the king). Defended: only a
    // cheaper attacker wins material; a defended square can't be taken by the king.
    final int risk = defenders.isEmpty
        ? landedValue
        : (cheapestAttacker < landedValue ? landedValue - cheapestAttacker : 0);
    return risk - gain >= 2;
  }

  /// Confidence of one analysed move (see [ReviewConfidence.assess]).
  static VerdictConfidence assessConfidence({
    required MoveClassification classification,
    required Position posBefore,
    required String playedUci,
    required Side mover,
    required int centipawnLoss,
    required EngineEvaluation evalBefore,
    required EngineEvaluation evalAfter,
    String? secondBestUci,
    int? secondBestGapCp,
    bool isChess960 = false,
    int minReliableDepth = ReviewConfidence.kMinReliableDepth,
  }) {
    final depth = math.min(evalBefore.depth, evalAfter.depth);
    // A mate found inside the horizon is exact even in a shallow search.
    final enemyMatesAfter = evalAfter.mateIn != null &&
        evalAfter.mateIn != 0 &&
        (mover == Side.white ? evalAfter.mateIn! < 0 : evalAfter.mateIn! > 0);
    final moverMatedBefore = evalBefore.mateIn != null &&
        evalBefore.mateIn != 0 &&
        (mover == Side.white ? evalBefore.mateIn! > 0 : evalBefore.mateIn! < 0);
    final mateProven = (enemyMatesAfter &&
            ReviewConfidence.mateWithinHorizon(
              evalAfter.mateIn,
              evalAfter.depth,
              sideToMoveMates: true,
            )) ||
        (moverMatedBefore &&
            ReviewConfidence.mateWithinHorizon(
              evalBefore.mateIn,
              evalBefore.depth,
              sideToMoveMates: true,
            ));
    final winDrop = math.max(
      0.0,
      ReviewConfidence.winPct(evalBefore, mover) -
          ReviewConfidence.winPct(evalAfter, mover),
    );
    final playedIsSecond = secondBestUci != null &&
        isSameMove(posBefore, secondBestUci, playedUci, isChess960: isChess960);
    return ReviewConfidence.assess(
      classification: classification,
      cpLoss: centipawnLoss,
      winDropPct: winDrop,
      depth: depth,
      playedIsSecondBest: playedIsSecond,
      secondBestGapCp: secondBestGapCp,
      mateProven: mateProven,
      minReliableDepth: minReliableDepth,
    );
  }

  static MoveClassification classify({
    required int ply,
    required int centipawnLoss,
    required bool isBestMove,
    required bool gaveMate,
    required double winDrop,
    int? secondBestGapCp,
    bool isRepertoireMove = false,
    bool isBookMove = false,
    bool isSacrifice = false,
  }) {
    if ((isRepertoireMove || isBookMove) && centipawnLoss <= 35) {
      return MoveClassification.book;
    }
    // "Brilliant" requires a sound material sacrifice. A large gap to the
    // second-best move alone is true of every forced recapture.
    if (isSacrifice &&
        (gaveMate || isBestMove) &&
        (secondBestGapCp ?? 0) >= 220 &&
        ply > 6) {
      return MoveClassification.brilliant;
    }
    if (ply <= 4 && centipawnLoss <= 30) return MoveClassification.book;
    if (isBestMove &&
        ply > 6 &&
        !isBookMove &&
        secondBestGapCp != null &&
        secondBestGapCp >= 180) {
      return MoveClassification.great;
    }
    if (isBestMove || centipawnLoss <= 15) return MoveClassification.best;
    if (centipawnLoss <= 45) return MoveClassification.good;
    if (centipawnLoss <= 110) return MoveClassification.inaccuracy;
    if (centipawnLoss <= 240) return MoveClassification.mistake;
    return MoveClassification.blunder;
  }

  static ({
    String white,
    String black,
    String result,
    String initialFen,
    bool isChess960,
    String? openingName,
    int? whiteElo,
    int? blackElo,
    List<({Move move, String san, String fenBefore, String fenAfter, Side side, Position posBefore})> plies,
  })? parsePgnMoves(String rawPgn) {
    final trimmed = rawPgn.trim();
    if (trimmed.isEmpty) return null;

    final game = PgnGame.parsePgn(trimmed);
    var pos = PgnGame.startingPosition(game.headers);
    final initialFen = pos.fen;
    final variantHdr = (game.headers['Variant'] ?? '').toLowerCase();
    final isChess960 =
        variantHdr.contains('960') || variantHdr.contains('fischer');
    final plies = <({Move move, String san, String fenBefore, String fenAfter, Side side, Position posBefore})>[];

    for (final node in game.moves.mainline()) {
      final move = pos.parseSan(node.san);
      if (move == null) break;
      final norm = move is NormalMove ? pos.normalizeMove(move) : move;
      final fenBefore = pos.fen;
      final posBefore = pos;
      final mover = pos.turn;
      final (nextPos, san) = pos.makeSan(norm);
      plies.add((
        move: norm,
        san: san,
        fenBefore: fenBefore,
        fenAfter: nextPos.fen,
        side: mover,
        posBefore: posBefore,
      ));
      pos = nextPos;
    }

    if (plies.isEmpty) return null;

    final opHdr = (game.headers['Opening'] ?? '').trim();
    final ecoUrl = (game.headers['ECOUrl'] ?? '').trim();
    final opName = opHdr.isNotEmpty && opHdr != '?'
        ? opHdr
        : (ecoUrl.isNotEmpty
            ? ecoUrl.split('/').last.replaceAll('-', ' ').trim()
            : null);

    return (
      white: game.headers['White'] ?? 'White',
      black: game.headers['Black'] ?? 'Black',
      result: game.headers['Result'] ?? '*',
      initialFen: initialFen,
      isChess960: isChess960,
      openingName: opName,
      whiteElo: int.tryParse((game.headers['WhiteElo'] ?? '').trim()),
      blackElo: int.tryParse((game.headers['BlackElo'] ?? '').trim()),
      plies: plies,
    );
  }

  static Future<GameReviewReport> analyzePgn({
    required String pgn,
    required ChessEngineService engine,
    int depth = 9,
    int? moveTimeMs,
    void Function(int completed, int total)? onProgress,
    bool Function()? isCancelled,
    Map<String, Map<String, String>>? userRepertoireByFenKey,
    int? userRating,
    int? opponentRating,
    Side? userSide,
    String? openingName,
    bool enableDeepSecondPass = true,
    bool forceDeepSecondPass = false,
    int deepVerifyDepth = 14,
    int deepVerifyMoveTimeMs = 360,
    int maxDeepVerifyPlies = 14,
    EnginePriority priority = EnginePriority.normal,
  }) async {
    final parsed = parsePgnMoves(pgn);
    if (parsed == null) {
      throw FormatException('invalid_pgn');
    }

    final total = parsed.plies.length;
    final evals = <EngineEvaluation>[];
    final secondGaps = <int?>[];
    final secondUcis = <String?>[];

    for (var i = 0; i < total; i++) {
      if (isCancelled?.call() == true) {
        throw StateError('cancelled');
      }
      final ply = parsed.plies[i];
      final lines = await engine.evaluateMultiPvWithPriority(
        ply.fenBefore,
        depth: depth,
        multiPv: 2,
        moveTimeMs: moveTimeMs,
        isChess960: parsed.isChess960,
        priority: priority,
      );
      if (lines.isNotEmpty) {
        final l1 = lines.first;
        final ev = EngineEvaluation(
          centipawns: l1.centipawns,
          mateIn: l1.mateIn,
          bestMoveUci: l1.pv.isNotEmpty ? l1.pv.first : null,
          pv: l1.pv,
          depth: l1.depth,
        );
        evals.add(ev);
        if (lines.length >= 2) {
          final sign = ply.side == Side.white ? 1 : -1;
          final s1 = lines[0].effectiveCentipawns() * sign;
          final s2 = lines[1].effectiveCentipawns() * sign;
          secondGaps.add(math.max(0, s1 - s2));
          secondUcis.add(lines[1].pv.isNotEmpty ? lines[1].pv.first : null);
        } else {
          secondGaps.add(null);
          secondUcis.add(null);
        }
      } else {
        final ev = await engine.evaluateWithPriority(
          ply.fenBefore,
          depth: depth,
          moveTimeMs: moveTimeMs,
          isChess960: parsed.isChess960,
          priority: priority,
        );
        evals.add(ev);
        secondGaps.add(null);
        secondUcis.add(null);
      }
      onProgress?.call(i, total);
    }

    final finalEval = await engine.evaluateWithPriority(
      parsed.plies.last.fenAfter,
      depth: depth,
      moveTimeMs: moveTimeMs,
      isChess960: parsed.isChess960,
      priority: priority,
    );
    evals.add(finalEval);

    if (enableDeepSecondPass &&
        total > 0 &&
        (engine.isNativeStockfish || forceDeepSecondPass) &&
        deepVerifyDepth > depth) {
      final deepCandidates = <({int idx, int loss})>[];
      for (var i = 0; i < total; i++) {
        final ply = parsed.plies[i];
        final eb = evals[i];
        final ea = evals[i + 1];
        final bScore = eb.effectiveCentipawns();
        final aScore = ea.effectiveCentipawns();
        final rawLoss = math.max(
          0,
          ply.side == Side.white ? (bScore - aScore) : (aScore - bScore),
        );
        final wDrop = math.max(
          0.0,
          _winPct(eb, ply.side) - _winPct(ea, ply.side),
        );
        final mateSwing = (eb.mateIn == null) != (ea.mateIn == null);
        if ((rawLoss >= 65 || wDrop >= 5.0 || mateSwing) &&
            math.min(eb.depth, ea.depth) < deepVerifyDepth) {
          deepCandidates.add((idx: i, loss: rawLoss));
        }
      }
      deepCandidates.sort((a, b) => b.loss.compareTo(a.loss));
      for (final c in deepCandidates.take(maxDeepVerifyPlies)) {
        if (isCancelled?.call() == true) {
          throw StateError('cancelled');
        }
        final i = c.idx;
        final ply = parsed.plies[i];
        final deepBeforeLines = await engine.evaluateMultiPvWithPriority(
          ply.fenBefore,
          depth: deepVerifyDepth,
          multiPv: 2,
          moveTimeMs: deepVerifyMoveTimeMs,
          isChess960: parsed.isChess960,
          priority: priority,
        );
        if (deepBeforeLines.isNotEmpty) {
          final l1 = deepBeforeLines.first;
          evals[i] = EngineEvaluation(
            centipawns: l1.centipawns,
            mateIn: l1.mateIn,
            bestMoveUci: l1.pv.isNotEmpty ? l1.pv.first : null,
            pv: l1.pv,
            depth: l1.depth,
          );
          if (deepBeforeLines.length >= 2) {
            final sign = ply.side == Side.white ? 1 : -1;
            final s1 = deepBeforeLines[0].effectiveCentipawns() * sign;
            final s2 = deepBeforeLines[1].effectiveCentipawns() * sign;
            secondGaps[i] = math.max(0, s1 - s2);
            secondUcis[i] = deepBeforeLines[1].pv.isNotEmpty
                ? deepBeforeLines[1].pv.first
                : null;
          }
        }
        evals[i + 1] = await engine.evaluateWithPriority(
          ply.fenAfter,
          depth: deepVerifyDepth,
          moveTimeMs: deepVerifyMoveTimeMs,
          isChess960: parsed.isChess960,
          priority: priority,
        );
      }
    }

    onProgress?.call(total, total);

    final initEval = evals.first;
    final analyzed = <AnalyzedMove>[];
    final whiteAccuracies = <double>[];
    final blackAccuracies = <double>[];
    int? firstDeviationPly;
    String? deviationExpectedSan;

    for (var i = 0; i < total; i++) {
      final ply = parsed.plies[i];
      final evalBefore = evals[i];
      final evalAfter = evals[i + 1];
      final gapCp = secondGaps[i];

      final beforeScore = evalBefore.effectiveCentipawns();
      final afterScore = evalAfter.effectiveCentipawns();
      final rawLoss = ply.side == Side.white
          ? (beforeScore - afterScore)
          : (afterScore - beforeScore);
      final cpl = math.max(0, rawLoss);

      final winBefore = _winPct(evalBefore, ply.side);
      final winAfter = _winPct(evalAfter, ply.side);
      final winDrop = math.max(0.0, winBefore - winAfter);
      final moveAcc = _moveAccuracyFromWinDrop(winDrop);
      if (ply.side == Side.white) {
        whiteAccuracies.add(moveAcc);
      } else {
        blackAccuracies.add(moveAcc);
      }

      final fenKey = normalizeFen4(ply.fenBefore);
      final repMap = userRepertoireByFenKey?[fenKey];
      final playedUci = ply.move.uci;
      final isUserRep = repMap != null &&
          repMap.keys.any(
            (repUci) => isSameMove(
              ply.posBefore,
              repUci,
              playedUci,
              isChess960: parsed.isChess960,
            ),
          );
      String? expectedSan;
      if (repMap != null && repMap.isNotEmpty && !isUserRep) {
        expectedSan = repMap.values.first;
        if (firstDeviationPly == null) {
          firstDeviationPly = i + 1;
          deviationExpectedSan = expectedSan;
        }
      }

      var isBook = false;
      if (!parsed.isChess960 && !isUserRep && i < 12) {
        final bookLookup =
            await BinaryOpeningBook.instance.lookupByFen(ply.fenBefore);
        if (bookLookup != null) {
          isBook = bookLookup.moves.any(
            (m) => isSameMove(ply.posBefore, m.uci, playedUci),
          );
        }
      }

      final bestUci = evalBefore.bestMoveUci;
      final isBest = isSameMove(
        ply.posBefore,
        bestUci,
        playedUci,
        isChess960: parsed.isChess960,
      );
      final gaveMate = ply.san.endsWith('#');

      final cls = classify(
        ply: i + 1,
        centipawnLoss: cpl,
        isBestMove: isBest,
        gaveMate: gaveMate,
        winDrop: winDrop,
        secondBestGapCp: gapCp,
        isRepertoireMove: isUserRep,
        isBookMove: isBook,
        isSacrifice: isMaterialSacrifice(ply.posBefore, ply.move),
      );

      final onlyMove = isBest && (gapCp ?? 0) >= 220 && (i + 1) > 6;
      final confidence = assessConfidence(
        classification: cls,
        posBefore: ply.posBefore,
        playedUci: playedUci,
        mover: ply.side,
        centipawnLoss: cpl,
        evalBefore: evalBefore,
        evalAfter: evalAfter,
        secondBestUci: secondUcis[i],
        secondBestGapCp: gapCp,
        isChess960: parsed.isChess960,
        minReliableDepth: engine.isNativeStockfish
            ? ReviewConfidence.kMinReliableDepth
            : 3,
      );

      analyzed.add(
        AnalyzedMove(
          ply: i + 1,
          san: ply.san,
          uci: playedUci,
          move: ply.move,
          fenBefore: ply.fenBefore,
          fenAfter: ply.fenAfter,
          moverSide: ply.side,
          evalBefore: evalBefore,
          evalAfter: evalAfter,
          bestMoveUci: bestUci,
          centipawnLoss: cpl,
          classification: cls,
          secondBestGapCp: gapCp,
          isOnlyMove: onlyMove,
          isUserRepertoireMove: isUserRep,
          expectedTheorySan: expectedSan,
          secondBestUci: secondUcis[i],
          confidence: confidence,
        ),
      );
    }

    double avg(List<double> values) => values.isEmpty
        ? 0.0
        : (values.reduce((a, b) => a + b) / values.length).clamp(0.0, 100.0);

    final whiteAcc = avg(whiteAccuracies);
    final blackAcc = avg(blackAccuracies);

    final highlights = _extractHighlights(analyzed);
    final effUserSide = userSide ?? Side.white;
    final effUserRating = userRating ??
        (effUserSide == Side.white ? parsed.whiteElo : parsed.blackElo);
    final effOppRating = opponentRating ??
        (effUserSide == Side.white ? parsed.blackElo : parsed.whiteElo);
    final badges = _computeBadges(
      result: parsed.result,
      totalPlies: total,
      userSide: effUserSide,
      userAccuracy: effUserSide == Side.white ? whiteAcc : blackAcc,
      userRating: effUserRating,
      opponentRating: effOppRating,
    );

    return GameReviewReport(
      whiteName: parsed.white,
      blackName: parsed.black,
      result: parsed.result,
      initialFen: parsed.initialFen,
      initialEval: initEval,
      moves: analyzed,
      whiteAccuracy: whiteAcc,
      blackAccuracy: blackAcc,
      estimatedWhiteElo: estimatePerformanceElo(
        accuracy: whiteAcc,
        blunders: analyzed
            .where((m) =>
                m.moverSide == Side.white &&
                !m.verdictWithheld &&
                m.classification == MoveClassification.blunder)
            .length,
        mistakes: analyzed
            .where((m) =>
                m.moverSide == Side.white &&
                !m.verdictWithheld &&
                m.classification == MoveClassification.mistake)
            .length,
      ),
      estimatedBlackElo: estimatePerformanceElo(
        accuracy: blackAcc,
        blunders: analyzed
            .where((m) =>
                m.moverSide == Side.black &&
                !m.verdictWithheld &&
                m.classification == MoveClassification.blunder)
            .length,
        mistakes: analyzed
            .where((m) =>
                m.moverSide == Side.black &&
                !m.verdictWithheld &&
                m.classification == MoveClassification.mistake)
            .length,
      ),
      highlights: highlights,
      badges: badges,
      firstTheoryDeviationPly: firstDeviationPly,
      theoryDeviationExpectedSan: deviationExpectedSan,
      openingName: openingName ?? parsed.openingName,
    );
  }

  /// Builds a complete [GameReviewReport] immediately (< 5ms) from silent
  /// [PlyEvalSnapshot]s recorded during Play vs Bot, falling back to a calm
  /// neutral evaluation for any unrecorded ply.
  static Future<GameReviewReport?> buildReportFromSnapshots({
    required String pgn,
    required List<PlyEvalSnapshot> snapshots,
    Side? userSide,
    int? userRating,
    int? opponentRating,
    String? openingName,
    int minReliableDepth = 3,
  }) async {
    final parsed = parsePgnMoves(pgn);
    if (parsed == null || parsed.plies.isEmpty) return null;

    final byPly = <int, PlyEvalSnapshot>{
      for (final s in snapshots) s.ply: s,
    };
    final total = parsed.plies.length;
    final analyzed = <AnalyzedMove>[];
    final whiteAccs = <double>[];
    final blackAccs = <double>[];
    EngineEvaluation? lastKnownEval;

    for (var i = 0; i < total; i++) {
      final plyIdx = i + 1;
      final ply = parsed.plies[i];
      final snap = byPly[plyIdx];
      final evalBefore = snap?.evalBefore ??
          lastKnownEval ??
          const EngineEvaluation(centipawns: 20, depth: 0);
      final evalAfter = snap?.evalAfter ?? evalBefore;
      lastKnownEval = evalAfter;

      final gapCp = snap?.secondGapCp;
      final secondUci = snap?.secondUci;
      final beforeScore = evalBefore.effectiveCentipawns();
      final afterScore = evalAfter.effectiveCentipawns();
      final rawLoss = ply.side == Side.white
          ? (beforeScore - afterScore)
          : (afterScore - beforeScore);
      final cpl = snap == null ? 0 : math.max(0, rawLoss);
      final winDrop = snap == null
          ? 0.0
          : math.max(0.0, _winPct(evalBefore, ply.side) - _winPct(evalAfter, ply.side));
      final acc = _moveAccuracyFromWinDrop(winDrop);
      if (ply.side == Side.white) {
        whiteAccs.add(acc);
      } else {
        blackAccs.add(acc);
      }

      final playedUci = ply.move.uci;
      final bestUci = evalBefore.bestMoveUci;
      final isBest = snap != null &&
          isSameMove(
            ply.posBefore,
            bestUci,
            playedUci,
            isChess960: parsed.isChess960,
          );
      final gaveMate = ply.san.endsWith('#');
      final cls = classify(
        ply: plyIdx,
        centipawnLoss: cpl,
        isBestMove: isBest,
        gaveMate: gaveMate,
        winDrop: winDrop,
        secondBestGapCp: gapCp,
        isSacrifice: isMaterialSacrifice(ply.posBefore, ply.move),
      );
      final confidence = assessConfidence(
        classification: cls,
        posBefore: ply.posBefore,
        playedUci: playedUci,
        mover: ply.side,
        centipawnLoss: cpl,
        evalBefore: evalBefore,
        evalAfter: evalAfter,
        secondBestUci: secondUci,
        secondBestGapCp: gapCp,
        isChess960: parsed.isChess960,
        minReliableDepth: minReliableDepth,
      );
      analyzed.add(
        AnalyzedMove(
          ply: plyIdx,
          san: ply.san,
          uci: playedUci,
          move: ply.move,
          fenBefore: ply.fenBefore,
          fenAfter: ply.fenAfter,
          moverSide: ply.side,
          evalBefore: evalBefore,
          evalAfter: evalAfter,
          bestMoveUci: bestUci,
          centipawnLoss: cpl,
          classification: cls,
          secondBestGapCp: gapCp,
          isOnlyMove: isBest && (gapCp ?? 0) >= 220 && plyIdx > 6,
          secondBestUci: secondUci,
          confidence: confidence,
        ),
      );
    }

    double avg(List<double> v) =>
        v.isEmpty ? 0.0 : (v.reduce((a, b) => a + b) / v.length).clamp(0.0, 100.0);
    final whiteAcc = avg(whiteAccs);
    final blackAcc = avg(blackAccs);
    final effUserSide = userSide ?? Side.white;
    return GameReviewReport(
      whiteName: parsed.white,
      blackName: parsed.black,
      result: parsed.result,
      initialFen: parsed.initialFen,
      initialEval: analyzed.first.evalBefore,
      moves: analyzed,
      whiteAccuracy: whiteAcc,
      blackAccuracy: blackAcc,
      estimatedWhiteElo: estimatePerformanceElo(
        accuracy: whiteAcc,
        blunders: analyzed
            .where((m) =>
                m.moverSide == Side.white &&
                !m.verdictWithheld &&
                m.classification == MoveClassification.blunder)
            .length,
        mistakes: analyzed
            .where((m) =>
                m.moverSide == Side.white &&
                !m.verdictWithheld &&
                m.classification == MoveClassification.mistake)
            .length,
      ),
      estimatedBlackElo: estimatePerformanceElo(
        accuracy: blackAcc,
        blunders: analyzed
            .where((m) =>
                m.moverSide == Side.black &&
                !m.verdictWithheld &&
                m.classification == MoveClassification.blunder)
            .length,
        mistakes: analyzed
            .where((m) =>
                m.moverSide == Side.black &&
                !m.verdictWithheld &&
                m.classification == MoveClassification.mistake)
            .length,
      ),
      highlights: _extractHighlights(analyzed),
      badges: _computeBadges(
        result: parsed.result,
        totalPlies: total,
        userSide: effUserSide,
        userAccuracy: effUserSide == Side.white ? whiteAcc : blackAcc,
        userRating: userRating,
        opponentRating: opponentRating,
      ),
      openingName: openingName ?? parsed.openingName,
    );
  }

  /// Hydrates a full [GameReviewReport] from a remote `/v1/engine/game` response
  /// and caches ply evaluations in the local Rust Zobrist table.
  static GameReviewReport fromServerReport(
    ApiGameAnalysisResponse apiReport, {
    required String pgn,
    Map<String, Map<String, String>>? userRepertoireByFenKey,
    int? userRating,
    Side? userSide,
    String? openingName,
  }) {
    final parsed = parsePgnMoves(pgn);
    final pgnPlies = parsed?.plies;
    final analyzed = <AnalyzedMove>[];
    int? firstDeviationPly;
    String? deviationExpectedSan;

    for (var i = 0; i < apiReport.plies.length; i++) {
      final p = apiReport.plies[i];
      final side = p.moverSide == 'b' ? Side.black : Side.white;
      final parsedPly = (pgnPlies != null && i < pgnPlies.length)
          ? pgnPlies[i]
          : null;
      final move = parsedPly?.move ?? Move.parse(p.uci) ?? Move.parse('e2e4')!;

      final evalBefore = EngineEvaluation(
        centipawns: p.evalBeforeCp,
        mateIn: p.mateBefore,
        bestMoveUci: p.bestMoveUci,
        pv: p.bestMoveUci != null ? [p.bestMoveUci!] : const [],
        depth: 12,
      );
      // The next ply's best move is the opponent's best reply here: the
      // first move of the punishing line ("Show me why").
      final nextBest = i + 1 < apiReport.plies.length
          ? apiReport.plies[i + 1].bestMoveUci
          : null;
      final evalAfter = EngineEvaluation(
        centipawns: p.evalAfterCp,
        mateIn: p.mateAfter,
        bestMoveUci: nextBest,
        pv: nextBest != null ? [nextBest] : const [],
        depth: 12,
      );

      final fenKey = normalizeFen4(p.fenBefore);
      final repMap = userRepertoireByFenKey?[fenKey];
      final isUserRep = repMap != null && repMap.containsKey(move.uci);
      String? expectedSan;
      if (repMap != null && repMap.isNotEmpty && !isUserRep) {
        expectedSan = repMap.values.first;
        if (firstDeviationPly == null) {
          firstDeviationPly = p.ply;
          deviationExpectedSan = expectedSan;
        }
      }

      final cls = switch (p.classification) {
        'book' => MoveClassification.book,
        'brilliant' => MoveClassification.brilliant,
        'great' => MoveClassification.great,
        'best' => MoveClassification.best,
        'good' => MoveClassification.good,
        'inaccuracy' => MoveClassification.inaccuracy,
        'mistake' => MoveClassification.mistake,
        'blunder' => MoveClassification.blunder,
        _ => MoveClassification.good,
      };

      VerdictConfidence confidence = VerdictConfidence.confident;
      try {
        final posBefore = parsedPly?.posBefore ??
            Chess.fromSetup(Setup.parseFen(p.fenBefore));
        confidence = assessConfidence(
          classification: cls,
          posBefore: posBefore,
          playedUci: move.uci,
          mover: side,
          centipawnLoss: p.centipawnLoss,
          evalBefore: evalBefore,
          evalAfter: evalAfter,
        );
      } catch (_) {
        confidence = ReviewConfidence.isJudgement(cls)
            ? VerdictConfidence.uncertain
            : VerdictConfidence.confident;
      }
      // A ply the server skipped (sample_rate > 1) copies the previous eval:
      // its verdict was never measured.
      if (!p.sampled && ReviewConfidence.isJudgement(cls)) {
        confidence = VerdictConfidence.uncertain;
      }

      analyzed.add(
        AnalyzedMove(
          ply: p.ply,
          san: p.san,
          uci: move.uci,
          move: move,
          fenBefore: p.fenBefore,
          fenAfter: p.fenAfter,
          moverSide: side,
          evalBefore: evalBefore,
          evalAfter: evalAfter,
          centipawnLoss: p.centipawnLoss,
          bestMoveUci: p.bestMoveUci,
          classification: cls,
          isOnlyMove: cls == MoveClassification.brilliant && p.ply > 6,
          isUserRepertoireMove: isUserRep,
          expectedTheorySan: expectedSan,
          confidence: confidence,
        ),
      );

      try {
        if (p.bestMoveUci != null && p.bestMoveUci!.isNotEmpty) {
          ChessMindRustBridge.instance.putCachedEval(
            p.fenBefore,
            evalCp: p.evalBeforeCp,
            mateIn: p.mateBefore,
            bestMove: p.bestMoveUci!,
            pv: [p.bestMoveUci!],
            depth: 12,
          );
        }
      } catch (_) {}
    }

    final srvInit = apiReport.initialEval;
    final firstPly = apiReport.plies.isNotEmpty ? apiReport.plies.first : null;
    final initEval = srvInit != null
        ? EngineEvaluation(
            centipawns: srvInit.evalCp,
            mateIn: srvInit.mateIn,
            bestMoveUci: srvInit.bestMoveUci,
            pv: srvInit.bestMoveUci != null
                ? [srvInit.bestMoveUci!]
                : const [],
            depth: srvInit.depth,
          )
        : (firstPly != null
            ? EngineEvaluation(
                centipawns: firstPly.evalBeforeCp,
                mateIn: firstPly.mateBefore,
                bestMoveUci: firstPly.bestMoveUci,
                pv: firstPly.bestMoveUci != null
                    ? [firstPly.bestMoveUci!]
                    : const [],
                depth: 12,
              )
            : const EngineEvaluation(centipawns: 20, depth: 10));

    if (firstDeviationPly == null && apiReport.firstTheoryDeviation != null) {
      firstDeviationPly = apiReport.firstTheoryDeviation!.ply;
      final expectedUci = apiReport.firstTheoryDeviation!.expectedUci;
      if (expectedUci.isNotEmpty) {
        deviationExpectedSan ??= expectedUci;
      }
    }

    final effUserSide = userSide ?? Side.white;
    final effUserRating = userRating ??
        (effUserSide == Side.white ? parsed?.whiteElo : parsed?.blackElo);
    final effOppRating =
        effUserSide == Side.white ? parsed?.blackElo : parsed?.whiteElo;

    return GameReviewReport(
      whiteName: apiReport.whiteName,
      blackName: apiReport.blackName,
      result: apiReport.result,
      initialFen: apiReport.initialFen,
      initialEval: initEval,
      moves: analyzed,
      whiteAccuracy: apiReport.accuracyWhite,
      blackAccuracy: apiReport.accuracyBlack,
      whiteOpeningAccuracy: apiReport.whiteOpeningAccuracy,
      whiteMiddlegameAccuracy: apiReport.whiteMiddlegameAccuracy,
      whiteEndgameAccuracy: apiReport.whiteEndgameAccuracy,
      blackOpeningAccuracy: apiReport.blackOpeningAccuracy,
      blackMiddlegameAccuracy: apiReport.blackMiddlegameAccuracy,
      blackEndgameAccuracy: apiReport.blackEndgameAccuracy,
      highlights: _extractHighlights(analyzed),
      badges: _computeBadges(
        result: apiReport.result,
        totalPlies: analyzed.length,
        userSide: effUserSide,
        userAccuracy: effUserSide == Side.white
            ? apiReport.accuracyWhite
            : apiReport.accuracyBlack,
        userRating: effUserRating,
        opponentRating: effOppRating,
      ),
      firstTheoryDeviationPly: firstDeviationPly,
      theoryDeviationExpectedSan: deviationExpectedSan,
      openingName: openingName ?? parsed?.openingName,
    );
  }

  /// Extracts up to 3 key game moments (only move, turning point, checkmate).
  static List<GameHighlight> extractHighlights(List<AnalyzedMove> moves) =>
      _extractHighlights(moves);

  static List<GameHighlight> _extractHighlights(List<AnalyzedMove> moves) {
    final highlights = <GameHighlight>[];
    final usedPlies = <int>{};

    // 1) Brilliant / Great / Only Move highlight
    for (final m in moves) {
      if (m.verdictWithheld) continue;
      if (m.isOnlyMove ||
          m.classification == MoveClassification.brilliant ||
          m.classification == MoveClassification.great) {
        usedPlies.add(m.ply);
        highlights.add(
          GameHighlight(
            kind: m.san.endsWith('#')
                ? GameHighlightKind.checkmateFinish
                : GameHighlightKind.onlyMove,
            ply: m.ply,
            san: m.san,
            moverSide: m.moverSide,
            titleAr: m.san.endsWith('#') ? 'كش مات الحسم' : 'النقلة الوحيدة (!)',
            titleEn: m.san.endsWith('#') ? 'Checkmate Finish' : 'Only Move (!)',
            subtitleAr: 'نقلة \u2066${m.san}\u2069 حافظت على التفوق الحاسم',
            subtitleEn: '${m.san} found the sole winning continuation',
          ),
        );
        if (highlights.length >= 2) break;
      }
    }

    // 2) Largest win-probability swing (Turning Point / Decisive Blunder)
    AnalyzedMove? maxSwingMove;
    var maxSwing = 0.0;
    for (final m in moves) {
      final wBefore = m.evalBefore.whiteWinProbability() * 100.0;
      final wAfter = m.evalAfter.whiteWinProbability() * 100.0;
      final swing = (wAfter - wBefore).abs();
      if (swing > maxSwing && !usedPlies.contains(m.ply)) {
        maxSwing = swing;
        maxSwingMove = m;
      }
    }
    if (maxSwingMove != null && maxSwing >= 18.0 && highlights.length < 3) {
      usedPlies.add(maxSwingMove.ply);
      final isBlunder = maxSwingMove.isConfidentError &&
          (maxSwingMove.classification == MoveClassification.blunder ||
              maxSwingMove.classification == MoveClassification.mistake);
      highlights.add(
        GameHighlight(
          kind: isBlunder
              ? GameHighlightKind.decisiveBlunder
              : GameHighlightKind.turningPoint,
          ply: maxSwingMove.ply,
          san: maxSwingMove.san,
          moverSide: maxSwingMove.moverSide,
          titleAr: isBlunder ? 'نقطة التحوّل (غلطة)' : 'نقطة التحوّل الحاسمة',
          titleEn: isBlunder ? 'Decisive Mistake' : 'Turning Point',
          subtitleAr:
              'نقلة \u2066${maxSwingMove.san}\u2069 قلبت فرص الفوز بنسبة ${maxSwing.round()}%',
          subtitleEn:
              '${maxSwingMove.san} shifted win chances by ${maxSwing.round()}%',
        ),
      );
    }

    // 3) Checkmate finish if not already captured
    if (moves.isNotEmpty &&
        moves.last.san.endsWith('#') &&
        !usedPlies.contains(moves.last.ply) &&
        highlights.length < 3) {
      final m = moves.last;
      highlights.add(
        GameHighlight(
          kind: GameHighlightKind.checkmateFinish,
          ply: m.ply,
          san: m.san,
          moverSide: m.moverSide,
          titleAr: 'كش مات النهاية',
          titleEn: 'Checkmate Finish',
          subtitleAr: 'حُسمت المباراة بنقلة \u2066${m.san}\u2069',
          subtitleEn: 'Game sealed cleanly with ${m.san}',
        ),
      );
    }

    return highlights;
  }

  static List<PostGameBadgeKind> _computeBadges({
    required String result,
    required int totalPlies,
    required Side userSide,
    required double userAccuracy,
    int? userRating,
    int? opponentRating,
  }) {
    final won = (userSide == Side.white && result == '1-0') ||
        (userSide == Side.black && result == '0-1');
    final badges = <PostGameBadgeKind>[];

    if (won &&
        userRating != null &&
        opponentRating != null &&
        opponentRating - userRating >= 100) {
      badges.add(PostGameBadgeKind.giantSlayer);
    }
    if (won && totalPlies > 0 && totalPlies <= 40) {
      badges.add(PostGameBadgeKind.sprinter);
    }
    if (totalPlies >= 80) {
      badges.add(PostGameBadgeKind.marathon);
    }
    if (userAccuracy >= 88.0 && totalPlies >= 16) {
      badges.add(PostGameBadgeKind.sharpshooter);
    }
    return badges;
  }
}

class ReviewController extends Notifier<ReviewState> {
  int _analysisToken = 0;
  bool _disposed = false;

  @override
  ReviewState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _analysisToken++;
    });
    return ReviewState(pgnInput: kSampleMasterGames.first.pgn);
  }

  void setPgnInput(String pgn) {
    state = state.copyWith(pgnInput: pgn, clearError: true);
  }

  Future<void> analyzePgn(
    String pgn, {
    bool forceReanalyze = false,
    int? initialPly,
    Side userSide = Side.white,
  }) async {
    if (!forceReanalyze) {
      final cached = ref.read(reviewCacheStoreProvider).get(pgn);
      if (cached != null) {
        final maxPly = cached.moves.length;
        state = state.copyWith(
          pgnInput: pgn,
          report: cached,
          selectedPly: (initialPly ?? 0).clamp(0, maxPly),
          isAnalyzing: false,
          analyzedCount: maxPly,
          totalPlies: maxPly,
          clearError: true,
        );
        return;
      }
    }
    final token = ++_analysisToken;
    final parsed = GameReviewService.parsePgnMoves(pgn);
    if (parsed == null) {
      state = state.copyWith(
        pgnInput: pgn,
        isAnalyzing: false,
        errorKey: 'invalidPgn',
      );
      return;
    }

    state = state.copyWith(
      pgnInput: pgn,
      isAnalyzing: true,
      analyzedCount: 0,
      totalPlies: parsed.plies.length,
      clearError: true,
    );

    Map<String, Map<String, String>>? repLookup;
    try {
      final openingsState = ref.read(openingsControllerProvider);
      final repLines = openingsState.repertoireLines;
      if (repLines.isNotEmpty) {
        repLookup = GameReviewService.buildRepertoireLookup(repLines);
      }
    } catch (_) {}

    int? userRating;
    try {
      userRating = ref.read(userStatsProvider).effectiveElo;
    } catch (_) {}

    try {
      final settings = ref.read(settingsProvider);
      if (settings.useCloudServer && !isFlutterTestEnv) {
        final api = ref.read(chessMindApiClientProvider);
        if (api.isConfigured && !api.isInOfflineCooldown) {
          final hasSess = await api.ensureSession();
          if (_disposed || token != _analysisToken) return;
          if (hasSess) {
            final cloudRes = await api.analyzeGame(
              pgn: pgn,
              depth: 12,
              movetimeMs: 140,
            );
            if (_disposed || token != _analysisToken) return;
            if (cloudRes.success &&
                cloudRes.data != null &&
                cloudRes.data!.plies.isNotEmpty) {
              final report = GameReviewService.fromServerReport(
                cloudRes.data!,
                pgn: pgn,
                userSide: userSide,
                userRepertoireByFenKey: repLookup,
                userRating: userRating,
              );
              ref.read(reviewCacheStoreProvider).put(pgn, report);
              ref.read(closedLoopTrainerServiceProvider).processReviewedGame(
                    report: report,
                    userSide: userSide,
                  );
              state = state.copyWith(
                report: report,
                selectedPly: (initialPly ?? 0).clamp(0, report.moves.length),
                isAnalyzing: false,
              );
              ref.read(guidedChainProgressProvider.notifier).markDone('review_game');
              return;
            }
          }
        }
      }

      final engine = ref.read(chessEngineProvider);
      final report = await GameReviewService.analyzePgn(
        pgn: pgn,
        engine: engine,
        depth: engine.isNativeStockfish ? 10 : 4,
        moveTimeMs: engine.isNativeStockfish ? 160 : 95,
        isCancelled: () => token != _analysisToken,
        userSide: userSide,
        userRepertoireByFenKey: repLookup,
        userRating: userRating,
        onProgress: (done, total) {
          if (!_disposed && token == _analysisToken) {
            state = state.copyWith(analyzedCount: done, totalPlies: total);
          }
        },
      );
      if (!_disposed && token == _analysisToken) {
        ref.read(reviewCacheStoreProvider).put(pgn, report);
        ref.read(closedLoopTrainerServiceProvider).processReviewedGame(
              report: report,
              userSide: userSide,
            );
        state = state.copyWith(
          report: report,
          selectedPly: (initialPly ?? 0).clamp(0, report.moves.length),
          isAnalyzing: false,
        );
        ref.read(guidedChainProgressProvider.notifier).markDone('review_game');
      }
    } on FormatException {
      if (!_disposed && token == _analysisToken) {
        state = state.copyWith(isAnalyzing: false, errorKey: 'invalidPgn');
      }
    } on ArgumentError {
      if (!_disposed && token == _analysisToken) {
        state = state.copyWith(isAnalyzing: false, errorKey: 'invalidPgn');
      }
    } catch (_) {
      if (!_disposed && token == _analysisToken) {
        state = state.copyWith(isAnalyzing: false, errorKey: 'analysisFailed');
      }
    }
  }

  void selectPly(int ply) {
    final maxPly = state.report?.moves.length ?? 0;
    state = state.copyWith(selectedPly: ply.clamp(0, maxPly));
  }

  void flipBoard() {
    state = state.copyWith(orientation: state.orientation.opposite);
  }

  void cancelAnalysis() {
    _analysisToken++;
    state = state.copyWith(isAnalyzing: false);
  }

  void clearReport() {
    _analysisToken++;
    state = const ReviewState(pgnInput: '');
  }
}

final reviewControllerProvider =
    NotifierProvider<ReviewController, ReviewState>(ReviewController.new);
