import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/profile/ranks_and_badges.dart';
import '../storage/app_storage.dart';
import 'lotus_celebration.dart';

/// What (if anything) a stats change should celebrate. Pure, so it is unit
/// tested without widgets. Large jumps (cloud sync / backup import) are
/// ignored so restoring progress does not fire a burst of celebrations.
class CelebrationEvent {
  const CelebrationEvent(this.kind, {this.rank, this.count = 0});

  final LotusCelebrationKind kind;
  final ChessRank? rank;
  final int count;

  static const puzzleStreakMilestones = <int>{3, 5, 10, 15, 20, 25, 30, 40, 50};

  static CelebrationEvent? detect(UserStats prev, UserStats next) {
    final xpGain = next.xp - prev.xp;
    if (xpGain > 0 && xpGain <= 600) {
      final beforeEffective = effectiveRankXp(
        xp: prev.xp,
        calibratedElo: prev.placementEstimatedElo,
      );
      final afterEffective = effectiveRankXp(
        xp: next.xp,
        calibratedElo: next.placementEstimatedElo,
      );
      final before = rankForXp(beforeEffective);
      final after = rankForXp(afterEffective);
      if (after.id != before.id) {
        return CelebrationEvent(LotusCelebrationKind.rankUp, rank: after);
      }
    }
    final streakPrev = prev.effectiveForgivingStreak;
    final streakNext = next.effectiveForgivingStreak;
    if (streakNext == streakPrev + 1 && streakNext >= 1) {
      return CelebrationEvent(LotusCelebrationKind.streak, count: streakNext);
    }
    if (next.completedLessonIds.length == prev.completedLessonIds.length + 1) {
      return CelebrationEvent(
        LotusCelebrationKind.lessonDone,
        count: next.completedLessonIds.length,
      );
    }
    if (next.puzzleStreak == prev.puzzleStreak + 1 &&
        puzzleStreakMilestones.contains(next.puzzleStreak)) {
      return CelebrationEvent(
        LotusCelebrationKind.puzzleStreak,
        count: next.puzzleStreak,
      );
    }
    return null;
  }

  String title(bool isAr) => switch (kind) {
        LotusCelebrationKind.rankUp => isAr
            ? 'رتبة جديدة: ${rank?.title(true) ?? ''}'
            : 'Rank up: ${rank?.title(false) ?? ''}',
        LotusCelebrationKind.streak => isAr
            ? (count == 1
                ? 'بدأت سلسلتك اليومية!'
                : 'سلسلة $count ${count <= 10 ? 'أيام' : 'يوماً'} متواصلة!')
            : (count == 1 ? 'Daily streak started!' : '$count-day streak!'),
        LotusCelebrationKind.lessonDone =>
          isAr ? 'أحسنت! أنهيت الدرس' : 'Lesson complete!',
        LotusCelebrationKind.puzzleStreak => isAr
            ? '$count ألغاز صحيحة على التوالي!'
            : '$count puzzles in a row!',
      };

  String subtitle(bool isAr) => switch (kind) {
        LotusCelebrationKind.rankUp =>
          isAr ? 'واصل التدريب لتبلغ الرتبة التالية' : 'Keep training to reach the next rank',
        LotusCelebrationKind.streak =>
          isAr ? 'عُد غداً لتحافظ عليها' : 'Come back tomorrow to keep it alive',
        LotusCelebrationKind.lessonDone => isAr
            ? 'دروس مكتملة: $count'
            : '$count lessons completed',
        LotusCelebrationKind.puzzleStreak =>
          isAr ? 'تركيز رائع — استمر!' : 'Great focus — keep going!',
      };
}

/// Listens to [userStatsProvider] and shows a Lotus-style star-burst toast on
/// rank-up, daily-streak increase, lesson completion and puzzle-streak
/// milestones — wherever in the app the change happened.
class CelebrationWatcher extends ConsumerWidget {
  const CelebrationWatcher({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<UserStats>(userStatsProvider, (prev, next) {
      if (prev == null) return;
      final event = CelebrationEvent.detect(prev, next);
      if (event == null) return;
      final settings = ref.read(settingsProvider);
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        LotusCelebrations.show(
          context,
          kind: event.kind,
          title: event.title(settings.isArabic),
          subtitle: event.subtitle(settings.isArabic),
          reduceEffects: settings.reduceVisualEffects,
          badge: event.rank == null
              ? null
              : RankShieldEmblem(rank: event.rank!, size: 40),
        );
      });
      SchedulerBinding.instance.scheduleFrame();
    });
    return child;
  }
}
