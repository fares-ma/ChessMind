import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/share_card_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/lotus_components.dart';
import 'player_rarity.dart';
import 'ranks_and_badges.dart';

/// Lotus `player_card/*.webp` texture for each rarity tier.
String playerCardTextureFor(String rarityKey) => switch (rarityKey) {
      'bronze' => 'assets/branding/player_card/bands_gold.webp',
      'silver' => 'assets/branding/player_card/bands_silver.webp',
      'gold' => 'assets/branding/player_card/bands_gold.webp',
      'blooming' => 'assets/branding/player_card/petals.webp',
      'prismatic' => 'assets/branding/player_card/bands_rainbow.webp',
      _ => 'assets/branding/player_card/clouds.webp',
    };

/// Everything the card shows — a plain value object so the card is pure and
/// testable without providers.
@immutable
class PlayerCardData {
  const PlayerCardData({
    required this.name,
    required this.rank,
    required this.nextRank,
    required this.rankProgress,
    required this.rarity,
    required this.elo,
    required this.xp,
    required this.streak,
    required this.bestStreak,
    required this.bossStars,
    required this.lessons,
    required this.puzzles,
  });

  factory PlayerCardData.from(AppSettings settings, UserStats stats) {
    final isAr = settings.isArabic;
    final name = settings.displayName.trim().isNotEmpty
        ? settings.displayName.trim()
        : (isAr ? 'لاعب عقل الشطرنج' : 'ChessMind Player');
    return PlayerCardData(
      name: name,
      rank: rankForXp(stats.xp),
      nextRank: nextRankForXp(stats.xp),
      rankProgress: progressToNextRank(stats.xp),
      rarity: stats.playerRarity,
      elo: stats.effectiveElo,
      xp: stats.xp,
      streak: stats.effectiveForgivingStreak,
      bestStreak: stats.longestDailyStreak,
      bossStars: stats.totalBossStars,
      lessons: stats.completedLessonIds.length,
      puzzles: stats.puzzlesSolvedIds.length,
    );
  }

  final String name;
  final ChessRank rank;
  final ChessRank? nextRank;
  final double rankProgress;
  final PlayerRarityInfo rarity;
  final int elo;
  final int xp;
  final int streak;
  final int bestStreak;
  final int bossStars;
  final int lessons;
  final int puzzles;

  String summary(bool isAr) => isAr
      ? '$name • ${rank.title(true)} • ${rarity.name(true)} • Elo $elo • سلسلة $streak يوم • $xp XP — عقل الشطرنج'
      : '$name • ${rank.title(false)} • ${rarity.name(false)} • Elo $elo • $streak-day streak • $xp XP — ChessMind';
}

/// Share-ready portrait player card (Lotus `profile/player_card.dart`
/// parity): rarity texture, chamfered corner, rank shield, key stats.
/// Aspect 870:1296 like Lotus's card art; capture at 3× for ~1080 px width.
class PlayerCard extends StatelessWidget {
  const PlayerCard({
    super.key,
    required this.data,
    required this.isArabic,
    this.width = 340,
  });

  static const aspect = 870 / 1296;

  final PlayerCardData data;
  final bool isArabic;
  final double width;

