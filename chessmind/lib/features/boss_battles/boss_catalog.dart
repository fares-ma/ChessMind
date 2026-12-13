import 'package:flutter/material.dart';

import 'engine/boss_models.dart';

class BossBriefingPoint {
  const BossBriefingPoint({
    required this.icon,
    required this.titleAr,
    required this.titleEn,
    required this.bodyAr,
    required this.bodyEn,
  });

  final IconData icon;
  final String titleAr;
  final String titleEn;
  final String bodyAr;
  final String bodyEn;

  String title(bool isAr) => isAr ? titleAr : titleEn;
  String body(bool isAr) => isAr ? bodyAr : bodyEn;
}

class BossStageMeta {
  const BossStageMeta({
    required this.id,
    required this.order,
    required this.nameAr,
    required this.nameEn,
    required this.subtitleAr,
    required this.subtitleEn,
    required this.archetypeAr,
    required this.archetypeEn,
    required this.accentColor,
    this.secondaryAccentColor = const Color(0xFF1F1C18),
    this.enemyArmyAr = '',
    this.enemyArmyEn = '',
    this.abilityTagsAr = const [],
    this.abilityTagsEn = const [],
    required this.heroAssetPath,
    required this.isPlayableInCurrentBuild,
    required this.comingPhaseLabelAr,
    required this.comingPhaseLabelEn,
    required this.briefingPoints,
  });

  final BossStageId id;
  final int order;
  final String nameAr;
  final String nameEn;
  final String subtitleAr;
  final String subtitleEn;
  final String archetypeAr;
  final String archetypeEn;
  final Color accentColor;
  final Color secondaryAccentColor;
  final String enemyArmyAr;
  final String enemyArmyEn;
  final List<String> abilityTagsAr;
  final List<String> abilityTagsEn;
  final String? heroAssetPath;
  final bool isPlayableInCurrentBuild;
  final String comingPhaseLabelAr;
  final String comingPhaseLabelEn;
  final List<BossBriefingPoint> briefingPoints;

  String name(bool isAr) => isAr ? nameAr : nameEn;
  String subtitle(bool isAr) => isAr ? subtitleAr : subtitleEn;
  String archetype(bool isAr) => isAr ? archetypeAr : archetypeEn;
  String enemyArmy(bool isAr) => isAr ? enemyArmyAr : enemyArmyEn;
  List<String> abilityTags(bool isAr) => isAr ? abilityTagsAr : abilityTagsEn;
  String comingLabel(bool isAr) =>
      isAr ? comingPhaseLabelAr : comingPhaseLabelEn;
}

class BossCatalog {
  const BossCatalog._();

