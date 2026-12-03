import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lotus_components.dart';
import '../../core/widgets/responsive_layout.dart';
import '../review/online_analytics_service.dart';
import 'player_rarity.dart';
import 'ranks_and_badges.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _showDetailedStats = false;

  Future<void> _exportBackup(
    BuildContext context,
    WidgetRef ref,
    AppStrings s,
  ) async {
    final json = ref.read(userStatsProvider.notifier).exportBackupJson();
    await Clipboard.setData(ClipboardData(text: json));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(s.backupCopied)),
    );
  }

  Future<void> _importBackup(
    BuildContext context,
    WidgetRef ref,
    AppStrings s,
  ) async {
    final textCtrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.importProgress),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: textCtrl,
            minLines: 4,
            maxLines: 8,
            decoration: InputDecoration(
              hintText: s.pasteBackupHint,
              border: const OutlineInputBorder(),
            ),
            autofocus: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(textCtrl.text),
            child: Text(s.confirm),
          ),
        ],
      ),
    );
    textCtrl.dispose();
    if (raw == null || raw.trim().isEmpty) return;

    final ok = await ref.read(userStatsProvider.notifier).importBackupJson(raw);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? s.backupRestored : s.backupInvalid),
        backgroundColor: ok ? AppColors.emerald : AppColors.coral,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final s = AppStrings.of(isAr);
    final stats = ref.watch(userStatsProvider);

    final currentRank = rankForXp(stats.xp);
    final nextRank = nextRankForXp(stats.xp);
    final progress = progressToNextRank(stats.xp);
    final rarity = stats.playerRarity;
    final unlocked = unlockedAchievements(stats);
    final unlockedIds = unlocked.map((a) => a.id).toSet();
    final weeks = StreakCalendarHelper.buildWeeks(
      stats.dailyActivity,
      weeks: 16,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          s.profileTitle,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ResponsiveContentBox(
          maxWidth: 1080,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final isWide = width >= 620;

              return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                _RankHeroCard(
                  rank: currentRank,
                  nextRank: nextRank,
                  xp: stats.xp,
                  progress: progress,
                  s: s,
                  isAr: isAr,
                ),
                const SizedBox(height: 14),
                _DailyStreakStrip(
                  currentStreak: stats.currentDailyStreak,
                  longestStreak: stats.longestDailyStreak,
                  activeDays: stats.activeDaysCount,
                  s: s,
                ),
                const SizedBox(height: 16),
                LotusGroupedList(
                  children: [
                    LotusListRow(
                      icon: Icons.route_outlined,
                      title: isAr ? 'خطة التطوير (90 يوماً)' : '90-Day Roadmap',
                      subtitle: isAr
                          ? 'توقّع تطور تقييمك اليومي وخطوتك القادمة'
                          : 'Daily Elo growth forecast & next milestones',
                      trailingText: 'Elo ${stats.effectiveElo}',
                      onTap: () => context.push('/roadmap'),
                    ),
                    LotusListRow(
                      icon: Icons.workspace_premium_outlined,
                      title: isAr ? 'اختبار الترقية والرتبة' : 'Rank Promotion Test',
                      subtitle: isAr
                          ? 'أثبت مستواك لفتح الرتبة التالية'
                          : 'Prove your level to unlock the next rank',
                      onTap: () => context.push('/rank-test'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                LotusElevatedCard(
                  onTap: () =>
                      setState(() => _showDetailedStats = !_showDetailedStats),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 13,
                  ),
                  radius: 16,
                  child: Row(
                    children: [
                      Icon(
                        Icons.analytics_outlined,
                        size: 19,
                        color: _showDetailedStats
                            ? AppColors.emerald
                            : Theme.of(context).hintColor,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isAr
                                  ? 'إحصائيات وشارات تفصيلية (متقدم)'
                                  : 'Detailed Stats & Badges (Advanced)',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              isAr
                                  ? 'خريطة النشاط، تفصيل المهارات، الإنجازات، والنسخ الاحتياطي'
                                  : 'Activity heatmap, skill grid, achievements & backup',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Theme.of(context).hintColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        _showDetailedStats
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 20,
                      ),
                    ],
                  ),
                ),
                if (_showDetailedStats) ...[
                  const SizedBox(height: 16),
                  _SpectralRarityCard(
                    rarity: rarity,
                    forgivingStreak: stats.effectiveForgivingStreak,
                    xp: stats.xp,
                    elo: stats.effectiveElo,
                    isAr: isAr,
                  ),
                  const SizedBox(height: 14),
                  _OnlineAccountAnalyticsCard(isAr: isAr),
                  const SizedBox(height: 14),
                  _LichessTourneyRadarCard(isAr: isAr),
                  const SizedBox(height: 14),
                  _StreakHeatmapCard(
                    weeks: weeks,
                    title: s.streakCalendarTitle,
                    isAr: isAr,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    s.skillBreakdown,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _SkillBreakdownGrid(
                    stats: stats,
                    s: s,
                    isAr: isAr,
                    crossAxisCount: isWide ? 3 : 2,
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.achievementsTitle,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.emerald.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${unlocked.length}/${kChessAchievements.length} ${s.unlockedLabel}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.emerald,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: kChessAchievements.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: isWide ? 3 : 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      mainAxisExtent: 144,
                    ),
                    itemBuilder: (context, index) {
                      final ach = kChessAchievements[index];
                      final isDone = unlockedIds.contains(ach.id);
                      return _AchievementCard(
                        achievement: ach,
                        unlocked: isDone,
                        isAr: isAr,
                        s: s,
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.sync_rounded,
                                color: AppColors.sky,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                s.syncBackupTitle,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          s.syncBackupDesc,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Theme.of(context).hintColor,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () => _exportBackup(context, ref, s),
                              icon: const Icon(
                                Icons.copy_all_rounded,
                                size: 18,
                              ),
                              label: Text(s.exportProgress),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _importBackup(context, ref, s),
                              icon: const Icon(
                                Icons.restore_page_outlined,
                                size: 18,
                              ),
                              label: Text(s.importProgress),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                ],
              ],
            );
          },
        ),
        ),
      ),
    );
  }
}

