import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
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
  final String? heroAssetPath;
  final bool isPlayableInCurrentBuild;
  final String comingPhaseLabelAr;
  final String comingPhaseLabelEn;
  final List<BossBriefingPoint> briefingPoints;

  String name(bool isAr) => isAr ? nameAr : nameEn;
  String subtitle(bool isAr) => isAr ? subtitleAr : subtitleEn;
  String archetype(bool isAr) => isAr ? archetypeAr : archetypeEn;
  String comingLabel(bool isAr) =>
      isAr ? comingPhaseLabelAr : comingPhaseLabelEn;
}

class BossCatalog {
  const BossCatalog._();

  static const stages = <BossStageMeta>[
    BossStageMeta(
      id: BossStageId.hexKing,
      order: 1,
      nameAr: 'الداهية',
      nameEn: 'Gambit',
      subtitleAr: 'درع 2 HP يأكل القطع المحمية ويسحب الخصوم ويستدعي حرساً كل أكلتين',
      subtitleEn: '2-HP armored monarch capturing defended foes, pulling targets & summoning',
      archetypeAr: 'مناورة · سحب · استدعاء',
      archetypeEn: 'Maneuver · Pull · Summon',
      accentColor: AppColors.darkSurfaceElevated,
      heroAssetPath: 'assets/boss_battles/svg/chaos_joker.svg',
      isPlayableInCurrentBuild: true,
      comingPhaseLabelAr: '',
      comingPhaseLabelEn: '',
      briefingPoints: [
        BossBriefingPoint(
          icon: Icons.open_with_rounded,
          titleAr: 'القوة والدرع (2 HP)',
          titleEn: 'Leaping Assault & 2 HP Armor',
          bodyAr: 'ملكك على e1 والدّاهية أمامه بدرع 2 HP: يقفز مربعاً أو مربعين ويأكل حتى القطع المحمية.',
          bodyEn: 'Guard your King on e1 while Gambit (2-HP armor) leaps 1–2 squares and captures even defended foes.',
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
          bodyAr: 'أبعد التهديدات عن ملكك الأبيض على e1 بينما يمزّق الدّاهية صفوف الأسود.',
          bodyEn: 'Keep your White King safe on e1 while Gambit shreds the Black ranks.',
        ),
      ],
    ),
    BossStageMeta(
      id: BossStageId.alienPawn,
      order: 2,
      nameAr: 'الجحفل',
      nameEn: 'Locust',
      subtitleAr: 'يبدأ بفردين ويتضاعف لـ 14 مع ترقية فورية لطليعة خارقة كل 3 أكلات',
      subtitleEn: 'Starts as twins, swarms to 14 & unlocks instant vanguard mutation every 3 kills',
      archetypeAr: 'سرب · تكاثر · طفرة',
      archetypeEn: 'Swarm · Clone · Mutate',
      accentColor: AppColors.darkSurfaceElevated,
      heroAssetPath: 'assets/boss_battles/svg/space_gremlin.svg',
      isPlayableInCurrentBuild: true,
      comingPhaseLabelAr: '',
      comingPhaseLabelEn: '',
      briefingPoints: [
        BossBriefingPoint(
          icon: Icons.north_rounded,
          titleAr: 'سرب مضاعف من البداية',
          titleEn: 'Twin Start & Cloning',
          bodyAr: 'يبدأ بفردين على d2 وe2 لحماية الملك: يستنسخ +1 عند التقدم الفردي و+2 مع الأكل حتى 14 فرداً.',
          bodyEn: 'Starts on d2 & e2 guarding e1: individual moves clone +1 on push and +2 on capture up to 14 units.',
        ),
        BossBriefingPoint(
          icon: Icons.workspaces_rounded,
          titleAr: 'زحف السرب والطفرة الفورية',
          titleEn: 'Hive March & Instant Mutate',
          bodyAr: 'زحف السرب يقدّم جميع بيادق السرب دفعة واحدة كل 3 أدوار، وكل 3 أكلات تشحن طفرة لترقية أي بيدق فوراً لطليعة خارقة.',
          bodyEn: 'Hive March advances every Locust together every 3 turns; every 3 kills charges Instant Mutate to evolve any pawn on the spot.',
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
      nameAr: 'الخيميائي',
      nameEn: 'Alchemist',
      subtitleAr: '5 طاقة ودرع 1 HP للتجميد المزدوج وانفجار 3×3 ودرع الرون',
      subtitleEn: '5 Energy & 1-HP Shield for twin Frost Lock, 3×3 Blast & Rune Shield',
      archetypeAr: 'طاقة · تجميد · انفجار',
      archetypeEn: 'Energy · Frost · AoE',
      accentColor: AppColors.darkSurfaceElevated,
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
      nameAr: 'الراعي',
      nameEn: 'Shepherd',
      subtitleAr: 'شعاع مسخ يُخفي القطع خلال دورين مع تبديل الأبعاد وإنقاذ الملك',
      subtitleEn: '2-turn abduction beam, dimensional Warp Swap & emergency rescue',
      archetypeAr: 'مسخ · سحب · تبديل',
      archetypeEn: 'Morph · Abduct · Warp',
      accentColor: AppColors.darkSurfaceElevated,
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
          titleAr: 'اختطاف خلال دورين وتبديل',
          titleEn: '2-Turn Abduct & Warp Swap',
          bodyAr: 'وجّه الشعاع نحو أي قطعة كبيرة لتحويلها وإخفائها خلال دورين، وبدّل موقعك معها أو بجانب ملكك كل 3 أدوار.',
          bodyEn: 'Target any major piece to morph and abduct it in 2 turns, and Warp Swap with any Cow or back to your King every 3 turns.',
        ),
        BossBriefingPoint(
          icon: Icons.health_and_safety_rounded,
          titleAr: 'إنقاذ السفينة الأم',
          titleEn: 'Mothership Rescue',
          bodyAr: 'إذا تعرض ملكك لكش مات والرّاعي حي، تضحي السفينة بنفسها وتستدعي 3 رخاخ حارسة فوراً.',
          bodyEn: 'If your King is checkmated while Shepherd lives, Mothership rescues him and summons 3 guarding Rooks.',
        ),
      ],
    ),
    BossStageMeta(
      id: BossStageId.theWall,
      order: 5,
      nameAr: 'الجدار',
      nameEn: 'Juggernaut',
      subtitleAr: 'حصن مدرع بـ 6 HP يدفع ويسحق الخصوم مع تعزيزات متصاعدة',
      subtitleEn: '6-HP armored full-rank bastion crushing foes with escalating upgrades',
      archetypeAr: 'حِصار · دفع · سحق',
      archetypeEn: 'Siege · Push · Crush',
      accentColor: AppColors.darkSurfaceElevated,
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
        BossPieceKind.alienPawn => isAr ? 'بيدق الجحفل' : 'Locust Pawn',
        BossPieceKind.alienBeast => isAr ? 'طليعة الجحفل' : 'Vanguard Beast',
        BossPieceKind.arcaneBoss => isAr ? 'الخيميائي' : 'Alchemist',
        BossPieceKind.alienUfo => isAr ? 'الراعي' : 'Shepherd',
        BossPieceKind.cow => isAr ? 'تمثال خشبي' : 'Carved Figurine',
        BossPieceKind.wallSegment => isAr ? 'جدار' : 'Wall',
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
