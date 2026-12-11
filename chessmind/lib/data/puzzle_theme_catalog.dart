/// Puzzle theme catalog v2: the superset of the Lotus Chess 4.0.6 puzzle
/// taxonomy (24 motif types × 13 rating bands) and ChessMind's own 24 CC0
/// chips, grouped as Tactics / Mates / Endgames / Phases, with bilingual
/// names and a short motif "teaching card" shown after a puzzle is solved.
library;

enum PuzzleThemeGroup { tactics, mates, endgames, phases }

class PuzzleThemeInfo {
  const PuzzleThemeInfo({
    required this.id,
    required this.group,
    required this.titleEn,
    required this.titleAr,
    required this.teachEn,
    required this.teachAr,
    this.lotus = false,
  });

  /// Lichess-style camelCase theme tag (also the shard / SQL theme key).
  final String id;
  final PuzzleThemeGroup group;
  final String titleEn;
  final String titleAr;

  /// One–two sentence motif explanation (teaching card).
  final String teachEn;
  final String teachAr;

  /// Part of the Lotus taxonomy (has a `puzzles/lotus_<id>.tsv.gz` shard).
  final bool lotus;

  String title(bool isAr) => isAr ? titleAr : titleEn;
  String teach(bool isAr) => isAr ? teachAr : teachEn;
}

String puzzleThemeGroupLabel(PuzzleThemeGroup g, bool isAr) => switch (g) {
      PuzzleThemeGroup.tactics => isAr ? 'التكتيك' : 'Tactics',
      PuzzleThemeGroup.mates => isAr ? 'الماتات' : 'Checkmates',
      PuzzleThemeGroup.endgames => isAr ? 'النهايات' : 'Endgames',
      PuzzleThemeGroup.phases => isAr ? 'مراحل المباراة' : 'Game phases',
    };

