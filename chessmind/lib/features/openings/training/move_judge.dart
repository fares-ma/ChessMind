import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../../../core/engine/chess_engine_service.dart';
import '../../../data/opening_stats_loader.dart';

/// What kind of move the user played compared with the line being drilled.
enum MoveVerdictKind {
  /// The move of the line being drilled.
  expected,

  /// Not this line's move, but a move saved in another repertoire line from
  /// the same position.
  repertoire,

  /// The best-scoring popular move in the opening book.
  recommended,

  /// The engine's first choice (when an engine evaluation is available).
  engineBest,

  /// Any other move that is in the opening book / ECO tree.
  book,

  /// A move outside the book that costs evaluation.
  mistake,
}

class MoveVerdict {
  const MoveVerdict({
    required this.kind,
    required this.playedUci,
    required this.playedSan,
    this.cpLoss,
    this.bookShare,
    this.refutationReplyUci,
    this.refutationReasonAr,
    this.refutationReasonEn,
  });

  final MoveVerdictKind kind;
  final String playedUci;
  final String playedSan;

  /// Estimated evaluation cost in centipawns (only for [MoveVerdictKind.mistake]).
  final int? cpLoss;

  /// Share (0..1) of book games that chose the played move, when known.
  final double? bookShare;

  /// Punishing opponent reply UCI when a causal mistake refutation is known.
  final String? refutationReplyUci;

  /// Concise Arabic explanation of why the move is punished.
  final String? refutationReasonAr;

  /// Concise English explanation of why the move is punished.
  final String? refutationReasonEn;

  MoveVerdict withRefutation({
    String? replyUci,
    String? reasonAr,
    String? reasonEn,
  }) =>
      MoveVerdict(
        kind: kind,
        playedUci: playedUci,
        playedSan: playedSan,
        cpLoss: cpLoss,
        bookShare: bookShare,
        refutationReplyUci: replyUci ?? refutationReplyUci,
        refutationReasonAr: reasonAr ?? refutationReasonAr,
        refutationReasonEn: reasonEn ?? refutationReasonEn,
      );

  bool get isCorrect => kind == MoveVerdictKind.expected;

  /// A playable move that simply is not the one stored for this line: it must
  /// not count as a failure (no mistake card, no lapse).
  bool get isAlternative =>
      kind == MoveVerdictKind.repertoire ||
      kind == MoveVerdictKind.recommended ||
      kind == MoveVerdictKind.engineBest ||
      kind == MoveVerdictKind.book;

  /// The user may adopt the played move as their new repertoire move.
  bool get canSwitchLine =>
      kind == MoveVerdictKind.recommended ||
      kind == MoveVerdictKind.engineBest ||
      kind == MoveVerdictKind.book;

  String title(bool isAr) => switch (kind) {
        MoveVerdictKind.expected => isAr ? 'صحيح' : 'Correct',
        MoveVerdictKind.repertoire =>
          isAr ? 'نقلة من افتتاحياتك' : 'Saved repertoire move',
        MoveVerdictKind.recommended => isAr ? 'نقلة موصى بها' : 'Recommended move',
        MoveVerdictKind.engineBest =>
          isAr ? 'أفضل نقلة للمحرك' : "Engine's best move",
        MoveVerdictKind.book => isAr ? 'نقلة افتتاحية' : 'Book move',
        MoveVerdictKind.mistake => isAr ? 'خطأ' : 'Mistake',
      };

  String message(bool isAr) {
    final san = playedSan;
    switch (kind) {
      case MoveVerdictKind.expected:
        return isAr
            ? 'أحسنت، $san هي نقلة هذا التفريع.'
            : 'Well done, $san is the move of this line.';
      case MoveVerdictKind.repertoire:
        return isAr
            ? '$san محفوظة في تفريع آخر من افتتاحياتك، لكن هذا المسار يكمل بنقلة مختلفة. حاول مرة أخرى.'
            : '$san is saved in another line of your repertoire, but this line continues differently. Try again.';
      case MoveVerdictKind.recommended:
        return isAr
            ? '$san تسجّل أعلى نتائج في الافتتاح، لكنها ليست نقلة افتتاحياتك هنا. حاول مرة أخرى أو انتقل لهذا التفريع.'
            : '$san scores best in the opening book, but it is not your repertoire move. Try again or switch to this line.';
      case MoveVerdictKind.engineBest:
        return isAr
            ? '$san هي اختيار المحرك الأول، لكن افتتاحياتك تلعب نقلة أخرى. حاول مرة أخرى أو انتقل لهذا التفريع.'
            : "$san is the engine's first choice, but your repertoire plays something else. Try again or switch to this line.";
      case MoveVerdictKind.book:
        return isAr
            ? '$san نقلة افتتاحية صحيحة، لكنها ليست نقلة مسارك هنا. حاول مرة أخرى أو انتقل لهذا التفريع.'
            : '$san is a valid book move, but not your repertoire move. Try again or switch to this line.';
      case MoveVerdictKind.mistake:
        final reason = isAr ? refutationReasonAr : refutationReasonEn;
        if (reason != null && reason.trim().isNotEmpty) {
          return reason.trim();
        }
        final cp = cpLoss;
        if (cp != null && cp > 0) {
          final pawns = (cp / 100).toStringAsFixed(1);
          return isAr
              ? '$san نقلة غير دقيقة تكلفك أفضلية واضحة (نحو $pawns). جرّب نقلة أخرى أو استخدم التلميح.'
              : '$san is a mistake costing a clear edge (~$pawns). Try again or use a hint.';
        }
        return isAr
            ? '$san ليست ضمن النقلات الموصى بها هنا. حاول مرة أخرى أو استخدم التلميح.'
            : '$san is not a book move here. Try again or use a hint.';
    }
  }
}

