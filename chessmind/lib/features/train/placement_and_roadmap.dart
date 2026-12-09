import '../../features/account/player_calibration_service.dart';

enum PlacementSkillCategory {
  tactics,
  openings,
  defense,
  endgame;

  String label(bool isAr) => switch (this) {
        PlacementSkillCategory.tactics => isAr ? 'التكتيك والحساب' : 'Tactics & Calculation',
        PlacementSkillCategory.openings => isAr ? 'الافتتاحيات والانتشار' : 'Openings & Development',
        PlacementSkillCategory.defense => isAr ? 'الدفاع وحماية القطع' : 'Defense & Piece Safety',
        PlacementSkillCategory.endgame => isAr ? 'النهايات والحسم' : 'Endgames & Conversion',
      };

  String get focusKey => switch (this) {
        PlacementSkillCategory.tactics => 'tactics',
        PlacementSkillCategory.openings => 'openings',
        PlacementSkillCategory.defense => 'tactics',
        PlacementSkillCategory.endgame => 'endgames',
      };

  String get digestTheme => switch (this) {
        PlacementSkillCategory.tactics => 'fork',
        PlacementSkillCategory.openings => 'opening',
        PlacementSkillCategory.defense => 'hangingPiece',
        PlacementSkillCategory.endgame => 'endgame',
      };
}

enum PlayerExperienceBand {
  absoluteBeginner(100, 'مبتدئ من الصفر', 'Brand New (From 0)'),
  casual(700, 'ألعب أحياناً', 'Casual Player'),
  intermediate(1200, 'لاعب متوسط (نادي)', 'Club / Intermediate'),
  advanced(1550, 'لاعب متقدم', 'Advanced Player');

  const PlayerExperienceBand(this.baseElo, this.labelAr, this.labelEn);
  final int baseElo;
  final String labelAr;
  final String labelEn;

  String label(bool isAr) => isAr ? labelAr : labelEn;
}

enum PlayerPlayStyle {
  attacking('هجومي ومخاطر', 'Attacking & Aggressive'),
  tactical('تكتيكي وحسابي', 'Tactical & Sharp'),
  positional('هادئ واستراتيجي', 'Positional & Solid'),
  balanced('شامل ومتوازن', 'Universal & Balanced');

  const PlayerPlayStyle(this.labelAr, this.labelEn);
  final String labelAr;
  final String labelEn;

  String label(bool isAr) => isAr ? labelAr : labelEn;
}

class PlacementDiagnosis {
  const PlacementDiagnosis({
    required this.correctCount,
    required this.totalPositions,
    required this.estimatedElo,
    required this.recommendedStage,
    required this.experience,
    required this.style,
    required this.strongestCategory,
    required this.weakestCategory,
    required this.strengthNoteAr,
    required this.strengthNoteEn,
    required this.weaknessNoteAr,
    required this.weaknessNoteEn,
    required this.coachDecisionAr,
    required this.coachDecisionEn,
  });

  final int correctCount;
  final int totalPositions;
  final int estimatedElo;
  final int recommendedStage;
  final PlayerExperienceBand experience;
  final PlayerPlayStyle style;
  final PlacementSkillCategory strongestCategory;
  final PlacementSkillCategory weakestCategory;
  final String strengthNoteAr;
  final String strengthNoteEn;
  final String weaknessNoteAr;
  final String weaknessNoteEn;
  final String coachDecisionAr;
  final String coachDecisionEn;

  String strengthNote(bool isAr) => isAr ? strengthNoteAr : strengthNoteEn;
  String weaknessNote(bool isAr) => isAr ? weaknessNoteAr : weaknessNoteEn;
  String coachDecision(bool isAr) => isAr ? coachDecisionAr : coachDecisionEn;
}

class ProficiencyQuestion {
  const ProficiencyQuestion({
    required this.id,
    required this.order,
    required this.difficultyElo,
    required this.category,
    required this.titleAr,
    required this.titleEn,
    required this.promptAr,
    required this.promptEn,
    required this.fen,
    required this.acceptedBestUcis,
    required this.conceptHintAr,
    required this.conceptHintEn,
    required this.explanationAr,
    required this.explanationEn,
  });

