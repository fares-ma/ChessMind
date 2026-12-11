import 'package:flutter/material.dart';

import '../../core/network/chessmind_api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lotus_components.dart';

/// Friends Rivalry: head-to-head record, streak, last games and this week's
/// friendly challenge between the viewer and one friend.
///
/// Pure presentation — the caller fetches [ApiRivalry] (see
/// `SocialController.loadRivalry`) so the widget stays easy to test.
class RivalryView extends StatelessWidget {
  const RivalryView({
    super.key,
    required this.rivalry,
    required this.isArabic,
    this.onChallenge,
    this.bossSection,
  });

  final ApiRivalry rivalry;
  final bool isArabic;
  final VoidCallback? onChallenge;

  /// "Same boss" challenges with this friend (see `BossChallengeSection`).
  final Widget? bossSection;

  static String metricLabel(String key, bool isAr) => switch (key) {
        'puzzles_solved' => isAr ? 'ألغاز محلولة' : 'Puzzles solved',
        'daily_puzzles' => isAr ? 'لغز اليوم' : 'Daily puzzles',
        'h2h_wins' => isAr ? 'انتصارات بينكما' : 'Head-to-head wins',
        'xp_gained' => isAr ? 'نقاط XP المكتسبة' : 'XP gained',
        _ => key,
      };

  static String leaderText(ApiRivalry r, bool isAr) => switch (r.leader) {
        'me' => isAr ? 'أنت متصدّر المنافسة!' : 'You lead the rivalry!',
        'friend' => isAr
            ? '${r.friendName} يتصدّر المنافسة'
            : '${r.friendName} leads the rivalry',
        _ => r.games == 0
            ? (isAr ? 'لم تلعبا بعد — ابدأ التحدي!' : 'No games yet — start the rivalry!')
            : (isAr ? 'المنافسة متعادلة' : 'The rivalry is level'),
      };

  static String? streakText(ApiRivalry r, bool isAr) {
    if (r.streakHolder == null || r.streakCount < 2) return null;
    if (r.streakHolder == 'me') {
      return isAr
          ? 'سلسلة انتصاراتك: ${r.streakCount} متتالية'
          : 'Your win streak: ${r.streakCount} in a row';
    }
    return isAr
        ? '${r.friendName} فاز ${r.streakCount} مرات متتالية'
        : '${r.friendName} has won ${r.streakCount} in a row';
  }

  static String weeklyLeaderText(ApiRivalry r, bool isAr) => switch (r.weeklyLeader) {
        'me' => isAr ? 'أنت تفوز بتحدي هذا الأسبوع' : 'You are winning this week',
        'friend' => isAr
            ? '${r.friendName} يفوز بتحدي هذا الأسبوع'
            : '${r.friendName} is winning this week',
        _ => isAr ? 'تحدي الأسبوع متعادل' : 'This week is tied',
      };

  static String _outcomeLabel(String outcome, bool isAr) => switch (outcome) {
        'win' => isAr ? 'فوز' : 'Win',
        'loss' => isAr ? 'خسارة' : 'Loss',
        _ => isAr ? 'تعادل' : 'Draw',
      };

  static Color _outcomeColor(String outcome) => switch (outcome) {
        'win' => AppColors.emerald,
        'loss' => AppColors.sectionOpenings,
        _ => AppColors.iosBlue,
      };

  static String _daysLeft(String endsAtIso, bool isAr) {
    final end = DateTime.tryParse(endsAtIso);
    if (end == null) return '';
    final left = end.difference(DateTime.now().toUtc());
    final days = left.inHours <= 0 ? 0 : (left.inHours / 24).ceil();
    return isAr ? 'يتبقى $days يوم' : '$days day${days == 1 ? '' : 's'} left';
  }

  @override
  Widget build(BuildContext context) {
    final r = rivalry;
    final isAr = isArabic;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final streak = streakText(r, isAr);

    Widget scoreCell(String label, int value, Color color) => Expanded(
          child: Column(
            children: [
              Text(
                '$value',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: color),
              ),
              Text(label, style: TextStyle(fontSize: 12, color: muted)),
            ],
          ),
        );