/// Expected score (0..1) of a book move for the side to move.
double? bookScoreFor(OpeningMoveStat m, Side mover) {
  final total = m.totalGames;
  if (total <= 0) return null;
  final wins = mover == Side.white ? m.whiteWins : m.blackWins;
  return (wins + 0.5 * m.draws) / total;
}

/// Converts an expected score into a centipawn-like number.
int scoreToCp(double score) {
  final p = score.clamp(0.03, 0.97);
  return (400 * math.log(p / (1 - p)) / math.ln10).round();
}

/// Moves with at least this share of the position's games count as book.
const double kBookShareThreshold = 0.01;

/// Classifies [playedUci] in [pos] against the line move [expectedUci].
///
/// [repertoireMoves] are moves saved for this exact position in OTHER
/// repertoire lines. [bookMoves] are the opening-book statistics of the
/// position, [ecoMoves] the moves of the ECO tree. [engineBestUci] and
/// [engineCpLoss] are optional engine results.
MoveVerdict judgeOpeningMove({
  required Position pos,
  required String expectedUci,
  required String playedUci,
  Set<String> repertoireMoves = const <String>{},
  List<OpeningMoveStat> bookMoves = const <OpeningMoveStat>[],
  Set<String> ecoMoves = const <String>{},
  String? engineBestUci,
  int? engineCpLoss,
}) {
  String san = playedUci;
  final parsed = Move.parse(playedUci);
  if (parsed != null && pos.isLegal(parsed)) {
    final norm = parsed is NormalMove ? pos.normalizeMove(parsed) : parsed;
    san = pos.makeSan(norm).$2;
  }

  bool same(String a, String b) => isSameMove(pos, a, b);

  if (same(playedUci, expectedUci)) {
    return MoveVerdict(
      kind: MoveVerdictKind.expected,
      playedUci: playedUci,
      playedSan: san,
    );
  }

  final totalGames = bookMoves.fold<int>(0, (s, m) => s + m.totalGames);
  OpeningMoveStat? playedStat;
  OpeningMoveStat? expectedStat;
  for (final m in bookMoves) {
    if (playedStat == null && same(m.uci, playedUci)) playedStat = m;
    if (expectedStat == null && same(m.uci, expectedUci)) expectedStat = m;
  }
  final share = (playedStat != null && totalGames > 0)
      ? playedStat.totalGames / totalGames
      : null;

  if (repertoireMoves.any((m) => same(m, playedUci))) {
    return MoveVerdict(
      kind: MoveVerdictKind.repertoire,
      playedUci: playedUci,
      playedSan: san,
      bookShare: share,
    );
  }

  // Recommended = best-scoring move among the popular ones (>= 5% share).
  OpeningMoveStat? recommended;
  double bestScore = -1;
  for (final m in bookMoves) {
    if (totalGames <= 0 || m.totalGames / totalGames < 0.05) continue;
    final sc = bookScoreFor(m, pos.turn) ?? -1;
    if (sc > bestScore) {
      bestScore = sc;
      recommended = m;
    }
  }
  if (recommended != null && same(recommended.uci, playedUci)) {
    return MoveVerdict(
      kind: MoveVerdictKind.recommended,
      playedUci: playedUci,
      playedSan: san,
      bookShare: share,
    );
  }

  if (engineBestUci != null &&
      engineBestUci.isNotEmpty &&
      same(engineBestUci, playedUci)) {
    return MoveVerdict(
      kind: MoveVerdictKind.engineBest,
      playedUci: playedUci,
      playedSan: san,
      bookShare: share,
    );
  }

  final inBook = (share != null && share >= kBookShareThreshold) ||
      ecoMoves.any((m) => same(m, playedUci));
  // A book move that the engine flags as a clear error is still a mistake.
  if (inBook && (engineCpLoss == null || engineCpLoss < 120)) {
    return MoveVerdict(
      kind: MoveVerdictKind.book,
      playedUci: playedUci,
      playedSan: san,
      bookShare: share,
    );
  }
  // Sound non-book alternatives within 45 cp (0.45 pawn) should not be penalized
  // as opening mistakes or trigger Mistake Flashcard creation.
  if (engineCpLoss != null && engineCpLoss <= 45) {
    return MoveVerdict(
      kind: MoveVerdictKind.book,
      playedUci: playedUci,
      playedSan: san,
      cpLoss: engineCpLoss,
      bookShare: share,
    );
  }

  int? cp = engineCpLoss;
  if (cp == null && playedStat != null && expectedStat != null) {
    final a = bookScoreFor(expectedStat, pos.turn);
    final b = bookScoreFor(playedStat, pos.turn);
    if (a != null && b != null) {
      cp = math.max(0, scoreToCp(a) - scoreToCp(b));
    }
  }
  return MoveVerdict(
    kind: MoveVerdictKind.mistake,
    playedUci: playedUci,
    playedSan: san,
    cpLoss: cp,
    bookShare: share,
  );
}

/// Centipawn loss of [playedUci] vs [expectedUci] for the side to move, given
/// White-perspective evaluations of the two resulting positions.
int cpLossFromEvals({
  required Side mover,
  required int evalAfterExpectedWhite,
  required int evalAfterPlayedWhite,
}) {
  final diff = evalAfterExpectedWhite - evalAfterPlayedWhite;
  final forMover = mover == Side.white ? diff : -diff;
  return math.max(0, forMover);
}
