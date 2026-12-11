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
      ruleAr: 'العسكري الذي يصل إلى الصف الأخير يترقّى إلى قطعة أقوى.',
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
      nameAr: 'الملك نعسان',
      nameEn: 'King Snooze',
      personalityAr: 'ملك كسلان يترك قطعه متباعدة ومكشوفة حتى لا يتعب.',
      personalityEn: 'A lazy king who leaves his pieces loose so he can nap.',
      tactic: BossTactic.fork,
      greeting: BossText(
        fusha: 'آه… مَن أيقظني؟ حسنًا، نلعب قليلًا ثم أعود للنوم.',
        egy: 'هااه… مين صحّاني؟ ماشي، نلعب شوية ونرجع ننام.',
        en: 'Yawn… who woke me? Fine, a few moves and back to bed.',
      ),
      tacticIntro: BossText(
        fusha: 'لكن إياك والشوكة: قطعة واحدة تهاجم قطعتين من قطعي معًا.',
        egy: 'بس أوعى تعملي شوكة: قطعة واحدة تهاجم اتنين من قطعي مع بعض.',
        en: 'Just don\'t fork me: one piece attacking two of mine at once.',
      ),
      phase2: BossText(
        fusha: 'ماذا؟ جيشي يتناقص! حسنًا، لقد استيقظت.',
        egy: 'إيه ده؟ جيشي بيخلص! خلاص، صحيت.',
        en: 'Wait, my army is shrinking! Fine, I\'m awake.',
      ),
      phase3: BossText(
        fusha: 'لم يبقَ معي إلا القليل… الآن أنا غاضب حقًا.',
        egy: 'مابقاش معايا غير شوية… أنا كده اتعصّبت بجد.',
        en: 'I\'m down to my last few pieces… now I\'m really cross.',
      ),
      bossLost: BossText(
        fusha: 'حسنًا… كش مات. دعوني أنام الآن.',
        egy: 'خلاص خلاص… كش مات. سيبوني أنام بقى.',
        en: 'Fine, fine… checkmate. Let me sleep now.',
      ),
      bossWon: BossText(
        fusha: 'أرأيت؟ القيلولة تأتي بنتيجة.',
        egy: 'شفت؟ التعسيلة بتجيب نتيجة.',
        en: 'See? Napping pays off.',
      ),
      draw: BossText(
        fusha: 'تعادل؟ جيد… سأنام مرتاحًا.',
        egy: 'تعادل؟ حلو… كده أنام مرتاح.',
        en: 'A draw? Good… I\'ll sleep well.',
      ),
    ),
    BossCharacter(
      stage: BossStageId.alienPawn,
      piece: BossCharacterPiece.knight,
      nameAr: 'الحصان طيّاش',
      nameEn: 'Sir Tumble',
      personalityAr: 'حصان متهور يقفز إلى الأمام دون أن ينظر خلفه.',
      personalityEn: 'A reckless knight who charges ahead without looking back.',
      tactic: BossTactic.promotion,
      greeting: BossText(
        fusha: 'هيا هيا! أنا أقفز أولًا وأفكر لاحقًا!',
        egy: 'يلا يلا! أنا بنطّ الأول وبفكر بعدين!',
        en: 'Let\'s go! I jump first and think later!',
      ),
      tacticIntro: BossText(
        fusha: 'لكن جنودك إن بلغوا الصف الأخير يترقّون… وهذا ما يخيفني.',
        egy: 'بس عساكرك لو وصلوا للصف الأخير بيترقّوا… وده اللي مخوّفني.',
        en: 'But if your pawns reach the last rank they promote… that\'s what scares me.',
      ),
      phase2: BossText(
        fusha: 'آه! هذا مؤلم!',
        egy: 'آي! دي وجعت!',
        en: 'Ouch! That one hurt!',
      ),
      phase3: BossText(
        fusha: 'لقد غضبت! لن أترك لك فرصة.',
        egy: 'أنا اتجننت! مش هسيبلك فرصة.',
        en: 'Now I\'m mad! You won\'t get a chance.',
      ),
      bossLost: BossText(
        fusha: 'سقطتُ على وجهي… في المرة القادمة سأنظر قبل أن أقفز.',
        egy: 'وقعت على وشي… المرة الجاية هبص قبل ما أنطّ.',
        en: 'Face-plant… next time I\'ll look before I leap.',
      ),
      bossWon: BossText(
        fusha: 'هوب! قلت لك إن القفز أسرع من التفكير.',
        egy: 'هوووب! قلتلك النطّ أسرع من التفكير.',
        en: 'Hup! Told you jumping beats thinking.',
      ),
      draw: BossText(
        fusha: 'تعادل؟ لنُعِدها فورًا!',
        egy: 'تعادل؟ طب نعيدها حالًا!',
        en: 'A draw? Let\'s go again right now!',
      ),
    ),
    BossCharacter(
      stage: BossStageId.arcaneBoss,
      piece: BossCharacterPiece.bishop,
      nameAr: 'الفيل فشّار',
      nameEn: 'Bishop Bluster',
      personalityAr: 'فيل متفاخر يتكلم عن انتصاراته أكثر مما يلعب.',
      personalityEn: 'A bragging bishop who talks more than he plays.',
      tactic: BossTactic.pin,
      greeting: BossText(
        fusha: 'أنا؟ لقد هزمتُ أبطال العالم جميعًا… تقريبًا.',
        egy: 'أنا؟ أنا غلبت أبطال العالم كلهم… تقريبًا.',
        en: 'Me? I\'ve beaten every champion in the world… almost.',
      ),
      tacticIntro: BossText(
        fusha: 'ولا أحد يثبّت قطعي: يحبس قطعة أمام قطعة أغلى منها على الخط نفسه.',
        egy: 'ومحدش يقدر يثبّت قطعي: يحبس قطعة قدام قطعة أغلى منها على نفس الخط.',
        en: 'And nobody pins my pieces: trapping one in front of a more valuable one on the same line.',
      ),
      phase2: BossText(
        fusha: 'هذا… هذا كان جزءًا من خطتي بالمناسبة.',
        egy: 'ده… ده كان جزء من خطتي على فكرة.',
        en: 'That… that was part of my plan, by the way.',
      ),
      phase3: BossText(
        fusha: 'كفى مزاحًا! الآن سترى الفيل الحقيقي.',
        egy: 'كفاية هزار! دلوقتي هتشوف الفيل بجد.',
        en: 'Enough games! Now you\'ll see the real bishop.',
      ),
      bossLost: BossText(
        fusha: 'حسنًا… هذه المرة فقط. سترى في المرة القادمة!',
        egy: 'طيب… المرة دي بس. هتشوف المرة الجاية!',
        en: 'Fine… just this once. You\'ll see next time!',
      ),
      bossWon: BossText(
        fusha: 'ألم أقل لكم؟ اكتبوها في الصحف.',
        egy: 'مش قلتلكم؟ اكتبوها في الجرايد.',
        en: 'Didn\'t I tell you? Put it in the papers.',
      ),
      draw: BossText(
        fusha: 'تعادل؟ إذن فزتُ معنويًا.',
        egy: 'تعادل؟ يعني أنا كسبت معنويًا.',
        en: 'A draw? So I won morally.',
      ),
    ),
    BossCharacter(
      stage: BossStageId.alienUfo,
      piece: BossCharacterPiece.rook,
      nameAr: 'عم طوبة',
      nameEn: 'Uncle Brick',
      personalityAr: 'رخ عنيد لا يتحرك من مكانه إلا مضطرًا.',
      personalityEn: 'A stubborn rook who refuses to budge.',
      tactic: BossTactic.skewer,
      greeting: BossText(
        fusha: 'لن أتحرك. لا اليوم ولا غدًا.',
        egy: 'أنا مش هتحرك. لا النهارده ولا بكرة.',
        en: 'I\'m not moving. Not today, not tomorrow.',
      ),
      tacticIntro: BossText(
        fusha: 'إلا إن صنعتَ سيخًا: تهاجم قطعة غالية، فإذا تحركت أكلتَ ما خلفها.',
        egy: 'إلا لو عملت سيخ: تهاجم قطعة غالية، ولما تتحرك تاكل اللي وراها.',
        en: 'Unless you skewer: attack a valuable piece, and when it moves, take the one behind it.',
      ),
      phase2: BossText(
        fusha: 'حسنًا… لقد لفتَّ انتباهي.',
        egy: 'ماشي… انت كده لفتّ نظري.',
        en: 'Fine… you\'ve got my attention.',
      ),
      phase3: BossText(
        fusha: 'هذا كثير! الآن أنا القادم إليك.',
        egy: 'كده كتير! دلوقتي أنا اللي جايلك.',
        en: 'That\'s it! Now I\'m coming for you.',
      ),
      bossLost: BossText(
        fusha: 'انهدمتُ… لكنني ما زلت عنيدًا.',
        egy: 'اتهدّيت… بس لسه عنيد على فكرة.',
        en: 'I crumbled… but I\'m still stubborn.',
      ),
      bossWon: BossText(
        fusha: 'قلت لك: العناد يربح.',
        egy: 'قلتلك: العِند بيكسب.',
        en: 'Told you: stubborn wins.',
      ),
      draw: BossText(
        fusha: 'تعادل؟ لا بأس، مكاني مريح.',
        egy: 'تعادل؟ ماشي، مكاني مريح.',
        en: 'A draw? Fine, my spot is comfy.',
      ),
    ),
    BossCharacter(
      stage: BossStageId.theWall,
      piece: BossCharacterPiece.queen,
      nameAr: 'الملكة دراما',
      nameEn: 'Queen Drama',
      personalityAr: 'ملكة تبكي على كل قطعة تخسرها.',
      personalityEn: 'A drama queen who weeps over every lost piece.',
      tactic: BossTactic.backRank,
      greeting: BossText(
        fusha: 'أهلًا! أجئتَ تثير الدراما في قصري؟',
        egy: 'أهلًا! جاي تعمل دراما في قصري؟',
        en: 'Hello! Come to make drama in my palace?',
      ),
      tacticIntro: BossText(
        fusha: 'ملكي جالس مرتاحًا في الصف الأخير… إياك أن تحبسه هناك بكِش.',
        egy: 'ملكي قاعد مرتاح في الصف الأخير… أوعى تحبسه هناك بكش.',
        en: 'My king sits cozy on the back rank… don\'t you dare trap him there with a check.',
      ),
      phase2: BossText(
        fusha: 'يا للمصيبة! أبنائي يسقطون واحدًا تلو الآخر!',
        egy: 'يا لهوي! ولادي بيروحوا واحد ورا التاني!',
        en: 'Oh no! My pieces are falling one after another!',
      ),
      phase3: BossText(
        fusha: 'كفى! انتهت الدراما… الآن الحرب.',
        egy: 'خلاص! الدراما خلصت… دلوقتي الحرب.',
        en: 'Enough! The drama\'s over… now it\'s war.',
      ),
      bossLost: BossText(
        fusha: 'آهٍ يا قلبي! انتهى عرضي…',
        egy: 'آه يا قلبي! العرض خلص…',
        en: 'Oh my heart! My show is over…',
      ),
      bossWon: BossText(
        fusha: 'تصفيقًا من فضلكم! نجح العرض.',
        egy: 'تصقيف لو سمحتم! العرض نجح.',
        en: 'Applause, please! The show was a hit.',
      ),
      draw: BossText(
        fusha: 'تعادل؟ نهاية مفتوحة… أحبها.',
        egy: 'تعادل؟ نهاية مفتوحة… بحبها.',
        en: 'A draw? An open ending… I love it.',
      ),
    ),
  ];
}
