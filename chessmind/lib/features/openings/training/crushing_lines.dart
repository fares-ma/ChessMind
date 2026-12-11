import 'package:dartchess/dartchess.dart';

import '../../../core/engine/chess_engine_service.dart';
import '../../../data/openings_data.dart';

/// A "crushing line": a short opening trap where a natural-looking opponent
/// reply loses material or gets mated within 15 moves.
///
/// The catalogue is hand-curated (ChessMind's own selection and copy) and
/// every line is machine-checked in `test/qa_h_openings_crushing_test.dart`:
/// legal, at most 30 plies, and ending either in checkmate or with the
/// trapping side at least two points of material ahead.
class CrushingLine {
  const CrushingLine({
    required this.id,
    required this.eco,
    required this.nameEn,
    required this.nameAr,
    required this.side,
    required this.san,
    required this.blunderPly,
    required this.introEn,
    required this.introAr,
  });

  final String id;
  final String eco;
  final String nameEn;
  final String nameAr;

  /// The side that sets (and wins with) the trap.
  final Side side;

  /// Main line in SAN from the initial position.
  final List<String> san;

  /// 0-based ply index of the opponent's losing move.
  final int blunderPly;
  final String introEn;
  final String introAr;

  String name(bool isAr) => isAr ? nameAr : nameEn;
  String intro(bool isAr) => isAr ? introAr : introEn;

  int get moveCount => (san.length + 1) ~/ 2;

  /// Converts the SAN line to an [OpeningLine] that can be added to the
  /// repertoire (category `crushing`).
  OpeningLine? toOpeningLine() {
    Position pos = Chess.initial;
    final uci = <String>[];
    final cleanSan = <String>[];
    for (final s in san) {
      final mv = pos.parseSan(s);
      if (mv == null || !pos.isLegal(mv)) return null;
      final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
      uci.add(canonicalEngineUci(pos, norm));
      final (next, clean) = pos.makeSan(norm);
      cleanSan.add(clean);
      pos = next;
    }
    return OpeningLine(
      id: 'crushing_$id',
      eco: eco,
      nameAr: nameAr,
      nameEn: nameEn,
      side: side,
      category: kCrushingCategory,
      movesUci: uci,
      movesSan: cleanSan,
      ideaAr: introAr,
      ideaEn: introEn,
      keyTrapAr: 'الخطأ القاتل للخصم: ${cleanSan[blunderPly]} في النقلة ${blunderPly ~/ 2 + 1}.',
      keyTrapEn:
          "The opponent's losing move: ${cleanSan[blunderPly]} on move ${blunderPly ~/ 2 + 1}.",
      difficulty: 2,
      isCustom: true,
    );
  }
}

const String kCrushingCategory = 'crushing';

bool isCrushingLine(OpeningLine line) => line.category == kCrushingCategory;

/// Generic intro card copy shown once before the first crushing line.
String crushingIntroTitle(bool isAr) =>
    isAr ? 'خطوط ساحقة' : 'Crushing lines';

String crushingIntroBody(bool isAr) => isAr
    ? 'هذه فخاخ افتتاحية قصيرة: إذا ردّ الخصم بالنقلة الطبيعية الخاطئة تحصل على كش مات أو تكسب قطعة كاملة قبل النقلة 15. تعلّم الخط مرة، وسيبحث عنه عقلك في كل مباراة.'
    : 'These are short opening traps: if your opponent answers with the natural-looking mistake, you mate or win a full piece before move 15. Learn the line once and you will spot it in every game.';