/// Ordered catalog (group, then teaching order).
const List<PuzzleThemeInfo> kPuzzleThemeCatalog = <PuzzleThemeInfo>[
  // ---------------------------------------------------------------- tactics
  PuzzleThemeInfo(
    id: 'fork',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Fork',
    titleAr: 'الشوكة',
    teachEn: 'A fork is one move that attacks two targets at once. The opponent can save only one of them.',
    teachAr: 'الشوكة نقلة واحدة تهاجم هدفين في الوقت نفسه، فلا يستطيع الخصم إنقاذ إلا واحدًا منهما.',
  ),
  PuzzleThemeInfo(
    id: 'pin',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Pin',
    titleAr: 'التثبيت',
    teachEn: 'A pinned piece cannot move without exposing a more valuable piece (or the king) behind it. Attack it again!',
    teachAr: 'القطعة المثبتة لا تستطيع التحرك دون كشف قطعة أثمن خلفها أو كشف الملك، فهاجمها مرة أخرى!',
  ),
  PuzzleThemeInfo(
    id: 'skewer',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Skewer',
    titleAr: 'السيخ',
    teachEn: 'A skewer attacks a valuable piece; when it steps away, the piece behind it falls.',
    teachAr: 'السيخ يهاجم قطعة ثمينة، فإذا ابتعدت سقطت القطعة التي خلفها.',
  ),
  PuzzleThemeInfo(
    id: 'discoveredAttack',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Discovered Attack',
    titleAr: 'الهجوم المكشوف',
    teachEn: 'Moving one piece uncovers an attack by the piece behind it — two threats with a single move.',
    teachAr: 'تحريك قطعة يكشف هجوم القطعة التي خلفها، فتصنع تهديدين بنقلة واحدة.',
  ),
  PuzzleThemeInfo(
    id: 'doubleCheck',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Double Check',
    titleAr: 'الكش المزدوج',
    teachEn: 'Two pieces give check at once, so blocking or capturing cannot help: the king must move.',
    teachAr: 'قطعتان تعطيان كشًّا معًا، فلا يفيد السدّ ولا الأخذ، ويجب على الملك أن يتحرك.',
  ),
  PuzzleThemeInfo(
    id: 'xRayAttack',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'X-Ray Attack',
    titleAr: 'الهجوم بالأشعة',
    teachEn: 'A piece attacks or defends a square through another piece standing on the same line.',
    teachAr: 'قطعة تهاجم مربعًا أو تدافع عنه عبر قطعة أخرى تقف على الخط نفسه.',
  ),
  PuzzleThemeInfo(
    id: 'deflection',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Deflection',
    titleAr: 'الإبعاد',
    teachEn: 'Force a defender away from the square or piece it guards, then strike what it left behind.',
    teachAr: 'أجبر المدافع على ترك المربع أو القطعة التي يحميها، ثم اضرب ما تركه خلفه.',
  ),
  PuzzleThemeInfo(
    id: 'capturingDefender',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Capturing the Defender',
    titleAr: 'أخذ المدافع',
    teachEn: 'Remove the piece that protects a target — often by an exchange — and the target becomes free to take.',
    teachAr: 'أزِل القطعة التي تحمي الهدف، غالبًا بتبادل، فيصبح الهدف مكشوفًا للأخذ.',
  ),
  PuzzleThemeInfo(
    id: 'intermezzo',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Intermezzo',
    titleAr: 'النقلة البينية',
    teachEn: 'Before the expected recapture, insert a stronger forcing move (a check or a threat) first.',
    teachAr: 'قبل الاسترداد المتوقع، أدخل أولًا نقلة إجبارية أقوى مثل كش أو تهديد.',
  ),
  PuzzleThemeInfo(
    id: 'clearance',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Clearance',
    titleAr: 'الإخلاء',
    teachEn: 'Move a piece out of the way, often with tempo, to open a square or line for another piece.',
    teachAr: 'أبعِد قطعة عن الطريق، غالبًا بكسب وقت، لتفتح مربعًا أو خطًّا لقطعة أخرى.',
  ),
  PuzzleThemeInfo(
    id: 'sacrifice',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Sacrifice',
    titleAr: 'التضحية',
    teachEn: 'Give up material on purpose to gain something bigger: mate, a decisive attack or more material back.',
    teachAr: 'تخلَّ عن مادة عمدًا لتكسب ما هو أكبر: مات، أو هجوم حاسم، أو مادة أكثر.',
  ),
  PuzzleThemeInfo(
    id: 'trappedPiece',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Trapped Piece',
    titleAr: 'القطعة المحاصرة',
    teachEn: 'A piece with no safe squares can be attacked and won. Take away its escape routes first.',
    teachAr: 'القطعة التي لا تملك مربعات آمنة يمكن مهاجمتها وكسبها، فاقطع طرق هروبها أولًا.',
  ),
  PuzzleThemeInfo(
    id: 'quietMove',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Quiet Move',
    titleAr: 'النقلة الهادئة',
    teachEn: 'No check, no capture — yet the move creates a threat the opponent cannot meet.',
    teachAr: 'لا كش ولا أخذ، ومع ذلك تصنع النقلة تهديدًا لا يستطيع الخصم صدّه.',
  ),
  PuzzleThemeInfo(
    id: 'zugzwang',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Zugzwang',
    titleAr: 'الزوغزوان',
    teachEn: 'The opponent would like to pass, but every legal move makes the position worse.',
    teachAr: 'يتمنى الخصم أن يمرّر دوره، لكن كل نقلة قانونية تُسيء إلى وضعه.',
  ),
  PuzzleThemeInfo(
    id: 'attraction',
    group: PuzzleThemeGroup.tactics,
    titleEn: 'Attraction',
    titleAr: 'الاجتذاب',
    teachEn: 'Lure an enemy piece (often the king) onto a square where it can be hit by a tactic.',
    teachAr: 'اجذب قطعة للخصم، غالبًا الملك، إلى مربع تصيبها فيه ضربة تكتيكية.',
  ),
  PuzzleThemeInfo(
    id: 'interference',
    group: PuzzleThemeGroup.tactics,
    titleEn: 'Interference',
    titleAr: 'الاعتراض',
    teachEn: 'Put a piece between two enemy pieces to cut the line that connects them.',
    teachAr: 'ضع قطعة بين قطعتين للخصم لتقطع الخط الذي يربطهما.',
  ),
  PuzzleThemeInfo(
    id: 'hangingPiece',
    group: PuzzleThemeGroup.tactics,
    titleEn: 'Hanging Piece',
    titleAr: 'القطعة المعلّقة',
    teachEn: 'An undefended piece is free material. Always check what is unprotected after every move.',
    teachAr: 'القطعة غير المحمية مادة مجانية، فتحقق دائمًا مما بقي دون حماية بعد كل نقلة.',
  ),
  PuzzleThemeInfo(
    id: 'kingsideAttack',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Kingside Attack',
    titleAr: 'الهجوم على جناح الملك',
    teachEn: 'Bring more attackers than defenders to the castled king and break its pawn shelter.',
    teachAr: 'اجلب مهاجمين أكثر من المدافعين نحو الملك المبيّت، واكسر درع بيادقه.',
  ),
  PuzzleThemeInfo(
    id: 'exposedKing',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Exposed King',
    titleAr: 'الملك المكشوف',
    teachEn: 'A king without its pawn cover is open to checks; use them to win material or mate.',
    teachAr: 'الملك الذي فقد غطاء بيادقه معرَّض للكش، فاستغل ذلك لكسب مادة أو للمات.',
  ),
  PuzzleThemeInfo(
    id: 'advancedPawn',
    group: PuzzleThemeGroup.tactics,
    lotus: true,
    titleEn: 'Advanced Pawn',
    titleAr: 'البيدق المتقدم',
    teachEn: 'A pawn close to promotion ties the opponent down — every tactic gains force when it can queen.',
    teachAr: 'البيدق القريب من الترقية يقيّد الخصم، وكل ضربة تكتيكية تزداد قوة حين يهدد بالترقية.',
  ),
  PuzzleThemeInfo(
    id: 'promotion',
    group: PuzzleThemeGroup.tactics,
    titleEn: 'Promotion',
    titleAr: 'الترقية',
    teachEn: 'Clear the path and promote: sometimes a knight or rook is better than a queen.',
    teachAr: 'افتح الطريق ورقِّ البيدق، وأحيانًا يكون الحصان أو الرخ أفضل من الوزير.',
  ),
  // ------------------------------------------------------------------ mates
  PuzzleThemeInfo(
    id: 'mate',
    group: PuzzleThemeGroup.mates,
    lotus: true,
    titleEn: 'Checkmate',
    titleAr: 'كش مات',
    teachEn: 'Look at checks first: find the forcing line that leaves the king no square, no block and no capture.',
    teachAr: 'ابدأ بالكش دائمًا: ابحث عن الخط الإجباري الذي لا يترك للملك مربعًا ولا سدًّا ولا أخذًا.',
  ),
  PuzzleThemeInfo(
    id: 'mateIn1',
    group: PuzzleThemeGroup.mates,
    titleEn: 'Mate in 1',
    titleAr: 'مات في نقلة',
    teachEn: 'Check every check: one of them leaves the king with no escape.',
    teachAr: 'جرّب كل كش ممكن، فأحدها لا يترك للملك أي مهرب.',
  ),
  PuzzleThemeInfo(
    id: 'mateIn2',
    group: PuzzleThemeGroup.mates,
    titleEn: 'Mate in 2',
    titleAr: 'مات في نقلتين',
    teachEn: 'The first move forces the reply (often a check or sacrifice); the second one mates.',
    teachAr: 'النقلة الأولى تفرض الرد، غالبًا بكش أو تضحية، والثانية تعطي المات.',
  ),
  PuzzleThemeInfo(
    id: 'mateIn3',
    group: PuzzleThemeGroup.mates,
    titleEn: 'Mate in 3',
    titleAr: 'مات في 3 نقلات',
    teachEn: 'Calculate every forcing reply to the end — checks narrow the opponent\'s choices.',
    teachAr: 'احسب كل رد إجباري حتى النهاية، فالكش يضيّق خيارات الخصم.',
  ),
  PuzzleThemeInfo(
    id: 'backRankMate',
    group: PuzzleThemeGroup.mates,
    titleEn: 'Back-Rank Mate',
    titleAr: 'مات الصف الأخير',
    teachEn: 'A king locked behind its own pawns can be mated by a rook or queen on the back rank.',
    teachAr: 'الملك المحبوس خلف بيادقه يمكن أن يُمات برخ أو وزير على الصف الأخير.',
  ),
  PuzzleThemeInfo(
    id: 'smotheredMate',
    group: PuzzleThemeGroup.mates,
    titleEn: 'Smothered Mate',
    titleAr: 'المات المخنوق',
    teachEn: 'The king is surrounded by its own pieces; a single knight check is mate.',
    teachAr: 'الملك محاط بقطعه، فيكفي كش واحد بالحصان ليكون ماتًا.',
  ),
  // --------------------------------------------------------------- endgames
  PuzzleThemeInfo(
    id: 'pawnEndgame',
    group: PuzzleThemeGroup.endgames,
    lotus: true,
    titleEn: 'Pawn Endgame',
    titleAr: 'نهاية البيادق',
    teachEn: 'Count tempi: opposition, the square rule and breakthroughs decide pawn endings.',
    teachAr: 'احسب النقلات بدقة: المعارضة وقاعدة المربع والاختراق تحسم نهايات البيادق.',
  ),
  PuzzleThemeInfo(
    id: 'rookEndgame',
    group: PuzzleThemeGroup.endgames,
    lotus: true,
    titleEn: 'Rook Endgame',
    titleAr: 'نهاية الرخ',
    teachEn: 'Activate the rook, cut off the enemy king and keep the rook behind passed pawns.',
    teachAr: 'نشّط الرخ، واقطع طريق ملك الخصم، وأبقِ الرخ خلف البيادق الحرة.',
  ),
  PuzzleThemeInfo(
    id: 'bishopEndgame',
    group: PuzzleThemeGroup.endgames,
    lotus: true,
    titleEn: 'Bishop Endgame',
    titleAr: 'نهاية الفيل',
    teachEn: 'Put your pawns on the colour your bishop does not control and use the king actively.',
    teachAr: 'ضع بيادقك على لون لا يسيطر عليه فيلك، واستخدم ملكك بنشاط.',
  ),
  PuzzleThemeInfo(
    id: 'knightEndgame',
    group: PuzzleThemeGroup.endgames,
    lotus: true,
    titleEn: 'Knight Endgame',
    titleAr: 'نهاية الحصان',
    teachEn: 'Knights are short-range: forks and races against passed pawns decide these endings.',
    teachAr: 'الحصان قصير المدى، والشوكات والسباق ضد البيادق الحرة تحسم هذه النهايات.',
  ),
  PuzzleThemeInfo(
    id: 'queenEndgame',
    group: PuzzleThemeGroup.endgames,
    lotus: true,
    titleEn: 'Queen Endgame',
    titleAr: 'نهاية الوزير',
    teachEn: 'Checks and king safety dominate: look for perpetual check or a forcing queen trade.',
    teachAr: 'الكش وأمان الملك هما الأساس: ابحث عن الكش الدائم أو عن تبادل وزير إجباري.',
  ),
  PuzzleThemeInfo(
    id: 'queenRookEndgame',
    group: PuzzleThemeGroup.endgames,
    lotus: true,
    titleEn: 'Queen & Rook Endgame',
    titleAr: 'نهاية الوزير والرخ',
    teachEn: 'Heavy pieces together create mating nets on open kings and ranks.',
    teachAr: 'القطع الثقيلة معًا تنسج شباك المات حول الملك المكشوف وعلى الصفوف المفتوحة.',
  ),
  PuzzleThemeInfo(
    id: 'endgame',
    group: PuzzleThemeGroup.endgames,
    titleEn: 'Endgame Tactics',
    titleAr: 'تكتيك النهايات',
    teachEn: 'With few pieces left, king activity and passed pawns are worth more than anything.',
    teachAr: 'حين تقلّ القطع، يصبح نشاط الملك والبيادق الحرة أثمن من أي شيء.',
  ),
  // ----------------------------------------------------------------- phases
  PuzzleThemeInfo(
    id: 'opening',
    group: PuzzleThemeGroup.phases,
    titleEn: 'Opening Tactics',
    titleAr: 'تكتيك الافتتاح',
    teachEn: 'Punish early mistakes: undeveloped pieces and an uncastled king invite tactics.',
    teachAr: 'عاقب الأخطاء المبكرة: القطع غير المطوّرة والملك غير المبيّت يستدعيان الضربات التكتيكية.',
  ),
];