  static const stages = <BossStageMeta>[
    BossStageMeta(
      id: BossStageId.hexKing,
      order: 1,
      nameAr: 'الفارس الداهية',
      nameEn: 'Royal Gambit',
      subtitleAr: 'حامي الملك بدرع 2 HP: يأكل القطع المحمية ويسحب الخصوم ويستدعي حرساً كل أكلتين',
      subtitleEn: 'Royal defender with 2-HP armor: captures defended foes, pulls targets & summons guards',
      archetypeAr: 'مناورة · سحب · استدعاء',
      archetypeEn: 'Maneuver · Pull · Summon',
      accentColor: Color(0xFFD4AF37),
      secondaryAccentColor: Color(0xFF8A6914),
      enemyArmyAr: 'الحرس الأسود',
      enemyArmyEn: 'Black Guard',
      abilityTagsAr: ['درع 2 HP', 'قفزة الوزير', 'سحب'],
      abilityTagsEn: ['2 HP Armor', 'Queen Leap', 'Pull'],
      heroAssetPath: 'assets/boss_battles/svg/chaos_joker.svg',
      isPlayableInCurrentBuild: true,
      comingPhaseLabelAr: '',
      comingPhaseLabelEn: '',
      briefingPoints: [
        BossBriefingPoint(
          icon: Icons.open_with_rounded,
          titleAr: 'القوة والدرع (2 HP)',
          titleEn: 'Leaping Assault & 2 HP Armor',
          bodyAr: 'ملكك على e1 والفارس الداهية يحميه بدرع 2 HP: يقفز مربعاً أو مربعين ويأكل حتى القطع المحمية.',
          bodyEn: 'Guard your King on e1 while Royal Gambit (2-HP armor) leaps 1–2 squares and captures even defended foes.',
        ),
        BossBriefingPoint(
          icon: Icons.auto_awesome_rounded,
          titleAr: 'قفزة الوزير والسحب والتصعيد',
          titleEn: 'Queen Leap, Gravity Pull & Nova',
          bodyAr: 'قفزة الوزير كل دورين (ودور واحد بعد 4 أكلات)، وسحب/إنقاذ كل 3 أدوار، واستدعاء حارس كل أكلتين وتجميد محيط عند 5 أكلات.',
          bodyEn: 'Queen Leap (2-turn cooldown, 1 after 4 kills), Gravity Pull/Rescue every 3 turns, guard summon every 2 kills, and AoE chill at 5 kills.',
        ),
        BossBriefingPoint(
          icon: Icons.shield_outlined,
          titleAr: 'هدف الدفاع',
          titleEn: 'Core Rule',
          bodyAr: 'أبعد التهديدات عن ملكك الأبيض على e1 بينما يكسر الفارس الداهية هجوم الأسود.',
          bodyEn: 'Shield your White King on e1 while Royal Gambit breaks the Black assault.',
        ),
      ],
    ),
    BossStageMeta(
      id: BossStageId.alienPawn,
      order: 2,
      nameAr: 'طليعة الحرس',
      nameEn: 'Emerald Vanguard',
      subtitleAr: 'كتيبة حراسة تبدأ بجنديين وتتضاعف لـ 14 مع ترقية لقائد الكتيبة كل 3 أكلات',
      subtitleEn: 'Emerald guard twins multiplying to 14 & promoting to Vanguard Captain every 3 kills',
      archetypeAr: 'حراسة · تكاثر · ترقية',
      archetypeEn: 'Guard · Multiply · Promote',
      accentColor: Color(0xFF10B981),
      secondaryAccentColor: Color(0xFF047857),
      enemyArmyAr: 'فيلق الظل',
      enemyArmyEn: 'Shadow Legion',
      abilityTagsAr: ['تضاعف لـ 14', 'زحف السرب', 'طفرة'],
      abilityTagsEn: ['Swarm ×14', 'Hive March', 'Mutate'],
      heroAssetPath: 'assets/boss_battles/svg/space_gremlin.svg',
      isPlayableInCurrentBuild: true,
      comingPhaseLabelAr: '',
      comingPhaseLabelEn: '',
      briefingPoints: [
        BossBriefingPoint(
          icon: Icons.north_rounded,
          titleAr: 'سرب مضاعف من البداية',
          titleEn: 'Twin Start & Cloning',
          bodyAr: 'يبدأ بجنديين على d2 وe2 لحماية الملك: يستنسخ +1 عند التقدم الفردي و+2 مع الأكل حتى 14 حارساً.',
          bodyEn: 'Starts on d2 & e2 guarding e1: individual moves clone +1 on push and +2 on capture up to 14 guards.',
        ),
        BossBriefingPoint(
          icon: Icons.workspaces_rounded,
          titleAr: 'زحف الصف وترقية القائد',
          titleEn: 'Vanguard March & Captain Promotion',
          bodyAr: 'زحف الصف يقدّم جميع حراس الطليعة دفعة واحدة كل 3 أدوار، وكل 3 أكلات تشحن ترقية فورية لقائد كتيبة.',
          bodyEn: 'Vanguard March advances every guard together every 3 turns; every 3 kills charges an instant promotion to Captain.',
        ),
        BossBriefingPoint(
          icon: Icons.warning_amber_rounded,
          titleAr: 'نصيحة قتالية',
          titleEn: 'Key Tip',
          bodyAr: 'استغل الأكل لتضاعف السرب بسرعة وتحاصر الملك الأسود من كل الجهات.',
          bodyEn: 'Capture early to multiply your swarm and overwhelm the Black King.',
        ),
      ],
    ),
    BossStageMeta(
      id: BossStageId.arcaneBoss,
      order: 3,
      nameAr: 'الحكيم الخيميائي',
      nameEn: 'Royal Alchemist',
      subtitleAr: 'حكيم البلاط بـ 5 طاقة ودرع 1 HP للتجميد المزدوج وموجة 3×3 ودرع الرون',
      subtitleEn: 'Court sage with 5 Energy & 1-HP Shield for twin Frost Lock, 3×3 Blast & Rune Shield',
      archetypeAr: 'طاقة · تجميد · انفجار',
      archetypeEn: 'Energy · Frost · AoE',
      accentColor: Color(0xFF8B5CF6),
      secondaryAccentColor: Color(0xFF5B21B6),
      enemyArmyAr: 'عصبة الطلاسم',
      enemyArmyEn: 'Arcane Coven',
      abilityTagsAr: ['تجميد', 'انفجار 3×3', 'درع الرون'],
      abilityTagsEn: ['Frost Lock', '3×3 Blast', 'Rune Shield'],
      heroAssetPath: 'assets/boss_battles/svg/mad_wizard.svg',
      isPlayableInCurrentBuild: true,
      comingPhaseLabelAr: '',
      comingPhaseLabelEn: '',
      briefingPoints: [
        BossBriefingPoint(
          icon: Icons.bolt_rounded,
          titleAr: 'وزير + حصان + درع جاهز',
          titleEn: 'Queen + Knight + Starting Shield',
          bodyAr: 'يتحرك مثل الوزير والحصان معاً ويبدأ بدرع 1 HP و5 طاقة جاهزة من النقلة الأولى.',
          bodyEn: 'Moves like a Queen & Knight combined and starts Turn 1 with a 1-HP Shield plus 5 Energy.',
        ),
        BossBriefingPoint(
          icon: Icons.whatshot_rounded,
          titleAr: 'تعويذات فتاكة وتصعيد',
          titleEn: 'Arcane Spells & Escalation',
          bodyAr: 'تجميد (5 — ويصبح مزدوجاً بعد 3 أكلات)، انفجار 3×3 (10)، ودرع جديد (12).',
          bodyEn: 'Frost Lock (5 — freezes 2 enemies after 3 kills), 3×3 Blast (10), and Shield (12).',
        ),
        BossBriefingPoint(
          icon: Icons.warning_amber_rounded,
          titleAr: 'نصيحة قتالية',
          titleEn: 'Tactical Tip',
          bodyAr: 'استهدف تجمعات القطع بـ 3×3 لاستعادة طاقتك فوراً من القطع المدمرة.',
          bodyEn: 'Drop 3×3 Arcane Blasts into clusters to refund energy from every piece destroyed.',
        ),
      ],
    ),
    BossStageMeta(
      id: BossStageId.alienUfo,
      order: 4,
      nameAr: 'الراعي الحارس',
      nameEn: 'Royal Shepherd',
      subtitleAr: 'حارس كهرماني يقيّد مهاجمي الملك بشعاع التقييد ويفديه بـ 3 رخاخ حراسة',
      subtitleEn: 'Amber sentinel with 2-turn Restraint Beam, Warp Swap & Royal Guard Rescue',
      archetypeAr: 'تقييد · سحب · تبديل',
      archetypeEn: 'Bind · Abduct · Warp',
      accentColor: Color(0xFFF59E0B),
      secondaryAccentColor: Color(0xFFB45309),
      enemyArmyAr: 'طليعة الحصار',
      enemyArmyEn: 'Siege Vanguard',
      abilityTagsAr: ['شعاع التقييد', 'تبديل أبعاد', 'نجدة الملك'],
      abilityTagsEn: ['Restraint Beam', 'Warp Swap', 'Royal Rescue'],
      heroAssetPath: 'assets/boss_battles/svg/cow_ufo.svg',
      isPlayableInCurrentBuild: true,
      comingPhaseLabelAr: '',
      comingPhaseLabelEn: '',
      briefingPoints: [
        BossBriefingPoint(
          icon: Icons.rocket_launch_rounded,
          titleAr: 'حركة مدارية شاملة',
          titleEn: 'Multi-Vector Flight',
          bodyAr: 'يجمع حركة الوزير وقفزات الحصان المتتالية والقفز فوق القطع والهبوط خلفها مباشرة.',
          bodyEn: 'Combines Queen rays, chained knight leaps, and hurdle jumps over any piece onto the square behind it.',
        ),
        BossBriefingPoint(
          icon: Icons.radar_rounded,
          titleAr: 'تقييد خلال دورين وتبديل',
          titleEn: '2-Turn Restraint & Warp Swap',
          bodyAr: 'وجّه شعاع التقييد نحو أي قطعة كبيرة لتجميدها وإقصائها خلال دورين، وبدّل موقعك مع أي قطعة مقيّدة أو بجانب ملكك كل 3 أدوار.',
          bodyEn: 'Aim the Restraint Beam at any major piece to seal and banish it in 2 turns, and Warp Swap with any Spellbound piece or back to your King every 3 turns.',
        ),
        BossBriefingPoint(
          icon: Icons.health_and_safety_rounded,
          titleAr: 'نجدة الحرس الملكي',
          titleEn: 'Royal Guard Rescue',
          bodyAr: 'إذا تعرض ملكك لكش مات والحارس حي، يفدي الراعي الملك وتُنصب 3 رخاخ لحمايته فوراً.',
          bodyEn: 'If your King is checkmated while Royal Shepherd lives, Royal Guard Rescue deploys 3 guarding Rooks.',
        ),
      ],
    ),
    BossStageMeta(
      id: BossStageId.theWall,
      order: 5,
      nameAr: 'الجدار الحصين',
      nameEn: 'Royal Bastion',
      subtitleAr: 'سور القلعة الملكي بـ 6 HP يحمي الملك ويدفع العدو مع فرسان الرمح',
      subtitleEn: '6-HP armored royal bastion shielding the King with escalating guard upgrades',
      archetypeAr: 'حماية · دفع · فرسان',
      archetypeEn: 'Bastion · Push · Lancers',
      accentColor: Color(0xFFE11D48),
      secondaryAccentColor: Color(0xFF881337),
      enemyArmyAr: 'العرش الحديدي',
      enemyArmyEn: 'Iron Throne',
      abilityTagsAr: ['حصن 6 HP', 'دفع وسحق', 'فرسان الرمح'],
      abilityTagsEn: ['6 HP Bastion', 'Push & Crush', 'Spear Knights'],
      heroAssetPath: 'assets/boss_battles/svg/mega_bulldozer.svg',
      isPlayableInCurrentBuild: true,
      comingPhaseLabelAr: '',
      comingPhaseLabelEn: '',
      briefingPoints: [
        BossBriefingPoint(
          icon: Icons.view_week_rounded,
          titleAr: 'الحصن المنيع (6 HP)',
          titleEn: 'Full-Rank Bastion (6 HP)',
          bodyAr: 'كيان مدرع بعرض الصف كله (6 HP): يتقدم أو يتراجع لدفع القطع وسحق الأعداء عند الحافة.',
          bodyEn: 'One 8-square 6-HP fortress: advances or retreats, pushing chains and crushing foes at the edge.',
        ),
        BossBriefingPoint(
          icon: Icons.shield_moon_rounded,
          titleAr: 'فرسان الرمح وترقيتهم',
          titleEn: 'Spear Knights & Royal Lancers',
          bodyAr: 'استدعِ فرسان الرمح أمام الجدار (أحصنة العدو تقفز فوقه)، وعند وصولهم للصف 8 يترقون إلى الفارس الملكي.',
          bodyEn: 'Summon Spear Knights ahead (Enemy Knights jump over), promoting to Royal Lancers at Rank 8.',
        ),
        BossBriefingPoint(
          icon: Icons.trending_up_rounded,
          titleAr: 'تعزيزات الأدوار 4 و8 و12',
          titleEn: 'Escalating Upgrades (Turns 4 / 8 / 12)',
          bodyAr: 'في الدور 4 يضيف +2 HP، وفي الدور 8 يستدعي فارسين معاً، وفي الدور 12 يمنح درعاً وضربة قطرية.',
          bodyEn: 'Turn 4 adds +2 HP, Turn 8 double-summons Knights, and Turn 12 grants 1-HP Shields plus diagonal capture.',
        ),
      ],
    ),
  ];