  @override
  Widget build(BuildContext context) {
    final rarity = data.rarity;
    final rank = data.rank;
    final height = width / aspect;
    final ink = const Color(0xFFF6F4F1);
    final inkMuted = ink.withValues(alpha: 0.72);
    final bgTop = Color.lerp(rarity.secondary, rank.color, 0.28)!;
    final bgBottom = Color.lerp(rarity.secondary, Colors.black, 0.45)!;
    final unit = width / 340; // all metrics scale with the card

    TextStyle t(double size, FontWeight w, {Color? color, double? h}) =>
        TextStyle(
          fontSize: size * unit,
          fontWeight: w,
          color: color ?? ink,
          height: h,
        );

    Widget stat(String value, String label, {Widget? icon}) => Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[icon, SizedBox(width: 4 * unit)],
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        value,
                        maxLines: 1,
                        style: t(20, FontWeight.w700).copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 2 * unit),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: t(11, FontWeight.w600, color: inkMuted),
              ),
            ],
          ),
        );

    final textScaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15);

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: textScaler),
      child: SizedBox(
        width: width,
        height: height,
        child: ClipPath(
          clipper: _ChamferClipper(
            radius: 22 * unit,
            chamfer: 46 * unit,
            rtl: Directionality.of(context) == TextDirection.rtl,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [bgTop, bgBottom],
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Lotus rarity texture (bands / petals / clouds).
                Opacity(
                  opacity: rarity.key == 'base' ? 0.35 : 0.42,
                  child: Image.asset(
                    playerCardTextureFor(rarity.key),
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
                // Soft vignette so text always sits on a dark, even base.
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.05),
                        Colors.black.withValues(alpha: 0.10),
                        Colors.black.withValues(alpha: 0.55),
                      ],
                      stops: const [0, 0.45, 1],
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    20 * unit,
                    18 * unit,
                    20 * unit,
                    18 * unit,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          ChessMindBrandLogo(size: 26 * unit),
                          SizedBox(width: 8 * unit),
                          Expanded(
                            child: Text(
                              isArabic ? 'عقل الشطرنج' : 'ChessMind',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t(13, FontWeight.w700),
                            ),
                          ),
                          _Pill(
                            text: rarity.name(isArabic),
                            color: rarity.accent,
                            unit: unit,
                          ),
                          // Keeps the pill clear of the chamfered corner.
                          SizedBox(width: 26 * unit),
                        ],
                      ),
                      const Spacer(flex: 2),
                      Center(
                        child: Container(
                          width: 132 * unit,
                          height: 132 * unit,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                rank.color.withValues(alpha: 0.55),
                                rank.color.withValues(alpha: 0.0),
                              ],
                            ),
                          ),
                          alignment: Alignment.center,
                          child: RankShieldEmblem(rank: rank, size: 104 * unit),
                        ),
                      ),
                      SizedBox(height: 8 * unit),
                      Text(
                        data.name,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t(24, FontWeight.w700, h: 1.2),
                      ),
                      SizedBox(height: 2 * unit),
                      Text(
                        rank.title(isArabic),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t(15, FontWeight.w600, color: inkMuted),
                      ),
                      const Spacer(flex: 2),
                      Container(
                        padding: EdgeInsets.symmetric(
                          vertical: 12 * unit,
                          horizontal: 6 * unit,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.28),
                          borderRadius: BorderRadius.circular(16 * unit),
                          border: Border.all(
                            color: ink.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Row(
                          children: [
                            stat('${data.elo}', 'Elo'),
                            stat(
                              '${data.streak}',
                              isArabic ? 'السلسلة' : 'Streak',
                              icon: Image.asset(
                                'assets/icons/badges/flame_new.webp',
                                width: 16 * unit,
                                height: 16 * unit,
                                errorBuilder: (_, _, _) => const SizedBox.shrink(),
                              ),
                            ),
                            stat('${data.xp}', 'XP'),
                            stat(
                              '${data.bossStars}',
                              isArabic ? 'نجوم' : 'Stars',
                              icon: Icon(
                                Icons.star_rounded,
                                size: 16 * unit,
                                color: const Color(0xFFFFC73F),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: 12 * unit),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6 * unit),
                        child: LinearProgressIndicator(
                          value: data.rankProgress,
                          minHeight: 6 * unit,
                          backgroundColor: ink.withValues(alpha: 0.16),
                          valueColor: AlwaysStoppedAnimation(
                            Color.lerp(rank.color, Colors.white, 0.25)!,
                          ),
                        ),
                      ),
                      SizedBox(height: 6 * unit),
                      Text(
                        data.nextRank == null
                            ? (isArabic ? 'أعلى رتبة!' : 'Top rank reached!')
                            : (isArabic
                                ? 'التالي: ${data.nextRank!.title(true)}'
                                : 'Next: ${data.nextRank!.title(false)}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t(11.5, FontWeight.w600, color: inkMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color, required this.unit});
  final String text;
  final Color color;
  final double unit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 9 * unit, vertical: 3 * unit),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.30),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.9), width: 1.2),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11 * unit,
          fontWeight: FontWeight.w700,
          color: Color.lerp(color, Colors.white, 0.35),
        ),
      ),
    );
  }
}