  final String id;
  final int order;
  final int difficultyElo;
  final PlacementSkillCategory category;
  final String titleAr;
  final String titleEn;
  final String promptAr;
  final String promptEn;
  final String fen;
  final List<String> acceptedBestUcis;
  final String conceptHintAr;
  final String conceptHintEn;
  final String explanationAr;
  final String explanationEn;

  String title(bool isArabic) => isArabic ? titleAr : titleEn;
  String prompt(bool isArabic) => isArabic ? promptAr : promptEn;
  String hint(bool isArabic) => isArabic ? conceptHintAr : conceptHintEn;
  String explanation(bool isArabic) => isArabic ? explanationAr : explanationEn;
}

const kProficiencyQuestions = <ProficiencyQuestion>[
  ProficiencyQuestion(
    id: 'prof_1_backrank',
    order: 1,
    difficultyElo: 650,
    category: PlacementSkillCategory.tactics,
    titleAr: 'الموقف 1/8 • كش مات الصف الأخير',
    titleEn: 'Position 1/8 • Back-Rank Checkmate',
    promptAr: 'الأبيض يلعب — اعثر على نقلة الحسم الفوري!',
    promptEn: 'White to move — find the immediate winning move!',
    fen: '6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1',
    acceptedBestUcis: ['a1a8'],
    conceptHintAr:
        'ابحث عن كش على الصف الثامن بينما الملك محبوس ببيادقه.',
    conceptHintEn:
        'Look for a check along the 8th rank while the king is boxed in by pawns.',
    explanationAr:
        'ممتاز! Ra8# كش مات الصف الأخير لأن بيادق الأسود تمنع الملك من الهروب.',
    explanationEn: 'Sharp! Ra8# delivers an immediate back-rank checkmate.',
  ),
  ProficiencyQuestion(
    id: 'prof_2_opening_damiano',
    order: 2,
    difficultyElo: 820,
    category: PlacementSkillCategory.openings,
    titleAr: 'الموقف 2/8 • مبادئ الافتتاح ومعاقبة 2...f6؟',
    titleEn: 'Position 2/8 • Opening Principle (Punishing 2...f6?)',
    promptAr: 'الأبيض يلعب — الأسود أضعف وتر ملكه بنقلة f6! كيف تعاقبه فوراً؟',
    promptEn: 'White to move — Black weakened the e8-h5 diagonal with f6! Strike now:',
    fen: 'rnbqkbnr/pppp2pp/5p2/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 3',
    acceptedBestUcis: ['f3e5'],
    conceptHintAr: 'تضحية جريئة بالحصان على e5 تفتح كش الوزير القاتل من h5!',
    conceptHintEn: 'Sacrificing the Knight on e5 opens the lethal Qh5+ diagonal!',
    explanationAr: 'رائع! Nxe5! تضحية افتتاحية كلاسيكية: لو أخذ fxe5 تلعب Qh5+ وتكسب فوراً.',
    explanationEn: 'Classic! Nxe5! punishes f6 instantly — fxe5 walks into Qh5+.',
  ),
  ProficiencyQuestion(
    id: 'prof_3_fork',
    order: 3,
    difficultyElo: 960,
    category: PlacementSkillCategory.tactics,
    titleAr: 'الموقف 3/8 • شوكة الحصان الملكية',
    titleEn: 'Position 3/8 • Royal Knight Fork',
    promptAr: 'الأبيض يلعب — هاجم قطعتين ثمينتين بنقلة واحدة!',
    promptEn: 'White to move — attack two valuable targets in one move!',
    fen: 'r3k3/8/8/3N4/8/8/8/4K3 w - - 0 1',
    acceptedBestUcis: ['d5c7'],
    conceptHintAr: 'مربع c7 يضرب الملك والرخ معاً بنفس القفزة.',
    conceptHintEn: 'The c7 square attacks both the King and the Rook at once.',
    explanationAr: 'صحيح! Nc7+ شوكة ملكية مزدوجة تكسب الرخ في النقلة التالية.',
    explanationEn: 'Correct! Nc7+ forks the King and the Rook cleanly.',
  ),
  ProficiencyQuestion(
    id: 'prof_4_hanging_capture',
    order: 4,
    difficultyElo: 1120,
    category: PlacementSkillCategory.defense,
    titleAr: 'الموقف 4/8 • قراءة القطع المعلّقة',
    titleEn: 'Position 4/8 • Spotting Undefended Pieces',
    promptAr: 'الأبيض يلعب — التقط الأفضلية الحاسمة بالضغط على القطع غير المحمية!',
    promptEn: 'White to move — punish the undefended Black pieces!',
    fen: '4k3/8/8/3b4/6r1/8/3Q4/4K3 w - - 0 1',
    acceptedBestUcis: ['d2e2', 'd2d5'],
    conceptHintAr:
        'الفيل على d5 معلق والرخ على g4 غير محمي — فكّر كيف تربط بينهما!',
    conceptHintEn:
        'The Bishop on d5 is undefended and the Rook on g4 is also loose!',
    explanationAr:
        'ممتاز! Qe2+ أو Qxd5 يربح قطعة كاملة مستغلاً ضعف حماية قطع الخصم.',
    explanationEn:
        'Well spotted! Qe2+ or Qxd5 wins a full piece cleanly.',
  ),
  ProficiencyQuestion(
    id: 'prof_5_pin_tactic',
    order: 5,
    difficultyElo: 1340,
    category: PlacementSkillCategory.tactics,
    titleAr: 'الموقف 5/8 • استثمار التثبيت القاتل',
    titleEn: 'Position 5/8 • Exploiting an Absolute Pin',
    promptAr: 'الأبيض يلعب — استغل التثبيت على العمود e لضرب المدافع!',
    promptEn: 'White to move — exploit the pin along the e-file!',
    fen: '4k3/4n3/8/8/1B6/8/4R3/4K3 w - - 0 1',
    acceptedBestUcis: ['b4e7', 'e2e7'],
    conceptHintAr:
        'الحصان على e7 مثبت بالرخ — يمكنك أخذه أو كسب تفوق حاسم.',
    conceptHintEn:
        'The Knight on e7 is pinned by the Rook — strike immediately.',
    explanationAr: 'ممتاز! Bxe7 يستثمر التثبيت مباشرة ويكسب قطعة صافية.',
    explanationEn: 'Clean calculation! Bxe7 wins the pinned Knight immediately.',
  ),
  ProficiencyQuestion(
    id: 'prof_6_opening_pin',
    order: 6,
    difficultyElo: 1480,
    category: PlacementSkillCategory.openings,
    titleAr: 'الموقف 6/8 • تكتيك الافتتاح الإيطالي (تثبيت الحصان)',
    titleEn: 'Position 6/8 • Italian Opening Pin',
    promptAr: 'الأسود يلعب — ثبّت حصان الأبيض على f3 مع الوزير بنقلة افتتاحية قاتلة!',
    promptEn: 'Black to move — pin White’s Knight on f3 to the Queen immediately!',
    fen: 'r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 b - - 0 6',
    acceptedBestUcis: ['c8g4'],
    conceptHintAr: 'حرّك فيل c8 إلى g4 لتثبيت الحصان على f3 والضغط على الوسط.',
    conceptHintEn: 'Develop your c8 Bishop to g4 to pin the f3 Knight against the Queen.',
    explanationAr: 'نموذجي! Bg4 يربط الحصان مع الوزير ويمنع الأبيض من السيطرة على d4/d5 بسهولة.',
    explanationEn: 'Textbook! Bg4 pins the Knight to the Queen and fights for the central squares.',
  ),
  ProficiencyQuestion(
    id: 'prof_7_endgame_promote',
    order: 7,
    difficultyElo: 1680,
    category: PlacementSkillCategory.endgame,
    titleAr: 'الموقف 7/8 • تقنية المربعات المفتاحية',
    titleEn: 'Position 7/8 • Endgame Key-Square Technique',
    promptAr:
        'الأبيض يلعب — حذارِ من فخ التعادل (Stalemate)! حرّك الملك أولاً لضمان الترقية:',
    promptEn:
        'White to move — avoid the stalemate trap and lead with your King to force promotion!',
    fen: '4k3/8/4K3/4P3/8/8/8/8 w - - 0 1',
    acceptedBestUcis: ['e6d6', 'e6f6'],
    conceptHintAr:
        'دفع البيدق مباشرة e7؟ ينتهي بتعادل! وجّه الملك جانب البيدق (d6 أو f6).',
    conceptHintEn:
        'Pushing the pawn immediately walks into a draw! Step your King to d6 or f6.',
    explanationAr:
        'احترافي! Kd6 أو Kf6 يسيطر على مربعي الترقية d7/f7 ويجبر البيدق على الوصول لوزير.',
    explanationEn:
        'Masterful! Stepping to d6 or f6 controls the promotion corridor.',
  ),
  ProficiencyQuestion(
    id: 'prof_8_endgame_deflection',
    order: 8,
    difficultyElo: 1860,
    category: PlacementSkillCategory.endgame,
    titleAr: 'الموقف 8/8 • تشتيت المدافع في النهاية',
    titleEn: 'Position 8/8 • Rook Endgame Checkmate Combination',
    promptAr: 'الأبيض يلعب — أوجد التضحية الإجبارية لكش مات في نقلتين!',
    promptEn: 'White to move — find the forcing sacrifice for Checkmate in 2!',
    fen: '6k1/6p1/6K1/8/8/8/5r2/4R3 w - - 0 1',
    acceptedBestUcis: ['e1e8'],
    conceptHintAr: 'اضرب الصف الأخير بالرخ Re8+ لتجبر الرخ على التغطية!',
    conceptHintEn: 'Invade the back rank with Re8+ to force the Rook to block!',
    explanationAr: 'أداء أستاذ! Re8+ يجبر الأسود على Rf8 ثم Rxf8# كش مات إجبارية.',
    explanationEn: 'Master calculation! Re8+ forces Rf8 and Rxf8# checkmate.',
  ),
];