  static BossStageMeta byId(BossStageId id) => stages.firstWhere(
        (s) => s.id == id,
        orElse: () => stages.first,
      );

  static String? assetForPiece(BossPieceKind kind) => switch (kind) {
        BossPieceKind.hexKing => 'assets/boss_battles/svg/chaos_joker.svg',
        BossPieceKind.hexKnight => 'assets/boss_battles/svg/hex_knight.svg',
        BossPieceKind.hexBishop => 'assets/boss_battles/svg/hex_bishop.svg',
        BossPieceKind.hexRook => 'assets/boss_battles/svg/hex_rook.svg',
        BossPieceKind.hexQueen => 'assets/boss_battles/svg/hex_queen.svg',
        BossPieceKind.alienPawn => 'assets/boss_battles/svg/space_gremlin.svg',
        BossPieceKind.alienBeast => 'assets/boss_battles/svg/mega_gremlin.svg',
        BossPieceKind.arcaneBoss => 'assets/boss_battles/svg/mad_wizard.svg',
        BossPieceKind.alienUfo => 'assets/boss_battles/svg/cow_ufo.svg',
        BossPieceKind.cow => 'assets/boss_battles/svg/cow.svg',
        BossPieceKind.wallSegment => 'assets/boss_battles/svg/mega_bulldozer.svg',
        BossPieceKind.spearKnight => 'assets/boss_battles/svg/spear_knight.svg',
        BossPieceKind.royalLancer => 'assets/boss_battles/svg/royal_lancer.svg',
        _ => null,
      };

