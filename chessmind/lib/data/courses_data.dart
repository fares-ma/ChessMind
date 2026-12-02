enum CourseTrack {
  foundations,
  tactics,
  strategyEndgames;

  String label(bool isArabic) {
    switch (this) {
      case CourseTrack.foundations:
        return isArabic ? 'المسار ١: الأساسيات والقواعد' : 'Track 1: Foundations & Rules';
      case CourseTrack.tactics:
        return isArabic ? 'المسار ٢: التكتيكات والهجوم' : 'Track 2: Tactics & Combinations';
      case CourseTrack.strategyEndgames:
        return isArabic ? 'المسار ٣: الاستراتيجية والنهايات' : 'Track 3: Strategy & Endgames';
    }
  }
}

class LessonStep {
  const LessonStep({
    required this.fen,
    required this.explanationAr,
    required this.explanationEn,
    this.expectedMovesUci = const [],
    this.highlightSquares = const [],
    this.arrows = const [],
  });

  final String fen;
  final String explanationAr;
  final String explanationEn;

  /// If non-empty, `expectedMovesUci[0]` is player's move, odd indices are
  /// opponent replies, ending on a player move (odd length).
  /// If empty, this step is an interactive-free explanation slide.
  final List<String> expectedMovesUci;

  /// Algebraic squares e.g. ['e4', 'd5'].
  final List<String> highlightSquares;

  /// UCI arrows e.g. ['e2e4'].
  final List<String> arrows;

  bool get isInteractive => expectedMovesUci.isNotEmpty;

  String explanation(bool isArabic) => isArabic ? explanationAr : explanationEn;
}

class CourseLesson {
  const CourseLesson({
    required this.id,
    required this.chapterId,
    required this.titleAr,
    required this.titleEn,
    required this.xpReward,
    required this.steps,
  });

  final String id;
  final String chapterId;
  final String titleAr;
  final String titleEn;
  final int xpReward;
  final List<LessonStep> steps;

  String title(bool isArabic) => isArabic ? titleAr : titleEn;
}

class CourseChapter {
  const CourseChapter({
    required this.id,
    required this.order,
    required this.track,
    required this.titleAr,
    required this.titleEn,
    required this.subtitleAr,
    required this.subtitleEn,
    required this.isCheckpoint,
    required this.lessons,
  });

  final String id;
  final int order;
  final CourseTrack track;
  final String titleAr;
  final String titleEn;
  final String subtitleAr;
  final String subtitleEn;
  final bool isCheckpoint;
  final List<CourseLesson> lessons;

  String title(bool isArabic) => isArabic ? titleAr : titleEn;
  String subtitle(bool isArabic) => isArabic ? subtitleAr : subtitleEn;
}

