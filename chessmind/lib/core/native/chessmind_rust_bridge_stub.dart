class RustCachedEval {
  const RustCachedEval({
    this.evalCp,
    this.mateIn,
    required this.depth,
    required this.bestMove,
    required this.pv,
  });

  final int? evalCp;
  final int? mateIn;
  final int depth;
  final String bestMove;
  final List<String> pv;
}

class RustMoveAnalysis {
  const RustMoveAnalysis({
    required this.classification,
    required this.badge,
    required this.accuracy,
    required this.cpl,
    required this.winProbDelta,
    required this.primaryMotif,
    required this.voiceClipKey,
    required this.motifs,
    required this.highlightSquares,
    required this.headlineAr,
    required this.headlineEn,
    required this.reasonAr,
    required this.reasonEn,
  });

  final String classification;
  final String badge;
  final double accuracy;
  final int cpl;
  final double winProbDelta;
  final String primaryMotif;
  final String voiceClipKey;
  final List<String> motifs;
  final List<String> highlightSquares;
  final String headlineAr;
  final String headlineEn;
  final String reasonAr;
  final String reasonEn;

  String headline(bool isAr) => isAr ? headlineAr : headlineEn;
  String reason(bool isAr) => isAr ? reasonAr : reasonEn;
}

class ChessMindRustBridge {
  ChessMindRustBridge._();

  static final ChessMindRustBridge instance = ChessMindRustBridge._();

  bool get isAvailable => false;

  bool get isBossAvailable => false;

  int openPositionCache(String filePath) => -1;

  RustCachedEval? getCachedEval(String fen) => null;

  void putCachedEval(
    String fen, {
    int? evalCp,
    int? mateIn,
    required String bestMove,
    required List<String> pv,
    required int depth,
  }) {}

  int flushPositionCache() => 0;

  Map<String, int> cacheStats() => const {'entries': 0, 'hits': 0, 'misses': 0};

  RustMoveAnalysis? analyzeMove({
    required String fenBefore,
    required String moveUci,
    String bestMoveUci = '',
    int? evalBeforeCp,
    int? mateBefore,
    int? evalAfterCp,
    int? mateAfter,
    bool isBook = false,
  }) => null;

  Map<String, dynamic>? analyzeGamesTsv(String tsv, String username) => null;

  Map<String, dynamic>? bossInitStage(String stageId, String difficulty) => null;

  Map<String, dynamic>? bossLegalActions(String stateJson) => null;

  Map<String, dynamic>? bossApplyAction(String stateJson, String actionJson) => null;

  Map<String, dynamic>? bossBestMove(
    String stateJson,
    String difficulty, {
    int budgetMs = 180,
  }) => null;
}
