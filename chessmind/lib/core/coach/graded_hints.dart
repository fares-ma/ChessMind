/// Graded hints (improvement plan, Phase 1 item 6):
///
/// * stage 1 — the **idea**: a verified motif (puzzle theme tag) or a fact
///   computed from the position with dartchess (mate in one, the solution
///   line ends in mate, the move gives check, wins an undefended piece …).
///   When nothing can be verified, a neutral thinking prompt is used — the
///   coach never claims an idea it cannot prove.
/// * stage 2 — the **piece**: the piece to move is circled.
/// * stage 3 — the **move**: an arrow shows the full move.
///
/// Scoring (documented in [HintScoring]) reduces the reward gradually.
library;

import 'package:dartchess/dartchess.dart';

import '../../data/puzzle_theme_catalog.dart';
import 'coach_phrases.dart';
import 'move_facts.dart';

/// Number of graded hint stages.
const int kMaxHintStage = 3;

/// What the stage-1 idea is based on (for tests / analytics).
enum HintIdeaKind {
  mateInOne,
  lineEndsInMate,
  engineMate,
  theme,
  check,
  winsUndefended,
  capture,
  promotion,
  attack,
  route,
  plan,
  neutral,
}

class HintIdea {
  const HintIdea(this.kind, this.line, {this.themeId});

  final HintIdeaKind kind;
  final CoachLine line;
  final String? themeId;
}

/// Egyptian one-liners for the catalog motifs (the Fusha / English teaching
/// text comes from the vetted catalog itself).
const Map<String, String> kThemeIdeaEgy = {
  'fork': 'نقلة واحدة بتهاجم حاجتين مع بعض، والخصم مش هيلحق ينقذ غير واحدة.',
  'pin': 'القطعة المتثبتة مش قادرة تتحرك من غير ما تكشف حاجة أغلى وراها، فهاجمها تاني.',
  'skewer': 'بتهاجم قطعة غالية، ولما تهرب بتاخد اللي وراها.',
  'discoveredAttack':
      'تحرّك قطعة فتفتح الطريق لقطعة تانية وراها، فيبقى عندك تهديدين بنقلة واحدة.',
  'doubleCheck': 'قطعتين بيكشّوا مع بعض، فمينفعش سد ولا أخد، والملك لازم يتحرك.',
  'xRayAttack': 'قطعة بتهاجم أو بتحمي مربع من ورا قطعة تانية على نفس الخط.',
  'deflection': 'خلّي المدافع يسيب مكانه، وبعدين اضرب اللي كان بيحميه.',
  'capturingDefender': 'خد القطعة اللي بتحمي الهدف، فالهدف يبقى مكشوف.',
  'intermezzo': 'قبل ما ترد بالأخد المتوقع، العب الأول نقلة إجبارية أقوى زي كش أو تهديد.',
  'clearance': 'شيل قطعتك من الطريق عشان تفتح مربع أو خط لقطعة تانية.',
  'sacrifice': 'اتنازل عن قطعة بمزاجك عشان تكسب حاجة أكبر: مات أو هجوم أو قطع أكتر.',
  'trappedPiece': 'فيه قطعة مالهاش مربعات آمنة، اقفل عليها وبعدين اكسبها.',
  'quietMove': 'مفيش كش ولا أخد، بس فيه تهديد الخصم مش هيقدر يصدّه.',
  'zugzwang': 'الخصم نفسه يعدّي الدور، بس أي نقلة هيلعبها هتبوّظ موقفه.',
  'attraction': 'اسحب قطعة للخصم، غالبًا الملك، لمربع تقدر تضربها فيه.',
  'interference': 'حط قطعة بين قطعتين للخصم عشان تقطع الخط اللي بينهم.',
  'hangingPiece': 'القطعة اللي مش محمية دي مادة ببلاش، دايمًا بُص على اللي اتساب من غير حماية.',
  'kingsideAttack': 'هات مهاجمين أكتر من المدافعين ناحية الملك، واكسر العساكر اللي قدامه.',
  'exposedKing': 'الملك اللي مالوش عساكر تحميه معرّض للكش، استغل ده.',
  'advancedPawn': 'العسكري القريب من الترقية بيقيّد الخصم، وكل ضربة بتبقى أقوى معاه.',
  'promotion': 'افتح الطريق ورقّي العسكري، وساعات الحصان أو الطابية أحسن من الوزير.',
  'mate': 'ابدأ دايمًا بالكش، ودوّر على الخط اللي ميسبش للملك مربع ولا سد ولا أخد.',
  'mateIn1': 'جرّب كل كش ممكن، واحد منهم مش هيسيب للملك أي مهرب.',
  'mateIn2': 'النقلة الأولى بتجبر الخصم على رد معيّن، والتانية مات.',
  'mateIn3': 'احسب كل رد إجباري للآخر، والكش بيضيّق اختيارات الخصم.',
  'backRankMate': 'الملك المحبوس ورا عساكره ممكن ياخد مات بطابية أو وزير على الصف الأخير.',
  'smotheredMate': 'الملك محاصر بقطعه، فكش واحد بالحصان يبقى مات.',
  'pawnEndgame': 'احسب بالظبط: المعارضة وقاعدة المربع والاختراق بيحسموا نهايات العساكر.',
  'rookEndgame': 'نشّط الطابية، واقطع طريق ملك الخصم، وخلّي الطابية ورا العساكر الحرة.',
  'bishopEndgame': 'حط عساكرك على لون مش بيتحكم فيه فيلك، واستخدم ملكك بنشاط.',
  'knightEndgame': 'الحصان مداه قصير، والشوكات والسباق مع العساكر الحرة بيحسموا النهاية.',
  'queenEndgame': 'الكش وأمان الملك هما الأساس: دوّر على كش دايم أو تبديل وزير إجباري.',
  'queenRookEndgame': 'القطع التقيلة مع بعض بتعمل شبكة مات حوالين الملك المكشوف.',
  'endgame': 'لما القطع تقل، نشاط الملك والعساكر الحرة بيبقوا أهم حاجة.',
  'opening': 'عاقب الغلطات بدري: القطع اللي ماطلعتش والملك اللي متبيّتش بيستاهلوا ضربة.',
};