const List<CrushingLine> kCrushingLines = [
  // ----------------------------- WHITE ------------------------------------
  CrushingLine(
    id: 'legal_mate',
    eco: 'C41',
    nameEn: "Legal's Mate",
    nameAr: 'كش مات ليغال',
    side: Side.white,
    san: ['e4', 'e5', 'Nf3', 'd6', 'Bc4', 'Bg4', 'Nc3', 'g6', 'Nxe5', 'Bxd1', 'Bxf7+', 'Ke7', 'Nd5#'],
    blunderPly: 9,
    introEn:
        'Black pins your knight and grabs your queen. You sacrifice it on purpose: bishop check on f7 and a second knight jump deliver mate on move 7.',
    introAr:
        'الأسود يثبّت حصانك ثم يأخذ وزيرك، لكنك تضحي به عمداً: كش بالفيل على f7 ثم قفزة الحصان الثاني تعطي كش مات في النقلة السابعة.',
  ),
  CrushingLine(
    id: 'scholars_mate',
    eco: 'C20',
    nameEn: "Scholar's Mate",
    nameAr: 'كش مات المبتدئين',
    side: Side.white,
    san: ['e4', 'e5', 'Bc4', 'Nc6', 'Qh5', 'Nf6', 'Qxf7#'],
    blunderPly: 5,
    introEn:
        'Queen and bishop both aim at f7, the weakest square in Black\'s camp. If Black attacks your queen instead of defending f7, it is mate on move 4.',
    introAr:
        'الوزير والفيل يستهدفان f7، أضعف مربع عند الأسود. إذا هاجم الخصم وزيرك بدل حماية f7 فهو كش مات في النقلة الرابعة.',
  ),
  CrushingLine(
    id: 'petrov_queen_trap',
    eco: 'C42',
    nameEn: 'Petrov Discovered-Check Trap',
    nameAr: 'فخ الكش المكشوف في دفاع بتروف',
    side: Side.white,
    san: ['e4', 'e5', 'Nf3', 'Nf6', 'Nxe5', 'Nxe4', 'Qe2', 'Nf6', 'Nc6+', 'Be7', 'Nxd8', 'Kxd8'],
    blunderPly: 5,
    introEn:
        'Copying your capture on e4 is a classic error. Your queen lines up on the e-file and the knight jumps to c6 with a discovered check, winning Black\'s queen.',
    introAr:
        'تقليد أخذك على e4 خطأ مشهور. وزيرك يقف على عمود e ثم يقفز الحصان إلى c6 بكش مكشوف فيكسب وزير الأسود.',
  ),
  CrushingLine(
    id: 'caro_smothered',
    eco: 'B17',
    nameEn: 'Caro-Kann Smothered Mate',
    nameAr: 'الكش المخنوق في دفاع كارو-كان',
    side: Side.white,
    san: ['e4', 'c6', 'd4', 'd5', 'Nc3', 'dxe4', 'Nxe4', 'Nd7', 'Qe2', 'Ngf6', 'Nd6#'],
    blunderPly: 9,
    introEn:
        'With your queen on e2 the e7 pawn is pinned. If Black develops the other knight to f6, Nd6 is a smothered mate on move 6.',
    introAr:
        'وزيرك على e2 يثبّت بيدق e7. إذا طوّر الأسود الحصان الآخر إلى f6 فإن Nd6 كش مات مخنوق في النقلة السادسة.',
  ),
  CrushingLine(
    id: 'owen_mate',
    eco: 'B00',
    nameEn: "Owen's Defense Bishop Mate",
    nameAr: 'كش مات الفيل في دفاع أوين',
    side: Side.white,
    san: ['e4', 'b6', 'd4', 'Bb7', 'Bd3', 'f5', 'exf5', 'Bxg2', 'Qh5+', 'g6', 'fxg6', 'Nf6', 'gxh7+', 'Nxh5', 'Bg6#'],
    blunderPly: 11,
    introEn:
        'Black grabs your g2 pawn and weakens the king. After the queen check and pawn storm, taking your queen walks straight into a bishop mate on g6.',
    introAr:
        'الأسود يأخذ بيدق g2 ويضعف ملكه. بعد كش الوزير وتقدّم البيادق، أخذ وزيرك يقود مباشرة إلى كش مات بالفيل على g6.',
  ),
  CrushingLine(
    id: 'damiano_rook',
    eco: 'C40',
    nameEn: 'Damiano Defense Punishment',
    nameAr: 'معاقبة دفاع داميانو',
    side: Side.white,
    san: ['e4', 'e5', 'Nf3', 'f6', 'Nxe5', 'fxe5', 'Qh5+', 'g6', 'Qxe5+', 'Qe7', 'Qxh8'],
    blunderPly: 5,
    introEn:
        'f6 weakens the king\'s diagonal. Sacrifice the knight on e5: after the queen check the queen forks king and rook and collects the h8 rook.',
    introAr:
        'نقلة f6 تضعف قطر الملك. ضحِّ بالحصان على e5: بعد كش الوزير يهاجم الوزير الملك والطابية معاً ويكسب طابية h8.',
  ),
  CrushingLine(
    id: 'qga_rook_trap',
    eco: 'D20',
    nameEn: "Queen's Gambit Accepted Long-Diagonal Trap",
    nameAr: 'فخ القطر الطويل في الغامبيت المقبول',
    side: Side.white,
    san: ['d4', 'd5', 'c4', 'dxc4', 'e3', 'b5', 'a4', 'c6', 'axb5', 'cxb5', 'Qf3', 'Nd7', 'Qxa8'],
    blunderPly: 9,
    introEn:
        'Holding the extra c4 pawn with ...b5 and ...c6 opens the long diagonal. Qf3 hits the a8 rook and wins it.',
    introAr:
        'محاولة الاحتفاظ ببيدق c4 بالنقلتين b5 وc6 تفتح القطر الطويل. Qf3 تهاجم طابية a8 وتكسبها.',
  ),
  // ----------------------------- BLACK ------------------------------------
  CrushingLine(
    id: 'blackburne_shilling',
    eco: 'C50',
    nameEn: 'Blackburne Shilling Gambit',
    nameAr: 'غامبيت بلاكبيرن شيلينغ',
    side: Side.black,
    san: ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4', 'Nd4', 'Nxe5', 'Qg5', 'Nxf7', 'Qxg2', 'Rf1', 'Qxe4+', 'Be2', 'Nf3#'],
    blunderPly: 6,
    introEn:
        'Your knight on d4 looks like it drops the e5 pawn. When White grabs it, your queen raids g2 and e4 and the knight lands on f3 with a smothered mate.',
    introAr:
        'حصانك على d4 يبدو أنه يترك بيدق e5. عندما يأخذه الأبيض يغزو وزيرك g2 ثم e4 ويقفز الحصان إلى f3 بكش مات مخنوق.',
  ),
  CrushingLine(
    id: 'englund_trap',
    eco: 'A40',
    nameEn: 'Englund Gambit Trap',
    nameAr: 'فخ غامبيت إنغلوند',
    side: Side.black,
    san: ['d4', 'e5', 'dxe5', 'Nc6', 'Nf3', 'Qe7', 'Bf4', 'Qb4+', 'Bd2', 'Qxb2', 'Bc3', 'Bb4', 'Qd2', 'Bxc3', 'Qxc3', 'Qc1#'],
    blunderPly: 6,
    introEn:
        'White defends the extra pawn with Bf4, leaving b2 loose. Your queen check and raid on b2 end with a back-rank mate on c1.',
    introAr:
        'الأبيض يحمي البيدق الزائد بـ Bf4 ويترك b2 بلا حماية. كش وزيرك ثم غزو b2 ينتهي بكش مات على c1.',
  ),
  CrushingLine(
    id: 'fishing_pole',
    eco: 'C65',
    nameEn: 'Fishing Pole Trap',
    nameAr: 'فخ صنارة الصيد',
    side: Side.black,
    san: ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'Nf6', 'O-O', 'Ng4', 'h3', 'h5', 'hxg4', 'hxg4', 'Nxe5', 'Qh4', 'Nf3', 'gxf3', 'Qxf3', 'Qh2#'],
    blunderPly: 10,
    introEn:
        'The knight on g4 is bait. Once White takes it, the h-file opens toward the castled king and your queen and rook mate on h2.',
    introAr:
        'الحصان على g4 طُعم. عندما يأخذه الأبيض يُفتح عمود h نحو الملك المبيّت ويعطي وزيرك وطابيتك كش مات على h2.',
  ),
  CrushingLine(
    id: 'elephant_trap',
    eco: 'D51',
    nameEn: 'Elephant Trap',
    nameAr: 'فخ الفيل',
    side: Side.black,
    san: ['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6', 'Bg5', 'Nbd7', 'cxd5', 'exd5', 'Nxd5', 'Nxd5', 'Bxd8', 'Bb4+', 'Qd2', 'Bxd2+', 'Kxd2', 'Kxd8'],
    blunderPly: 10,
    introEn:
        'The d5 pawn looks pinned, but it is not. If White grabs it, you give up your queen and win it back with a bishop check, ending a full piece up.',
    introAr:
        'يبدو بيدق d5 مثبّتاً لكنه ليس كذلك. إذا أخذه الأبيض تتخلى عن وزيرك ثم تستعيده بكش الفيل وتخرج متقدماً بقطعة كاملة.',
  ),
  CrushingLine(
    id: 'lasker_trap',
    eco: 'D08',
    nameEn: 'Lasker Trap (Albin Countergambit)',
    nameAr: 'فخ لاسكر (غامبيت ألبين المضاد)',
    side: Side.black,
    san: ['d4', 'd5', 'c4', 'e5', 'dxe5', 'd4', 'e3', 'Bb4+', 'Bd2', 'dxe3', 'Bxb4', 'exf2+', 'Ke2', 'fxg1=N+', 'Rxg1', 'Bg4+', 'Ke1', 'Bxd1'],
    blunderPly: 6,
    introEn:
        'Striking the d4 pawn with e3 lets your pawn run all the way: it captures on f2 and g1, promotes to a knight with check, and a bishop check wins the queen.',
    introAr:
        'ضرب بيدق d4 بالنقلة e3 يسمح لبيدقك بالاندفاع: يأخذ على f2 ثم g1 ويترقى إلى حصان بكش، ثم كش الفيل يكسب الوزير.',
  ),
  CrushingLine(
    id: 'siberian_trap',
    eco: 'B21',
    nameEn: 'Siberian Trap (Smith-Morra)',
    nameAr: 'الفخ السيبيري (سميث-مورا)',
    side: Side.black,
    san: ['e4', 'c5', 'd4', 'cxd4', 'c3', 'dxc3', 'Nxc3', 'Nc6', 'Nf3', 'e6', 'Bc4', 'Qc7', 'O-O', 'Nf6', 'Qe2', 'Ng4', 'h3', 'Nd4', 'Nxd4', 'Qh2#'],
    blunderPly: 18,
    introEn:
        'Your knights on g4 and d4 and the queen on the b8-h2 diagonal combine. If White takes the d4 knight, Qh2 is mate.',
    introAr:
        'حصاناك على g4 وd4 والوزير على القطر b8-h2 يتعاونون. إذا أخذ الأبيض حصان d4 فإن Qh2 كش مات.',
  ),
  CrushingLine(
    id: 'kieninger_trap',
    eco: 'A52',
    nameEn: 'Kieninger Trap (Budapest Gambit)',
    nameAr: 'فخ كيننغر (غامبيت بودابست)',
    side: Side.black,
    san: ['d4', 'Nf6', 'c4', 'e5', 'dxe5', 'Ng4', 'Bf4', 'Nc6', 'Nf3', 'Bb4+', 'Nbd2', 'Qe7', 'a3', 'Ngxe5', 'axb4', 'Nd3#'],
    blunderPly: 14,
    introEn:
        'Your queen on e7 pins the e2 pawn. If White takes the bishop, the knight jumps to d3 for a smothered mate the pawn cannot capture.',
    introAr:
        'وزيرك على e7 يثبّت بيدق e2. إذا أخذ الأبيض الفيل يقفز الحصان إلى d3 بكش مات مخنوق لا يستطيع البيدق أخذه.',
  ),
  CrushingLine(
    id: 'stafford_mate',
    eco: 'C42',
    nameEn: 'Stafford Gambit Mate',
    nameAr: 'كش مات غامبيت ستافورد',
    side: Side.black,
    san: ['e4', 'e5', 'Nf3', 'Nf6', 'Nxe5', 'Nc6', 'Nxc6', 'dxc6', 'd3', 'Bc5', 'Bg5', 'Nxe4', 'Bxd8', 'Bxf2+', 'Ke2', 'Bg4#'],
    blunderPly: 12,
    introEn:
        'You offer your queen on d8. If White takes it, the two bishops and the e4 knight trap the king on e2 for mate.',
    introAr:
        'تعرض وزيرك على d8. إذا أخذه الأبيض يحاصر الفيلان وحصان e4 الملك على e2 بكش مات.',
  ),
  CrushingLine(
    id: 'fools_mate',
    eco: 'A00',
    nameEn: "Fool's Mate",
    nameAr: 'كش مات الأحمق',
    side: Side.black,
    san: ['f3', 'e5', 'g4', 'Qh4#'],
    blunderPly: 2,
    introEn:
        'The fastest mate in chess. When White opens the e1-h4 diagonal with f3 and g4, your queen ends the game on move 2.',
    introAr:
        'أسرع كش مات في الشطرنج. عندما يفتح الأبيض القطر e1-h4 بالنقلتين f3 وg4 ينهي وزيرك المباراة في النقلة الثانية.',
  ),
];

/// Material values used to verify a crushing line.
int materialBalance(Position pos, Side side) {
  int value(Role r) => switch (r) {
        Role.pawn => 1,
        Role.knight => 3,
        Role.bishop => 3,
        Role.rook => 5,
        Role.queen => 9,
        Role.king => 0,
      };
  var score = 0;
  for (final sq in pos.board.occupied.squares) {
    final p = pos.board.pieceAt(sq);
    if (p == null) continue;
    score += p.color == side ? value(p.role) : -value(p.role);
  }
  return score;
}

/// Plays a crushing line and returns the final position (null if illegal).
Position? playCrushingLine(CrushingLine line) {
  Position pos = Chess.initial;
  for (final s in line.san) {
    final mv = pos.parseSan(s);
    if (mv == null || !pos.isLegal(mv)) return null;
    pos = pos.play(mv);
  }
  return pos;
}

/// True when the line ends in mate for [CrushingLine.side] or with that side
/// at least two material points ahead, within 15 moves.
bool verifyCrushingLine(CrushingLine line) {
  if (line.san.length > 30) return false;
  final end = playCrushingLine(line);
  if (end == null) return false;
  if (end.isCheckmate) return end.turn != line.side;
  return materialBalance(end, line.side) >= 2;
}