class _OnlineAccountAnalyticsCard extends ConsumerWidget {
  const _OnlineAccountAnalyticsCard({required this.isAr});

  final bool isAr;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final hasHandle =
        settings.chessComUsername.isNotEmpty || settings.lichessUsername.isNotEmpty;
    if (!hasHandle) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.link_rounded, color: AppColors.emerald),
          title: Text(
            isAr
                ? 'اربط حساب Chess.com أو Lichess لتحليلات Rust العميقة'
                : 'Link Chess.com / Lichess for Deep Rust Analytics',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
          ),
          subtitle: Text(
            isAr
                ? 'أقوى وأضعف افتتاحياتك، الخصوم المتكررون، وأفضل انتصاراتك.'
                : 'Strongest/weakest openings, head-to-head rivals & best wins.',
            style: const TextStyle(fontSize: 12),
          ),
          trailing: FilledButton.tonal(
            onPressed: () => context.push('/onboarding'),
            child: Text(isAr ? 'ربط' : 'Link'),
          ),
        ),
      );
    }

    final snapAsync = ref.watch(onlineProfileAnalyticsProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: snapAsync.when(
          loading: () => Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Text(
                isAr
                    ? 'جارٍ تحليل مباريات حسابك بمحرك Rust...'
                    : 'Analyzing your linked games via Rust...',
              ),
            ],
          ),
          error: (_, _) => Text(
            isAr
                ? 'تعذر جلب بيانات الحساب حالياً (أوفلاين).'
                : 'Linked account analytics unavailable offline.',
            style: TextStyle(color: Theme.of(context).hintColor),
          ),
          data: (snap) {
            if (snap == null) return const SizedBox.shrink();
            final an = snap.analytics;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.public_rounded, color: AppColors.emerald, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${snap.platform == 'lichess' ? 'Lichess' : 'Chess.com'} • ${snap.username}',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                      ),
                    ),
                    if (snap.title != null)
                      Chip(
                        label: Text(snap.title!),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (snap.rapidElo != null)
                      Chip(label: Text('Rapid ${snap.rapidElo}')),
                    if (snap.blitzElo != null)
                      Chip(label: Text('Blitz ${snap.blitzElo}')),
                    if (snap.bulletElo != null)
                      Chip(label: Text('Bullet ${snap.bulletElo}')),
                    if (an != null)
                      Chip(
                        label: Text(
                          '${an.wins}W / ${an.draws}D / ${an.losses}L (${an.winRatePct.round()}%)',
                        ),
                      ),
                  ],
                ),
                if (an != null) ...[
                  const SizedBox(height: 10),
                  if (an.strongestOpening.isNotEmpty)
                    Text(
                      '${isAr ? 'أقوى افتتاح' : 'Strongest Opening'}: ${an.strongestOpening}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.emerald,
                      ),
                    ),
                  if (an.weakestOpening.isNotEmpty)
                    Text(
                      '${isAr ? 'افتتاح يحتاج مراجعة' : 'Needs Work'}: ${an.weakestOpening}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.coral,
                      ),
                    ),
                  if (an.longestWinStreak > 0)
                    Text(
                      '${isAr ? 'أطول سلسلة انتصارات' : 'Best Win Streak'}: ${an.longestWinStreak}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  if (an.bestWins.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      '${isAr ? 'أفضل فوز' : 'Best Win'}: vs ${an.bestWins.first['opponent']} (${an.bestWins.first['opponent_elo']})',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.amber,
                      ),
                    ),
                  ],
                  if (an.rivals.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${isAr ? 'أكثر خصم متكرر' : 'Top Rival'}: ${an.rivals.first['opponent']} (${an.rivals.first['wins']}W-${an.rivals.first['losses']}L)',
                      style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
                    ),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LichessTourneyRadarCard extends ConsumerWidget {
  const _LichessTourneyRadarCard({required this.isAr});

  final bool isAr;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncT = ref.watch(lichessTourneyRadarProvider);
    return asyncT.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (list) {
        if (list.isEmpty) return const SizedBox.shrink();
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.radar_rounded, color: AppColors.amber, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      isAr ? 'رادار بطولات Lichess المباشرة' : 'Lichess Tourney Radar',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...list.take(4).map(
                      (t) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Icon(
                              t.isStarted ? Icons.play_circle_filled_rounded : Icons.schedule_rounded,
                              size: 16,
                              color: t.isStarted ? AppColors.emerald : AppColors.sky,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${t.name} (${t.perfName})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                              ),
                            ),
                            Text(
                              '${t.playersCount} 👤',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Theme.of(context).hintColor,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RankHeroCard extends StatelessWidget {
  const _RankHeroCard({
    required this.rank,
    required this.nextRank,
    required this.xp,
    required this.progress,
    required this.s,
    required this.isAr,
  });

  final ChessRank rank;
  final ChessRank? nextRank;
  final int xp;
  final double progress;
  final AppStrings s;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final remaining = nextRank == null ? 0 : (nextRank!.minXp - xp).clamp(0, 999999);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: isDark
              ? [
                  AppColors.darkSurfaceElevated,
                  AppColors.darkSurface,
                ]
              : [
                  Colors.white,
                  AppColors.lightSurfaceElevated,
                ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: rank.color.withValues(alpha: 0.45),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: rank.color.withValues(alpha: 0.16),
                  border: Border.all(
                    color: rank.color.withValues(alpha: 0.6),
                    width: 1.5,
                  ),
                ),
                child: Icon(rank.icon, size: 30, color: rank.color),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.currentRank,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: theme.hintColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      rank.title(isAr),
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: rank.color,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.star_rounded,
                      size: 16,
                      color: AppColors.amber,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '$xp XP',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.amber,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 9,
              backgroundColor: theme.dividerColor.withValues(alpha: 0.45),
              valueColor: AlwaysStoppedAnimation<Color>(rank.color),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  nextRank == null
                      ? (isAr
                            ? 'بلغت أعلى رتبة في عقل الشطرنج!'
                            : 'Maximum rank achieved!')
                      : '${s.nextRank}: ${nextRank!.title(isAr)}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: theme.hintColor,
                  ),
                ),
              ),
              if (nextRank != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    isAr
                        ? 'متبقي $remaining XP'
                        : '$remaining XP left',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: rank.color,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _DailyStreakStrip extends StatelessWidget {
  const _DailyStreakStrip({
    required this.currentStreak,
    required this.longestStreak,
    required this.activeDays,
    required this.s,
  });

  final int currentStreak;
  final int longestStreak;
  final int activeDays;
  final AppStrings s;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _StreakStatTile(
            icon: Icons.local_fire_department_rounded,
            color: AppColors.amber,
            value: '$currentStreak',
            label: s.dailyStreak,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StreakStatTile(
            icon: Icons.whatshot_rounded,
            color: AppColors.orange,
            value: '$longestStreak',
            label: s.longestStreak,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StreakStatTile(
            icon: Icons.calendar_month_rounded,
            color: AppColors.emerald,
            value: '$activeDays',
            label: s.activeDays,
          ),
        ),
      ],
    );
  }
}