/// Themes that only describe a phase or a broad picture: used as an idea only
/// when nothing more specific is verified.
const Set<String> _kBroadThemes = {
  'endgame',
  'opening',
  'kingsideAttack',
  'advancedPawn',
  'pawnEndgame',
  'rookEndgame',
  'bishopEndgame',
  'knightEndgame',
  'queenEndgame',
  'queenRookEndgame',
};

/// Mate-family tags: only trusted after the line itself is verified to end in
/// mate (handled by [HintIdeaKind.lineEndsInMate]).
const Set<String> _kMateThemes = {
  'mate',
  'mateIn1',
  'mateIn2',
  'mateIn3',
  'backRankMate',
  'smotheredMate',
};

HintIdea themeIdea(String themeId) {
  final info = kPuzzleThemeById[themeId]!;
  return HintIdea(
    HintIdeaKind.theme,
    CoachPhrases.ideaTheme(
      info.titleAr,
      info.teachAr,
      kThemeIdeaEgy[themeId],
      info.titleEn,
      info.teachEn,
    ),
    themeId: themeId,
  );
}

/// Idea derived only from the facts of the expected [move] in [pos].
HintIdea? moveFactIdea(Position pos, Move? move) {
  if (findMateInOne(pos) != null) {
    // Only claim "mate in one" when the expected move itself mates (another
    // mate in one existing while the lesson wants a different move would be
    // confusing) — or when no expected move is known.
    final f = moveFactsOf(pos, move);
    if (f == null || f.isMate) {
      return const HintIdea(HintIdeaKind.mateInOne, CoachPhrases.ideaMateInOne);
    }
  }
  final f = moveFactsOf(pos, move);
  if (f == null) return null;
  if (f.isMate) {
    return const HintIdea(HintIdeaKind.mateInOne, CoachPhrases.ideaMateInOne);
  }
  if (f.promotion != null) {
    return const HintIdea(HintIdeaKind.promotion, CoachPhrases.ideaPromotion);
  }
  if (f.isCapture && f.capturedWasUndefended && f.captured != Role.pawn) {
    return const HintIdea(
      HintIdeaKind.winsUndefended,
      CoachPhrases.ideaUndefended,
    );
  }
  if (f.givesCheck) {
    return const HintIdea(HintIdeaKind.check, CoachPhrases.ideaCheck);
  }
  if (f.isCapture) {
    return const HintIdea(HintIdeaKind.capture, CoachPhrases.ideaCapture);
  }
  final a = f.attacked;
  if (a == Role.queen || a == Role.rook) {
    return HintIdea(HintIdeaKind.attack, CoachPhrases.ideaAttack(a!));
  }
  return null;
}