  /// Short spoken/readable name for a board piece (screen readers, tooltips).
  static String pieceName(BossPieceKind kind, bool isAr) => switch (kind) {
        BossPieceKind.pawn => isAr ? 'بيدق' : 'Pawn',
        BossPieceKind.knight => isAr ? 'حصان' : 'Knight',
        BossPieceKind.bishop => isAr ? 'فيل' : 'Bishop',
        BossPieceKind.rook => isAr ? 'رخ' : 'Rook',
        BossPieceKind.queen => isAr ? 'وزير' : 'Queen',
        BossPieceKind.king => isAr ? 'ملك' : 'King',
        BossPieceKind.hexKing => isAr ? 'ملك السحر' : 'Hex King',
        BossPieceKind.hexKnight => isAr ? 'حصان السحر' : 'Hex Knight',
        BossPieceKind.hexBishop => isAr ? 'فيل السحر' : 'Hex Bishop',
        BossPieceKind.hexRook => isAr ? 'رخ السحر' : 'Hex Rook',
        BossPieceKind.hexQueen => isAr ? 'وزير السحر' : 'Hex Queen',
        BossPieceKind.alienPawn => isAr ? 'جندي الطليعة' : 'Vanguard Guard',
        BossPieceKind.alienBeast => isAr ? 'قائد الطليعة' : 'Vanguard Captain',
        BossPieceKind.arcaneBoss => isAr ? 'الحكيم الخيميائي' : 'Royal Alchemist',
        BossPieceKind.alienUfo => isAr ? 'الراعي الحارس' : 'Royal Shepherd',
        BossPieceKind.cow => isAr ? 'قطعة مقيّدة' : 'Spellbound',
        BossPieceKind.wallSegment => isAr ? 'الجدار الحصين' : 'Royal Bastion',
        BossPieceKind.spearKnight => isAr ? 'فارس الرمح' : 'Spear Knight',
        BossPieceKind.royalLancer => isAr ? 'الرمّاح الملكي' : 'Royal Lancer',
      };