/// Rounded card with one chamfered top corner (top-end), like Lotus's card.
class _ChamferClipper extends CustomClipper<Path> {
  const _ChamferClipper({
    required this.radius,
    required this.chamfer,
    required this.rtl,
  });

  final double radius;
  final double chamfer;
  final bool rtl;

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final r = radius;
    final path = Path()
      ..moveTo(r, 0)
      ..lineTo(w - chamfer, 0)
      ..lineTo(w, chamfer)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..close();
    if (!rtl) return path;
    final mirror = Matrix4.identity()
      ..translateByDouble(w, 0, 0, 1)
      ..scaleByDouble(-1, 1, 1, 1);
    return path.transform(mirror.storage);
  }

  @override
  bool shouldReclip(covariant _ChamferClipper old) =>
      old.radius != radius || old.chamfer != chamfer || old.rtl != rtl;
}

/// Full-screen "share your card" view with entry animation and share/copy.
class PlayerCardScreen extends ConsumerStatefulWidget {
  const PlayerCardScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        fullscreenDialog: true,
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, _, _) => const PlayerCardScreen(),
        transitionsBuilder: (context, anim, _, child) {
          final curved =
              CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  ConsumerState<PlayerCardScreen> createState() => _PlayerCardScreenState();
}

class _PlayerCardScreenState extends ConsumerState<PlayerCardScreen> {
  final GlobalKey _cardKey = GlobalKey();
  bool _busy = false;

  Future<void> _share(PlayerCardData data, bool isAr) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final outcome = await ShareCardService.shareWidgetAsPng(
        boundaryKey: _cardKey,
        fileName: 'chessmind_player_card.png',
        fallbackText: data.summary(isAr),
        pixelRatio: 3.0,
      );
      if (!mounted) return;
      final msg = switch (outcome) {
        ShareCardOutcome.sharedNative =>
          isAr ? 'تم تجهيز بطاقة اللاعب للمشاركة!' : 'Player Card shared!',
        ShareCardOutcome.copiedFallback => isAr
            ? 'تم نسخ ملخص بطاقة اللاعب للحافظة'
            : 'Player Card summary copied to clipboard',
        ShareCardOutcome.failed =>
          isAr ? 'تعذرت مشاركة البطاقة' : 'Could not share card',
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy(PlayerCardData data, bool isAr) async {
    var ok = true;
    try {
      await Clipboard.setData(ClipboardData(text: data.summary(isAr)));
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? (isAr ? 'تم نسخ الملخص' : 'Summary copied')
              : (isAr ? 'تعذر النسخ' : 'Could not copy'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(userStatsProvider);
    final isAr = settings.isArabic;
    final data = PlayerCardData.from(settings, stats);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(isAr ? 'بطاقة اللاعب' : 'Player Card'),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            // Leave room for the two buttons below the card.
            final byHeight = (c.maxHeight - 150) * PlayerCard.aspect;
            final cardWidth =
                [c.maxWidth - 40, byHeight, 380.0].reduce((a, b) => a < b ? a : b)
                    .clamp(200.0, 380.0);
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                children: [
                  Center(
                    child: RepaintBoundary(
                      key: _cardKey,
                      child: PlayerCard(
                        data: data,
                        isArabic: isAr,
                        width: cardWidth,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: Row(
                      children: [
                        Expanded(
                          child: LotusPressScale(
                            child: FilledButton.icon(
                              onPressed: _busy ? null : () => _share(data, isAr),
                              icon: _busy
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.ios_share_rounded),
                              label: Text(isAr ? 'مشاركة' : 'Share'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: LotusPressScale(
                            child: OutlinedButton.icon(
                              onPressed: () => _copy(data, isAr),
                              icon: const Icon(Icons.copy_rounded),
                              label: Text(isAr ? 'نسخ الملخص' : 'Copy summary'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