const kCourseChapters = <CourseChapter>[
  // ===========================================================================
  // TRACK 1: FOUNDATIONS (Chapters 1 - 4)
  // ===========================================================================
  CourseChapter(
    id: 'ch_1',
    order: 1,
    track: CourseTrack.foundations,
    titleAr: 'حركة القطع والأسر',
    titleEn: 'Piece Movement & Captures',
    subtitleAr: 'أتقن حركة كل قطعة شطرنج وكيفية أسر قطع الخصم.',
    subtitleEn: 'Master how every chess piece moves and captures opponent pieces.',
    isCheckpoint: false,
    lessons: [
      CourseLesson(
        id: 'ch1_l1',
        chapterId: 'ch_1',
        titleAr: 'الرخ والفيل',
        titleEn: 'The Rook & Bishop',
        xpReward: 20,
        steps: [
          LessonStep(
            fen: '4k3/8/8/4n3/8/8/8/4R1K1 w - - 0 1',
            explanationAr:
                'يتحرّك الرخ أفقياً أو عمودياً لأي عدد من المربعات المفتوحة. التقط الحصان الأسود على e5!',
            explanationEn:
                'The Rook slides vertically or horizontally across open squares. Capture the black knight on e5!',
            expectedMovesUci: ['e1e5'],
            highlightSquares: ['e1', 'e5'],
          ),
          LessonStep(
            fen: '6k1/5p2/4r3/8/8/1B6/8/6K1 w - - 0 1',
            explanationAr:
                'يتحرّك الفيل قطرياً على نفس لون مربعاته دائماً. التقط الرخ على e6!',
            explanationEn:
                'The Bishop glides diagonally, always staying on the same square color. Capture the rook on e6!',
            expectedMovesUci: ['b3e6'],
            highlightSquares: ['b3', 'e6'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch1_l2',
        chapterId: 'ch_1',
        titleAr: 'الوزير والحصان',
        titleEn: 'The Queen & Knight',
        xpReward: 20,
        steps: [
          LessonStep(
            fen: '6k1/8/8/2q5/8/4Q3/8/6K1 w - - 0 1',
            explanationAr:
                'الوزير أقوى قطعة في الشطرنج؛ يجمع بين حركة الرخ والفيل. التقط الوزير الأسود على c5!',
            explanationEn:
                'The Queen is the most powerful piece, combining Rook and Bishop movement. Capture the queen on c5!',
            expectedMovesUci: ['e3c5'],
            highlightSquares: ['e3', 'c5'],
          ),
          LessonStep(
            fen: '4k3/8/8/8/3q4/3PPP2/4N3/4K3 w - - 0 1',
            explanationAr:
                'الحصان هو القطعة الوحيدة التي تقفز فوق القطع الأخرى على شكل حرف L. اقفز فوق بيادقك والتقط الوزير على d4!',
            explanationEn:
                'The Knight is the only piece that can jump over other pieces in an L-shape. Leap over your pawns to capture on d4!',
            expectedMovesUci: ['e2d4'],
            highlightSquares: ['e2', 'd4'],
          ),
          LessonStep(
            fen: '4k3/8/8/3r4/8/2N5/8/4K3 w - - 0 1',
            explanationAr:
                'اقفز بالحصان مربعين للأعلى ومربعاً لليمين لالتقاط الرخ على d5.',
            explanationEn:
                'Jump two squares up and one square right to capture the rook on d5.',
            expectedMovesUci: ['c3d5'],
            highlightSquares: ['c3', 'd5'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch1_l3',
        chapterId: 'ch_1',
        titleAr: 'البيادق والملك',
        titleEn: 'Pawns & The King',
        xpReward: 20,
        steps: [
          LessonStep(
            fen: '4k3/8/8/8/8/8/4P3/4K3 w - - 0 1',
            explanationAr:
                'في نقلته الأولى فقط، يستطيع البيدق التقدّم مربعين للأمام. ادفع البيدق إلى e4 للسيطرة على الوسط!',
            explanationEn:
                'On its very first move, a pawn may advance two squares forward. Push the pawn to e4 to claim the center!',
            expectedMovesUci: ['e2e4'],
            highlightSquares: ['e4'],
          ),
          LessonStep(
            fen: '4k3/8/8/3p4/4P3/8/8/4K3 w - - 0 1',
            explanationAr:
                'يتحرّك البيدق للأمام لكنه يأسر قطرياً بمربع واحد! التقط البيدق الأسود على d5.',
            explanationEn:
                'Pawns move forward, but they capture diagonally by one square! Capture the black pawn on d5.',
            expectedMovesUci: ['e4d5'],
            highlightSquares: ['e4', 'd5'],
          ),
          LessonStep(
            fen: '6k1/5p2/8/8/8/4n3/4K3/8 w - - 0 1',
            explanationAr:
                'يتحرّك الملك مربعاً واحداً في أي اتجاه آمن. التقط الحصان غير المحمي على e3!',
            explanationEn:
                'The King moves one square in any safe direction. Capture the undefended knight on e3!',
            expectedMovesUci: ['e2e3'],
            highlightSquares: ['e2', 'e3'],
          ),
        ],
      ),
    ],
  ),

  CourseChapter(
    id: 'ch_2',
    order: 2,
    track: CourseTrack.foundations,
    titleAr: 'الكش والهروب',
    titleEn: 'Checks & Escapes',
    subtitleAr: 'تعلّم كيف تهدد الملك، وكيف تنجو من الكش، والفرق بين المات والتعادل.',
    subtitleEn: 'Learn how to give check, escape danger, and tell checkmate from stalemate.',
    isCheckpoint: false,
    lessons: [
      CourseLesson(
        id: 'ch2_l1',
        chapterId: 'ch_2',
        titleAr: 'إعطاء الكش',
        titleEn: 'Delivering Check',
        xpReward: 25,
        steps: [
          LessonStep(
            fen: '6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1',
            explanationAr:
                'الكش يعني تهديد ملك الخصم مباشرة. انقل الرخ إلى الصف الثامن لإعطاء كش حاسم!',
            explanationEn:
                'A check is a direct attack on the enemy king. Slide your rook to the 8th rank to deliver check!',
            expectedMovesUci: ['a1a8'],
            highlightSquares: ['a8'],
          ),
          LessonStep(
            fen: '5k2/4pp2/8/8/8/8/3B4/4K3 w - - 0 1',
            explanationAr:
                'هاجم الملك الأسود على وتر h6-f8 بنقلة الفيل إلى h6.',
            explanationEn:
                'Attack the black king along the h6-f8 diagonal by moving your bishop to h6.',
            expectedMovesUci: ['d2h6'],
            highlightSquares: ['h6', 'f8'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch2_l2',
        chapterId: 'ch_2',
        titleAr: 'طرق الهروب الثلاث (أسر - حجب - هروب)',
        titleEn: 'Three Ways to Escape Check',
        xpReward: 25,
        steps: [
          LessonStep(
            fen: '4k3/8/8/8/4r3/8/2B5/4K3 w - - 0 1',
            explanationAr:
                'عندما تتعرض للكش لديك ٣ خيارات: الأسر أو الحجب أو تحريك الملك. التقط الرخ المهاجم بالفيل على e4!',
            explanationEn:
                'When in check, you have 3 defenses: Capture, Block, or Move. Capture the attacking rook on e4 with your bishop!',
            expectedMovesUci: ['c2e4'],
            highlightSquares: ['e4'],
          ),
          LessonStep(
            fen: '4r2k/8/8/8/2B5/8/3P1P2/3RKB2 w - - 0 1',
            explanationAr:
                'الملك محاصر ولا يمكنه الحركة؛ احجب الكش بوضع الفيل في طريق الرخ على e2.',
            explanationEn:
                'Your king has no flight squares! Block the check by interposing your bishop on e2.',
            expectedMovesUci: ['c4e2'],
            highlightSquares: ['e2'],
          ),
          LessonStep(
            fen: '4k3/8/8/8/8/5n1b/3PPP2/4K3 w - - 0 1',
            explanationAr:
                'لا يمكن حجب كش الحصان ولا أسره هنا، والخانة f1 مراقبة بالفيل؛ اهرب بالملك إلى d1.',
            explanationEn:
                'A knight check cannot be blocked, and f1 is covered by the bishop. Move your king to safety on d1!',
            expectedMovesUci: ['e1d1'],
            highlightSquares: ['d1'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch2_l3',
        chapterId: 'ch_2',
        titleAr: 'كش مات مقابل التعادل (Stalemate)',
        titleEn: 'Checkmate vs Stalemate',
        xpReward: 25,
        steps: [
          LessonStep(
            fen: '6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1',
            explanationAr:
                'كش مات تعني أن الملك تحت الكش ولا توجد أي نقلة قانونية للنجاة. نفّذ مات الصف الخلفي!',
            explanationEn:
                'Checkmate means the king is in check with zero legal escapes. Deliver back-rank checkmate!',
            expectedMovesUci: ['a1a8'],
          ),
          LessonStep(
            fen: '7k/3p4/6K1/2Q5/8/8/8/8 w - - 0 1',
            explanationAr:
                'انتبه! وضع الوزير على f7 يعطي تعادلاً (Stalemate) بلا كش. اختر Qf8# لتحقيق كش مات النظيف!',
            explanationEn:
                'Careful! Moving to f7 would cause stalemate. Play Qf8# for a clean checkmate!',
            expectedMovesUci: ['c5f8'],
            highlightSquares: ['f8'],
          ),
        ],
      ),
    ],
  ),

  CourseChapter(
    id: 'ch_3',
    order: 3,
    track: CourseTrack.foundations,
    titleAr: 'القواعد الخاصة: التبييت والتجاوز والترقية',
    titleEn: 'Special Rules: Castling, En Passant & Promotion',
    subtitleAr: 'أتقن النقلات الخاصة التي تصنع الفارق في كل مباراة.',
    subtitleEn: 'Master the special chess rules that decide real games.',
    isCheckpoint: false,
    lessons: [
      CourseLesson(
        id: 'ch3_l1',
        chapterId: 'ch_3',
        titleAr: 'التبييت القصير والطويل',
        titleEn: 'Kingside & Queenside Castling',
        xpReward: 25,
        steps: [
          LessonStep(
            fen: 'r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 0 1',
            explanationAr:
                'التبييت يحمي الملك وينشّط الرخ في نقلة واحدة. بيّت تبييتاً قصيراً بنقل الملك إلى g1!',
            explanationEn:
                'Castling protects your king and activates a rook in one move. Castle kingside by moving your king to g1!',
            expectedMovesUci: ['e1g1'],
            highlightSquares: ['g1'],
          ),
          LessonStep(
            fen: 'r3kbnr/pppqpppp/2n5/3p4/3P4/2N1B3/PPPQPPPP/R3KBNR w KQkq - 0 1',
            explanationAr:
                'يمكنك أيضاً التبييت الطويل نحو جناح الوزير لوضع الرخ على العمود d. انقل الملك إلى c1!',
            explanationEn:
                'You can also castle queenside to bring your rook straight to the d-file. Move your king to c1!',
            expectedMovesUci: ['e1c1'],
            highlightSquares: ['c1'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch3_l2',
        chapterId: 'ch_3',
        titleAr: 'الأخذ بالتجاوز (En Passant)',
        titleEn: 'En Passant Capture',
        xpReward: 25,
        steps: [
          LessonStep(
            fen: '4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1',
            explanationAr:
                'قفز بيدق الأسود للتو مربعين من d7 إلى d5 بجانب بيدقك. التقطه بالتجاوز على المربع d6!',
            explanationEn:
                'Black just pushed the d-pawn two squares past your pawn. Capture it en passant on d6!',
            expectedMovesUci: ['e5d6'],
            highlightSquares: ['d6'],
          ),
          LessonStep(
            fen: '4k3/8/8/8/1Pp5/8/8/4K3 b - b3 0 1',
            explanationAr:
                'الآن دورك بالأسود! قفز بيدق الأبيض إلى b4، فالتقطه فوراً بالتجاوز على b3.',
            explanationEn:
                'Now it is your turn as Black! White just jumped to b4 — capture en passant on b3 immediately.',
            expectedMovesUci: ['c4b3'],
            highlightSquares: ['b3'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch3_l3',
        chapterId: 'ch_3',
        titleAr: 'ترقية البيدق والترقية لحصان',
        titleEn: 'Pawn Promotion & Underpromotion',
        xpReward: 25,
        steps: [
          LessonStep(
            fen: '6k1/4P1p1/6K1/8/8/8/8/8 w - - 0 1',
            explanationAr:
                'عندما يصل البيدق للصف الأخير يترقّى لأي قطعة عدا الملك. رقِّ البيدق إلى وزير لتنفيذ كش مات!',
            explanationEn:
                'When a pawn reaches the last rank, it promotes! Promote to a Queen for immediate checkmate.',
            expectedMovesUci: ['e7e8q'],
            highlightSquares: ['e8'],
          ),
          LessonStep(
            fen: '8/3P4/2k1q3/8/8/8/8/6K1 w - - 0 1',
            explanationAr:
                'أحياناً الترقية لحصان أفضل من الوزير! رقِّ البيدق إلى حصان على d8 لصنع شوكة ملكية على الملك والوزير!',
            explanationEn:
                'Sometimes underpromoting to a Knight is strongest! Promote to a Knight on d8 to fork the king and queen!',
            expectedMovesUci: ['d7d8n'],
            highlightSquares: ['d8', 'c6', 'e6'],
          ),
        ],
      ),
    ],
  ),

  CourseChapter(
    id: 'ch_4',
    order: 4,
    track: CourseTrack.foundations,
    titleAr: 'نقطة التفتيش ١: إتقان القواعد',
    titleEn: 'Checkpoint 1: Rules Mastery',
    subtitleAr: 'اختبر إتقانك لحركة القطع والكش والقواعد الخاصة.',
    subtitleEn: 'Prove your mastery of piece movement, checks, and special rules.',
    isCheckpoint: true,
    lessons: [
      CourseLesson(
        id: 'ch4_l1',
        chapterId: 'ch_4',
        titleAr: 'اختبار الأسر والكش',
        titleEn: 'Capture & Check Quiz',
        xpReward: 60,
        steps: [
          LessonStep(
            fen: '4k3/8/3q4/8/2N5/8/8/4K3 w - - 0 1',
            explanationAr:
                'الوزير الأسود على d6 دون حماية. التقطه بالحصان!',
            explanationEn:
                'The black queen on d6 is undefended. Capture it with your knight!',
            expectedMovesUci: ['c4d6'],
          ),
          LessonStep(
            fen: '6k1/5ppp/8/8/8/8/4R3/6K1 w - - 0 1',
            explanationAr:
                'الصف الخلفي للأسود مفتوح تماماً. نفّذ كش مات في نقلة واحدة!',
            explanationEn:
                'Black\'s back rank is wide open. Deliver checkmate in one move!',
            expectedMovesUci: ['e2e8'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch4_l2',
        chapterId: 'ch_4',
        titleAr: 'اختبار القواعد الخاصة',
        titleEn: 'Special Rules Quiz',
        xpReward: 60,
        steps: [
          LessonStep(
            fen: '4k3/8/8/2Pp4/8/8/8/4K3 w - d6 0 1',
            explanationAr:
                'نفّذ الأخذ بالتجاوز لإزالة البيدق الأسود الذي تحرك إلى d5.',
            explanationEn:
                'Use the en passant rule to capture the pawn that just moved to d5.',
            expectedMovesUci: ['c5d6'],
          ),
          LessonStep(
            fen: 'r1bqk2r/pppp1ppp/2n2n2/2b1p3/4P3/2N2N2/PPPPBPPP/R1BQK2R w KQkq - 0 1',
            explanationAr:
                'أكملت انتشار قطعك؛ حصّن ملكك الآن بالتبييت القصير.',
            explanationEn:
                'Your pieces are developed — tuck your king into safety with kingside castling.',
            expectedMovesUci: ['e1g1'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch4_l3',
        chapterId: 'ch_4',
        titleAr: 'اختبار الهروب والترقية',
        titleEn: 'Escape & Promote',
        xpReward: 80,
        steps: [
          LessonStep(
            fen: '4k3/8/8/8/4B3/3r4/8/3K4 w - - 0 1',
            explanationAr:
                'أنت تحت الكش من الرخ الأسود. اختر أفضل رد لربح الرخ فوراً!',
            explanationEn:
                'You are in check from the black rook. Find the best response to win the rook immediately!',
            expectedMovesUci: ['e4d3'],
          ),
          LessonStep(
            fen: '5k2/3P4/5K2/8/8/8/8/8 w - - 0 1',
            explanationAr:
                'بيدقك على وشك الترقية؛ اختم نقطة التفتيش الأولى بترقية قاتلة!',
            explanationEn:
                'Your pawn is ready to crown — finish Checkpoint 1 with a mating promotion!',
            expectedMovesUci: ['d7d8q'],
          ),
        ],
      ),
    ],
  ),

  // ===========================================================================
  // TRACK 2: TACTICS (Chapters 5 - 8)
  // ===========================================================================
  CourseChapter(
    id: 'ch_5',
    order: 5,
    track: CourseTrack.tactics,
    titleAr: 'الشوكة والهجوم المزدوج',
    titleEn: 'Forks & Double Attacks',
    subtitleAr: 'هاجم قطعتين في آن واحد لتحقيق مكسب مادي حتمي.',
    subtitleEn: 'Attack two targets at once to win material by force.',
    isCheckpoint: false,
    lessons: [
      CourseLesson(
        id: 'ch5_l1',
        chapterId: 'ch_5',
        titleAr: 'شوكة الحصان الملكية',
        titleEn: 'The Knight Fork',
        xpReward: 30,
        steps: [
          LessonStep(
            fen: 'q3k3/8/8/3N4/8/8/8/4K3 w - - 0 1',
            explanationAr:
                'اصنع شوكة ملكية بالحصان تهاجم الملك والوزير معاً ثم التقط الوزير!',
            explanationEn:
                'Execute a royal knight fork attacking both the king and queen, then capture the queen!',
            expectedMovesUci: ['d5c7', 'e8d7', 'c7a8'],
            highlightSquares: ['c7'],
          ),
          LessonStep(
            fen: '1r3k2/8/8/2N5/8/8/8/4K3 w - - 0 1',
            explanationAr:
                'اقفز بالحصان لمهاجمة الملك والرخ في وقت واحد ثم اربح الرخ.',
            explanationEn:
                'Jump with the knight to fork the king and rook simultaneously, then win the rook.',
            expectedMovesUci: ['c5d7', 'f8e7', 'd7b8'],
            highlightSquares: ['d7'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch5_l2',
        chapterId: 'ch_5',
        titleAr: 'شوكة البيدق والوزير',
        titleEn: 'Pawn & Queen Forks',
        xpReward: 30,
        steps: [
          LessonStep(
            fen: '4k3/8/8/2b1n3/8/3P4/8/4K3 w - - 0 1',
            explanationAr:
                'حتى البيدق البسيط يصنع شوكة مدمّرة! ادفع البيدق إلى d4 لمهاجمة الفيل والحصان معاً.',
            explanationEn:
                'Even a humble pawn can deliver a crushing fork! Push to d4 to attack both minor pieces.',
            expectedMovesUci: ['d3d4'],
            highlightSquares: ['d4', 'c5', 'e5'],
          ),
          LessonStep(
            fen: '4k3/8/8/8/r7/8/1Q6/4K3 w - - 0 1',
            explanationAr:
                'أعطِ كشاً بالوزير على b5 لمهاجمة الملك والرخ البعيد على a4، ثم التقط الرخ!',
            explanationEn:
                'Check with your queen on b5 to fork the king and the distant rook on a4, then win the rook!',
            expectedMovesUci: ['b2b5', 'e8d8', 'b5a4'],
            highlightSquares: ['b5'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch5_l3',
        chapterId: 'ch_5',
        titleAr: 'شوكة الفيل والملك',
        titleEn: 'Bishop & King Forks',
        xpReward: 30,
        steps: [
          LessonStep(
            fen: '4k3/1r3r2/8/8/8/1B6/8/4K3 w - - 0 1',
            explanationAr:
                'ضع الفيل على المربع المركزي d5 لصنع شوكة على الرخّين معاً!',
            explanationEn:
                'Place your bishop on the central d5 square to fork both black rooks at once!',
            expectedMovesUci: ['b3d5'],
            highlightSquares: ['d5', 'b7', 'f7'],
          ),
          LessonStep(
            fen: '7k/8/8/2n1b3/3K4/8/8/8 w - - 0 1',
            explanationAr:
                'في النهايات يصبح الملك قطعة مهاجمة! تقدّم بالملك إلى d5 لصنع شوكة على الحصان والفيل.',
            explanationEn:
                'In the endgame, the king becomes an attacker! Step to d5 to fork the knight and bishop.',
            expectedMovesUci: ['d4d5'],
            highlightSquares: ['d5'],
          ),
        ],
      ),
    ],
  ),

  CourseChapter(
    id: 'ch_6',
    order: 6,
    track: CourseTrack.tactics,
    titleAr: 'التثبيت والسيخ',
    titleEn: 'Pins & Skewers',
    subtitleAr: 'شلّ حركة قطع الخصم أو اخترقها للحصول على القطعة الخلفية.',
    subtitleEn: 'Immobilize enemy defenders with pins or skewer through high-value pieces.',
    isCheckpoint: false,
    lessons: [
      CourseLesson(
        id: 'ch6_l1',
        chapterId: 'ch_6',
        titleAr: 'التثبيت المطلق',
        titleEn: 'The Absolute Pin',
        xpReward: 30,
        steps: [
          LessonStep(
            fen: '4k3/8/4n3/8/8/8/3R4/4K3 w - - 0 1',
            explanationAr:
                'ثبّت الحصان على e6 أمام ملكه باستخدام الرخ ثم التقطه عندما يبتعد الملك.',
            explanationEn:
                'Pin the knight on e6 to the black king with your rook, then win it!',
            expectedMovesUci: ['d2e2', 'e8f7', 'e2e6'],
            highlightSquares: ['e2', 'e6', 'e8'],
          ),
          LessonStep(
            fen: '4k3/8/4n3/8/8/8/8/3R2K1 w - - 0 1',
            explanationAr:
                'احتل العمود المفتوح e بالرخ لتثبيت الحصان أمام الملك بشكل كامل.',
            explanationEn:
                'Seize the open e-file with your rook to place the knight in an absolute pin.',
            expectedMovesUci: ['d1e1'],
            highlightSquares: ['e1'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch6_l2',
        chapterId: 'ch_6',
        titleAr: 'مهاجمة القطعة المثبتة',
        titleEn: 'Attacking the Pinned Piece',
        xpReward: 30,
        steps: [
          LessonStep(
            fen: '4k3/8/4n3/8/3P4/8/8/4R1K1 w - - 0 1',
            explanationAr:
                'الحصان مثبت على العمود e ولا يستطيع الهروب. هاجمه بالبيدق (أقل القطع قيمة)!',
            explanationEn:
                'The knight is pinned on the e-file and cannot move. Pressure it with your pawn!',
            expectedMovesUci: ['d4d5'],
            highlightSquares: ['d5', 'e6'],
          ),
          LessonStep(
            fen: '3k4/8/3r4/8/4P3/8/8/3RK3 w - - 0 1',
            explanationAr:
                'الرخ الأسود على d6 مثبت أمام الملك؛ ادفع البيدق إلى e5 لربحه!',
            explanationEn:
                'Black\'s rook on d6 is pinned to the king; push e5 to attack and win it!',
            expectedMovesUci: ['e4e5'],
            highlightSquares: ['e5', 'd6'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch6_l3',
        chapterId: 'ch_6',
        titleAr: 'السيخ (Skewer)',
        titleEn: 'The Skewer',
        xpReward: 30,
        steps: [
          LessonStep(
            fen: '8/7q/6k1/8/8/8/4B3/4K3 w - - 0 1',
            explanationAr:
                'السيخ عكس التثبيت: هاجم الملك أولاً ليضطر للابتعاد وكشف الوزير خلفه!',
            explanationEn:
                'A skewer attacks a high-value piece first so it must move, exposing the piece behind it. Check on d3 and win the queen!',
            expectedMovesUci: ['e2d3', 'g6f6', 'd3h7'],
            highlightSquares: ['d3', 'h7'],
          ),
          LessonStep(
            fen: '4k2q/8/8/8/8/8/8/R5K1 w - - 0 1',
            explanationAr:
                'أعطِ كشاً بالرخ على الصف الثامن لصنع سيخ على الملك والوزير، ثم التقط الوزير!',
            explanationEn:
                'Deliver check on the 8th rank to skewer the king and queen, then capture the queen!',
            expectedMovesUci: ['a1a8', 'e8e7', 'a8h8'],
            highlightSquares: ['a8', 'h8'],
          ),
        ],
      ),
    ],
  ),

  CourseChapter(
    id: 'ch_7',
    order: 7,
    track: CourseTrack.tactics,
    titleAr: 'الهجوم المكشوف والصف الخلفي',
    titleEn: 'Discovered Attacks & Back Rank',
    subtitleAr: 'افتح خط الهجوم بتحريك قطعة أمامية واستثمر ضعف الصف الأخير.',
    subtitleEn: 'Unleash hidden lines with discovered checks and punish weak back ranks.',
    isCheckpoint: false,
    lessons: [
      CourseLesson(
        id: 'ch7_l1',
        chapterId: 'ch_7',
        titleAr: 'الكش المكشوف والكش المزدوج',
        titleEn: 'Discovered & Double Check',
        xpReward: 35,
        steps: [
          LessonStep(
            fen: '4k3/8/8/q3N3/8/8/8/4R1K1 w - - 0 1',
            explanationAr:
                'انقل الحصان إلى c6 لفتح كش الرخ على الملك ومهاجمة الوزير على a5 في وقت واحد!',
            explanationEn:
                'Move your knight to c6 to unleash a discovered check from your rook while attacking the queen on a5!',
            expectedMovesUci: ['e5c6', 'e8f7', 'c6a5'],
            highlightSquares: ['c6', 'a5'],
          ),
          LessonStep(
            fen: 'r3k3/8/4N3/8/8/8/8/4R1K1 w - - 0 1',
            explanationAr:
                'الكش المزدوج يجبر الملك على الحركة دون أي فرصة لحجب الكش! نفّذ Nc7++ ثم التقط الرخ.',
            explanationEn:
                'A double check forces the king to move — no block is possible! Play Nc7++ and capture the rook.',
            expectedMovesUci: ['e6c7', 'e8d8', 'c7a8'],
            highlightSquares: ['c7', 'a8'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch7_l2',
        chapterId: 'ch_7',
        titleAr: 'إبعاد المدافع عن الصف الخلفي',
        titleEn: 'Back-Rank Deflection',
        xpReward: 35,
        steps: [
          LessonStep(
            fen: '6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1',
            explanationAr:
                'عندما تنحصر البيادق أمام الملك يصبح الصف الخلفي نقطة ضعف قاتلة. نفّذ كش مات!',
            explanationEn:
                'When pawns trap the king on the back rank, a rook invasion is fatal. Deliver checkmate!',
            expectedMovesUci: ['d1d8'],
          ),
          LessonStep(
            fen: '3r2k1/5ppp/8/3q4/8/1Q6/5PPP/4R1K1 w - - 0 1',
            explanationAr:
                'الرخ الأسود يحرس الصف الخلفي لكنه مشغول بحماية وزيره؛ التقط الوزير على d5 ثم نفّذ Re8#!',
            explanationEn:
                'The black rook defends the back rank and the queen at the same time! Capture on d5, then mate on e8!',
            expectedMovesUci: ['b3d5', 'd8d5', 'e1e8'],
            highlightSquares: ['d5', 'e8'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch7_l3',
        chapterId: 'ch_7',
        titleAr: 'فتح منفذ للملك (Luft)',
        titleEn: 'Creating Luft (Escape Square)',
        xpReward: 35,
        steps: [
          LessonStep(
            fen: '6k1/4Rpp1/7p/8/8/5PN1/1r4PP/6K1 w - - 0 1',
            explanationAr:
                'يهدد الأسود بكش مات على b1! افتح منفذاً لملكك بدفع البيدق h3 لتأمين الهروب.',
            explanationEn:
                'Black threatens Rb1+ back-rank mate! Create luft for your king by pushing h3.',
            expectedMovesUci: ['h2h3'],
            highlightSquares: ['h3', 'h2'],
          ),
          LessonStep(
            fen: '6k1/5ppp/8/8/8/8/1Q3PPP/6K1 w - - 0 1',
            explanationAr:
                'بالمقابل، عاقب غياب المنفذ عند الخصم بكش مات فوري بالوزير على b8!',
            explanationEn:
                'Now punish the opponent\'s lack of luft with an immediate queen mate on b8!',
            expectedMovesUci: ['b2b8'],
          ),
        ],
      ),
    ],
  ),

  CourseChapter(
    id: 'ch_8',
    order: 8,
    track: CourseTrack.tactics,
    titleAr: 'نقطة التفتيش ٢: التكتيك والانتصار',
    titleEn: 'Checkpoint 2: First Wins & Tactics',
    subtitleAr: 'طبّق الشوكة والتثبيت والكش المكشوف لاجتياز اختبار التكتيك.',
    subtitleEn: 'Combine forks, pins, and discovered attacks to pass Checkpoint 2.',
    isCheckpoint: true,
    lessons: [
      CourseLesson(
        id: 'ch8_l1',
        chapterId: 'ch_8',
        titleAr: 'ماتات تكتيكية',
        titleEn: 'Tactical Checkmates',
        xpReward: 70,
        steps: [
          LessonStep(
            fen: '5r1k/6pp/8/8/3Q4/2B5/5PPP/6K1 w - - 0 1',
            explanationAr:
                'الوزير والفيل يشكلان بطارية قاتلة على الوتر الطويل. نفّذ كش مات على g7!',
            explanationEn:
                'Your queen and bishop form a deadly battery on the long diagonal. Mate on g7!',
            expectedMovesUci: ['d4g7'],
          ),
          LessonStep(
            fen: '4r1k1/3q1ppp/8/1Q6/8/7P/5PP1/4R1K1 w - - 0 1',
            explanationAr:
                'استغل تفوّقك على العمود e؛ ضحِّ بالرخ على e8 ثم اختم بالمات بالوزير!',
            explanationEn:
                'Exploit your control of the e-file: sacrifice the rook on e8 and finish with your queen!',
            expectedMovesUci: ['e1e8', 'd7e8', 'b5e8'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch8_l2',
        chapterId: 'ch_8',
        titleAr: 'تحدي الشوكة والتثبيت',
        titleEn: 'Forks & Pins Challenge',
        xpReward: 70,
        steps: [
          LessonStep(
            fen: '8/1q3k2/8/8/2N5/8/8/4K3 w - - 0 1',
            explanationAr:
                'اعثر على نقلة الحصان التي تهاجم الملك والوزير معاً ثم التقط الوزير.',
            explanationEn:
                'Find the knight jump that forks king and queen, then win the queen.',
            expectedMovesUci: ['c4d6', 'f7f6', 'd6b7'],
          ),
          LessonStep(
            fen: '4k3/4n3/8/5P2/8/8/4R3/4K3 w - - 0 1',
            explanationAr:
                'الحصان مثبت أمام ملكه. هاجمه بالبيدق بدلاً من التبادل المتعجل!',
            explanationEn:
                'The knight is pinned to its king. Attack it with your pawn rather than trading prematurely!',
            expectedMovesUci: ['f5f6'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch8_l3',
        chapterId: 'ch_8',
        titleAr: 'تحدي الهجوم المكشوف',
        titleEn: 'Discovered Attack Challenge',
        xpReward: 80,
        steps: [
          LessonStep(
            fen: '4k3/8/8/r3B3/8/8/8/4R1K1 w - - 0 1',
            explanationAr:
                'أعطِ كشاً مكشوفاً بالفيل يهاجم الرخ الأسود على a5، ثم اربح الرخ!',
            explanationEn:
                'Unleash a discovered check with your bishop that simultaneously attacks the rook on a5!',
            expectedMovesUci: ['e5c7', 'e8f7', 'c7a5'],
          ),
          LessonStep(
            fen: '7k/8/5N2/8/8/8/6R1/6K1 w - - 0 1',
            explanationAr:
                'نسّق بين الحصان والرخ لتنفيذ «المات العربي» الكلاسيكي!',
            explanationEn:
                'Coordinate your knight and rook to deliver the classic Arabian Checkmate!',
            expectedMovesUci: ['g2g8'],
          ),
        ],
      ),
    ],
  ),

  // ===========================================================================
  // TRACK 3: STRATEGY & ENDGAMES (Chapters 9 - 12)
  // ===========================================================================
  CourseChapter(
    id: 'ch_9',
    order: 9,
    track: CourseTrack.strategyEndgames,
    titleAr: 'السيطرة على الوسط والانتشار',
    titleEn: 'Center & Development',
    subtitleAr: 'ابنِ افتتاحاً متيناً بالسيطرة على الوسط وتطوير القطع وأمان الملك.',
    subtitleEn: 'Build a strong opening with central control, fast development, and king safety.',
    isCheckpoint: false,
    lessons: [
      CourseLesson(
        id: 'ch9_l1',
        chapterId: 'ch_9',
        titleAr: 'السيطرة على الوسط',
        titleEn: 'Controlling the Center',
        xpReward: 35,
        steps: [
          LessonStep(
            fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
            explanationAr:
                'تبدأ الخطة السليمة بالسيطرة على مربعات الوسط (e4, d4, e5, d5). افتح المباراة بنقلة e4!',
            explanationEn:
                'A sound opening starts by claiming central space (e4, d4, e5, d5). Open with 1. e4!',
            expectedMovesUci: ['e2e4'],
            highlightSquares: ['e4', 'd5', 'f5'],
          ),
          LessonStep(
            fen: 'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3',
            explanationAr:
                'نازع الأسود على الوسط وافتح خطوط فيلتك بدفع البيدق إلى d4!',
            explanationEn:
                'Challenge the center immediately and open diagonals for your pieces by pushing d4!',
            expectedMovesUci: ['d2d4'],
            highlightSquares: ['d4', 'e5'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch9_l2',
        chapterId: 'ch_9',
        titleAr: 'الانتشار السريع للقطع الخفيفة',
        titleEn: 'Rapid Minor-Piece Development',
        xpReward: 35,
        steps: [
          LessonStep(
            fen: 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
            explanationAr:
                'انشر الحصان نحو الوسط مبكراً! العب Nf3 لتهديد البيدق e5 والتمهيد للتبييت.',
            explanationEn:
                'Develop knights toward the center early! Play Nf3 to attack e5 and prepare castling.',
            expectedMovesUci: ['g1f3'],
            highlightSquares: ['f3', 'e5'],
          ),
          LessonStep(
            fen: 'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3',
            explanationAr:
                'طوّر الفيل إلى c4 لتصويب النظر نحو نقطة f7 الضعيفة في معسكر الأسود.',
            explanationEn:
                'Develop your bishop to c4, eyeing Black\'s vulnerable f7 square.',
            expectedMovesUci: ['f1c4'],
            highlightSquares: ['c4', 'f7'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch9_l3',
        chapterId: 'ch_9',
        titleAr: 'أمان الملك وربط الرخاخ',
        titleEn: 'King Safety & Connecting Rooks',
        xpReward: 35,
        steps: [
          LessonStep(
            fen: 'r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/3P1N2/PPP2PPP/RNBQK2R w KQkq - 0 5',
            explanationAr:
                'لا تترك ملكك في الوسط طويلاً؛ بيّت تبييتاً قصيراً الآن!',
            explanationEn:
                'Never leave your king in the center too long — castle kingside now!',
            expectedMovesUci: ['e1g1'],
            highlightSquares: ['g1'],
          ),
          LessonStep(
            fen: 'r2q1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 0 7',
            explanationAr:
                'أكمل الانتشار بتثبيت الحصان على f6 بواسطة Bg5؛ هذه النقلة تربط أيضاً بين رخّيك في الصف الأول.',
            explanationEn:
                'Complete development by pinning the f6 knight with Bg5 — this also connects your rooks!',
            expectedMovesUci: ['c1g5'],
            highlightSquares: ['g5', 'f6'],
          ),
        ],
      ),
    ],
  ),

  CourseChapter(
    id: 'ch_10',
    order: 10,
    track: CourseTrack.strategyEndgames,
    titleAr: 'نقطة التفتيش ٣: المعاقل والأعمدة المفتوحة',
    titleEn: 'Checkpoint 3: Outposts & Open Files',
    subtitleAr: 'استغل المربعات الضعيفة والأعمدة المفتوحة لبناء تفوّق موضعي حاسم.',
    subtitleEn: 'Dominate outposts, open files, and pawn breaks for positional mastery.',
    isCheckpoint: true,
    lessons: [
      CourseLesson(
        id: 'ch10_l1',
        chapterId: 'ch_10',
        titleAr: 'معاقل الحصان (Outposts)',
        titleEn: 'Knight Outposts',
        xpReward: 80,
        steps: [
          LessonStep(
            fen: 'r2q1rk1/pp1nbppp/3p4/2p1p3/4P3/2N1BP2/PPP1B1PP/R2Q1RK1 w - - 0 1',
            explanationAr:
                'ترك الأسود فجوة دائمة على d5 لا يمكن لأي بيدق طردك منها. ازرع حصانك في هذا المعقل القوي!',
            explanationEn:
                'Black created a permanent hole on d5 that no pawn can ever attack. Plant your knight on the d5 outpost!',
            expectedMovesUci: ['c3d5'],
            highlightSquares: ['d5'],
          ),
          LessonStep(
            fen: 'r2q1rk1/pp2bppp/3p1n2/2p1p1B1/4P3/2N2N2/PPP1BPPP/R2Q1RK1 w - - 0 1',
            explanationAr:
                'قبل احتلال d5، تخلّص من الحصان الأسود على f6 الذي يراقبه!',
            explanationEn:
                'Before occupying d5, eliminate the f6 knight that guards that outpost!',
            expectedMovesUci: ['g5f6'],
            highlightSquares: ['f6', 'd5'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch10_l2',
        chapterId: 'ch_10',
        titleAr: 'الأعمدة المفتوحة والصف السابع',
        titleEn: 'Open Files & 7th Rank',
        xpReward: 80,
        steps: [
          LessonStep(
            fen: 'r4rk1/pp3ppp/2p5/8/8/2P5/PPQ2PPP/R5K1 w - - 0 1',
            explanationAr:
                'العمود d مفتوح تماماً من البيادق. احتلّه فوراً بالرخ على d1!',
            explanationEn:
                'The d-file is completely open of pawns. Seize it immediately with Rd1!',
            expectedMovesUci: ['a1d1'],
            highlightSquares: ['d1'],
          ),
          LessonStep(
            fen: 'r4rk1/pp3ppp/2p5/8/8/2P5/PP3PPP/3R2K1 w - - 0 1',
            explanationAr:
                'اقتحم الصف السابع بالرخ إلى d7 لمهاجمة بيادق الأسود وشلّ قطعه!',
            explanationEn:
                'Invade the 7th rank with Rd7 to pressure Black\'s pawns and tie down their pieces!',
            expectedMovesUci: ['d1d7'],
            highlightSquares: ['d7', 'b7', 'f7'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch10_l3',
        chapterId: 'ch_10',
        titleAr: 'كسر البيادق وتنشيط الفيل',
        titleEn: 'Pawn Breaks & Active Pieces',
        xpReward: 90,
        steps: [
          LessonStep(
            fen: 'r1bq1rk1/pp1nbppp/3p4/2p1p3/4P3/2P2N2/PP1PBPPP/R1BQ1RK1 w - - 0 1',
            explanationAr:
                'حارب مساحة الوسط بالضربة البيدقية المحضّرة d4!',
            explanationEn:
                'Strike at Black\'s central structure with the prepared d4 pawn break!',
            expectedMovesUci: ['d2d4'],
            highlightSquares: ['d4'],
          ),
          LessonStep(
            fen: 'r2q1rk1/pp3ppp/2p5/3p4/3P4/1P6/P4PPP/2B1R1K1 w - - 0 1',
            explanationAr:
                'الفيل على c1 خامد؛ نشّطه على الوتر المفتوح a3-f8 لمهاجمة الرخ ومنع تنفّس الأسود!',
            explanationEn:
                'Your bishop on c1 is passive — activate it on a3 to target the f8 rook along the open diagonal!',
            expectedMovesUci: ['c1a3'],
            highlightSquares: ['a3', 'f8'],
          ),
        ],
      ),
    ],
  ),

  CourseChapter(
    id: 'ch_11',
    order: 11,
    track: CourseTrack.strategyEndgames,
    titleAr: 'أساسيات النهايات',
    titleEn: 'Essential Endgames',
    subtitleAr: 'أتقن تقنيات الملك والبيدق وعزل الملك بالرخ والماتات الأساسية.',
    subtitleEn: 'Learn king opposition, rook cutoffs, and fundamental mating patterns.',
    isCheckpoint: false,
    lessons: [
      CourseLesson(
        id: 'ch11_l1',
        chapterId: 'ch_11',
        titleAr: 'نشاط الملك والتقابل',
        titleEn: 'King Activity & Opposition',
        xpReward: 40,
        steps: [
          LessonStep(
            fen: '4k3/8/8/3K4/3P4/8/8/8 w - - 0 1',
            explanationAr:
                'تقابل الملكين أمام البيدق مفتاح الفوز! ادخل إلى e6 لانتزاع التقابل المباشر.',
            explanationEn:
                'Direct opposition in front of your pawn wins the game! Step to e6 to seize the opposition.',
            expectedMovesUci: ['d5e6'],
            highlightSquares: ['e6', 'e8'],
          ),
          LessonStep(
            fen: '3k4/8/3K4/4P3/8/8/8/8 w - - 0 1',
            explanationAr:
                'الملك متمركز أمام البيدق بالفعل؛ ادفع البيدق خطوة بخطوة نحو الترقية!',
            explanationEn:
                'Your king already leads the pawn. Advance the pawn steadily toward promotion!',
            expectedMovesUci: ['e5e6', 'd8e8', 'e6e7'],
            highlightSquares: ['e7'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch11_l2',
        chapterId: 'ch_11',
        titleAr: 'عزل الملك بالرخ',
        titleEn: 'Rook Cutoffs & Positioning',
        xpReward: 40,
        steps: [
          LessonStep(
            fen: '8/8/8/4k3/1P6/8/R7/4K3 w - - 0 1',
            explanationAr:
                'لا تتسرع بالكش على e2؛ اعزل الملك الأسود عن بيدقك على عمود d باستخدام Rd2!',
            explanationEn:
                'Avoid giving a useless check on e2 — cut off the black king from your pawn with Rd2!',
            expectedMovesUci: ['a2d2'],
            highlightSquares: ['d2'],
          ),
          LessonStep(
            fen: '1r2k3/8/8/8/1P6/8/8/3RK3 w - - 0 1',
            explanationAr:
                'القاعدة الذهبية في نهايات الرخاخ: ضع رخّك خلف البيدق السالك! العب Rb1.',
            explanationEn:
                'Golden rule of rook endgames: place your rook behind the passed pawn! Play Rb1.',
            expectedMovesUci: ['d1b1'],
            highlightSquares: ['b1', 'b4'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch11_l3',
        chapterId: 'ch_11',
        titleAr: 'الماتات الأساسية بالوزير والرخ',
        titleEn: 'Queen & Rook Basic Mates',
        xpReward: 40,
        steps: [
          LessonStep(
            fen: '7k/7p/5K2/8/8/8/4Q3/8 w - - 0 1',
            explanationAr:
                'الملك الأبيض يساند الوزير من مسافة مثالية؛ نفّذ كش مات بالوزير على الصف الثامن!',
            explanationEn:
                'Your king supports the 8th rank cleanly. Deliver checkmate with your queen!',
            expectedMovesUci: ['e2e8'],
          ),
          LessonStep(
            fen: '4k3/8/4K3/8/8/8/R7/8 w - - 0 1',
            explanationAr:
                'حصلت على التقابل مع الملك على الحافة؛ اختم بمات الرخ والملك!',
            explanationEn:
                'With direct opposition against a king on the edge, deliver rook checkmate!',
            expectedMovesUci: ['a2a8'],
          ),
        ],
      ),
    ],
  ),

  CourseChapter(
    id: 'ch_12',
    order: 12,
    track: CourseTrack.strategyEndgames,
    titleAr: 'نقطة التفتيش ٤: التخرج والإتقان الكامل',
    titleEn: 'Checkpoint 4: Master Graduation',
    subtitleAr: 'الاختبار الختامي: تقنيات النهايات الدقيقة والتركيبات القاتلة.',
    subtitleEn: 'Final mastery exam: precision endgames and full-board checkmate combinations.',
    isCheckpoint: true,
    lessons: [
      CourseLesson(
        id: 'ch12_l1',
        chapterId: 'ch_12',
        titleAr: 'دقة النهايات (لوسينا والاختراق)',
        titleEn: 'Endgame Precision',
        xpReward: 90,
        steps: [
          LessonStep(
            fen: '1K1k4/1P6/8/8/8/8/r7/4R3 w - - 0 1',
            explanationAr:
                'وضعية لوسينا: أبعد الملك الأسود بكش Rd1+ ثم ارفع رخّك للصف الرابع لبناء الجسر!',
            explanationEn:
                'Lucena Position: check the black king away with Rd1+, then lift your rook to the 4th rank to build the bridge!',
            expectedMovesUci: ['e1d1', 'd8e7', 'd1d4'],
          ),
          LessonStep(
            fen: '8/5ppp/2k5/5PPP/8/3K4/8/8 w - - 0 1',
            explanationAr:
                'نفّذ اختراق البيادق الكلاسيكي بتضحية g6 لفتح طريق الترقية!',
            explanationEn:
                'Execute the classic 3-vs-3 pawn breakthrough with g6! to force a passed pawn.',
            expectedMovesUci: ['g5g6'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch12_l2',
        chapterId: 'ch_12',
        titleAr: 'التركيبات الهجومية الكلاسيكية',
        titleEn: 'Classic Attacking Combinations',
        xpReward: 90,
        steps: [
          LessonStep(
            fen: 'r1bq1rk1/pp1n1ppp/2n1p3/3p4/3P4/2NBPN2/PP3PPP/R1BQ1RK1 w - - 0 1',
            explanationAr:
                'تضحية الهدية اليونانية! ضحِّ بالفيل على h7 ثم اقفز بالحصان إلى g5 بكش!',
            explanationEn:
                'The Greek Gift Sacrifice! Sacrifice your bishop on h7, then leap with Ng5+!',
            expectedMovesUci: ['d3h7', 'g8h7', 'f3g5'],
          ),
          LessonStep(
            fen: '2kr4/p2n1ppp/2p5/8/5B2/2P5/PP2BPPP/R3K2R w - - 0 1',
            explanationAr:
                'نفّذ «مات بودن» الخاطف بتقاطع الفيلين عبر وترَي a6-c8 وf4-b8!',
            explanationEn:
                'Deliver Boden\'s Checkmate with criss-crossing bishops along a6-c8 and f4-b8!',
            expectedMovesUci: ['e2a6'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch12_l3',
        chapterId: 'ch_12',
        titleAr: 'الاختبار النهائي — مات في نقلتين',
        titleEn: 'Grand Finale — Mate in 2',
        xpReward: 100,
        steps: [
          LessonStep(
            fen: '4rqk1/5p1p/6p1/8/3Q4/8/5PPP/4R1K1 w - - 0 1',
            explanationAr:
                'ضحِّ بالرخ على e8 لفتح الوتر الطويل أمام الوزير واختم بالمات في الزاوية h8!',
            explanationEn:
                'Sacrifice your rook on e8 to clear the long diagonal and mate with Qh8#!',
            expectedMovesUci: ['e1e8', 'f8e8', 'd4h8'],
          ),
          LessonStep(
            fen: '5r1k/6pp/7N/8/8/1Q6/8/6K1 w - - 0 1',
            explanationAr:
                'الخطوة الأخيرة للتخرج: نفّذ «المات المختنق» بتضحية الوزير على g8 ثم Nf7#!',
            explanationEn:
                'Final step to graduation: deliver the Smothered Mate with Qg8+ followed by Nf7#!',
            expectedMovesUci: ['b3g8', 'f8g8', 'h6f7'],
          ),
        ],
      ),
    ],
  ),

  // ===========================================================================
  // TRACK 3 CONTINUED: MASTERY CHAPTERS (Chapters 13 - 14)
  // ===========================================================================
  CourseChapter(
    id: 'ch13_pawn_endgames',
    order: 13,
    track: CourseTrack.strategyEndgames,
    titleAr: 'إتقان نهايات البيادق',
    titleEn: 'Pawn Endgames Mastery',
    subtitleAr: 'أتقن التقابل المباشر والبعيد وقاعدة المربع والالتفاف واختراقات البيادق.',
    subtitleEn: 'Master direct & distant opposition, rule of the square, outflanking, and pawn breakthroughs.',
    isCheckpoint: false,
    lessons: [
      CourseLesson(
        id: 'ch13_l1',
        chapterId: 'ch13_pawn_endgames',
        titleAr: 'التقابل المباشر والبعيد',
        titleEn: 'Direct & Distant Opposition',
        xpReward: 50,
        steps: [
          LessonStep(
            fen: '8/8/3k4/8/2K5/3P4/8/8 w - - 0 1',
            explanationAr:
                'تحرّك إلى d4 لانتزاع التقابل المباشر أمام الملك الأسود، ثم تسلّل إلى e5 عندما يتراجع!',
            explanationEn:
                'Step to d4 to seize direct opposition in front of the black king, then outflank to e5 when it gives way!',
            expectedMovesUci: ['c4d4', 'd6c6', 'd4e5'],
            highlightSquares: ['d4', 'd6'],
          ),
          LessonStep(
            fen: '4k3/8/8/8/8/8/3P4/4K3 w - - 0 1',
            explanationAr:
                'اترك عدداً فردياً من المربعات بين الملكين على العمود e عبر Ke2 وحافظ على التقابل البعيد!',
            explanationEn:
                'Leave an odd number of squares between the kings on the e-file with Ke2 and maintain distant opposition!',
            expectedMovesUci: ['e1e2', 'e8e7', 'e2e3'],
            highlightSquares: ['e2', 'e8'],
          ),
          LessonStep(
            fen: '3k4/7p/4K3/4P2P/8/8/8/8 w - - 0 1',
            explanationAr:
                'تجنّب d6 أو f6 اللتين تسمحان بدفاعات التعادل؛ تسلّل إلى f7 أولاً ثم ادفع البيدق بكش!',
            explanationEn:
                'Avoid d6 or f6 which allow stalemate defenses; step to f7 first, then push e6+!',
            expectedMovesUci: ['e6f7', 'd8d7', 'e5e6'],
            highlightSquares: ['f7', 'e6'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch13_l2',
        chapterId: 'ch13_pawn_endgames',
        titleAr: 'قاعدة المربع والبيادق السالكة',
        titleEn: 'Rule of the Square & Passed Pawns',
        xpReward: 50,
        steps: [
          LessonStep(
            fen: '8/8/k7/4K3/p7/8/8/8 w - - 0 1',
            explanationAr:
                'تطبيق قاعدة المربع: ادخل مربع البيدق a4 فوراً بالنقلة الوحيدة Kd4 للحاق به قبل الترقية!',
            explanationEn:
                'Apply the Rule of the Square: step inside the a4 pawn\'s square immediately with Kd4 to catch it!',
            expectedMovesUci: ['e5d4', 'a4a3', 'd4c3'],
            highlightSquares: ['d4', 'a4'],
          ),
          LessonStep(
            fen: '8/8/3k2p1/5p2/P2K1P2/6P1/8/8 w - - 0 1',
            explanationAr:
                'البيدق السالك الخارجي يجذب ملك الخصم بعيداً! ادفع a5 لإلهاء الأسود ثم اخترق إلى e5!',
            explanationEn:
                'An outside passed pawn decoys the enemy king away! Push a5 to distract Black, then invade on e5!',
            expectedMovesUci: ['a4a5', 'd6c6', 'd4e5'],
            highlightSquares: ['a5', 'e5'],
          ),
          LessonStep(
            fen: '8/1p6/p2k4/3P2p1/P1P3P1/2K5/8/8 w - - 0 1',
            explanationAr:
                'البيدق السالك المحمي على d5 يقيّد الملك الأسود؛ وجّه ملكك عبر d4 ثم e4 لغزو جناح الملك!',
            explanationEn:
                'Your protected passed pawn on d5 ties down Black\'s king; march your king via d4 and e4 to raid the kingside!',
            expectedMovesUci: ['c3d4', 'b7b6', 'd4e4'],
            highlightSquares: ['d5', 'e4'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch13_l3',
        chapterId: 'ch13_pawn_endgames',
        titleAr: 'الالتفاف واختراقات البيادق',
        titleEn: 'Outflanking & Pawn Breakthroughs',
        xpReward: 55,
        steps: [
          LessonStep(
            fen: '8/8/4k3/p3p3/P3P3/3K4/8/8 w - - 0 1',
            explanationAr:
                'الالتفاف الدقيق: تقدّم بملكك إلى c4 لتهديد Kb5 والانقضاض على البيدق a5 عند تراجع الأسود!',
            explanationEn:
                'Precise outflanking: step to c4 threatening Kb5, then seize the b5 infiltration square!',
            expectedMovesUci: ['d3c4', 'e6d6', 'c4b5'],
            highlightSquares: ['c4', 'b5'],
          ),
          LessonStep(
            fen: '8/ppp5/5k2/PPP5/8/4K3/8/8 w - - 0 1',
            explanationAr:
                'اختراق 3 ضد 3 الكلاسيكي! ضحِّ بالبيدق الأوسط b6 ثم افتح الطريق بالنقلة القاضية a6!',
            explanationEn:
                'Classic 3-vs-3 pawn breakthrough! Sacrifice the center pawn with b6, then smash through with a6!',
            expectedMovesUci: ['b5b6', 'c7b6', 'a5a6'],
            highlightSquares: ['b6', 'a6'],
          ),
          LessonStep(
            fen: '8/8/5k2/8/P3K3/8/8/8 w - - 0 1',
            explanationAr:
                'أسلوب «الكتف»: اعترض طريق الملك الأسود بالنقلة Kd5 ثم Kc6 لتأمين ترقية بيدق الرخ a4!',
            explanationEn:
                'Shoulder the enemy king away! Play Kd5 followed by Kc6 to clear the path for the a-pawn!',
            expectedMovesUci: ['e4d5', 'f6e7', 'd5c6'],
            highlightSquares: ['d5', 'c6'],
          ),
        ],
      ),
    ],
  ),

  CourseChapter(
    id: 'ch14_rook_endgames',
    order: 14,
    track: CourseTrack.strategyEndgames,
    titleAr: 'إتقان نهايات الرخاخ',
    titleEn: 'Rook Endgames Mastery',
    subtitleAr: 'أتقن تقنية جسر لوسينا ودفاع فيليدور ووضع الرخ خلف البيدق وعزل الملك.',
    subtitleEn: 'Master the Lucena bridge, Philidor 6th-rank defense, rook behind the passer, and king cutoffs.',
    isCheckpoint: false,
    lessons: [
      CourseLesson(
        id: 'ch14_l1',
        chapterId: 'ch14_rook_endgames',
        titleAr: 'تقنية جسر لوسينا',
        titleEn: 'Lucena Bridge Technique',
        xpReward: 55,
        steps: [
          LessonStep(
            fen: '4K1k1/4P3/8/8/8/8/7r/1R6 w - - 0 1',
            explanationAr:
                'الخطوة الأولى في لوسينا: أبعد الملك الأسود بكش Rg1+ ثم ارفع رخّك إلى الصف الرابع Rg4 لبناء الجسر!',
            explanationEn:
                'Lucena Step 1: check the enemy king farther away with Rg1+, then lift your rook to the 4th rank with Rg4!',
            expectedMovesUci: ['b1g1', 'g8h7', 'g1g4'],
            highlightSquares: ['g1', 'g4'],
          ),
          LessonStep(
            fen: '4K3/4P3/7k/8/6R1/8/7r/8 w - - 0 1',
            explanationAr:
                'الخطوة الثانية: أخرج ملكك من أمام البيدق عبر Kf7 واقترب من رخّك على الصف الرابع رغم الكشات!',
            explanationEn:
                'Lucena Step 2: step your king out with Kf7 and march toward your 4th-rank rook!',
            expectedMovesUci: ['e8f7', 'h2f2', 'f7e6'],
            highlightSquares: ['f7', 'e6'],
          ),
          LessonStep(
            fen: '8/4P3/7k/4K3/6R1/8/4r3/8 w - - 0 1',
            explanationAr:
                'إتمام الجسر! سدّ الكش بالنقلة Re4 لتأمين الترقية الحاسمة لبيدق e7!',
            explanationEn:
                'Complete the bridge! Interpose with Re4 to shield the king and guarantee promotion!',
            expectedMovesUci: ['g4e4', 'e2e4', 'e5e4'],
            highlightSquares: ['e4', 'e7'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch14_l2',
        chapterId: 'ch14_rook_endgames',
        titleAr: 'دفاع فيليدور والصف السادس',
        titleEn: 'Philidor 6th-Rank Defense & Checking from Behind',
        xpReward: 55,
        steps: [
          LessonStep(
            fen: '8/4k3/8/4P3/5K2/8/r7/3R4 b - - 0 1',
            explanationAr:
                'دفاع فيليدور: ثبّت رخّك على الصف السادس بالنقلة Ra6 لمنع الملك الأبيض من التقدّم أمام بيدقه!',
            explanationEn:
                'Philidor Defense: anchor your rook on the 6th rank with Ra6 to deny White\'s king access to d6 and f6!',
            expectedMovesUci: ['a2a6'],
            highlightSquares: ['a6', 'f6', 'd6'],
          ),
          LessonStep(
            fen: '8/4k3/r3P3/5K2/3R4/8/8/8 b - - 0 1',
            explanationAr:
                'بمجرد أن يتقدّم البيدق إلى e6 يفقد الملك غطاءه! اسحب الرخ فوراً إلى الخلف على a1 للاستعداد للكش!',
            explanationEn:
                'Once the pawn advances to e6, the king loses shelter! Drop your rook behind White with Ra1!',
            expectedMovesUci: ['a6a1'],
            highlightSquares: ['a1', 'f1'],
          ),
          LessonStep(
            fen: '4k3/3R4/4P3/5K2/8/8/8/r7 b - - 0 1',
            explanationAr:
                'الكش المتواصل من الخلف: أطلق كش Rf1+ ثم واصل الملاحقة من الخلف بـ Re1+ لانتزاع التعادل!',
            explanationEn:
                'Checking from behind: fire Rf1+ and keep harassing White\'s king with Re1+ to secure the draw!',
            expectedMovesUci: ['a1f1', 'f5e5', 'f1e1'],
            highlightSquares: ['f1', 'e1'],
          ),
        ],
      ),
      CourseLesson(
        id: 'ch14_l3',
        chapterId: 'ch14_rook_endgames',
        titleAr: 'الرخ خلف البيدق السالك وعزل الملك',
        titleEn: 'Rook Behind the Passed Pawn & Cutting Off the King',
        xpReward: 55,
        steps: [
          LessonStep(
            fen: '4R3/5pk1/6p1/8/8/rp6/5PPP/6K1 w - - 0 1',
            explanationAr:
                'قاعدة تاراش الذهبية: ضع رخّك خلف البيدق السالك للخصم! العب Rb8 لتجميد الرخ والضغط على b3!',
            explanationEn:
                'Tarrasch\'s Golden Rule: put your rook behind the passed pawn! Play Rb8 to tie Black down, then activate your king.',
            expectedMovesUci: ['e8b8', 'g7f6', 'g1f1'],
            highlightSquares: ['b8', 'b3'],
          ),
          LessonStep(
            fen: '6r1/8/4k3/1P6/2K5/8/7R/8 w - - 0 1',
            explanationAr:
                'العزل العمودي: اعزل الملك الأسود عن البيدق b5 بوضع الرخ على d2 ثم تقدّم بملكك إلى b4!',
            explanationEn:
                'Vertical cutoff: cut off Black\'s king along the d-file with Rd2, then shelter your king on b4!',
            expectedMovesUci: ['h2d2', 'g8c8', 'c4b4'],
            highlightSquares: ['d2', 'e6'],
          ),
          LessonStep(
            fen: '5k2/8/8/4P3/4K3/8/6r1/3R4 w - - 0 1',
            explanationAr:
                'العزل الأفقي على الصف السابع: احبس الملك الأسود في الصف الثامن بـ Rd7 وحافظ على الصف السابع!',
            explanationEn:
                'Horizontal 7th-rank cutoff: trap Black\'s king on the back rank with Rd7 and stay on the 7th!',
            expectedMovesUci: ['d1d7', 'f8e8', 'd7a7'],
            highlightSquares: ['d7', 'a7'],
          ),
        ],
      ),
    ],
  ),
];

/// Returns all lessons across all chapters in progression order.
List<CourseLesson> get kAllCourseLessons =>
    [for (final ch in kCourseChapters) ...ch.lessons];

/// Returns the first lesson not in [completedLessonIds], or null if all are completed.
CourseLesson? nextUnfinishedLesson(Set<String> completedLessonIds) {
  for (final chapter in kCourseChapters) {
    for (final lesson in chapter.lessons) {
      if (!completedLessonIds.contains(lesson.id)) {
        return lesson;
      }
    }
  }
  return null;
}

/// Finds the parent chapter for a given [lessonId].
CourseChapter? chapterForLesson(String lessonId) {
  for (final chapter in kCourseChapters) {
    for (final lesson in chapter.lessons) {
      if (lesson.id == lessonId) return chapter;
    }
  }
  return null;
}