class PlacementTestHelper {
  const PlacementTestHelper._();

  static int estimateElo(int score) {
    final clamped = score.clamp(0, kProficiencyQuestions.length);
    if (clamped == 0) return 100;
    if (clamped <= 5) return 100 + clamped * 250;
    return 1350 + (clamped - 5) * 200;
  }

  static String startingSectionForElo(int elo) {
    if (elo < 850) return 'beginner_1';
    if (elo < 1150) return 'beginner_4';
    if (elo < 1450) return 'beginner_7';
    return 'endgame_1';
  }

  /// Evaluates the full 10-step diagnostic assessment (experience + playing style +
  /// 8 multi-skill positions) to determine level, strengths, weaknesses, and Coach Plan.
  static PlacementDiagnosis evaluateAssessment({
    required PlayerExperienceBand experience,
    required PlayerPlayStyle style,
    required Map<String, bool> positionResults,
  }) {
    final total = kProficiencyQuestions.length;
    var correct = 0;
    var earnedWeight = 0.0;
    var maxWeight = 0.0;

    final catHits = <PlacementSkillCategory, int>{
      for (final c in PlacementSkillCategory.values) c: 0,
    };
    final catTotals = <PlacementSkillCategory, int>{
      for (final c in PlacementSkillCategory.values) c: 0,
    };

    for (final q in kProficiencyQuestions) {
      final weight = (q.difficultyElo - 450) / 100.0;
      maxWeight += weight;
      catTotals[q.category] = (catTotals[q.category] ?? 0) + 1;
      if (positionResults[q.id] == true) {
        correct++;
        earnedWeight += weight;
        catHits[q.category] = (catHits[q.category] ?? 0) + 1;
      }
    }

    final testRatio = maxWeight > 0 ? (earnedWeight / maxWeight) : 0.0;
    final int blendedElo;
    if (correct == 0) {
      blendedElo = experience == PlayerExperienceBand.absoluteBeginner
          ? 100
          : (100 + (experience.baseElo * 0.20).round()).clamp(100, 350);
    } else {
      final positionElo = (200 + testRatio * 1850).round();
      // Blend 75% practical board performance + 25% self-reported experience
      blendedElo = ((positionElo * 0.75) + (experience.baseElo * 0.25))
          .round()
          .clamp(100, 2100);
    }
    final stage =
        PlayerCalibrationService.recommendedChapterIndexForElo(blendedElo) + 1;

    PlacementSkillCategory strongest = PlacementSkillCategory.tactics;
    PlacementSkillCategory weakest = PlacementSkillCategory.defense;
    var bestRate = -1.0;
    var worstRate = 2.0;
    for (final c in PlacementSkillCategory.values) {
      final t = catTotals[c] ?? 0;
      if (t == 0) continue;
      final r = (catHits[c] ?? 0) / t;
      if (r > bestRate) {
        bestRate = r;
        strongest = c;
      }
      if (r < worstRate) {
        worstRate = r;
        weakest = c;
      }
    }
    if (strongest == weakest) {
      weakest = PlacementSkillCategory.endgame;
    }

    final strengthAr = correct == 0
        ? 'بداية ممتازة للتعلم من الصفر — سنبني الأساس معك خطوة بخطوة في المرحلة 1.'
        : (correct >= 6
              ? 'رؤية قوية في «${strongest.label(true)}» ($correct من $total مواقف صحيحة).'
              : 'أفضل مهاراتك حالياً في «${strongest.label(true)}» مع أسلوب ${style.label(true)}.');
    final strengthEn = correct == 0
        ? 'Great fresh start — we will build your fundamentals step by step from Stage 1.'
        : (correct >= 6
              ? 'Sharp calculation in ${strongest.label(false)} ($correct/$total solved cleanly).'
              : 'Best natural instinct in ${strongest.label(false)} with a ${style.label(false)} style.');

    final weaknessAr = correct == 0
        ? 'سنبدأ بتعلّم حركة القطع، الأمان، وأنماط الكش مات الأساسية قبل الانتقال للتكتيك.'
        : (correct == total
              ? 'التركيز القادم: رفع الدقة العملية في «${weakest.label(true)}» للعبور فوق ${blendedElo + 120}.'
              : 'نقطة التحسين الأكبر الآن: «${weakest.label(true)}» وتفادي الأخطاء تحت الضغط.');
    final weaknessEn = correct == 0
        ? 'We will start with piece movement, safety, and basic checkmates before jumping into tactics.'
        : (correct == total
              ? 'Next frontier: pushing ${weakest.label(false)} precision past ${blendedElo + 120}.'
              : 'Biggest growth gap detected: ${weakest.label(false)}.');

    final decisionAr =
        'قرّر المدرب ضبط مسارك على المرحلة $stage (Elo $blendedElo)، والبدء فوراً بألغاز «${weakest.label(true)}» ثم درسك المخصّص.';
    final decisionEn =
        'Your Coach placed you at Stage $stage (Elo $blendedElo) and locked today’s plan onto ${weakest.label(false)} + Stage $stage lessons.';

    return PlacementDiagnosis(
      correctCount: correct,
      totalPositions: total,
      estimatedElo: blendedElo,
      recommendedStage: stage,
      experience: experience,
      style: style,
      strongestCategory: strongest,
      weakestCategory: weakest,
      strengthNoteAr: strengthAr,
      strengthNoteEn: strengthEn,
      weaknessNoteAr: weaknessAr,
      weaknessNoteEn: weaknessEn,
      coachDecisionAr: decisionAr,
      coachDecisionEn: decisionEn,
    );
  }
}

