import 'dart:convert';
import '../core/platform/platform_compat.dart';

import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum EndgameGoal { win, draw }

class EndgameDrill {
  const EndgameDrill({
    required this.id,
    required this.category,
    required this.fen,
    required this.playerSide,
    required this.goal,
    required this.difficulty,
    required this.titleAr,
    required this.titleEn,
    required this.goalAr,
    required this.goalEn,
    required this.tipAr,
    required this.tipEn,
    this.goalKind,
    this.groupId,
    this.groupAr = '',
    this.groupEn = '',
    this.chapterAr = '',
    this.chapterEn = '',
    this.sectionAr = '',
    this.sectionEn = '',
    this.source = 'chessmind',
    this.solutionUci = const [],
  });

  final String id;
  final String category;
  final String fen;
  final Side playerSide;
  final EndgameGoal goal;
  final int difficulty; // 1..3
  final String titleAr;
  final String titleEn;
  final String goalAr;
  final String goalEn;
  final String tipAr;
  final String tipEn;

  /// Lotus-style playout goal (`mate`, `promote`, `advantage`, `hold`) for
  /// drills imported from the Lotus endgame course; null for the core drills
  /// (which use the classic win = checkmate / draw = survive rules).
  final String? goalKind;

  /// Lesson group (e.g. `endgame_7:building_a_bridge`) the drill came from.
  final String? groupId;
  final String groupAr;
  final String groupEn;
  final String chapterAr;
  final String chapterEn;

  /// Course section the lesson belongs to (e.g. "Promotion with Two Pawns").
  final String sectionAr;
  final String sectionEn;

  /// Provenance tag (`chessmind_endgames` for pro drills).
  final String source;

  /// Model solution (UCI) when the source ships one (endgame_8 strict mode).
  final List<String> solutionUci;

  bool get isLotusPlayout => goalKind != null;

  String group(bool isArabic) => isArabic && groupAr.isNotEmpty ? groupAr : groupEn;
  String chapter(bool isArabic) =>
      isArabic && chapterAr.isNotEmpty ? chapterAr : chapterEn;

  /// Section title when known, else the chapter title.
  String section(bool isArabic) {
    final v = isArabic ? sectionAr : sectionEn;
    return v.isNotEmpty ? v : chapter(isArabic);
  }

  String title(bool isArabic) => isArabic ? titleAr : titleEn;
  String goalText(bool isArabic) => isArabic ? goalAr : goalEn;
  String tipText(bool isArabic) => isArabic ? tipAr : tipEn;
}

const kEndgameCategories = <String>[
  'basicMates',
  'pawnEndgames',
  'rookEndgames',
  'minorPieces',
  'queenEndgames',
];

