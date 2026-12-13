import '../../../core/coach/coach_text.dart';
import '../characters/boss_character.dart';
import '../engine/boss_models.dart';

/// What the boss is reacting to. Every kind maps to a fact the controller
/// checked on the board before emitting the line.
enum BossLineKind {
  greeting,
  tacticIntro,
  easedIntro,
  retryIntro,
  playerCapture,
  playerCheck,
  tactic,
  phase,
  botCapture,
  botCheck,
  shieldHit,
  wallHit,
  threat,
  insight,
  rewind,
  ability,
  bossLost,
  bossWon,
  draw,
}

/// One spoken line. Pieces are stored as kinds and resolved to words only
/// when rendered, so the register (Fusha / Egyptian / English) can change.
class BossLine {
  const BossLine({
    required this.kind,
    required this.expression,
    this.pieces = const [],
    this.phase = 0,
    this.stronger = false,
    this.tactic,
    this.eventType,
    this.eventCount = 1,
  });

  final BossLineKind kind;
  final BossExpression expression;

  /// Piece kinds the line names, in order ({p}, or {a} and {b}).
  final List<BossPieceKind> pieces;

  /// For [BossLineKind.phase]: the phase reached (2 or 3).
  final int phase;

  /// For [BossLineKind.phase]: the bot really plays one tier stronger now.
  final bool stronger;

  final BossTactic? tactic;

  /// For [BossLineKind.ability]: the engine event to caption (see
  /// [bossEventCaption]) and how many squares it touched.
  final String? eventType;
  final int eventCount;
}

/// Definite piece nouns per register. White custom pieces use the champion
/// names shown on the map.
String bossPieceNoun(BossPieceKind k, CoachRegister r) {
  final (fusha, egy, en) = switch (k) {
    BossPieceKind.pawn => ('البيدق', 'العسكري', 'pawn'),
    BossPieceKind.knight => ('الحصان', 'الحصان', 'knight'),
    BossPieceKind.bishop => ('الفيل', 'الفيل', 'bishop'),
    BossPieceKind.rook => ('الرخ', 'الطابية', 'rook'),
    BossPieceKind.queen => ('الوزير', 'الوزير', 'queen'),
    BossPieceKind.king => ('الملك', 'الملك', 'king'),
    BossPieceKind.cow => ('القطعة المقيّدة', 'القطعة المقيّدة', 'spellbound piece'),
    BossPieceKind.hexKing => ('الفارس الداهية', 'الفارس الداهية', 'Royal Gambit'),
    BossPieceKind.hexKnight => ('حصان السحر', 'حصان السحر', 'Hex Knight'),
    BossPieceKind.hexBishop => ('فيل السحر', 'فيل السحر', 'Hex Bishop'),
    BossPieceKind.hexRook => ('رخ السحر', 'رخ السحر', 'Hex Rook'),
    BossPieceKind.hexQueen => ('وزير السحر', 'وزير السحر', 'Hex Queen'),
    BossPieceKind.alienPawn => ('جندي الطليعة', 'جندي الطليعة', 'Vanguard Guard'),
    BossPieceKind.alienBeast => ('قائد الطليعة', 'قائد الطليعة', 'Vanguard Captain'),
    BossPieceKind.arcaneBoss => ('الحكيم الخيميائي', 'الحكيم الخيميائي', 'Royal Alchemist'),
    BossPieceKind.alienUfo => ('الراعي الحارس', 'الراعي الحارس', 'Royal Shepherd'),
    BossPieceKind.wallSegment => ('الجدار الحصين', 'الجدار الحصين', 'Royal Bastion'),
    BossPieceKind.spearKnight => ('فارس الرمح', 'فارس الرمح', 'Spear Knight'),
    BossPieceKind.royalLancer => ('الرمّاح الملكي', 'الرمّاح الملكي', 'Royal Lancer'),
  };
  return coachTextFor(r, fusha: fusha, egy: egy, en: en);
}

