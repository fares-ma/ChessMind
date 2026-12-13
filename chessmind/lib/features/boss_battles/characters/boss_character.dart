import '../engine/boss_models.dart';

/// Face shown by a boss character. Driven by real game events only.
enum BossExpression { neutral, happy, angry, shocked, defeated }

/// The chess piece a boss character is drawn as.
enum BossCharacterPiece { king, knight, bishop, rook, queen }

/// The tactic a boss teaches. Each one is detected from the board after the
/// player's move (see `boss_facts.dart`), never guessed.
enum BossTactic { fork, promotion, pin, skewer, backRank }

/// One line in three registers: Fusha (default Arabic), Egyptian colloquial
/// and English. Picked with `coachText` (settings.coachEgyptian).
class BossText {
  const BossText({required this.fusha, required this.egy, required this.en});

  final String fusha;
  final String egy;
  final String en;
}

class BossTacticInfo {
  const BossTacticInfo({
    required this.tactic,
    required this.nameAr,
    required this.nameEn,
    required this.ruleAr,
    required this.ruleEn,
  });

  final BossTactic tactic;
  final String nameAr;
  final String nameEn;

  /// One-sentence definition, shown before the battle and in the summary.
  final String ruleAr;
  final String ruleEn;

  String name(bool isAr) => isAr ? nameAr : nameEn;
  String rule(bool isAr) => isAr ? ruleAr : ruleEn;

  static const all = <BossTactic, BossTacticInfo>{
    BossTactic.fork: BossTacticInfo(
      tactic: BossTactic.fork,
      nameAr: 'الشوكة',
      nameEn: 'Fork',
      ruleAr: 'قطعة واحدة تهاجم قطعتين أو أكثر في نفس الوقت.',
      ruleEn: 'One piece attacks two or more enemy pieces at once.',
    ),
    BossTactic.promotion: BossTacticInfo(
      tactic: BossTactic.promotion,
      nameAr: 'الترقية',
      nameEn: 'Promotion',
      ruleAr: 'البيدق الذي يصل إلى الصف الأخير يترقّى إلى قطعة أقوى.',
      ruleEn: 'A pawn that reaches the last rank turns into a stronger piece.',
    ),
    BossTactic.pin: BossTacticInfo(
      tactic: BossTactic.pin,
      nameAr: 'التثبيت',
      nameEn: 'Pin',
      ruleAr: 'قطعة تقف أمام قطعة أغلى منها على خط هجومك، فإن تحركت انكشفت الأغلى.',
      ruleEn:
          'A piece stands in front of a more valuable one on your line of attack; if it moves, the valuable one is exposed.',
    ),
    BossTactic.skewer: BossTacticInfo(
      tactic: BossTactic.skewer,
      nameAr: 'السيخ',
      nameEn: 'Skewer',
      ruleAr: 'تهاجم قطعة غالية، فإن تحركت أكلت القطعة التي خلفها على الخط نفسه.',
      ruleEn:
          'Attack a valuable piece; when it moves, take the piece behind it on the same line.',
    ),
    BossTactic.backRank: BossTacticInfo(
      tactic: BossTactic.backRank,
      nameAr: 'الصف الأخير',
      nameEn: 'Back rank',
      ruleAr: 'كِش للملك وهو محبوس في صفه الأخير خلف قطعه، بلا مربع هروب للأمام.',
      ruleEn:
          'Check the king while it is trapped on its back rank behind its own pieces, with no square to step forward.',
    ),
  };
}

/// A comic chess-piece boss commanding the Black army in one stage.
class BossCharacter {
  const BossCharacter({
    required this.stage,
    required this.piece,
    required this.nameAr,
    required this.nameEn,
    required this.personalityAr,
    required this.personalityEn,
    required this.tactic,
    required this.greeting,
    required this.tacticIntro,
    required this.phase2,
    required this.phase3,
    required this.bossLost,
    required this.bossWon,
    required this.draw,
  });

  final BossStageId stage;
  final BossCharacterPiece piece;
  final String nameAr;
  final String nameEn;
  final String personalityAr;
  final String personalityEn;
  final BossTactic tactic;