const kEndgameDrills = <EndgameDrill>[
  // 1. Basic Checkmates (4)
  EndgameDrill(
    id: 'mate_kq_k',
    category: 'basicMates',
    fen: '8/8/8/4k3/8/8/3Q4/4K3 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 1,
    titleAr: 'كش مات بالوزير والملك',
    titleEn: 'King & Queen Checkmate',
    goalAr: 'ادفع الملك الأسود إلى الحافة ونفّذ كش مات دون تعادل.',
    goalEn: 'Drive the black king to the edge and deliver checkmate without stalemate.',
    tipAr: 'احصر الملك بالوزير على مسافة قفزة حصان، ثم اقترب بملكك لتنفيذ المات.',
    tipEn: 'Restrict the king with your queen at a knight\'s distance, then bring your king in.',
  ),
  EndgameDrill(
    id: 'mate_kr_k',
    category: 'basicMates',
    fen: '8/8/3k4/8/8/8/2R5/4K3 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 1,
    titleAr: 'كش مات بالرخ والملك',
    titleEn: 'King & Rook Checkmate',
    goalAr: 'اقطع الطريق على الملك بالرخ وحاصره على حافة الرقعة.',
    goalEn: 'Cut off the king with your rook and corner it on the board edge.',
    tipAr: 'استخدم الرخ لبناء سياج، وانتظر نقلة انتظار عند اللزوم لتحقيق التقابل.',
    tipEn: 'Use the rook to cut off ranks/files and wait when needed to gain opposition.',
  ),
  EndgameDrill(
    id: 'mate_k2r_k',
    category: 'basicMates',
    fen: '8/8/4k3/8/8/8/R7/1R2K3 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 1,
    titleAr: 'مات السُّلّم برُخّين',
    titleEn: 'Ladder Mate (Two Rooks)',
    goalAr: 'ادفع الملك صفاً بعد صف باستخدام الرخّين بالتناوب.',
    goalEn: 'Push the king back rank by rank using alternating rook checks.',
    tipAr: 'اقطع صفاً بالرخ الأول ثم أعطِ كشاً بالرخ الثاني، وابعِدهما إذا اقترب الملك.',
    tipEn: 'Cut off a rank with one rook, check with the other, and swing away if attacked.',
  ),
  EndgameDrill(
    id: 'mate_k2b_k',
    category: 'basicMates',
    fen: '8/8/8/3k4/8/8/2BB4/4K3 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'كش مات بالفيلين',
    titleEn: 'Two Bishops Checkmate',
    goalAr: 'تعاون بالملك والفيلين لدفع الملك الأسود إلى الزاوية.',
    goalEn: 'Coordinate king and bishops to herd the enemy king into a corner.',
    tipAr: 'ضع الفيلين جنباً إلى جنب في الوسط لخلق حاجز قطري لا يُخترق.',
    tipEn: 'Place the bishops side by side in the center to form an impassable diagonal wall.',
  ),

  // 2. Pawn Endgames (4)
  EndgameDrill(
    id: 'pawn_opposition_1',
    category: 'pawnEndgames',
    fen: '4k3/8/4K3/4P3/8/8/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 1,
    titleAr: 'المربعات المفتاحية والتقابل',
    titleEn: 'Key Squares & Opposition',
    goalAr: 'رقِّ البيدق إلى وزير وحقّق الفوز.',
    goalEn: 'Promote the pawn to a queen and win the game.',
    tipAr: 'تقدّم بالملك أولاً ولا تدفع البيدق بكش! حافظ على التقابل المباشر.',
    tipEn: 'Lead with your king, avoid pushing with check, and seize direct opposition.',
  ),
  EndgameDrill(
    id: 'pawn_breakthrough',
    category: 'pawnEndgames',
    fen: '8/5ppp/2k5/5PPP/8/3K4/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'اختراق البيادق؟ (3 ضد 3)',
    titleEn: 'Pawn Breakthrough? (3 vs 3)',
    goalAr: 'ملك الأسود قريب بما يكفي لإيقاف الاختراق، لذلك يقيّم المحرك الوضعية تعادلًا. حافظ على التعادل دون أن تخسر بيادقك.',
    goalEn: 'Black\'s king is close enough to stop the breakthrough, so Stockfish rates this a draw. Hold it without losing your pawns.',
    tipAr: 'اختراق g6 لا يفوز إلا إذا كان ملك الأسود بعيدًا. هنا قرّب ملكك (Kd4 أو Ke4).',
    tipEn: 'The g6 breakthrough only wins when Black\'s king is far away. Here bring your king up (Kd4 or Ke4).',
  ),
  EndgameDrill(
    id: 'pawn_outside_passer',
    category: 'pawnEndgames',
    fen: '8/8/1p2k3/p7/P2K4/1P6/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'التقاط البيادق بالملك النشيط',
    titleEn: 'Active King Penetration',
    goalAr: 'ملك الأسود يدافع في الوقت المناسب، لذلك يقيّم المحرك الوضعية تعادلًا. أبقِ ملكك نشطًا ولا تخسر أي بيدق.',
    goalEn: 'Black\'s king defends in time, so Stockfish rates this a draw. Keep your king active and do not lose a pawn.',
    tipAr: 'Kc4 ثم Kb5 يحافظان على الضغط، لكن ملك الأسود يصمد على جناح الوزير.',
    tipEn: 'Kc4 and Kb5 keep the pressure, but Black\'s king holds the queenside.',
  ),
  EndgameDrill(
    id: 'pawn_stalemate_defense',
    category: 'pawnEndgames',
    fen: '8/8/8/8/4k3/4p3/8/4K3 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 1,
    titleAr: 'الدفاع وانتزاع التعادل',
    titleEn: 'Stalemate Defense',
    goalAr: 'امنع الأسود من الفوز وانتزع التعادل بتكنيك التقابل العكسي.',
    goalEn: 'Hold the draw by forcing stalemate or winning the pawn.',
    tipAr: 'تراجع مباشرة إلى e1 عند الضرورة واستعد لاحتلال خانة الترقية.',
    tipEn: 'Step directly in front of the pawn and use stalemate motifs.',
  ),

  // 3. Rook Endgames (4)
  EndgameDrill(
    id: 'rook_lucena',
    category: 'rookEndgames',
    fen: '1K1k4/1P6/8/8/8/8/r7/4R3 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'وضعية لوسينا (بناء الجسر)',
    titleEn: 'Lucena Position (Building the Bridge)',
    goalAr: 'حرّر الملك الأبيض ورقِّ البيدق للفوز.',
    goalEn: 'Free your king from the promotion square and win.',
    tipAr: 'أعطِ كشاً بالرخ لإبعاد الملك الأسود، ثم ضع رخك في الصف الرابع لبناء الجسر.',
    tipEn: 'Check the enemy king away, then lift your rook to the 4th rank to shield checks.',
  ),
  EndgameDrill(
    id: 'rook_philidor',
    category: 'rookEndgames',
    fen: '8/8/4k3/4p3/8/4K3/r7/5R2 b - - 0 1',
    playerSide: Side.black,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'دفاع فيليدور (التعادل في الرخاخ)',
    titleEn: 'Philidor Defense (Draw)',
    goalAr: 'دافع بدقة بالرخ في الصف السادس لمنع تقدم الملك الأبيض.',
    goalEn: 'Hold the draw by keeping your rook on the 3rd/6th rank until the pawn advances.',
    tipAr: 'ثبّت رخك على الصف السادس (a6) لمنع الملك، وعندما يتقدّم البيدق انتقل للكش من الخلف.',
    tipEn: 'Keep your rook on the 3rd rank from white (6th rank); once the pawn pushes, check from behind.',
  ),
  EndgameDrill(
    id: 'rook_cutoff',
    category: 'rookEndgames',
    fen: '8/5pk1/8/4P3/4K3/8/8/3R1r2 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'عزل ملك الخصم في نهاية الرخاخ',
    titleEn: 'Cutting Off the King',
    goalAr: 'ادفع البيدق السالك بالتعاون مع الملك والرخ لتحقيق الفوز.',
    goalEn: 'Push the passed pawn with king support while keeping the enemy king cut off.',
    tipAr: 'الرخ ينشط خلف البيدق السالك، والملك يتقدم للمساندة.',
    tipEn: 'Place your rook behind the passed pawn and advance your king.',
  ),
  EndgameDrill(
    id: 'rook_vs_pawn',
    category: 'rookEndgames',
    fen: '8/8/8/8/3k4/3p4/8/R3K3 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'الرخ ضد بيدق متقدم',
    titleEn: 'Rook vs Advanced Pawn',
    goalAr: 'أوقف البيدق الأسود واقبض عليه لتحقيق الفوز.',
    goalEn: 'Stop the enemy pawn, capture it, and convert the rook advantage.',
    tipAr: 'اقطع طريق الملك بالكش أو قف خلف البيدق واقترب بملكك فوراً.',
    tipEn: 'Check to gain a tempo or attack the pawn while rushing your king in.',
  ),

  // 4. Minor Piece Endgames (2)
  EndgameDrill(
    id: 'minor_knight_fork',
    category: 'minorPieces',
    fen: '8/8/2k5/8/2N5/4K3/5P2/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 1,
    titleAr: 'الحصان والبيدق ضد الملك',
    titleEn: 'Knight & Pawn vs King',
    goalAr: 'رافق البيدق بالملك والحصان حتى الترقية والفوز.',
    goalEn: 'Escort the pawn to promotion with coordinated king and knight maneuvers.',
    tipAr: 'استخدم الحصان لإبعاد الملك عن المربعات الحرجة ولا تتعجل بدفع البيدق.',
    tipEn: 'Control key squares with the knight and advance your king ahead of the pawn.',
  ),
  EndgameDrill(
    id: 'minor_opposite_bishops',
    category: 'minorPieces',
    fen: '8/8/3k4/3p4/4b3/3B4/3KP3/8 b - - 0 1',
    playerSide: Side.black,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'فيلان متعاكسا اللون (حصن التعادل)',
    titleEn: 'Opposite-Colored Bishops Fortress',
    goalAr: 'ابنِ حصناً دفاعياً على المربعات المتاحة وانتزع التعادل.',
    goalEn: 'Set up a blockade on the bishop\'s color complex to hold the draw.',
    tipAr: 'ضع ملكك وفيلك على ألوان المربعات التي لا يسيطر عليها فيل الخصم.',
    tipEn: 'Blockade on the opposite color squares where the enemy bishop cannot attack.',
  ),

  // 5. Queen Endgames (2)
  EndgameDrill(
    id: 'queen_vs_7th_pawn',
    category: 'queenEndgames',
    fen: '8/8/2Q5/K7/8/8/3pk3/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 3,
    titleAr: 'الوزير ضد بيدق على الصف السابع',
    titleEn: 'Queen vs Pawn on the 7th Rank',
    goalAr: 'أجبر الملك الأسود على الوقوف أمام بيدقه لتقريب ملكك والفوز.',
    goalEn: 'Force the enemy king in front of its pawn to gain tempos for your king.',
    tipAr: 'اقترب بالوزير بسلسلة كشات حتى يضطر الملك للنزول لـ d1 أو e1 ثم قرّب ملكك.',
    tipEn: 'Staircase check the black king onto the promotion square, then step your king closer.',
  ),
  EndgameDrill(
    id: 'queen_perpetual',
    category: 'queenEndgames',
    fen: '6k1/5ppp/8/8/8/1Q6/5PPP/q4RK1 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'كش مات الصف الخلفي بالوزير والرخ',
    titleEn: 'Back-Rank Queen & Rook Coordination',
    goalAr: 'احمِ ملكك واستثمر ضعف الصف الخلفي للأسود.',
    goalEn: 'Exploit Black\'s back-rank weakness while securing your king.',
    tipAr: 'ابحث عن تهديد مباشر على f7 أو الصف الثامن قبل أن ينظم الخصم دفاعه.',
    tipEn: 'Look for forcing checks on the 8th rank or f7.',
  ),

  // 6. Expanded Practical Drills (+8 = 24 Total)
  EndgameDrill(
    id: 'pawn_distant_opposition',
    category: 'pawnEndgames',
    fen: '4k3/8/8/8/3P4/8/8/4K3 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'التقابل البعيد في نهايات البيادق',
    titleEn: 'Distant Opposition',
    goalAr: 'ملك الأسود أمام بيدقك، لذلك فإن الملك والبيدق ضد الملك تعادل هنا. احتفظ ببيدقك ولا تخسره.',
    goalEn: 'Black\'s king is in front of your pawn, so king and pawn against king is a draw here. Keep your pawn and do not lose it.',
    tipAr: 'Ke2 أو Kf2 يقرّبان ملكك؛ ويحافظ الأسود على التقابل أمام البيدق.',
    tipEn: 'Ke2 or Kf2 bring your king up; Black keeps the opposition in front of the pawn.',
  ),
  EndgameDrill(
    id: 'pawn_rule_of_square',
    category: 'pawnEndgames',
    fen: '8/8/k7/p7/5K2/8/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 1,
    titleAr: 'قاعدة المربع (اللحاق بالبيدق)',
    titleEn: 'Rule of the Square',
    goalAr: 'ادخل مربع البيدق السالك فوراً وأمسك به لانتزاع التعادل.',
    goalEn: 'Step inside the passed pawn\'s square immediately to catch it and draw.',
    tipAr: 'تقدّم نحو عمود e (Ke4 أو Ke3) لتدخل مربع البيدق قبل أن يبتعد.',
    tipEn: 'Move into the e-file (Ke4 or Ke3) to enter the pawn\'s square in time.',
  ),
  EndgameDrill(
    id: 'rook_vancura',
    category: 'rookEndgames',
    fen: 'R7/6k1/P7/8/8/1K6/8/5r2 b - - 0 1',
    playerSide: Side.black,
    goal: EndgameGoal.draw,
    difficulty: 3,
    titleAr: 'دفاع فانكورا (ضد بيدق الرخ)',
    titleEn: 'Vancura Rook Defense',
    goalAr: 'هاجم البيدق من الجانب واعطِ كشات جانبية لتعادل النهاية.',
    goalEn: 'Attack the rook pawn laterally and give side checks to hold the draw.',
    tipAr: 'العب \u200ERf6!\u200E لمهاجمة a6 من الجانب (والكش أولًا يصمد أيضًا)؛ أما Ra1 أو Re1 فتخسران.',
    tipEn: 'Play Rf6! to attack a6 from the side (a check first also holds); Ra1? or Re1? lose.',
  ),
  EndgameDrill(
    id: 'rook_connected_pawns',
    category: 'rookEndgames',
    fen: '4r3/6k1/8/5PP1/6K1/8/8/7R w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'الرخ وبيدقان متصلان',
    titleEn: 'Rook + Two Connected Pawns',
    goalAr: 'ادفع البيدقين المتصلين بتناغم مع الملك والرخ لتحقيق الفوز.',
    goalEn: 'Advance the connected pawns in harmony with king and rook to win.',
    tipAr: 'حافظ على البيدقين جنباً إلى جنب، واستخدم الرخ على العمود السابع أو السادس عند اللزوم.',
    tipEn: 'Keep the pawns advancing side-by-side and activate your rook to shield checks.',
  ),
  EndgameDrill(
    id: 'minor_knight_vs_bad_bishop',
    category: 'minorPieces',
    fen: '3b1k2/8/3p4/p1pNpKp1/P1P1P1P1/3P4/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'الحصان الجيد ضد الفيل السيئ',
    titleEn: 'Good Knight vs Bad Bishop',
    goalAr: 'اخترق بالملك والحصان عبر المربعات الفاتحة التي لا يحميها الفيل.',
    goalEn: 'Penetrate with your king and knight on the light squares the bad bishop cannot guard.',
    tipAr: 'كل بيادق الأسود على مربعات داكنة تعيق فيله؛ تسلّل بملكك إلى e6 ثم التهم d6.',
    tipEn: 'Black\'s pawns are stuck on dark squares; infiltrate with Ke6 to capture d6.',
  ),
  EndgameDrill(
    id: 'minor_wrong_bishop_draw',
    category: 'minorPieces',
    fen: '6k1/8/5K2/5B1P/8/8/8/8 b - - 0 1',
    playerSide: Side.black,
    goal: EndgameGoal.draw,
    difficulty: 1,
    titleAr: 'الفيل وبيدق الرخ المخالف للون',
    titleEn: 'Bishop + Wrong-Color Rook Pawn Draw',
    goalAr: 'ثبّت ملكك في الزاوية h8 المخالفة للون الفيل وانتزع التعادل.',
    goalEn: 'Anchor your king in the h8 corner opposite the bishop\'s color to hold the draw.',
    tipAr: 'خانة الترقية h8 داكنة وفيل الأبيض فاتح؛ ادخل الزاوية h8 ولن يقدر الأبيض على إخراجك.',
    tipEn: 'The h8 promotion square is dark while White\'s bishop is light-squared — reach h8 to draw.',
  ),
  EndgameDrill(
    id: 'minor_rook_vs_bishop_draw',
    category: 'minorPieces',
    fen: '6k1/R7/4bK2/8/8/8/8/8 b - - 0 1',
    playerSide: Side.black,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'الرخ ضد الفيل (الزاوية الآمنة)',
    titleEn: 'Rook vs Bishop Draw',
    goalAr: 'توجّه نحو الزاوية الآمنة المخالفة للون فيلك ودافع بدقة للتعادل.',
    goalEn: 'Head to the safe corner opposite your bishop\'s color and defend cleanly.',
    tipAr: 'فيلك على المربعات الفاتحة، لذا الزاوية h8 الداكنة هي ملاذك الآمن ضد المات.',
    tipEn: 'With a light-squared bishop, the dark h8 corner is the safe haven against checkmate.',
  ),
  EndgameDrill(
    id: 'queen_vs_rook',
    category: 'queenEndgames',
    fen: '4k3/3r4/4K3/2Q5/8/8/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 3,
    titleAr: 'الوزير ضد الرخ (وضعية فيليدور)',
    titleEn: 'Queen vs Rook (Philidor Position)',
    goalAr: 'ابعد الرخ عن ملكه بالشوكات والكشات المتتالية حتى تربحه أو تنفّذ المات.',
    goalEn: 'Separate the rook from its king with forcing checks and forks to win.',
    tipAr: 'ابدأ بكش \u200EQc8+\u200E لإجبار الرخ على الرجوع، ثم هاجم بالوزير وملكك معاً.',
    tipEn: 'Check with Qc8+ to drive the rook back, then coordinate queen forks and mating threats.',
  ),

  // 7. Mastery Expansion Drills (+6 = 30 Total)
  EndgameDrill(
    id: 'pawn_triangulation',
    category: 'pawnEndgames',
    fen: '8/3k4/p7/P2P4/4K3/8/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 3,
    titleAr: 'التثليث وزوغزوانغ النهايات',
    titleEn: 'Triangulation & Zugzwang',
    goalAr: 'تسلّل إلى المربعات المفتاحية وضع الملك الأسود في زوغزوانغ لربح البيدق a6.',
    goalEn: 'Maneuver onto the key squares and place Black in zugzwang to win the a6 pawn.',
    tipAr: 'حافظ على التقابل واجبر الملك الأسود على التراجع من d7 عند دفع \u200Ed6+\u200E.',
    tipEn: 'Seize the key squares around d5/c6 so Black must abandon the a6 pawn.',
  ),
  EndgameDrill(
    id: 'pawn_protected_passer',
    category: 'pawnEndgames',
    fen: '8/1p6/p2k4/3P2p1/P1P3P1/2K5/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'البيدق السالك المحمي',
    titleEn: 'Protected Passed Pawn',
    goalAr: 'استغل تقييد الملك الأسود بالبيدق المحمي d5 واغزُ جناح الملك.',
    goalEn: 'Exploit Black\'s king being tied to d5 and invade the kingside to win.',
    tipAr: 'لا تتعجل بدفع d6؛ وجّه ملكك إلى d4 ثم e4 وf5 لالتهام بيدق g5.',
    tipEn: 'Keep d5 protected by c4 while marching your king via d4-e4-f5 to capture g5.',
  ),
  EndgameDrill(
    id: 'rook_behind_passer',
    category: 'rookEndgames',
    fen: '1r4k1/5ppp/8/1P6/8/5P2/6PP/3R2K1 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'الرخ خلف البيدق السالك',
    titleEn: 'Rook Behind the Passed Pawn',
    goalAr: 'ضع الرخ خلف البيدق السالك وادفع به للترقية بمساندة الملك.',
    goalEn: 'Place your rook behind the passed pawn and escort it to promotion.',
    tipAr: 'العب Rb1 لحماية البيدق من الخلف ثم قرّب ملكك لدعم التقدّم.',
    tipEn: 'Play Rb1 to support b5 from behind, then march your king up to assist the push.',
  ),
  EndgameDrill(
    id: 'rook_back_rank_cutoff',
    category: 'rookEndgames',
    fen: '5k2/8/8/4P3/4K3/8/6r1/3R4 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'العزل الأفقي على الصف السابع',
    titleEn: 'Back-Rank Horizontal Cutoff',
    goalAr: 'رخ الأسود وملكه يدافعان جيدًا، لذلك يقيّم المحرك الوضعية تعادلًا. حافظ على التعادل دون أن تخسر بيدق e.',
    goalEn: 'Black\'s rook and king defend well enough, so Stockfish rates this a draw. Hold it without losing your e-pawn.',
    tipAr: 'Rd7 يُبقي ملك الأسود على الصف الأخير؛ أبقِ ملكك قريبًا من البيدق.',
    tipEn: 'Rd7 keeps Black\'s king on the back rank; keep your king close to the pawn.',
  ),
  EndgameDrill(
    id: 'minor_knight_vs_pawns',
    category: 'minorPieces',
    fen: '8/8/8/4p1p1/5k2/2N5/5K2/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'الحصان ضد بيدقين متصلين (تعادل)',
    titleEn: 'Knight vs Two Pawns Draw',
    goalAr: 'أوقف البيدقين بالحصان والملك وانتزع التعادل بالحصار أو التضحية.',
    goalEn: 'Blockade both pawns with your king and knight to secure the draw.',
    tipAr: 'استخدم كشات الحصان (\u200ENe2+\u200E) لتعطيل تقدّم الملك والبيادق واقتناص أحدهما.',
    tipEn: 'Use knight checks like Ne2+ to disrupt the pawns and sacrifice for the last pawn if needed.',
  ),
  EndgameDrill(
    id: 'queen_vs_bishop_pawn',
    category: 'queenEndgames',
    fen: '8/8/8/8/Q2K4/8/2p5/1k6 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 3,
    titleAr: 'الوزير ضد بيدق الفيل على الصف السابع',
    titleEn: 'Queen vs Bishop Pawn on 7th',
    goalAr: 'ملكك بعيد جدًا: بيدق c في الصف السابع يضمن التعادل بحيل الجمود. لا تخسر: استمر في الكش ولا تسمح للأسود بالترقية.',
    goalEn: 'Your king is too far away: the c-pawn on the 7th holds a draw with stalemate tricks. Do not lose: keep checking and never let Black promote.',
    tipAr: 'الكشات مثل \u200EQb3+\u200E تُشغل الأسود. أخذ البيدق على c2 وملك الأسود على a1 جمود.',
    tipEn: 'Checks like Qb3+ keep Black busy. Taking on c2 when Black\'s king is on a1 is stalemate.',
  ),
  // --- v5 Expansion: Drills 31-60 ---
  EndgameDrill(
    id: 'mate_rr_ladder',
    category: 'basicMates',
    fen: '6k1/8/8/8/8/8/R7/1R4K1 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 1,
    titleAr: 'كش مات السُلّم بالرخّين (زاوية أخرى)',
    titleEn: 'Double Rook Ladder Precision',
    goalAr: 'ادفع الملك الأسود إلى الصف الثامن بالتناوب السليم بين الرخّين.',
    goalEn: 'Alternate both rooks cleanly up the ranks to force checkmate.',
    tipAr: 'ابدأ بـ Ra7 لقطع الصف السابع، ثم \u200ERb8+\u200E لإتمام السُلّم.',
    tipEn: 'Cut the 7th rank with Ra7 first, then deliver the ladder with Rb8+.',
  ),
  EndgameDrill(
    id: 'mate_q_vs_corner_n',
    category: 'basicMates',
    fen: '7k/5K2/6Q1/8/8/8/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 1,
    titleAr: 'التثبيت الأخير بالوزير والملك',
    titleEn: 'Queen & King Final Mate Net',
    goalAr: 'نفّذ كش مات في نقلة واحدة مع تجنّب أي خنق للملك.',
    goalEn: 'Deliver immediate checkmate without falling for stalemate.',
    tipAr: 'الوزير محمي بالملك على f7، لذا \u200EQg7#\u200E أو \u200EQh5#\u200E أو \u200EQg8#\u200E يحسم الدور.',
    tipEn: 'With f7 supported by your king, Qg7# or Qg8# finishes cleanly.',
  ),
  EndgameDrill(
    id: 'mate_two_bishops_net',
    category: 'basicMates',
    fen: '7k/8/6K1/8/2B5/4B3/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 3,
    titleAr: 'حصر الفيلين عند الزاوية',
    titleEn: 'Two Bishops Corner Squeeze',
    goalAr: 'أحكم السيطرة القطرية بالفيلين وأتمم المات عند h8.',
    goalEn: 'Tighten the diagonal vise with both bishops to mate on h8.',
    tipAr: 'فيل c4 وe3 يضغطان على الزاوية h8؛ حرّك الفيلين لتضييق المربع الأخير.',
    tipEn: 'Coordinate Bc4 and Be3 smoothly to deliver checkmate in the h8 corner.',
  ),
  EndgameDrill(
    id: 'mate_rook_cutoff_rank',
    category: 'basicMates',
    fen: '8/8/3k4/8/2K5/8/8/R7 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'قطع الملك بالرخ قبل الاقتراب',
    titleEn: 'Rook Cut-Off Before Approach',
    goalAr: 'اقطع طريق الملك الأسود على الصف الخامس ثم احصره للحافة.',
    goalEn: 'Cut off the enemy king along the 5th rank and herd it to the edge.',
    tipAr: 'Ra5 تحبس الملك وتجبره على التراجع عند التقاء الملكين.',
    tipEn: 'Ra5 locks the king above the 5th rank while your king marches up.',
  ),
  EndgameDrill(
    id: 'mate_knight_bishop_edge',
    category: 'basicMates',
    fen: 'k7/8/1K6/8/2BN4/8/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 3,
    titleAr: 'الفيل والحصان: التوجيه لزاوية الفيل',
    titleEn: 'Bishop & Knight Corner Conversion',
    goalAr: 'الملك الأسود محصور بالفعل في زاوية الفيل الأبيض (a8) — نفّذ المات.',
    goalEn: 'Black\'s king is already in your bishop corner (a8); convert the mate.',
    tipAr: 'استخدم الحصان لتغطية مربع b8 والفيل لتنفيذ الكش النهائي.',
    tipEn: 'Cover b8 with the knight and finish along the a8-h1 diagonal.',
  ),
  EndgameDrill(
    id: 'pawn_triangulation_classic',
    category: 'pawnEndgames',
    fen: '8/8/3k4/3p4/2PK4/8/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'كسر التعادل حول البيدق الساقط',
    titleEn: 'Outflanking Around the Center Pawn',
    goalAr: 'يدافع الأسود عن بيدق d5 في الوقت المناسب، لذلك يقيّم المحرك الوضعية تعادلًا. حافظ على التعادل دون أن تخسر بيدقك.',
    goalEn: 'Black defends the d5 pawn in time, so Stockfish rates this a draw. Hold it without losing your pawn.',
    tipAr: 'cxd5 هو الأبسط؛ وبعدها أبقِ ملكك بجانب البيدق.',
    tipEn: 'cxd5 is the simplest; afterwards keep your king next to the pawn.',
  ),
  EndgameDrill(
    id: 'pawn_three_vs_two_wing',
    category: 'pawnEndgames',
    fen: '6k1/5ppp/8/8/8/8/4PPPP/6K1 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'أغلبية 4 مقابل 3 على جناح الملك',
    titleEn: '4 vs 3 Kingside Majority',
    goalAr: 'اصنع بيدقًا سالكًا من الأغلبية وحقق الفوز.',
    goalEn: 'Create a passed pawn from your 4 vs 3 majority and convert.',
    tipAr: 'قرّب ملكك إلى المركز أولًا ثم قدّم البيادق بلا ثغرات.',
    tipEn: 'Centralize your king first, then advance the majority without holes.',
  ),
  EndgameDrill(
    id: 'pawn_distant_passer',
    category: 'pawnEndgames',
    fen: '8/5pk1/8/P7/6K1/8/5P2/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'سلاح البيدق البعيد المشتِّت',
    titleEn: 'Outside Passed Pawn Decoy',
    goalAr: 'استعمل البيدق a5 لإبعاد الملك الأسود ثم التهم بيدق f7.',
    goalEn: 'Use the distant a-pawn to deflect Black\'s king and sweep the kingside.',
    tipAr: 'ادفع a6 لإجبار الملك على الابتعاد، ثم اقتحم جناح الملك.',
    tipEn: 'Push a6 as a decoy and invade the kingside pawns while Black chases.',
  ),
  EndgameDrill(
    id: 'pawn_shouldering',
    category: 'pawnEndgames',
    fen: '8/8/2k5/8/P2K4/8/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 1,
    titleAr: 'الملك وبيدق a ضد الملك',
    titleEn: 'King and a-Pawn vs King',
    goalAr: 'لا يمكن ترقية بيدق a إذا وصل ملك الأسود إلى الزاوية، لذلك الوضعية تعادل. احتفظ ببيدقك ولا تخسر.',
    goalEn: 'An a-pawn cannot promote once Black\'s king reaches the corner, so this is a draw. Keep your pawn and do not lose.',
    tipAr: 'Kc4 ثم Kb4 يحميان البيدق؛ وملك الأسود يتجه إلى a8.',
    tipEn: 'Kc4 and Kb4 keep the pawn protected; Black\'s king heads for a8.',
  ),
  EndgameDrill(
    id: 'pawn_trebuchet_zugzwang',
    category: 'pawnEndgames',
    fen: '8/8/4k3/3pP3/3P4/3K4/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'كسر التعادل والزوكزوانج المتبادل',
    titleEn: 'King Tempo & Mutual Zugzwang',
    goalAr: 'استغل المربع الحرج e3/c3 لإجبار الملك الأسود على ترك حماية d5.',
    goalEn: 'Seize the key squares around d5 to force Black into zugzwang.',
    tipAr: 'احسب بدقة كيف تصل بملكك عبر c3-b4 أو e3-f4 لكسب بيدق d5.',
    tipEn: 'Calculate the king outflank route to overload Black around d5.',
  ),
  EndgameDrill(
    id: 'pawn_rook_pawn_fortress',
    category: 'pawnEndgames',
    fen: '8/8/8/8/8/5k2/7p/6K1 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 1,
    titleAr: 'إنقاذ التعادل أمام بيدق الرخ',
    titleEn: 'Saving Draw vs Rook Pawn',
    goalAr: 'تمسّك بالزاوية h1 واضغط على الملك الأسود لفرض التعادل بالخنق.',
    goalEn: 'Anchor on h1 to hold the classic rook-pawn stalemate draw.',
    tipAr: 'ادخل إلى h1 أو حاصر طريق الملك؛ بيدق h لا يربح إن بقيت في الزاوية.',
    tipEn: 'Step into the corner; Black cannot dislodge you without stalemating.',
  ),
  EndgameDrill(
    id: 'pawn_double_breakthrough',
    category: 'pawnEndgames',
    fen: '4k3/ppp5/8/PPP5/8/4K3/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'اختراق 3 ضد 3 على جناح الوزير؟',
    titleEn: 'Queenside 3 vs 3 Breakthrough?',
    goalAr: 'ملك الأسود على e8 قريب بما يكفي لإيقاف b6، لذلك يقيّم المحرك الوضعية تعادلًا. حافظ على التعادل دون أن تخسر بيادقك.',
    goalEn: 'Black\'s king on e8 is close enough to stop b6, so Stockfish rates this a draw. Hold it without losing pawns.',
    tipAr: 'b6 لا يفوز إلا إذا كان ملك الأسود بعيدًا. هنا قدّم ملكك (Kd4 أو Ke4).',
    tipEn: 'b6 only wins when Black\'s king is far away. Here bring your king forward (Kd4 or Ke4).',
  ),
  EndgameDrill(
    id: 'rook_lucena_black',
    category: 'rookEndgames',
    fen: '3k4/3P4/8/8/8/1R6/4K3/5r2 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 3,
    titleAr: 'بناء الجسر مع ملك منسق',
    titleEn: 'Lucena Rescue With Active Rook',
    goalAr: 'أخرج الملك الأسود أو ارفع رخّك لبناء الجسر وحسم الترقية.',
    goalEn: 'Escort the d7 pawn using your rook as a shield against checks.',
    tipAr: 'اقترب بالملك لـ d2-c3 أو أبعِد الرخ الأسود بتقاطعات الصف الرابع.',
    tipEn: 'Coordinate king and rook to block vertical and horizontal checks.',
  ),
  EndgameDrill(
    id: 'rook_vancura_draw',
    category: 'rookEndgames',
    fen: 'R7/6k1/P7/8/8/1r6/2K5/8 b - - 0 1',
    playerSide: Side.black,
    goal: EndgameGoal.draw,
    difficulty: 3,
    titleAr: 'دفاع فانكورا ضد بيدق الرخ',
    titleEn: 'Vancura Lateral Rook Defense',
    goalAr: 'هاجم بيدق a من الجانب لتحافظ على التعادل.',
    goalEn: 'Attack the a-pawn from the side to hold the draw.',
    tipAr: '\u200ERb6!\u200E يهاجم a6 من الصف السادس ويصمد؛ أما Ra3 أو Rg3 فتخسران.',
    tipEn: 'Rb6! attacks a6 from the 6th rank and holds; Ra3? or Rg3? lose.',
  ),
  EndgameDrill(
    id: 'rook_active_seventh',
    category: 'rookEndgames',
    fen: '3rk3/p4ppp/8/8/8/1P3PPP/1R4K1/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'النشاط على الصف السابع أولوية قصوى',
    titleEn: 'Active Rook on the 7th Rank',
    goalAr: 'المادة متساوية ويقيّم المحرك الوضعية تعادلًا. أبقِ رخك نشطًا ولا تخسر بيادقك.',
    goalEn: 'Material is equal and Stockfish rates this a draw. Keep your rook active and do not lose pawns.',
    tipAr: '\u200ERe2+\u200E أو Ra2 ينشّطان رخك.',
    tipEn: 'Re2+ or Ra2 activate your rook.',
  ),
  EndgameDrill(
    id: 'rook_kling_horwitz_cutoff',
    category: 'rookEndgames',
    fen: '8/8/2k5/2P5/8/2K5/8/R4r2 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'الدفع المنسق لبيدق c5 أمام الرخ',
    titleEn: 'Advancing the C-Pawn vs Enemy Rook',
    goalAr: 'حرّر ملكك واستعمل رخّك لحجب الكشات وفرض الترقية.',
    goalEn: 'Advance your king and c-pawn while shielding against rook checks.',
    tipAr: 'أبعِد رخ الأسود أو حضّر مربع c6-c7 مع دعم الرخ على العمود المجاور.',
    tipEn: 'Use your rook to shelter the king as it climbs behind/beside c5.',
  ),
  EndgameDrill(
    id: 'rook_pawn_race_finish',
    category: 'rookEndgames',
    fen: '8/1R6/8/p7/8/4k1P1/4p3/6K1 b - - 0 1',
    playerSide: Side.black,
    goal: EndgameGoal.win,
    difficulty: 3,
    titleAr: 'سباق البيدق ضد الرخ: رقِّ أولًا',
    titleEn: 'Pawn Race vs Rook: Promote First',
    goalAr: 'يبيّن المحرك أنك (الأسود) تفوز: رقِّ بيدق e واستخدم الوزير الجديد لإنهاء المباراة.',
    goalEn: 'Stockfish shows that you (Black) win: promote the e-pawn and use the new queen to finish the game.',
    tipAr: '\u200Ee1=Q+\u200E يفوز؛ أما الترقية إلى قطعة أخرى فلا.',
    tipEn: 'e1=Q+ wins; promoting to another piece does not.',
  ),
  EndgameDrill(
    id: 'rook_king_cut_three_files',
    category: 'rookEndgames',
    fen: '4k3/4P3/8/8/8/2K5/5r2/6R1 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'بيدق على e7 ضد الرخ',
    titleEn: 'Pawn on e7 vs Rook',
    goalAr: 'يستطيع رخ الأسود دائمًا كسب بيدقك على e7، لذلك يقيّم المحرك الوضعية تعادلًا. لا تخسر: أبقِ رخك في أمان.',
    goalEn: 'Black\'s rook can always win your e7 pawn, so Stockfish rates this a draw. Do not lose: keep your rook safe.',
    tipAr: 'Re1 يحمي البيدق مؤقتًا؛ و‏\u200ERg8+\u200E ثم Kxe7 تعادل أيضًا.',
    tipEn: 'Re1 protects the pawn for now; Rg8+ Kxe7 is also a draw.',
  ),
  EndgameDrill(
    id: 'rook_passive_defense_lesson',
    category: 'rookEndgames',
    fen: 'r7/6pk/5p1p/8/8/5PP1/3R2KP/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 1,
    titleAr: 'تحسين وضع الملك في نهاية الأرخاخ المتعادلة',
    titleEn: 'King Activation in Equal Rook Ending',
    goalAr: 'قرّب ملكك إلى المركز واضمن بقاء الموقف متماسكًا بدون ثغرات.',
    goalEn: 'Bring your king toward the center and hold the rook endgame effortlessly.',
    tipAr: 'في نهايات الأرخاخ المتعادلة، تفعيل الملك على الصف الثالث يمنع أي تسلل.',
    tipEn: 'Activate your king via f2-e3 rather than waiting passively.',
  ),
  EndgameDrill(
    id: 'minor_wrong_rook_pawn_draw',
    category: 'minorPieces',
    fen: '7k/8/6K1/7P/8/4B3/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'فيل الزاوية الصحيحة! (h8 مربع داكن)',
    titleEn: 'Right-Color Bishop Pawn Win',
    goalAr: 'فيل e3 يسيطر على المربع الداكن أم الفاتح؟ تأكّد وأتمم الترقية!',
    goalEn: 'Check whether h8 matches your bishop color (light/dark) and convert.',
    tipAr: 'مربع h8 داكن وفيل e3 داكن المربعات! طرد الملك بالكش التكتيكي يحسم الفوز.',
    tipEn: 'h8 is a dark square and Be3 is dark-squared! Force the king off h8.',
  ),
  EndgameDrill(
    id: 'minor_wrong_corner_hold',
    category: 'minorPieces',
    fen: '7k/8/6K1/7P/8/5B2/8/8 b - - 0 1',
    playerSide: Side.black,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'الدفاع بالزاوية الخاطئة (h8 داكن والفيل فاتح)',
    titleEn: 'Wrong-Color Corner Fortress',
    goalAr: 'ابقَ حول زاوية h8؛ الفيل ذو المربعات الفاتحة لا يستطيع إخراجك أبدًا.',
    goalEn: 'Stay in the h8/g8/g7 corner; the light-squared bishop cannot expel you.',
    tipAr: 'تأرجح بين h8 وg8 وg7 ولا تبتعد عن الزاوية.',
    tipEn: 'Oscillate safely around h8/g8 to enforce an ironclad fortress.',
  ),
  EndgameDrill(
    id: 'minor_opposite_bishops_win',
    category: 'minorPieces',
    fen: '4k3/8/4K3/2P5/4B3/8/1b6/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'فيلان مختلفا اللون: بيدق واحد لا يكفي',
    titleEn: 'Opposite Bishops: One Pawn Is Not Enough',
    goalAr: 'مع فيلين مختلفي اللون وبيدق واحد، يستطيع الأسود التضحية بفيله مقابل البيدق، لذلك الوضعية تعادل. حافظ على التعادل دون أن تخسر فيلك.',
    goalEn: 'With opposite-colored bishops and one pawn, Black can give the bishop for the pawn, so this is a draw. Hold it without losing your bishop.',
    tipAr: 'أبقِ بيدقك وفيلك في أمان؛ \u200EBg6+\u200E و‏Kd6 نقلتان جيدتان.',
    tipEn: 'Keep your pawn and bishop safe; Bg6+ and Kd6 are fine.',
  ),
  EndgameDrill(
    id: 'minor_knight_edge_pawn',
    category: 'minorPieces',
    fen: '8/8/8/8/k7/N7/K7/1n6 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'حصر الحصان على الحافة في موقف دقيق',
    titleEn: 'Precision Knight & King Defense',
    goalAr: 'حافظ على التنسيق ومنع فقدان القطعة على الحافة للتعادل.',
    goalEn: 'Keep king and knight coordinated cleanly along the queenside edge.',
    tipAr: 'الحصان على الحافة ضعيف الحركة — أدخِله نحو المركز عبر b1/c4.',
    tipEn: 'Reroute the rim knight toward central squares quickly.',
  ),
  EndgameDrill(
    id: 'minor_two_knights_vs_pawn',
    category: 'minorPieces',
    fen: '7k/6p1/5K2/8/5N2/4N3/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 3,
    titleAr: 'حصانان ضد بيدق (سر الفوز النادر!)',
    titleEn: 'Two Knights vs Pawn (Troitsky Line)',
    goalAr: 'بوجود البيدق g7 يتفادى الأسود قاعدة التعادل! احصره وأجبر البيدق على السقوط في اللحظة الصحيحة.',
    goalEn: 'With Black\'s pawn present, stalemate is avoided — execute the mating net.',
    tipAr: 'احصر الملك بالحصان الأول والملك ثم حرّر الثاني لإتمام الحصار.',
    tipEn: 'Blockade the pawn while driving the king into h8 with the second knight.',
  ),
  EndgameDrill(
    id: 'minor_bishop_outpost_race',
    category: 'minorPieces',
    fen: '8/5pk1/6p1/7p/4B3/6K1/5PP1/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 1,
    titleAr: 'الفيل ضد البيادق: حوّل القطعة الزائدة إلى فوز',
    titleEn: 'Bishop vs Pawns: Convert the Extra Piece',
    goalAr: 'أنت متقدم بفيل ويقيّم المحرك الوضعية فوزًا: استخدم ملكك وفيلك لكسب بيادق الأسود.',
    goalEn: 'You are a bishop up and Stockfish rates this winning: use your king and bishop to win Black\'s pawns.',
    tipAr: 'Kf4 مع Bc2 أو Bd3 يهاجمان بيادق الأسود.',
    tipEn: 'Kf4 together with Bc2 or Bd3 attacks the black pawns.',
  ),
  EndgameDrill(
    id: 'minor_knight_fork_endgame',
    category: 'minorPieces',
    fen: '4k3/8/8/3N4/4p3/4K3/8/8 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 1,
    titleAr: 'تفكيك البيدق المعزول بالملك والحصان',
    titleEn: 'Neutralizing the Central Pawn',
    goalAr: 'اصطد بيدق e4 أو جمّد تقدمه لتحقق التعادل النظري فورًا.',
    goalEn: 'Capture or blockade the e4 pawn to lock in the theoretical draw.',
    tipAr: 'الحصان والملك يتعاونان على محاصرة البيدق المتقدم.',
    tipEn: 'Attack e4 cleanly with your knight while the king guards e2/f3.',
  ),
  EndgameDrill(
    id: 'queen_central_stalemate_trap',
    category: 'queenEndgames',
    fen: '8/8/8/8/8/1Q1K4/p7/k7 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 3,
    titleAr: 'تقنية الاقتراب أمام بيدق a2',
    titleEn: 'King Staircase vs A2 Pawn',
    goalAr: 'لا تسقط في التعادل؛ كشّ الملك حتى يدخل a1 ثم قرّب ملكك.',
    goalEn: 'Force Black onto a1 with checks so your king gains a free tempo.',
    tipAr: 'كلما دخل الملك الأسود إلى a1، كسب ملكك خطوة اقتراب نحو b3.',
    tipEn: 'Whenever Black steps onto a1, gain a king tempo closer to the pawn.',
  ),
  EndgameDrill(
    id: 'queen_check_switch_passers',
    category: 'queenEndgames',
    fen: '6k1/8/6P1/5Q2/8/1q6/8/6K1 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.draw,
    difficulty: 2,
    titleAr: 'وزير وبيدق g ضد وزير',
    titleEn: 'Queen and g-Pawn vs Queen',
    goalAr: 'يستطيع وزير الأسود الاستمرار في الكش، لذلك يقيّم المحرك الوضعية تعادلًا. احتفظ ببيدق g ولا تخسر وزيرك.',
    goalEn: 'Black\'s queen can keep checking, so Stockfish rates this a draw. Keep your g-pawn and do not lose your queen.',
    tipAr: 'Qf6 يحمي البيدق؛ أبعد ملكك عن الكشات (Kf1 أو Kh1).',
    tipEn: 'Qf6 guards the pawn; hide your king from the checks (Kf1 or Kh1).',
  ),
  EndgameDrill(
    id: 'queen_perpetual_rescue',
    category: 'queenEndgames',
    fen: '6k1/5ppp/8/8/8/8/1q3PPP/4Q1K1 b - - 0 1',
    playerSide: Side.black,
    goal: EndgameGoal.draw,
    difficulty: 1,
    titleAr: 'كش التهديد المستمر لانتزاع التعادل',
    titleEn: 'Perpetual Check Escape',
    goalAr: 'استغل ضعف الصف الأول للبقاء في كشات مستمرة وتعادل حتمي.',
    goalEn: 'Exploit the back rank with continuous checks to rescue the draw.',
    tipAr: 'راقب مربع التهديد القاتل على الصف الأول والعمود b/e.',
    tipEn: 'Check along the open 1st rank and b-file to stop White from consolidating.',
  ),
  EndgameDrill(
    id: 'queen_knight_pawn_trap',
    category: 'queenEndgames',
    fen: '8/8/8/8/4Q3/3K4/1p6/k7 w - - 0 1',
    playerSide: Side.white,
    goal: EndgameGoal.win,
    difficulty: 2,
    titleAr: 'الوزير ضد بيدق b2 (تثبيت الترقية)',
    titleEn: 'Queen vs Knight Pawn on 7th',
    goalAr: 'على عكس بيدق الفيل، بيدق الحصان b2 خاسر دائمًا! ثبّته وقرّب ملكك.',
    goalEn: 'Unlike bishop pawns, knight pawns lose cleanly — pin b2 and bring your king.',
    tipAr: 'كشّ وأجبر الملك على c1 أو a1 واقترب بملكك حتى تلتهم البيدق.',
    tipEn: 'Use queen checks to freeze the pawn and march your king in.',
  ),
];

