class ProficiencyQuestion {
  const ProficiencyQuestion({
    required this.id,
    required this.order,
    required this.difficultyElo,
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
    titleAr: 'الاختبار 1/5 • كش مات الصف الأخير',
    titleEn: 'Test 1/5 • Back-Rank Checkmate',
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
    id: 'prof_2_fork',
    order: 2,
    difficultyElo: 880,
    titleAr: 'الاختبار 2/5 • شوكة الحصان المزدوجة',
    titleEn: 'Test 2/5 • Royal Knight Fork',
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
    id: 'prof_3_hanging_capture',
    order: 3,
    difficultyElo: 1120,
    titleAr: 'الاختبار 3/5 • استغلال القطعة المعلقة',
    titleEn: 'Test 3/5 • Winning an Undefended Piece',
    promptAr: 'الأبيض يلعب — التقط الأفضلية الحاسمة بهجوم مزدوج على g4/d5!',
    promptEn:
        'White to move — spot the double attack to win material cleanly!',
    fen: '4k3/8/8/3b4/6r1/8/3Q4/4K3 w - - 0 1',
    acceptedBestUcis: ['d2e2', 'd2d5'],
    conceptHintAr:
        'الفيل على d5 معلق والرخ على g4 أيضاً غير محمي — فكّر كيف تربط بينهما!',
    conceptHintEn:
        'The Bishop on d5 is undefended and the Rook on g4 can also be pressured!',
    explanationAr:
        'رائع! الفيل على d5 أو الهجوم المزدوج عبر Qe2+ يمنحك قطعة كاملة مجاناً.',
    explanationEn:
        'Well spotted! Capturing d5 or skewering via Qe2+ wins a full piece.',
  ),
  ProficiencyQuestion(
    id: 'prof_4_pin_tactic',
    order: 4,
    difficultyElo: 1380,
    titleAr: 'الاختبار 4/5 • استثمار التثبيت القاتل',
    titleEn: 'Test 4/5 • Exploiting an Absolute Pin',
    promptAr: 'الأبيض يلعب — ضاعف الضغط على القطعة المثبتة أمام الملك!',
    promptEn:
        'White to move — pile pressure onto the pinned piece in front of the King!',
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
    id: 'prof_5_endgame_promote',
    order: 5,
    difficultyElo: 1620,
    titleAr: 'الاختبار 5/5 • تقنية المربعات المفتاحية في النهاية',
    titleEn: 'Test 5/5 • Endgame Key-Square Technique',
    promptAr:
        'الأبيض يلعب — حذارِ من فخ التعادل (Stalemate)! حرّك الملك أولاً لضمان الترقية:',
    promptEn:
        'White to move — avoid the stalemate trap and lead with your King to force promotion!',
    fen: '4k3/8/4K3/4P3/8/8/8/8 w - - 0 1',
    acceptedBestUcis: ['e6d6', 'e6f6'],
    conceptHintAr:
        'دفع البيدق مباشرة e6 قد ينتهي بتعادل! وجّه الملك جانب البيدق (d6 أو f6).',
    conceptHintEn:
        'Pushing e6 immediately walks into a draw! Step your King to d6 or f6.',
    explanationAr:
        'احترافي! Kd6 أو Kf6 يسيطر على مربعي الترقية d7/f7 ويجبر البيدق على الوصول لوزير.',
    explanationEn:
        'Masterful! Stepping to d6 or f6 controls the promotion corridor.',
  ),
];

class PlacementTestHelper {
  const PlacementTestHelper._();

  static int estimateElo(int score) {
    final clamped = score.clamp(0, kProficiencyQuestions.length);
    return 550 + clamped * 220;
  }

  static String startingSectionForElo(int elo) {
    if (elo < 850) return 'beginner_1';
    if (elo < 1150) return 'beginner_4';
    if (elo < 1450) return 'beginner_7';
    return 'endgame_1';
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
    goalsAr: '• أتقن 10 تفريعات بالتكرار المتباعد • طبّق في جلسة Playout',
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
    final targetElo = currentElo < 950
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
    final projected90d = (currentElo + gain90d).clamp(500, 3000);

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