  /// Pre-battle dialogue: a greeting, then the tactic this boss teaches.
  final BossText greeting;
  final BossText tacticIntro;

  /// Said once when the boss enters phase 2 / phase 3 (it has lost a third
  /// / two thirds of its material).
  final BossText phase2;
  final BossText phase3;

  /// Post-battle lines.
  final BossText bossLost;
  final BossText bossWon;
  final BossText draw;

  String name(bool isAr) => isAr ? nameAr : nameEn;
  String personality(bool isAr) => isAr ? personalityAr : personalityEn;
  BossTacticInfo get tacticInfo => BossTacticInfo.all[tactic]!;
}

class BossCharacters {
  const BossCharacters._();

  static BossCharacter forStage(BossStageId stage) =>
      all.firstWhere((c) => c.stage == stage, orElse: () => all.first);

  static const all = <BossCharacter>[
    BossCharacter(
      stage: BossStageId.hexKing,
      piece: BossCharacterPiece.king,
      nameAr: 'الحرس الأسود',
      nameEn: 'Black Guard',
      personalityAr: 'ملك محنّك يراهن على التضحية والمباغتة ليفتح خطوط الهجوم.',
      personalityEn: 'A calculating monarch who sacrifices tempo to open tactical lines.',
      tactic: BossTactic.fork,
      greeting: BossText(
        fusha: 'الميدان مفتوح؛ فلنرَ إن كانت حساباتك أدق من حساباتي.',
        egy: 'الميدان قدامنا؛ خلّينا نشوف حساباتك أدق ولا حساباتي.',
        en: 'The board is open; let us see whose calculation runs deeper.',
      ),
      tacticIntro: BossText(
        fusha: 'احذر من الشوكة: قطعة واحدة تهدد قطعتين في آنٍ واحد.',
        egy: 'خلي بالك من الشوكة: قطعة واحدة تضرب قطعتين في نقلة واحدة.',
        en: 'Watch for the fork: one piece striking two targets at once.',
      ),
      phase2: BossText(
        fusha: 'خسرتُ بعض القطع… سأشدّد الضغط الآن.',
        egy: 'خسرت شوية قطع… هشدّ اللعب من دلوقتي.',
        en: 'My ranks thinned… tightening the grip now.',
      ),
      phase3: BossText(
        fusha: 'المعركة في ذروتها؛ لا مجال لأي هفوة.',
        egy: 'وصلنا للآخر؛ مفيش مساحة لأي غلطة.',
        en: 'The endgame is here; no room left for error.',
      ),
      bossLost: BossText(
        fusha: 'أحسنت الحساب… كش مات حاسمة.',
        egy: 'حساباتك كسبت… كش مات مظبوطة.',
        en: 'Well calculated… a decisive checkmate.',
      ),
      bossWon: BossText(
        fusha: 'المبادرة حسمت الموقف هذه المرة.',
        egy: 'المبادرة خلّصت الماتش المرة دي.',
        en: 'The initiative decided this match.',
      ),
      draw: BossText(
        fusha: 'تعادل متوازن؛ مواجهة متكافئة.',
        egy: 'تعادل عادل؛ ماتش متكافئ.',
        en: 'An even draw; a balanced contest.',
      ),
    ),
    BossCharacter(
      stage: BossStageId.alienPawn,
      piece: BossCharacterPiece.knight,
      nameAr: 'فيلق الظل',
      nameEn: 'Shadow Legion',
      personalityAr: 'طليعة هجومية تتكاثر مع كل تقدّم وتضغط على الصفوف الأمامية.',
      personalityEn: 'A relentless vanguard that multiplies with every advance.',
      tactic: BossTactic.promotion,
      greeting: BossText(
        fusha: 'جيشي يتضاعف خطوةً بعد خطوة… هل تصمد دفاعاتك؟',
        egy: 'جيشي بيزيد خطوة ورا خطوة… دفاعك هيستحمل؟',
        en: 'My ranks multiply with every step… can your defense hold?',
      ),
      tacticIntro: BossText(
        fusha: 'تذكّر قوة الترقية: البيدق الذي يبلغ الصف الأخير يقلب الموازين.',
        egy: 'افتكر قوة الترقية: العسكري اللي يوصل لآخر صف بيقلب الماتش.',
        en: 'Remember promotion: a pawn reaching the eighth rank turns the tide.',
      ),
      phase2: BossText(
        fusha: 'تقدّم جيد… لكن فيلق الظل ما زال صامداً.',
        egy: 'تقدّم كويس… بس فيلق الظل لسه واقف على رجله.',
        en: 'Solid breakthrough… yet the Shadow Legion stands firm.',
      ),
      phase3: BossText(
        fusha: 'لن أسمح لبيدقك بالوصول إلى الصف الأخير.',
        egy: 'مش هسيب عسكري منك يوصل لآخر صف.',
        en: 'I will not yield the eighth rank.',
      ),
      bossLost: BossText(
        fusha: 'اخترقتَ الصفوف وحسمتَ المعركة بجدارة.',
        egy: 'اخترقت الصفوف وكسبت بجدارة.',
        en: 'You broke through the lines and earned the win.',
      ),
      bossWon: BossText(
        fusha: 'الضغط المتواصل أطاح بدفاعك.',
        egy: 'الضغط المتواصل كسر دفاعك.',
        en: 'Relentless pressure broke your defense.',
      ),
      draw: BossText(
        fusha: 'توقّف الزحف عند التعادل.',
        egy: 'الزحف وقف على التعادل.',
        en: 'The advance stalls at a draw.',
      ),
    ),
    BossCharacter(
      stage: BossStageId.arcaneBoss,
      piece: BossCharacterPiece.bishop,
      nameAr: 'عصبة الطلاسم',
      nameEn: 'Arcane Coven',
      personalityAr: 'سيد الأوتار والخطوط المتقاطعة، يتحكم بالإيقاع والطاقة.',
      personalityEn: 'Master of diagonals and tempo, balancing energy and shields.',
      tactic: BossTactic.pin,
      greeting: BossText(
        fusha: 'كل نقلة محسوبة بميزان؛ راقب الأوتار المفتوحة جيداً.',
        egy: 'كل نقلة بميزان؛ خليك عينك على الأوتار المفتوحة.',
        en: 'Every move is weighed; watch the open diagonals closely.',
      ),
      tacticIntro: BossText(
        fusha: 'أتقن التثبيت: قيّد قطعة أمام قطعة أغلى منها على نفس الخط.',
        egy: 'اتقن التثبيت: اربط قطعة قدام قطعة أغلى منها على نفس الخط.',
        en: 'Master the pin: bind a piece in front of a higher-value target.',
      ),
      phase2: BossText(
        fusha: 'توازن دقيق… سأرفع مستوى التركيز.',
        egy: 'توازن دقيق… هرفع تركيزي دلوقتي.',
        en: 'A delicate balance… raising my precision now.',
      ),
      phase3: BossText(
        fusha: 'الآن تتضح حقيقة الموقف في الأوتار.',
        egy: 'دلوقتي الموقف الحقيقي هيبان على الأوتار.',
        en: 'Now the true geometry of the board decides.',
      ),
      bossLost: BossText(
        fusha: 'كشفتَ الوتر الحاسم وأنهيتَ المواجهة.',
        egy: 'كشفت الوتر الصح وخلّصت المواجهة.',
        en: 'You found the decisive line.',
      ),
      bossWon: BossText(
        fusha: 'الخطوط المغلقة رجّحت كفّتي.',
        egy: 'الخطوط المقفولة رجّحت كفّتي.',
        en: 'Control of the lines carried the day.',
      ),
      draw: BossText(
        fusha: 'تعادل محكم على طول الرقعة.',
        egy: 'تعادل محكم على الرقعة كلها.',
        en: 'A tightly contested draw.',
      ),
    ),
    BossCharacter(
      stage: BossStageId.alienUfo,
      piece: BossCharacterPiece.rook,
      nameAr: 'طليعة الحصار',
      nameEn: 'Siege Vanguard',
      personalityAr: 'حارس الأعمدة والانتقالات السريعة، يعيد تشكيل الرقعة بهدوء.',
      personalityEn: 'Guardian of files and swift repositions across the board.',
      tactic: BossTactic.skewer,
      greeting: BossText(
        fusha: 'أراقب كل عمود وصف… لا تستعجل الخطوة.',
        egy: 'أنا شايف كل عمود وصف… ما تستعجلش خطوتك.',
        en: 'Every file and rank is watched… choose your path carefully.',
      ),
      tacticIntro: BossText(
        fusha: 'تدرّب على السيخ: هاجم القطعة الأغلى لتأخذ ما خلفها.',
        egy: 'اتدرّب على السيخ: اضرب القطعة الأغلى عشان تاخد اللي وراها.',
        en: 'Use the skewer: strike the high-value piece to win what lies behind.',
      ),
      phase2: BossText(
        fusha: 'قراءة جيدة… سأعيد ترتيب الحراسة.',
        egy: 'قراءة حلوة… هعيد ترتيب الحراسة.',
        en: 'Sharp reading… tightening the guard.',
      ),
      phase3: BossText(
        fusha: 'آخر خط دفاع؛ اقترب إن استطعت.',
        egy: 'ده آخر خط دفاع؛ قرّب لو تقدر.',
        en: 'The final line of defense; break through if you can.',
      ),
      bossLost: BossText(
        fusha: 'أصبتَ الهدف بنقلة نظيفة… أحسنت.',
        egy: 'جبت الهدف بنقلة نضيفة… برافو.',
        en: 'Clean execution… well played.',
      ),
      bossWon: BossText(
        fusha: 'الحصن صمد حتى النهاية.',
        egy: 'الدفاع صمد لحد الآخر.',
        en: 'The guard held to the very end.',
      ),
      draw: BossText(
        fusha: 'لا غالب اليوم؛ تعادل مستحق.',
        egy: 'مفيش خسران النهارده؛ تعادل مستحق.',
        en: 'Neither side yields; a fair draw.',
      ),
    ),
    BossCharacter(
      stage: BossStageId.theWall,
      piece: BossCharacterPiece.queen,
      nameAr: 'العرش الحديدي',
      nameEn: 'Iron Throne',
      personalityAr: 'حصن منيع يتقدّم بثبات ويحمي الصف الأخير بصلابة.',
      personalityEn: 'An armored bastion advancing steadily while guarding the back rank.',
      tactic: BossTactic.backRank,
      greeting: BossText(
        fusha: 'جدار متين أمامك؛ حاول أن تجد الثغرة.',
        egy: 'قدامك جدار متين؛ وريني هتلاقي الثغرة فين.',
        en: 'A fortress stands before you; find the weakness.',
      ),
      tacticIntro: BossText(
        fusha: 'راقب الصف الأخير: كِش مفاجئ هناك يحسم المواجهة.',
        egy: 'خلي عينك على الصف الأخير: كش هناك يخلص الدور.',
        en: 'Watch the back rank: a check behind the pawns ends the siege.',
      ),
      phase2: BossText(
        fusha: 'تصدّع الجدار قليلًا… لكن الصمود مستمر.',
        egy: 'الجدار اتخبط شوية… بس لسه ثابت.',
        en: 'The wall took a hit… yet it holds.',
      ),
      phase3: BossText(
        fusha: 'المعركة الآن عند أبواب الملك.',
        egy: 'الماتش دلوقتي على باب الملك.',
        en: 'The siege reaches the king’s gate.',
      ),
      bossLost: BossText(
        fusha: 'انهار الحصن أمام ضغطك الدقيق.',
        egy: 'الجدار وقع قدام ضغطك الصح.',
        en: 'The bastion fell to your precision.',
      ),
      bossWon: BossText(
        fusha: 'الحصن المنيع فرض سيطرته.',
        egy: 'الحصن المتين فرض سيطرته.',
        en: 'The fortress prevailed.',
      ),
      draw: BossText(
        fusha: 'صمود متبادل ينتهي بالتعادل.',
        egy: 'صمود من الطرفين خلّص الماتش تعادل.',
        en: 'Mutual resilience ends in a draw.',
      ),
    ),
  ];
}
