import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/chessmind_api_client.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lotus_components.dart';
import '../boss_battles/boss_catalog.dart';
import '../boss_battles/engine/boss_models.dart';
import 'friend_play_controller.dart';

/// Localised boss name for a stage wire id.
String bossStageName(String stageId, bool isAr) {
  final match = BossStageId.values.where((e) => e.wire == stageId);
  if (match.isEmpty) return stageId;
  return BossCatalog.byId(match.first).name(isAr);
}

/// "2 of 3 stars · best win in 24 moves" (or "no win yet").
String bossRecordText(ApiBossRecord r, bool isAr) {
  if (r.stars <= 0) return isAr ? 'لم يفز بعد' : 'no win yet';
  final stars = isAr ? '${r.stars} من 3 نجوم' : '${r.stars} of 3 stars';
  if (r.bestTurns <= 0) return stars;
  return isAr
      ? '$stars · أسرع فوز في ${r.bestTurns} نقلة'
      : '$stars · fastest win in ${r.bestTurns} moves';
}

/// Who has the better record, in plain words.
String bossLeaderText(ApiBossChallenge c, bool isAr) => switch (c.leader) {
      'me' => isAr ? 'نتيجتك أفضل' : 'Your result is better',
      'friend' => isAr ? 'نتيجة ${c.friendName} أفضل' : '${c.friendName} has the better result',
      'tied' => isAr ? 'النتيجتان متساويتان' : 'Level results',
      _ => isAr ? 'لم يفز أحدكما بهذا البوس بعد' : 'Neither of you has beaten this boss yet',
    };

/// Rivalry sheet section: "beat my result" boss challenges with one friend.
class BossChallengeSection extends ConsumerStatefulWidget {
  const BossChallengeSection({
    super.key,
    required this.friendUserId,
    required this.friendName,
  });

  final String friendUserId;
  final String friendName;

  @override
  ConsumerState<BossChallengeSection> createState() =>
      _BossChallengeSectionState();
}

class _BossChallengeSectionState extends ConsumerState<BossChallengeSection> {
  List<ApiBossChallenge>? _items;
  bool _loading = true;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await ref
        .read(friendPlayProvider.notifier)
        .loadBossChallenges(widget.friendUserId);
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _pickStage(bool isAr) async {
    final stats = ref.read(userStatsProvider);
    final stageId = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isAr
                      ? 'اختر البوس الذي تتحدّى فيه ${widget.friendName}'
                      : 'Pick the boss to challenge ${widget.friendName} on',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const SizedBox(height: 6),
                for (final id in kFriendBossStageIds)
                  ListTile(
                    key: ValueKey('boss_pick_$id'),
                    contentPadding: EdgeInsets.zero,
                    enabled: stats.isBossStageUnlocked(id),
                    title: Text(bossStageName(id, isAr)),
                    subtitle: Text(
                      stats.isBossStageUnlocked(id)
                          ? '${isAr ? 'نتيجتك' : 'You'}: ${bossRecordText(localBossRecord(stats, id), isAr)}'
                          : (isAr ? 'مقفلة عندك بعد' : 'Still locked for you'),
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                    onTap: () => Navigator.of(ctx).pop(id),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (stageId == null || !mounted) return;
    setState(() => _loading = true);
    final err = await ref
        .read(friendPlayProvider.notifier)
        .challengeBoss(widget.friendUserId, stageId);
    if (!mounted) return;
    _message = err ??
        (isAr
            ? 'أُرسل التحدي إلى ${widget.friendName}.'
            : 'Challenge sent to ${widget.friendName}.');
    await _load();
  }

  void _play(String stageId) {
    final router = GoRouter.of(context);
    Navigator.of(context).maybePop();
    router.push(bossStageLink(stageId));
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(settingsProvider.select((s) => s.isArabic));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final items = _items;

    Widget link(String text, VoidCallback onTap, {Key? key}) => InkWell(
          key: key,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Text(
              text,
              style: const TextStyle(
                color: AppColors.lotusOrange,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        );

    return Column(
      key: const ValueKey('boss_challenge_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LotusSectionHeader(
          title: isAr ? 'تحدّي نفس البوس' : 'Same-boss challenge',
          trailing: items == null
              ? null
              : link(
                  isAr ? 'تحدَّ في بوس' : 'Challenge on a boss',
                  () => _pickStage(isAr),
                  key: const ValueKey('boss_challenge_new'),
                ),
        ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (items == null)
          Text(
            isAr ? 'تعذّر تحميل التحديات الآن.' : 'Could not load challenges right now.',
            style: TextStyle(color: muted, fontSize: 12.5),
          )
        else if (items.isEmpty)
          Text(
            isAr
                ? 'اختر بوساً ليحاول ${widget.friendName} هزيمته، وتُقارَن أفضل نتيجة لكل منكما هنا.'
                : 'Pick a boss for ${widget.friendName} to beat; your best results are compared here.',
            style: TextStyle(color: muted, fontSize: 12.5),
          )
        else
          for (final c in items)
            Padding(
              key: ValueKey('boss_challenge_${c.challengeId}'),
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bossStageName(c.stageId, isAr),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${isAr ? 'أنت' : 'You'}: ${bossRecordText(c.me, isAr)}',
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                        Text(
                          '${c.friendName}: ${bossRecordText(c.friend, isAr)}',
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                        Text(
                          c.isReceived && c.me.stars == 0
                              ? (isAr
                                  ? '${c.friendName} يتحدّاك في هذا البوس'
                                  : '${c.friendName} challenged you on this boss')
                              : bossLeaderText(c, isAr),
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  link(
                    isAr ? 'العب' : 'Play',
                    () => _play(c.stageId),
                    key: ValueKey('boss_challenge_play_${c.stageId}'),
                  ),
                ],
              ),
            ),
        if (_message != null)
          Text(_message!, style: TextStyle(fontSize: 12, color: muted)),
      ],
    );
  }
}