class _StreakStatTile extends StatelessWidget {
  const _StreakStatTile({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: theme.hintColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _StreakHeatmapCard extends StatelessWidget {
  const _StreakHeatmapCard({
    required this.weeks,
    required this.title,
    required this.isAr,
  });

  final List<List<StreakDayCell>> weeks;
  final String title;
  final bool isAr;

  Color _colorForLevel(BuildContext context, int level) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    switch (level) {
      case 0:
        return isDark
            ? AppColors.darkSurfaceElevated
            : AppColors.lightSurfaceElevated;
      case 1:
        return AppColors.emerald.withValues(alpha: 0.28);
      case 2:
        return AppColors.emerald.withValues(alpha: 0.52);
      case 3:
        return AppColors.emerald.withValues(alpha: 0.78);
      case 4:
      default:
        return AppColors.emerald;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 4.0;
              final count = weeks.isEmpty ? 16 : weeks.length;
              final rawSize = (constraints.maxWidth - gap * (count - 1)) / count;
              final cellSize = rawSize.clamp(12.0, 22.0);

              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var w = 0; w < weeks.length; w++) ...[
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var d = 0; d < weeks[w].length; d++) ...[
                            Tooltip(
                              message:
                                  '${weeks[w][d].dateKey}: ${weeks[w][d].count}',
                              child: Container(
                                width: cellSize,
                                height: cellSize,
                                decoration: BoxDecoration(
                                  color: _colorForLevel(
                                    context,
                                    weeks[w][d].level,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: theme.dividerColor
                                        .withValues(alpha: 0.35),
                                    width: 0.6,
                                  ),
                                ),
                              ),
                            ),
                            if (d < weeks[w].length - 1)
                              const SizedBox(height: gap),
                          ],
                        ],
                      ),
                      if (w < weeks.length - 1) const SizedBox(width: gap),
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                isAr ? 'أقل' : 'Less',
                style: TextStyle(fontSize: 11, color: theme.hintColor),
              ),
              const SizedBox(width: 6),
              for (var lvl = 0; lvl <= 4; lvl++) ...[
                Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: _colorForLevel(context, lvl),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 3),
              ],
              const SizedBox(width: 3),
              Text(
                isAr ? 'أكثر' : 'More',
                style: TextStyle(fontSize: 11, color: theme.hintColor),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SkillBreakdownGrid extends StatelessWidget {
  const _SkillBreakdownGrid({
    required this.stats,
    required this.s,
    required this.isAr,
    required this.crossAxisCount,
  });

  final UserStats stats;
  final AppStrings s;
  final bool isAr;
  final int crossAxisCount;

  @override
  Widget build(BuildContext context) {
    final items = <_SkillMetric>[
      _SkillMetric(
        label: s.puzzleRating,
        value: '${stats.puzzleElo}',
        icon: Icons.extension_rounded,
        color: AppColors.emerald,
      ),
      _SkillMetric(
        label: s.puzzleRushBestLabel,
        value: '${stats.puzzleRushBest}',
        icon: Icons.bolt_rounded,
        color: AppColors.amber,
      ),
      _SkillMetric(
        label: isAr ? 'دروس مكتملة' : 'Courses Completed',
        value: '${stats.completedLessonIds.length}',
        icon: Icons.menu_book_rounded,
        color: AppColors.sky,
      ),
      _SkillMetric(
        label: s.endgamesMastered,
        value: '${stats.completedEndgameIds.length}',
        icon: Icons.flag_rounded,
        color: AppColors.teal,
      ),
      _SkillMetric(
        label: isAr ? 'مراجعات الفلاش' : 'Flash Reviews',
        value: '${stats.flashReviewsCompleted}',
        icon: Icons.style_rounded,
        color: AppColors.orange,
      ),
      _SkillMetric(
        label: isAr ? 'مباريات محللة' : 'Games Reviewed',
        value: '${stats.gamesReviewedCount}',
        icon: Icons.analytics_rounded,
        color: const Color(0xFFA855F7),
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        mainAxisExtent: 82,
      ),
      itemBuilder: (context, index) {
        final item = items[index];
        final theme = Theme.of(context);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(item.icon, color: item.color, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.value,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.hintColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SkillMetric {
  const _SkillMetric({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
}

class _AchievementCard extends StatelessWidget {
  const _AchievementCard({
    required this.achievement,
    required this.unlocked,
    required this.isAr,
    required this.s,
  });

  final ChessAchievement achievement;
  final bool unlocked;
  final bool isAr;
  final AppStrings s;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = unlocked ? achievement.color : theme.hintColor;

    return Opacity(
      opacity: unlocked ? 1.0 : 0.62,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: unlocked
                ? achievement.color.withValues(alpha: 0.55)
                : theme.dividerColor,
            width: unlocked ? 1.3 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    achievement.icon,
                    color: accent,
                    size: 19,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: unlocked
                        ? AppColors.emerald.withValues(alpha: 0.14)
                        : theme.dividerColor.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        unlocked
                            ? Icons.check_circle_rounded
                            : Icons.lock_outline_rounded,
                        size: 12,
                        color: unlocked ? AppColors.emerald : theme.hintColor,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        unlocked ? s.unlockedLabel : s.lockedLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: unlocked ? AppColors.emerald : theme.hintColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              achievement.title(isAr),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 3),
            Expanded(
              child: Text(
                achievement.description(isAr),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.2,
                  color: theme.hintColor,
                  height: 1.25,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpectralRarityCard extends StatelessWidget {
  const _SpectralRarityCard({
    required this.rarity,
    required this.forgivingStreak,
    required this.xp,
    required this.elo,
    required this.isAr,
  });

  final PlayerRarityInfo rarity;
  final int forgivingStreak;
  final int xp;
  final int elo;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final isPrismatic = rarity.key == 'prismatic';
    final borderColors = isPrismatic
        ? const [
            AppColors.violet,
            AppColors.sky,
            AppColors.emeraldNeon,
            AppColors.amber,
          ]
        : [rarity.accent, rarity.secondary];

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          colors: borderColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: Theme.of(context).cardTheme.color ?? AppColors.darkSurface,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: rarity.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isAr
                        ? 'بطاقة الندرة: ${rarity.name(true)}'
                        : 'Spectral Rarity: ${rarity.name(false)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15.5,
                      color: rarity.accent,
                    ),
                  ),
                ),
                Chip(
                  label: Text(
                    isAr
                        ? 'سلسلة مرنة: $forgivingStreak'
                        : 'Streak: $forgivingStreak',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              isAr
                  ? 'التقييم التقديري: $elo Elo • $xp XP • التالي: ${rarity.nextTierName(true) ?? "القمة (Prismatic)"}'
                  : 'Effective Elo: $elo • $xp XP • Next: ${rarity.nextTierName(false) ?? "Max Tier (Prismatic)"}',
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).hintColor,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _RarityCriterion(
                    label: isAr ? 'المباريات' : 'Games',
                    cur: rarity.gamesCurrent,
                    goal: rarity.gamesGoal,
                    color: AppColors.sky,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _RarityCriterion(
                    label: isAr ? 'السلسلة' : 'Streak',
                    cur: rarity.streakCurrent,
                    goal: rarity.streakGoal,
                    color: AppColors.amber,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _RarityCriterion(
                    label: isAr ? 'الإتقان' : 'Mastery',
                    cur: rarity.masteryCurrent,
                    goal: rarity.masteryGoal,
                    color: AppColors.emeraldNeon,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RarityCriterion extends StatelessWidget {
  const _RarityCriterion({
    required this.label,
    required this.cur,
    required this.goal,
    required this.color,
  });

  final String label;
  final int cur;
  final int goal;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final pct = goal <= 0 ? 1.0 : (cur / goal).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label $cur/$goal',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 5,
            color: color,
          ),
        ),
      ],
    );
  }
}