/// Stage-1 idea for a puzzle at [pos] whose remaining solution is
/// [remainingLine] (player's move first) and whose tags are [tags].
HintIdea puzzleHintIdea({
  required Position pos,
  required List<String> remainingLine,
  required Iterable<String> tags,
}) {
  final expected =
      remainingLine.isEmpty ? null : Move.parse(remainingLine.first);

  // 1. The rest of the solution ends in checkmate (verified by playing it).
  final played = playUciLine(pos, remainingLine);
  if (played != null && played.isNotEmpty && played.last.isCheckmate) {
    final playerMoves = (remainingLine.length + 1) ~/ 2;
    if (playerMoves == 1) {
      return const HintIdea(HintIdeaKind.mateInOne, CoachPhrases.ideaMateInOne);
    }
    return HintIdea(
      HintIdeaKind.lineEndsInMate,
      CoachPhrases.ideaLineMate(playerMoves),
    );
  }

  // Any checkmate is accepted as a solution, so a mate in one (found by
  // exhaustive search) is always a true idea.
  if (findMateInOne(pos) != null) {
    return const HintIdea(HintIdeaKind.mateInOne, CoachPhrases.ideaMateInOne);
  }

  // 2. A specific motif tag of the puzzle (evidence: the dataset tag).
  final themes = catalogThemesOf(tags);
  for (final t in themes) {
    if (_kBroadThemes.contains(t) || _kMateThemes.contains(t)) continue;
    return themeIdea(t);
  }

  // 3. Facts of the expected move.
  final fact = moveFactIdea(pos, expected);
  if (fact != null) return fact;

  // 4. A broad tag (endgame type / phase) is still true evidence.
  for (final t in themes) {
    if (_kBroadThemes.contains(t)) return themeIdea(t);
  }
  return const HintIdea(HintIdeaKind.neutral, CoachPhrases.ideaNeutral);
}

/// Stage-1 idea for an exercise with a known [expected] move (lessons,
/// endgame drills). [engineMateIn] is the engine's mate distance for the
/// side to move (positive), when known.
HintIdea exerciseHintIdea({
  required Position? pos,
  required Move? expected,
  int? engineMateIn,
  CoachLine? fallback,
}) {
  if (pos != null) {
    final fact = moveFactIdea(pos, expected);
    if (fact != null) return fact;
    if (engineMateIn != null && engineMateIn > 1) {
      return HintIdea(
        HintIdeaKind.engineMate,
        CoachPhrases.ideaEngineMate(engineMateIn),
      );
    }
  }
  if (fallback != null) return HintIdea(HintIdeaKind.plan, fallback);
  return const HintIdea(HintIdeaKind.neutral, CoachPhrases.ideaNeutral);
}

