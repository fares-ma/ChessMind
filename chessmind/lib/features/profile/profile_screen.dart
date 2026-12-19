import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/coach/impulse_detector_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lotus_components.dart';
import '../../core/widgets/responsive_layout.dart';
import '../account/connect_accounts_sheet.dart';
import '../review/online_analytics_service.dart';
import 'player_card_view.dart';
import 'player_rarity.dart';
import 'ranks_and_badges.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key, this.embedded = false});

  /// When true, renders the scrollable body without wrapping in a nested
  /// [Scaffold]/[AppBar] (used inside the unified 2-tab [AccountHubScreen]).
  final bool embedded;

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

    final rankXp = effectiveRankXp(
      xp: stats.xp,
      calibratedElo: stats.placementEstimatedElo,
    );
    final currentRank = rankForXp(rankXp);
    final nextRank = nextRankForXp(rankXp);
    final progress = progressToNextRank(rankXp);
    final effectiveDisplayName = settings.displayName.trim().isNotEmpty
        ? settings.displayName.trim()
        : (settings.lichessUsername.isNotEmpty
            ? settings.lichessUsername
            : settings.chessComUsername);
    final rarity = stats.playerRarity;
    final unlocked = unlockedAchievements(stats);
    final unlockedIds = unlocked.map((a) => a.id).toSet();
    final weeks = StreakCalendarHelper.buildWeeks(
      stats.dailyActivity,
      weeks: 16,
    );

    final body = ResponsiveContentBox(
      maxWidth: 1080,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isWide = width >= 620;

          return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                Semantics(
                  button: true,
                  hint: isAr ? 'افتح بطاقة اللاعب' : 'Open Player Card',
                  child: GestureDetector(
                  onTap: () => PlayerCardScreen.open(context),
                  child: LotusPressScale(
                  pressedScale: 0.985,
                  child: _RankHeroCard(
                    rank: currentRank,
                    nextRank: nextRank,
                    xp: rankXp,
                    progress: progress,
                    displayName: effectiveDisplayName,
                    effectiveElo: stats.effectiveElo,
                    s: s,
                    isAr: isAr,
                  ),
                  ),
                  ),
                ),
                const SizedBox(height: 12),
                _RankLadderStrip(
                  currentRank: currentRank,
                  currentXp: rankXp,
                  isAr: isAr,
                ),
                const SizedBox(height: 14),
                _DailyStreakStrip(
                  currentStreak: stats.effectiveForgivingStreak,
                  longestStreak: stats.longestDailyStreak,
                  activeDays: stats.activeDaysCount,
                  s: s,
                ),
                Builder(
                  builder: (ctx) {
                    final impulseState = ref.watch(impulseSessionProvider);
                    if (impulseState.samples < 3 ||
                        impulseState.totalErrors <= 0) {
                      return const SizedBox.shrink();
                    }
                    final insight = impulseState.toInsight();
                    final isDark = Theme.of(ctx).brightness == Brightness.dark;
                    final bg = isDark
                        ? AppColors.darkSurfaceElevated
                        : AppColors.lightSurfaceElevated;
                    final border =
                        isDark ? AppColors.darkBorder : AppColors.lightBorder;
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Container(
                        key: const ValueKey('impulse_insight_strip'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: border, width: 1.0),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.speed_rounded,
                              size: 16,
                              color: insight.kind == ErrorCauseKind.impulse
                                  ? AppColors.amber
                                  : Theme.of(ctx).colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                insight.summary(isAr),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(ctx)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                if (stats.canRecoverYesterdayStreak) ...[
                  const SizedBox(height: 10),
                  LotusElevatedCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    radius: 14,
                    child: Row(
                      children: [
                        Icon(
                          Icons.restore_rounded,
                          color: Theme.of(context).colorScheme.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isAr
                                ? 'فاتك تدريب أمس — استرجع سلسلتك مجاناً اليوم'
                                : 'Missed yesterday — recover your streak once today',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: () {
                            final ok = ref
                                .read(userStatsProvider.notifier)
                                .recoverYesterdayStreak();
                            if (!ok) return;
                            ref.read(soundServiceProvider).play(
                                  ChessSoundType.streak,
                                  soundEnabled: settings.soundEnabled,
                                  hapticsEnabled: settings.hapticsEnabled,
                                );
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isAr
                                      ? 'تم استرجاع سلسلة أمس بنجاح!'
                                      : 'Yesterday\'s streak recovered!',
                                ),
                              ),
                            );
                          },
                          child: Text(isAr ? 'استرجاع' : 'Recover'),
                        ),
                      ],
                    ),
                  ),
                ],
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
                    LotusListRow(
                      icon: Icons.shield_outlined,
                      title: isAr
                          ? 'نجوم الزعماء: ${stats.totalBossStars}/15'
                          : 'Boss Stars: ${stats.totalBossStars}/15',
                      subtitle: isAr
                          ? 'اهزم الزعماء لتجمع النجوم'
                          : 'Beat the bosses to collect stars',
                      onTap: () => context.push('/boss-battles'),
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
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).hintColor,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isAr
                                  ? 'إحصائيات تفصيلية'
                                  : 'Detailed stats',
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
                      Text(
                        '${unlocked.length}/${kChessAchievements.length} ${s.unlockedLabel}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).hintColor,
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
    );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
        leading: const LotusBackOrHomeButton(),
        title: Text(
          s.profileTitle,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: isAr ? 'مشاركة بطاقة اللاعب' : 'Share Player Card',
            onPressed: () => PlayerCardScreen.open(context),
            icon: const Icon(Icons.ios_share_rounded),
          ),
        ],
      ),
      body: SafeArea(child: body),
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
                ? 'اربط حساب Chess.com أو Lichess لتحليل مبارياتك'
                : 'Link Chess.com or Lichess to analyze your games',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
          ),
          subtitle: Text(
            isAr
                ? 'أقوى وأضعف افتتاحياتك، الخصوم المتكررون، وأفضل انتصاراتك.'
                : 'Strongest/weakest openings, head-to-head rivals & best wins.',
            style: const TextStyle(fontSize: 12),
          ),
          trailing: FilledButton.tonal(
            onPressed: () => ConnectAccountsSheet.show(context),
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
              Expanded(
                child: Text(
                  isAr
                      ? 'جارٍ تحليل مباريات حسابك...'
                      : 'Analyzing your linked games...',
                ),
              ),
            ],
          ),
          error: (_, _) => LotusStateView.error(
            icon: Icons.cloud_off_rounded,
            title: isAr
                ? 'تعذر جلب بيانات الحساب حالياً'
                : 'Linked account analytics unavailable',
            message: isAr
                ? 'تحقق من الاتصال ثم أعد المحاولة.'
                : 'Check your connection and try again.',
            actionLabel: isAr ? 'إعادة المحاولة' : 'Retry',
            onAction: () => ref.invalidate(onlineProfileAnalyticsProvider),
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
                      Chip(label: Text('${isAr ? 'سريع' : 'Rapid'} ${snap.rapidElo}')),
                    if (snap.blitzElo != null)
                      Chip(label: Text('${isAr ? 'خاطف' : 'Blitz'} ${snap.blitzElo}')),
                    if (snap.bulletElo != null)
                      Chip(label: Text('${isAr ? 'رصاصي' : 'Bullet'} ${snap.bulletElo}')),
                    if (an != null)
                      Chip(
                        label: Text(
                          isAr
                              ? '${an.wins} فوز / ${an.draws} تعادل / ${an.losses} خسارة (${an.winRatePct.round()}%)'
                              : '${an.wins}W / ${an.draws}D / ${an.losses}L (${an.winRatePct.round()}%)',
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
                      '${isAr ? 'أفضل فوز: ضد' : 'Best Win: vs'} ${an.bestWins.first['opponent']} (${an.bestWins.first['opponent_elo']})',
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
                      isAr
                          ? 'أكثر خصم متكرر: ${an.rivals.first['opponent']} (${an.rivals.first['wins']} فوز - ${an.rivals.first['losses']} خسارة)'
                          : 'Top Rival: ${an.rivals.first['opponent']} (${an.rivals.first['wins']}W-${an.rivals.first['losses']}L)',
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
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${t.playersCount}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Theme.of(context).hintColor,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Icon(
                                  Icons.people_outline_rounded,
                                  size: 13,
                                  color: Theme.of(context).hintColor,
                                ),
                              ],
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
    required this.displayName,
    required this.effectiveElo,
    required this.s,
    required this.isAr,
  });

  final ChessRank rank;
  final ChessRank? nextRank;
  final int xp;
  final double progress;
  final String displayName;
  final int effectiveElo;
  final AppStrings s;
  final bool isAr;

  /// Lotus profile header: big rank emblem, rank name, one muted line and a
  /// thin accent progress bar. No pills, no multi-hue badges.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final remaining =
        nextRank == null ? 0 : (nextRank!.minXp - xp).clamp(0, 999999);
    final playerLabel = displayName.trim().isNotEmpty
        ? displayName.trim()
        : (isAr ? 'لاعب ChessMind' : 'ChessMind Player');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          RankShieldEmblem(rank: rank, size: 84, active: true),
          const SizedBox(height: 12),
          Text(
            rank.title(isAr),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            // RLM / LRM keep "name · Elo 1234" in order inside RTL text.
            isAr
                ? '$playerLabel\u200F  ·  \u200EElo $effectiveElo\u200E'
                : '$playerLabel  ·  Elo $effectiveElo',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: muted),
          ),
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 6,
                    backgroundColor: isDark
                        ? AppColors.darkSurfaceElevated
                        : AppColors.lightSurfaceElevated,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      theme.colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  nextRank == null
                      ? (isAr
                          ? 'بلغت أعلى رتبة في ChessMind'
                          : 'Highest rank reached')
                      : (isAr
                          ? '${s.nextRank}: ${nextRank!.title(isAr)} · متبقي \u200E$remaining XP\u200E'
                          : '${s.nextRank}: ${nextRank!.title(isAr)} · $remaining XP left'),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RankLadderStrip extends StatelessWidget {
  const _RankLadderStrip({
    required this.currentRank,
    required this.currentXp,
    required this.isAr,
  });

  final ChessRank currentRank;
  final int currentXp;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.65)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    isAr ? 'الرتب' : 'Ranks',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${kChessRanks.indexOf(currentRank) + 1}/${kChessRanks.length}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: theme.hintColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: (94.0 * MediaQuery.textScalerOf(context).scale(1.0))
                .clamp(94.0, 148.0),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kChessRanks.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final item = kChessRanks[index];
                final isCurrent = item.id == currentRank.id;
                final isUnlocked = currentXp >= item.minXp;
                return Container(
                  width: 80,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isCurrent
                          ? theme.colorScheme.primary
                          : theme.dividerColor.withValues(alpha: 0.45),
                      width: isCurrent ? 1.5 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      RankShieldEmblem(
                        rank: item,
                        size: 36,
                        active: isUnlocked,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        item.title(isAr),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight:
                              isCurrent ? FontWeight.w800 : FontWeight.w600,
                          color: isUnlocked
                              ? theme.colorScheme.onSurface
                              : theme.hintColor,
                        ),
                      ),
                      Text(
                        '${item.minXp}',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: theme.hintColor,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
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
          Icon(icon, color: Theme.of(context).colorScheme.primary, size: 22),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final items = <_SkillMetric>[
      _SkillMetric(
        label: s.puzzleRating,
        value: '${stats.puzzleElo}',
        icon: Icons.extension_rounded,
        color: AppColors.emeraldText(isDark),
      ),
      _SkillMetric(
        label: s.puzzleRushBestLabel,
        value: '${stats.puzzleRushBest}',
        icon: Icons.bolt_rounded,
        color: AppColors.amberText(isDark),
      ),
      _SkillMetric(
        label: isAr ? 'دروس مكتملة' : 'Lessons Completed',
        value: '${stats.completedLessonIds.length}',
        icon: Icons.menu_book_rounded,
        color: AppColors.skyText(isDark),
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
        color: Theme.of(context).colorScheme.primary,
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
        mainAxisExtent: (82.0 * MediaQuery.textScalerOf(context).scale(1.0))
            .clamp(82.0, 128.0),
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

    return Semantics(
      container: true,
      label:
          '${achievement.title(isAr)}، ${unlocked ? s.unlockedLabel : s.lockedLabel}',
      child: Opacity(
      opacity: unlocked ? 1.0 : 0.72,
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
                AchievementBadgeArt(
                  achievement: achievement,
                  unlocked: unlocked,
                  size: 40,
                ),
                const SizedBox(width: 6),
                const Spacer(),
                Flexible(
                  flex: 6,
                  child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Container(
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
                        color: unlocked
                            ? AppColors.emeraldText(
                                Theme.of(context).brightness == Brightness.dark,
                              )
                            : theme.hintColor,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        unlocked ? s.unlockedLabel : s.lockedLabel,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: unlocked
                              ? AppColors.emeraldText(
                                  Theme.of(context).brightness ==
                                      Brightness.dark,
                                )
                              : theme.hintColor,
                        ),
                      ),
                    ],
                  ),
                ),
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
                  fontSize: 11.5,
                  color: theme.hintColor,
                  height: 1.25,
                ),
              ),
            ),
          ],
        ),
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
    return LotusElevatedCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isAr
                        ? 'بطاقة الندرة: ${rarity.name(true)}'
                        : 'Rarity: ${rarity.name(false)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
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
                  ? 'التقييم التقديري: $elo Elo • $xp XP • التالي: ${rarity.nextTierName(true) ?? "القمة (الماسي)"}'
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
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _RarityCriterion(
                    label: isAr ? 'السلسلة' : 'Streak',
                    cur: rarity.streakCurrent,
                    goal: rarity.streakGoal,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _RarityCriterion(
                    label: isAr ? 'الإتقان' : 'Mastery',
                    cur: rarity.masteryCurrent,
                    goal: rarity.masteryGoal,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
          ],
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