  static String difficultyName(BossDifficulty d, bool isAr) => switch (d) {
        BossDifficulty.easy => isAr ? 'سهل' : 'Easy',
        BossDifficulty.medium => isAr ? 'متوسط' : 'Medium',
        BossDifficulty.hard => isAr ? 'صعب' : 'Hard',
      };

  /// Accurate tier text: Easy and Medium bosses step up one search tier
  /// in phase 2 (Easy caps at Medium); Hard is the top tier throughout.
  static String difficultyDesc(BossDifficulty d, bool isAr) => switch (d) {
        BossDifficulty.easy => isAr
            ? 'الأهدأ، ويقوى درجة بعد خسارة ثلث جيشه. التراجع متاح.'
            : 'Gentlest; steps up one level after losing a third of its army. Undo allowed.',
        BossDifficulty.medium => isAr
            ? 'يقوى درجة بعد خسارة ثلث جيشه. بلا تراجع مجاني (الرجعة بالتركيز).'
            : 'Steps up one level after losing a third of its army. No free Undo (Rewind costs Focus).',
        BossDifficulty.hard => isAr
            ? 'أقوى مستوى من أول نقلة. بلا تراجع مجاني (الرجعة بالتركيز).'
            : 'Strongest level from the first move. No free Undo (Rewind costs Focus).',
      };
}