    return Column(
      key: const ValueKey('rivalry_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isAr ? 'أنت' : 'You',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
            const Icon(Icons.bolt_rounded, color: AppColors.lotusOrange),
            Expanded(
              child: Text(
                r.friendName,
                textAlign: TextAlign.end,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LotusElevatedCard(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          child: Column(
            children: [
              Row(
                children: [
                  scoreCell(isAr ? 'فوز' : 'Wins', r.wins, AppColors.emerald),
                  scoreCell(isAr ? 'تعادل' : 'Draws', r.draws, AppColors.iosBlue),
                  scoreCell(isAr ? 'خسارة' : 'Losses', r.losses, AppColors.sectionOpenings),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                leaderText(r, isAr),
                key: const ValueKey('rivalry_leader'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (streak != null) ...[
                const SizedBox(height: 4),
                Text(
                  streak,
                  style: const TextStyle(color: AppColors.lotusOrange, fontWeight: FontWeight.w700),
                ),
              ],
              const SizedBox(height: 4),
              Text(
                isAr
                    ? '${r.games} مباراة • تقييمك ${r.myElo} مقابل ${r.friendElo}'
                    : '${r.games} games • Elo ${r.myElo} vs ${r.friendElo}',
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        LotusSectionHeader(
          title: isAr ? 'تحدي الأسبوع الودّي' : 'Weekly Friendly Challenge',
          trailing: Text(
            _daysLeft(r.weekEndsAt, isAr),
            style: TextStyle(fontSize: 12, color: muted),
          ),
        ),
        LotusElevatedCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${weeklyLeaderText(r, isAr)} (${r.weeklyMyPoints}–${r.weeklyFriendPoints})',
                key: const ValueKey('rivalry_weekly_leader'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              for (final m in r.weeklyMetrics) ...[
                Row(
                  children: [
                    Expanded(child: Text(metricLabel(m.key, isAr))),
                    Text(
                      '${m.me}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: m.leader == 'me' ? AppColors.emerald : null,
                      ),
                    ),
                    Text('  :  ', style: TextStyle(color: muted)),
                    Text(
                      '${m.friend}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: m.leader == 'friend' ? AppColors.sectionOpenings : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    minHeight: 5,
                    value: (m.me + m.friend) == 0 ? 0.5 : m.me / (m.me + m.friend),
                    color: AppColors.emerald,
                    backgroundColor: AppColors.sectionOpenings.withValues(alpha: 0.55),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text(
                isAr
                    ? 'يُحتسب التقدّم من المزامنة ويبدأ أسبوع جديد كل اثنين (UTC).'
                    : 'Progress counts from synced data; a new week starts every Monday (UTC).',
                style: TextStyle(fontSize: 11.5, color: muted),
              ),
            ],
          ),
        ),
        if (bossSection != null) ...[
          const SizedBox(height: 16),
          bossSection!,
        ],
        const SizedBox(height: 16),
        LotusSectionHeader(title: isAr ? 'آخر المباريات' : 'Last Games'),
        if (r.lastGames.isEmpty)
          Text(
            isAr ? 'لا توجد مباريات بينكما بعد.' : 'No games between you yet.',
            style: TextStyle(color: muted),
          )
        else
          for (final g in r.lastGames)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Container(
                    width: 54,
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    decoration: BoxDecoration(
                      color: _outcomeColor(g.outcome).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _outcomeLabel(g.outcome, isAr),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: _outcomeColor(g.outcome),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${g.mySide == 'white' ? (isAr ? 'بالأبيض' : 'as White') : (isAr ? 'بالأسود' : 'as Black')}'
                      // LTR isolate keeps "5+0" from being mirrored inside Arabic text.
                      ' • \u2066${(g.timeControlMs / 60000).round()}+${(g.incrementMs / 1000).round()}\u2069'
                      ' • ${(g.plies / 2).ceil()} ${isAr ? 'نقلة' : 'moves'}',
                      style: TextStyle(fontSize: 12.5, color: muted),
                    ),
                  ),
                  Text(
                    g.playedAt.length >= 10 ? g.playedAt.substring(0, 10) : g.playedAt,
                    style: TextStyle(fontSize: 11.5, color: muted),
                  ),
                ],
              ),
            ),
        if (onChallenge != null) ...[
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: onChallenge,
            icon: const Icon(Icons.sports_esports_rounded),
            label: Text(isAr ? 'تحدَّ ${r.friendName} الآن' : 'Challenge ${r.friendName} now'),
          ),
        ],
      ],
    );
  }
}