/// Decodes an endgame pack (`endgames_60` or `endgames_lotus` schema).
List<EndgameDrill> decodeEndgamesGz(Uint8List gzBytes) {
  final bytes = gzipDecodeBytes(gzBytes);
  final decoded = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  final packSource = decoded['source'] as String?;
  final rawItems = decoded['items'] as List<dynamic>? ?? const [];
  final drills = <EndgameDrill>[];
  final seen = <String>{};
  for (final item in rawItems) {
    if (item is! Map<String, dynamic>) continue;
    final id = item['id'] as String? ?? '';
    if (id.isEmpty || !seen.add(id)) continue;
    drills.add(
      EndgameDrill(
        id: id,
        category: item['category'] as String? ?? 'basicMates',
        fen: item['fen'] as String? ?? '',
        playerSide: item['player_side'] == 'b' ? Side.black : Side.white,
        goal: item['target_outcome'] == 'draw'
            ? EndgameGoal.draw
            : EndgameGoal.win,
        difficulty: (item['difficulty'] as num?)?.toInt() ?? 1,
        titleAr: item['title_ar'] as String? ?? '',
        titleEn: item['title_en'] as String? ?? '',
        goalAr: item['description_ar'] as String? ?? '',
        goalEn: item['description_en'] as String? ?? '',
        tipAr: item['hint_ar'] as String? ?? '',
        tipEn: item['hint_en'] as String? ?? '',
        goalKind: item['goal_kind'] as String?,
        groupId: item['group_id'] as String?,
        groupAr: item['group_ar'] as String? ?? '',
        groupEn: item['group_en'] as String? ?? '',
        chapterAr: item['chapter_ar'] as String? ?? '',
        chapterEn: item['chapter_en'] as String? ?? '',
        sectionAr: item['section_ar'] as String? ?? '',
        sectionEn: item['section_en'] as String? ?? '',
        source: item['source'] as String? ?? packSource ?? 'chessmind',
        solutionUci: (item['solution_uci'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(growable: false),
      ),
    );
  }
  return drills;
}

/// Merges the core pack with imported drills, dropping duplicate ids and
/// duplicate start positions (board + side to move).
List<EndgameDrill> mergeEndgamePacks(
  List<EndgameDrill> core,
  List<EndgameDrill> extra,
) {
  String key(EndgameDrill d) => d.fen.split(' ').take(2).join(' ');
  final ids = <String>{};
  final fens = <String>{};
  final out = <EndgameDrill>[];
  for (final d in [...core, ...extra]) {
    if (!ids.add(d.id) || !fens.add(key(d))) continue;
    out.add(d);
  }
  return out;
}

Future<List<EndgameDrill>> _loadPack(String asset) async {
  final data = await rootBundle.load(asset);
  final gzBytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  return kIsWeb
      ? decodeEndgamesGz(gzBytes)
      : await runCompute(() => decodeEndgamesGz(gzBytes));
}

/// Loads the canonical 64-drill endgames pack from `assets/data/endgames_60.json.gz`
/// plus the 204 pro endgame playouts (`endgames_pro.json.gz`), falling back cleanly to [kEndgameDrills].
final endgamesDatabaseProvider = FutureProvider<List<EndgameDrill>>((ref) async {
  var core = kEndgameDrills;
  try {
    final drills = await _loadPack('assets/data/endgames_60.json.gz');
    if (drills.length >= 60) core = drills;
  } catch (_) {}
  try {
    final pro = await _loadPack('assets/data/endgames_pro.json.gz');
    return mergeEndgamePacks(core, pro);
  } catch (_) {
    return core;
  }
});