String _pick(CoachRegister r, BossText t) =>
    coachTextFor(r, fusha: t.fusha, egy: t.egy, en: t.en);

String _t(CoachRegister r, String fusha, String egy, String en) =>
    coachTextFor(r, fusha: fusha, egy: egy, en: en);

/// Renders [line] for [character] in register [r].
String resolveBossLine(BossLine line, BossCharacter character, CoachRegister r) {
  String p(int i) => i < line.pieces.length
      ? bossPieceNoun(line.pieces[i], r)
      : bossPieceNoun(BossPieceKind.pawn, r);
  switch (line.kind) {
    case BossLineKind.greeting:
      return _pick(r, character.greeting);
    case BossLineKind.tacticIntro:
      return _pick(r, character.tacticIntro);
    case BossLineKind.easedIntro:
      return _t(
        r,
        'خسرتَ أمامي مرتين متتاليتين… هذه المرة لن أزيد قوتي.',
        'خسرت قدامي مرتين ورا بعض… المرة دي مش هقوّي لعبي.',
        'You lost to me twice in a row… this time I won\'t power up.',
      );
    case BossLineKind.retryIntro:
      return _t(
        r,
        'عدنا إلى الموقف نفسه… أرني ماذا ستلعب هذه المرة.',
        'رجعنا لنفس الموقف… وريني هتلعب إيه المرة دي.',
        'Back to the same position… show me what you play this time.',
      );
    case BossLineKind.playerCapture:
      return _t(r, 'أخذتَ مني ${p(0)}؟!', 'خدت مني ${p(0)}؟!',
          'You took my ${p(0)}?!');
    case BossLineKind.playerCheck:
      return _t(r, 'كِش؟! مهلًا…', 'كش؟! استنى بس…', 'Check?! Hold on…');
    case BossLineKind.tactic:
      return switch (line.tactic) {
        BossTactic.fork => _t(
            r,
            'شوكة! تهاجم ${p(0)} و${p(1)} في الوقت نفسه!',
            'شوكة! بتهاجم ${p(0)} و${p(1)} مع بعض!',
            'A fork! You\'re attacking my ${p(0)} and ${p(1)} at once!',
          ),
        BossTactic.pin => _t(
            r,
            'ثبّتَّ ${p(0)} أمام ${p(1)}!',
            'ثبّتّ ${p(0)} قدام ${p(1)}!',
            'You pinned my ${p(0)} to my ${p(1)}!',
          ),
        BossTactic.skewer => _t(
            r,
            'سيخ! ${p(0)} و${p(1)} على الخط نفسه… والأغلى في المقدمة!',
            'سيخ! ${p(0)} و${p(1)} على نفس الخط… والأغلى قدّام!',
            'A skewer! My ${p(0)} and ${p(1)} share a line… and the bigger one is in front!',
          ),
        BossTactic.backRank => _t(
            r,
            'الملك محبوس في الصف الأخير!',
            'الملك محبوس في الصف الأخير!',
            'My king is trapped on the back rank!',
          ),
        BossTactic.promotion => _t(
            r,
            'بيدق بلغ الصف الأخير وترقّى!',
            'عسكري وصل للآخر واترقّى!',
            'A pawn reached the last rank and promoted!',
          ),
        null => '',
      };
    case BossLineKind.phase:
      final base = _pick(
        r,
        line.phase >= 3 ? character.phase3 : character.phase2,
      );
      if (!line.stronger) return base;
      return '$base ${_t(r, 'ومن الآن سألعب أقوى.', 'ومن دلوقتي هلعب أقوى.', 'From now on I play stronger.')}';
    case BossLineKind.botCapture:
      return _t(r, 'ها! أخذتُ ${p(0)} الخاص بك.', 'هاها! كلت ${p(0)} بتاعك.',
          'Ha! I took your ${p(0)}.');
    case BossLineKind.botCheck:
      return _t(r, 'كِش!', 'كش عليك!', 'Check!');
    case BossLineKind.shieldHit:
      return _t(r, 'ضربةٌ في الدرع!', 'خبطة في الدرع!', 'A hit on your shield!');
    case BossLineKind.wallHit:
      return _t(r, 'ضربةٌ في الجدار!', 'خبطة في الجدار!', 'A hit on your wall!');
    case BossLineKind.threat:
      return _t(r, '${p(0)} الخاص بك مهدَّد!', '${p(0)} بتاعك تحت التهديد!',
          'Your ${p(0)} is under attack!');
    case BossLineKind.insight:
      return _t(r, 'تستشير المحرك؟ حسنًا، انظر إلى السهم.',
          'بتسأل المحرك؟ ماشي، بص على السهم.',
          'Asking the engine? Fine, look at the arrow.');
    case BossLineKind.rewind:
      return _t(r, 'تراجعتَ عن نقلتك؟! حسنًا…', 'رجعت في نقلتك؟! ماشي…',
          'Taking it back?! Fine…');
    case BossLineKind.ability:
      return bossEventCaption(
            line.eventType ?? '',
            line.eventCount,
            r != CoachRegister.english,
          ) ??
          '';
    case BossLineKind.bossLost:
      return _pick(r, character.bossLost);
    case BossLineKind.bossWon:
      return _pick(r, character.bossWon);
    case BossLineKind.draw:
      return _pick(r, character.draw);
  }
}