class LearningStage {
  const LearningStage({
    required this.id,
    required this.order,
    required this.targetEloBand,
    required this.titleAr,
    required this.titleEn,
    required this.subtitleAr,
    required this.subtitleEn,
    required this.goalsAr,
    required this.goalsEn,
    required this.actionRoute,
  });

  final String id;
  final int order;
  final String targetEloBand;
  final String titleAr;
  final String titleEn;
  final String subtitleAr;
  final String subtitleEn;
  final String goalsAr;
  final String goalsEn;
  final String actionRoute;

  String title(bool isArabic) => isArabic ? titleAr : titleEn;
  String subtitle(bool isArabic) => isArabic ? subtitleAr : subtitleEn;
  String goals(bool isArabic) => isArabic ? goalsAr : goalsEn;
}

const kLearningRoadmapStages = <LearningStage>[
  LearningStage(
    id: 'roadmap_1_basics',
    order: 1,
    targetEloBand: '0 – 700 Elo',
    titleAr: 'المرحلة 1 • مبادئ البداية والسيطرة',
    titleEn: 'Stage 1 • Opening Principles & Control',
    subtitleAr:
        'أسس اللعب السليم: الوسط، نشر القطع الخفيفة، وحماية الملك.',
    subtitleEn:
        'Golden rules: control the center, develop knights/bishops, and castle early.',
    goalsAr: '• أتقن 4 دروس من المسار الأساسي • لا تخرج بالوزير مبكراً',
    goalsEn: '• Complete 4 core lessons • Castle before move 10 cleanly',
    actionRoute: '/courses',
  ),
  LearningStage(
    id: 'roadmap_2_safety',
    order: 2,
    targetEloBand: '700 – 950 Elo',
    titleAr: 'المرحلة 2 • القضاء على القطع المعلّقة',
    titleEn: 'Stage 2 • Zero Hanging Pieces',
    subtitleAr:
        'اكسب مبارياتك لمجرد أنك تتأكد من حماية كل قطعة قبل تركها.',
    subtitleEn:
        'Win consistently simply by verifying piece safety and spotting undefended targets.',
    goalsAr: '• راجع بطاقات أخطائي • افحص كشّات الخصم وأخذياته كل نقلة',
    goalsEn: '• Drill My Mistakes Flashcards • Check checks & captures on every ply',
    actionRoute: '/flashcards',
  ),
  LearningStage(
    id: 'roadmap_3_tactics',
    order: 3,
    targetEloBand: '950 – 1250 Elo',
    titleAr: 'المرحلة 3 • الشوكة والتثبيت والكش المزدوج',
    titleEn: 'Stage 3 • Forks, Pins & Tactical Strikes',
    subtitleAr:
        'الوعي التكتيكي الذي يكسب لك بيدقاً أو قطعة في وسط الدور.',
    subtitleEn:
        'Sharp tactical vision to spot decisive forks, pins, and skewers reliably.',
    goalsAr: '• حل 25 لغزاً تكتيكياً • تحدَّ البوتات المتوسطة',
    goalsEn: '• Solve 25 tactical puzzles • Challenge Club-tier AI bots',
    actionRoute: '/puzzles',
  ),
  LearningStage(
    id: 'roadmap_4_openings',
    order: 4,
    targetEloBand: '1250 – 1550 Elo',
    titleAr: 'المرحلة 4 • ذخيرة افتتاحية واضحة',
    titleEn: 'Stage 4 • Focused Opening Repertoire',
    subtitleAr:
        'افهم أفكار افتتاحياتك للأبيض والأسود بدل الحفظ الأعمى.',
    subtitleEn:
        'Understand middlegame pawn plans for White & Black lines with Playout practice.',
    goalsAr: '• أتقن 10 تفريعات بالتكرار المتباعد • طبّق في جلسة استكمال ضد المحرك',
    goalsEn: '• Master 10 opening lines via SRS • Test in Coach Playout mode',
    actionRoute: '/openings',
  ),
  LearningStage(
    id: 'roadmap_5_review',
    order: 5,
    targetEloBand: '1550 – 1850 Elo',
    titleAr: 'المرحلة 5 • تحليل المباريات ومعالجة نقاط الضعف',
    titleEn: 'Stage 5 • Deep Game Review & Refutation',
    subtitleAr:
        'حوّل كل خسارة إلى درس عملي عبر «اعرض السبب» وسحابة Lichess.',
    subtitleEn:
        'Turn losses into permanent intuition via Show Why refutations and Lichess Explorer.',
    goalsAr: '• حلل مبارياتك الأخيرة • حوّل أخطاءك إلى بطاقات متقنة',
    goalsEn: '• Review recent games • Promote mistake flashcards to Done',
    actionRoute: '/review',
  ),
  LearningStage(
    id: 'roadmap_6_endgames',
    order: 6,
    targetEloBand: '1850+ Elo',
    titleAr: 'المرحلة 6 • تقنيات النهايات والحسم',
    titleEn: 'Stage 6 • Endgame Conversion & Mastery',
    subtitleAr:
        'تنشط الملك، المقابلة، نهايات الأرخاخ، وتحويل أفضلية بيدق لفوز.',
    subtitleEn:
        'King activation, opposition, Lucena/Philidor rooks, and clean technique.',
    goalsAr: '• أتقن 10+ تدريبات نهايات حاسمة من أصل 60+',
    goalsEn: '• Master 10+ essential endgame techniques out of 60+',
    actionRoute: '/endgames',
  ),
];