final Map<String, PuzzleThemeInfo> kPuzzleThemeById = {
  for (final t in kPuzzleThemeCatalog) t.id: t,
};

/// The 24 Lotus motif types (each has a `lotus_<id>` puzzle shard).
final List<String> kLotusPuzzleThemes = [
  for (final t in kPuzzleThemeCatalog)
    if (t.lotus) t.id,
];

/// Aliases from Lichess / legacy tags to catalog ids.
const Map<String, String> _kThemeAliases = {
  'backRank': 'backRankMate',
  'mateIn4': 'mate',
  'mateIn5': 'mate',
  'discoveredCheck': 'discoveredAttack',
};

String? canonicalPuzzleTheme(String tag) {
  final alias = _kThemeAliases[tag] ?? tag;
  return kPuzzleThemeById.containsKey(alias) ? alias : null;
}

/// Bilingual display name for any theme tag (catalog or raw).
String puzzleThemeTitle(String tag, bool isAr) {
  final id = canonicalPuzzleTheme(tag);
  if (id != null) return kPuzzleThemeById[id]!.title(isAr);
  return isAr ? 'لغز تكتيكي' : 'Tactical Puzzle';
}

/// Catalog themes a puzzle belongs to (deduplicated, catalog order of tags).
List<String> catalogThemesOf(Iterable<String> tags) {
  final out = <String>[];
  for (final t in tags) {
    final id = canonicalPuzzleTheme(t);
    if (id != null && !out.contains(id)) out.add(id);
  }
  return out;
}

/// Most specific catalog theme of a puzzle for the teaching card: a tactic or
/// mate motif beats a broad endgame/phase tag.
String? primaryCatalogTheme(Iterable<String> tags) {
  final themes = catalogThemesOf(tags);
  if (themes.isEmpty) return null;
  const broad = {'endgame', 'opening', 'kingsideAttack', 'advancedPawn'};
  for (final t in themes) {
    if (!broad.contains(t)) return t;
  }
  return themes.first;
}
