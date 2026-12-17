import '../../../data/openings_data.dart';

/// What a flash item asks the user to do.
enum FlashItemMode {
  /// A never-learned line: guided -> unguided -> fix mistakes -> replay.
  learn,

  /// A learned line, started at its first due position.
  review,

  /// One position of a rank test (single answer).
  rankTest,
}

/// Steps of the learn phase.
enum LearnPhase { guided, unguided, fixMistakes, replay }

extension LearnPhaseText on LearnPhase {
  int get step => index + 1;

  String title(bool isAr) => switch (this) {
        LearnPhase.guided => isAr ? 'تعلّم بالسهم' : 'Learn with arrows',
        LearnPhase.unguided => isAr ? 'العب من الذاكرة' : 'Play from memory',
        LearnPhase.fixMistakes =>
          isAr ? 'صحّح أخطاءك' : 'Fix your mistakes',
        LearnPhase.replay => isAr ? 'أعد الخط كاملاً' : 'Replay the full line',
      };

  String instruction(bool isAr) => switch (this) {
        LearnPhase.guided => isAr
            ? 'السهم يريك النقلة؛ العبها بنفسك.'
            : 'The arrow shows the move; play it yourself.',
        LearnPhase.unguided => isAr
            ? 'الآن بدون أسهم: العب الخط من الذاكرة.'
            : 'No arrows now: play the line from memory.',
        LearnPhase.fixMistakes => isAr
            ? 'راجع النقلات التي أخطأت فيها فقط.'
            : 'Review only the moves you got wrong.',
        LearnPhase.replay => isAr
            ? 'العب الخط كاملاً مرة أخيرة لتثبيته.'
            : 'Play the whole line one last time to lock it in.',
      };
}

/// The user's choice at session start.
enum OpeningSessionMode { rehearse, discover, rankTest }

class FlashItem {
  const FlashItem({
    required this.line,
    required this.mode,
    this.startPly = 0,
    this.fen = '',
    this.isRequeued = false,
  });

  final OpeningLine line;
  final FlashItemMode mode;

  /// Review: first due ply (or missed ply if re-queued). Rank test: ply of the tested position.
  final int startPly;

  /// Rank test: FEN of the tested position.
  final String fen;

  /// True when this item was re-queued in-session after a mistake or hint.
  final bool isRequeued;
}

/// Shown at the end of every session.
class OpeningSessionSummary {
  const OpeningSessionSummary({
    required this.mode,
    required this.newLinesLearned,
    required this.linesTrained,
    required this.positionsReviewed,
    required this.correct,
    required this.alternatives,
    required this.mistakes,
    required this.masteryBefore,
    required this.masteryAfter,
    this.nextDueAt,
    this.rankTestTotal = 0,
    this.rankTestCorrect = 0,
    this.rankTestPassed = false,
    this.rankTestXp = 0,
    this.rankTestRank = 0,
  });

  final OpeningSessionMode mode;
  final int newLinesLearned;
  final int linesTrained;
  final int positionsReviewed;
  final int correct;
  final int alternatives;
  final int mistakes;

  /// Sum of 0–10 line mastery over the lines touched in the session.
  final int masteryBefore;
  final int masteryAfter;
  final DateTime? nextDueAt;
  final int rankTestTotal;
  final int rankTestCorrect;
  final bool rankTestPassed;
  final int rankTestXp;
  final int rankTestRank;

  int get masteryDelta => masteryAfter - masteryBefore;

  int get accuracyPct {
    final total = correct + mistakes;
    return total == 0 ? 0 : ((correct * 100) / total).round();
  }
}