/// Text for hint [stage] (1..3) given the idea and the expected move.
CoachLine hintStageLine({
  required int stage,
  required HintIdea idea,
  required Position? pos,
  required NormalMove? expected,
}) {
  if (stage <= 1 || expected == null) return idea.line;
  Role? role;
  String? moveSan;
  if (pos != null) {
    final f = moveFactsOf(pos, expected);
    role = f?.role;
    moveSan = f?.san;
  }
  if (stage == 2) {
    return role != null ? CoachPhrases.hintPiece(role) : idea.line;
  }
  return CoachPhrases.hintMove(moveSan ?? expected.uci);
}

/// Scoring rules for graded hints and wrong moves (non-farmable: every award
/// is tied to a first, persisted result elsewhere).
///
/// * Credit per hint stage: none 100 %, idea 75 %, piece 50 %, move 0 %
///   (= counts as a miss, as before).
/// * Credit per wrong move: none 100 %, one 50 %, two or more 25 %.
/// * The attempt's credit is the minimum of the two.
///
/// Puzzles: the **rating** rule is unchanged — any hint or wrong move makes
/// the attempt a rated miss (recorded once per puzzle id, persisted). Only
/// the XP is graded: clean first solve 15 XP; a helped solve earns
/// 2 XP (the miss) + round(13 × credit) — idea 12, piece 9, move 2;
/// one wrong move 9, two or more 5; "Show solution" 2.
///
/// Lessons: XP is granted once per lesson (first completion only). Each
/// exercise step scores its hint credit (wrong moves are free — the coach
/// shows why and lets you retry); lesson XP = round(reward × mean credit),
/// at least 20 % of the reward for finishing.
///
/// Endgame drills: the idea and piece hints are free; once the move is shown
/// (stage 3) the attempt no longer counts as "mastered" (no mastery XP) —
/// replay without that hint to master it.
abstract final class HintScoring {
  static const int puzzleCleanXp = 15;
  static const int puzzleMissXp = 2;

  static double hintCredit(int stage) => switch (stage) {
        <= 0 => 1.0,
        1 => 0.75,
        2 => 0.5,
        _ => 0.0,
      };

  static double wrongMoveCredit(int wrongMoves) => wrongMoves <= 0
      ? 1.0
      : (wrongMoves == 1 ? 0.5 : 0.25);

  static double attemptCredit({required int hintStage, required int wrongMoves}) {
    final h = hintCredit(hintStage);
    final w = wrongMoveCredit(wrongMoves);
    return h < w ? h : w;
  }

  /// Total XP of a first (rated) puzzle attempt that ended solved by the
  /// learner. [revealed] = the solution was auto-played.
  static int puzzleXp({
    required int hintStage,
    required int wrongMoves,
    bool revealed = false,
  }) {
    if (revealed) return puzzleMissXp;
    if (hintStage <= 0 && wrongMoves <= 0) return puzzleCleanXp;
    final credit = attemptCredit(hintStage: hintStage, wrongMoves: wrongMoves);
    return puzzleMissXp + ((puzzleCleanXp - puzzleMissXp) * credit).round();
  }

  /// Extra XP to add on top of the miss already granted when the helped
  /// attempt was first recorded.
  static int puzzleHelpedSolveBonus({
    required int hintStage,
    required int wrongMoves,
  }) =>
      puzzleXp(hintStage: hintStage, wrongMoves: wrongMoves) - puzzleMissXp;

  /// Lesson XP given each exercise step's maximum hint stage.
  static int lessonXp(int reward, Iterable<int> stepHintStages) {
    if (reward <= 0) return 0;
    final stages = stepHintStages.toList();
    if (stages.isEmpty) return reward;
    var sum = 0.0;
    for (final s in stages) {
      sum += hintCredit(s);
    }
    final mean = sum / stages.length;
    final floor = (reward * 0.2).round();
    final xp = (reward * mean).round();
    return xp < floor ? floor : xp;
  }

  /// Whether an endgame drill win counts as mastered.
  static bool endgameCountsAsMastered(int maxHintStage) =>
      maxHintStage < kMaxHintStage;
}