class EloProjection {
  const EloProjection({
    required this.currentElo,
    required this.targetElo,
    required this.lessonsPerDay,
    required this.estimatedWeeks,
    required this.projectedElo90d,
    required this.summaryAr,
    required this.summaryEn,
  });

  final int currentElo;
  final int targetElo;
  final int lessonsPerDay;
  final int estimatedWeeks;
  final int projectedElo90d;
  final String summaryAr;
  final String summaryEn;

  String summary(bool isArabic) => isArabic ? summaryAr : summaryEn;
}

class SkillCalibrator {
  const SkillCalibrator._();

  static EloProjection computeEloProjection({
    required int currentElo,
    required int completedItems,
    required int totalItems,
    int lessonsPerDay = 2,
  }) {
    final targetElo = currentElo < 450
        ? 500
        : currentElo < 750
            ? 800
            : currentElo < 950
                ? 1000
                : currentElo < 1150
                    ? 1200
                    : currentElo < 1450
                        ? 1500
                        : currentElo < 1750
                            ? 1800
                            : currentElo < 1950
                                ? 2000
                                : currentElo + 150;
    final safeDaily = lessonsPerDay < 1 ? 1 : lessonsPerDay;
    final remaining = (totalItems - completedItems) < 8
        ? 8
        : (totalItems - completedItems);
    final weeks = (remaining / (safeDaily * 7)).ceil().clamp(2, 16);
    final gain90d = ((safeDaily * 35) + 45).clamp(60, 260);
    final projected90d = (currentElo + gain90d).clamp(200, 3000);

    return EloProjection(
      currentElo: currentElo,
      targetElo: targetElo,
      lessonsPerDay: safeDaily,
      estimatedWeeks: weeks,
      projectedElo90d: projected90d,
      summaryAr:
          'بمعدل $safeDaily تمرين يومياً، التوقع للوصول إلى $targetElo Elo خلال $weeks أسابيع (توقّع 90 يوماً: ~$projected90d).',
      summaryEn:
          'At $safeDaily sessions/day, projected to reach $targetElo Elo in $weeks weeks (90-day forecast: ~$projected90d).',
    );
  }

  static String classifySkillTierSlug(int elo) {
    if (elo < 750) return 'beginner';
    if (elo < 1050) return 'improver';
    if (elo < 1350) return 'intermediate';
    if (elo < 1650) return 'club';
    if (elo < 2000) return 'advanced';
    return 'master';
  }
}
