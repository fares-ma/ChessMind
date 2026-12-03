import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/chess_engine_service.dart';
import '../../core/theme/app_theme.dart';
import '../../data/sample_games_data.dart';

enum MoveClassification {
  brilliant('brilliant', '!!', Color(0xFF22D3EE)),
  best('best', '★', AppColors.emerald),
  book('book', '📖', Color(0xFFA78BFA)),
  good('good', '✓', Color(0xFF4ADE80)),
  inaccuracy('inaccuracy', '?!', AppColors.amber),
  mistake('mistake', '?', AppColors.orange),
  blunder('blunder', '??', AppColors.coral);

  const MoveClassification(this.key, this.symbol, this.color);

  final String key;
  final String symbol;
  final Color color;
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
  });

  final String whiteName;
  final String blackName;
  final String result;
  final String initialFen;
  final EngineEvaluation initialEval;
  final List<AnalyzedMove> moves;
  final double whiteAccuracy;
  final double blackAccuracy;

  int countFor(Side side, MoveClassification cls) =>
      moves.where((m) => m.moverSide == side && m.classification == cls).length;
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
    if (selectedPly <= 0) {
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
    if (selectedPly <= 0) return rep.initialEval;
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
  static double _winPct(EngineEvaluation eval, Side side) {
    final wProb = eval.whiteWinProbability();
    return side == Side.white ? wProb * 100.0 : (1.0 - wProb) * 100.0;
  }

  static double _moveAccuracyFromWinDrop(double winDrop) {
    final clamped = math.max(0.0, winDrop);
    return (103.1668 * math.exp(-0.04354 * clamped) - 3.1669).clamp(0.0, 100.0);
  }

  static MoveClassification classify({
    required int ply,
    required int centipawnLoss,
    required bool isBestMove,
    required bool gaveMate,
    required double winDrop,
  }) {
    if (gaveMate || (isBestMove && centipawnLoss == 0 && ply > 8 && winDrop <= 0.5)) {
      return ply > 12 && gaveMate ? MoveClassification.brilliant : MoveClassification.best;
    }
    if (ply <= 4 && centipawnLoss <= 30) return MoveClassification.book;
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
    List<({Move move, String san, String fenBefore, String fenAfter, Side side})> plies,
  })? parsePgnMoves(String rawPgn) {
    final trimmed = rawPgn.trim();
    if (trimmed.isEmpty) return null;

    final game = PgnGame.parsePgn(trimmed);
    var pos = PgnGame.startingPosition(game.headers);
    final initialFen = pos.fen;
    final plies = <({Move move, String san, String fenBefore, String fenAfter, Side side})>[];

    for (final node in game.moves.mainline()) {
      final move = pos.parseSan(node.san);
      if (move == null) break;
      final norm = move is NormalMove ? pos.normalizeMove(move) : move;
      final fenBefore = pos.fen;
      final mover = pos.turn;
      final (nextPos, san) = pos.makeSan(norm);
      plies.add((
        move: norm,
        san: san,
        fenBefore: fenBefore,
        fenAfter: nextPos.fen,
        side: mover,
      ));
      pos = nextPos;
    }

    if (plies.isEmpty) return null;

    return (
      white: game.headers['White'] ?? 'White',
      black: game.headers['Black'] ?? 'Black',
      result: game.headers['Result'] ?? '*',
      initialFen: initialFen,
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
  }) async {
    final parsed = parsePgnMoves(pgn);
    if (parsed == null) {
      throw FormatException('invalid_pgn');
    }

    final total = parsed.plies.length;
    final evals = <EngineEvaluation>[];

    final initEval = await engine.evaluate(
      parsed.initialFen,
      depth: depth,
      moveTimeMs: moveTimeMs,
    );
    evals.add(initEval);
    onProgress?.call(0, total);

    for (var i = 0; i < total; i++) {
      if (isCancelled?.call() == true) {
        throw StateError('cancelled');
      }
      final ply = parsed.plies[i];
      final ev = await engine.evaluate(
        ply.fenAfter,
        depth: depth,
        moveTimeMs: moveTimeMs,
      );
      evals.add(ev);
      onProgress?.call(i + 1, total);
    }

    final analyzed = <AnalyzedMove>[];
    final whiteAccuracies = <double>[];
    final blackAccuracies = <double>[];

    for (var i = 0; i < total; i++) {
      final ply = parsed.plies[i];
      final evalBefore = evals[i];
      final evalAfter = evals[i + 1];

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

      final bestUci = evalBefore.bestMoveUci;
      final playedUci = ply.move.uci;
      final isBest = bestUci != null && bestUci == playedUci;
      final gaveMate = ply.san.endsWith('#');

      final cls = classify(
        ply: i + 1,
        centipawnLoss: cpl,
        isBestMove: isBest,
        gaveMate: gaveMate,
        winDrop: winDrop,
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
        ),
      );
    }

    double avg(List<double> values) => values.isEmpty
        ? 100.0
        : (values.reduce((a, b) => a + b) / values.length).clamp(0.0, 100.0);

    return GameReviewReport(
      whiteName: parsed.white,
      blackName: parsed.black,
      result: parsed.result,
      initialFen: parsed.initialFen,
      initialEval: initEval,
      moves: analyzed,
      whiteAccuracy: avg(whiteAccuracies),
      blackAccuracy: avg(blackAccuracies),
    );
  }
}

class ReviewController extends Notifier<ReviewState> {
  int _analysisToken = 0;

  @override
  ReviewState build() {
    return ReviewState(pgnInput: kSampleMasterGames.first.pgn);
  }

  void setPgnInput(String pgn) {
    state = state.copyWith(pgnInput: pgn, clearError: true);
  }

  Future<void> analyzePgn(String pgn) async {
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

    try {
      final engine = ref.read(chessEngineProvider);
      final report = await GameReviewService.analyzePgn(
        pgn: pgn,
        engine: engine,
        depth: engine.isNativeStockfish ? 9 : 2,
        moveTimeMs: engine.isNativeStockfish ? 140 : null,
        isCancelled: () => token != _analysisToken,
        onProgress: (done, total) {
          if (token == _analysisToken) {
            state = state.copyWith(analyzedCount: done, totalPlies: total);
          }
        },
      );
      if (token == _analysisToken) {
        state = state.copyWith(
          report: report,
          selectedPly: 0,
          isAnalyzing: false,
        );
      }
    } catch (_) {
      if (token == _analysisToken) {
        state = state.copyWith(isAnalyzing: false, errorKey: 'invalidPgn');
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