/// Factual caption for an engine event, or null when the event needs none.
/// Moved here from `BossBattleUiState.combatCallout`.
String? bossEventCaption(String type, int count, bool isArabic) {
  switch (type) {
    case 'mothership_sacrifice':
      return isArabic
          ? 'نجدة الحرس الملكي: 3 رخاخ تحرس الملك'
          : 'Royal Guard Rescue: 3 guarding Rooks deployed';
    case 'hex_summon':
      return isArabic
          ? 'استدعاء حارس جديد إلى الميدان'
          : 'Allied guard summoned to the board';
    case 'gravity_pull':
      return isArabic
          ? 'تفعيل السحب وتجميد الهدف'
          : 'Gravity pull and frost activated';
    case 'warp_swap':
      return isArabic ? 'تم تبديل الموقع بنجاح' : 'Dimensional warp swap executed';
    case 'shield_break':
      return isArabic
          ? 'الدرع صدّ الهجوم وارتدّ المهاجم'
          : 'Shield absorbed hit and bounced attacker';
    case 'arcane_blast':
      return isArabic ? 'انفجار 3×3 أصاب المنطقة' : '3×3 Arcane Blast detonated';
    case 'frost_lock':
      return isArabic
          ? (count > 1 ? 'تجميد مزدوج ($count قطع)' : 'تم تجميد القطعة المستهدفة')
          : (count > 1 ? 'Twin Frost Lock ($count targets)' : 'Frost Lock applied');
    case 'arcane_shield':
      return isArabic ? 'درع الرون جاهز (1 HP)' : 'Rune Shield active (1 HP)';
    case 'tractor_beam':
      return isArabic
          ? 'شعاع التقييد: إقصاء خلال دورين'
          : 'Restraint Beam: sealing in 2 turns';
    case 'cow_abduct':
      return isArabic ? 'أُقصيت القطعة المقيّدة من الرقعة' : 'Spellbound piece banished';
    case 'alien_evolve':
      return isArabic ? 'ترقية إلى قائد الطليعة' : 'Promoted to Vanguard Captain';
    case 'lancer_promote':
      return isArabic ? 'ترقية إلى الفارس الملكي' : 'Promoted to Royal Lancer';
    case 'wall_crush':
      return isArabic ? 'دفع حاسم عند حافة الرقعة' : 'Edge push by Royal Bastion';
    case 'wall_upgrade':
      return isArabic ? 'تعزيز الحصن (+2 HP)' : 'Bastion reinforced (+2 HP)';
    case 'wall_collapse':
      return isArabic ? 'تحطّم الجدار الواقي' : 'Bastion barrier collapsed';
  }
  return null;
}
