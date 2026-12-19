import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/endgames/endgame_mastery.dart';
import '../../features/profile/player_rarity.dart';
import '../../features/profile/ranks_and_badges.dart';
import '../../features/train/mistake_flashcards_service.dart';
import '../../features/train/placement_and_roadmap.dart';
import '../audio/chess_sound_service.dart';
import '../network/chessmind_api_client.dart';
import '../services/app_icon_service.dart';
import '../services/external_ai_coach_service.dart';
import '../theme/app_theme.dart';
import 'secure_secrets_store.dart';

part 'app_storage_models.dart';
part 'app_storage_settings.dart';

class UserStatsNotifier extends Notifier<UserStats> {
  static const _kElo = 'stats_puzzle_elo';
  static const _kStreak = 'stats_puzzle_streak';
  static const _kBestStreak = 'stats_best_streak';
  static const _kSolved = 'stats_puzzles_solved';
  static const _kPuzzleSrs = 'stats_puzzle_srs_v1';
  static const _kEndgames = 'stats_endgames_done';
  static const _kEndgameMastery = 'user_endgame_mastery_v1';
  static const _kPriorityEndgameDrills = 'stats_priority_endgame_drills_v1';
  static const _kGames = 'stats_saved_games';
  static const kGamesMetaIndex = 'user_games_meta_v2';
  static const _kGamesMetaIndex = kGamesMetaIndex;
  static const kGamePgnKeyPrefix = 'user_game_pgn_';
  static String gamePgnKey(String id) => '$kGamePgnKeyPrefix$id';
  static const _kXp = 'stats_xp';
  static const _kDailyActivity = 'stats_daily_activity';
  static const _kLessonsDone = 'stats_lessons_done';
  static const _kCheckpointsDone = 'stats_checkpoints_done';
  static const _kPuzzleRushBest = 'stats_puzzle_rush_best';
  static const _kGamesReviewed = 'stats_games_reviewed';
  static const _kFlashReviews = 'stats_flash_reviews';
  static const _kRepertoireCount = 'stats_repertoire_count';
  static const _kStreakScore = 'stats_streak_score';
  static const _kLastTrainedDate = 'stats_last_trained_date';
  static const _kLastStreakRecovery = 'stats_last_streak_recovery';
  static const _kTrainedDates = 'stats_trained_dates';
  static const _kMistakeCards = 'stats_mistake_cards';
  static const _kPlacementDone = 'stats_placement_done';
  static const _kPlacementScore = 'stats_placement_score';
  static const _kPlacementElo = 'stats_placement_elo';
  static const _kBestVision = 'stats_best_vision_score';
  static const _kPassedRankTests = 'stats_passed_rank_tests';
  static const _kSyncDirty = 'sync_pending_dirty';
  static const _kLastSyncIso = 'sync_last_iso';
  static const _kSyncDeviceId = 'sync_device_id';
  static const _kPeerSyncSnapshot = 'sync_peer_snapshot_json';
  static const _kPuzzleEloUpdatedAt = 'stats_puzzle_elo_updated_at';
  static const _kPlacementCompletedAt = 'stats_placement_completed_at';
  static const _kCourseProgressUpdatedAt = 'stats_course_progress_updated_at';
  static const _kRankUpdatedAt = 'stats_rank_updated_at';
  static const _kRarityUpdatedAt = 'stats_rarity_updated_at';
  static const _kTrainingPlanUpdatedAt = 'stats_training_plan_updated_at';
  static const _kLineNotes = 'openings_line_notes_json';
  static const _kDeletedGameTombstones = 'stats_deleted_game_tombstones_json';
  static const _kBossProgress = 'stats_boss_progress_json';
  static const _kBossDailyReplayDate = 'stats_boss_replay_date';
  static const _kBossDailyReplayCount = 'stats_boss_replay_count';
  static const _kDailyPuzzlesDate = 'stats_daily_puzzles_date';
  static const _kDailyPuzzlesCount = 'stats_daily_puzzles_count';
  static const int _tombstoneRetentionDays = 90;

  Future<ChessMindApiResult<ApiSyncResponse>>? _syncInFlight;

  static String normalizeUtcIso(String? raw, {String? fallback}) {
    final fb = fallback ?? SettingsNotifier.epochFallbackIso;
    if (raw == null || raw.trim().isEmpty) return fb;
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) return fb;
    return parsed.toUtc().toIso8601String();
  }

  static String normalizeGameModeWire(String rawMode) {
    final lower = rawMode.trim().toLowerCase();
    if (lower == 'chess.com' || lower == 'chesscom') return 'chesscom';
    if (const {'local', 'ai', 'lichess', 'online_mp'}.contains(lower)) {
      return lower;
    }
    return 'ai';
  }

  @override
  UserStats build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final games = <SavedGame>[];
    final rawMeta = prefs.getString(_kGamesMetaIndex);
    if (rawMeta != null && rawMeta.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMeta);
        if (decoded is List) {
          for (var i = 0; i < decoded.length; i++) {
            final item = decoded[i];
            if (item is Map<String, dynamic>) {
              final id = item['id'] as String? ?? '';
              games.add(
                SavedGame.fromMetaJson(
                  item,
                  pgnResolver: id.isEmpty
                      ? null
                      : () => prefs.getString(gamePgnKey(id)) ?? '',
                ),
              );
            }
          }
        }
      } catch (_) {}
    } else {
      final rawGames = prefs.getStringList(_kGames) ?? const <String>[];
      if (rawGames.isNotEmpty) {
        final metaList = <Map<String, dynamic>>[];
        for (final raw in rawGames) {
          try {
            final parsed = SavedGame.fromJson(
              jsonDecode(raw) as Map<String, dynamic>,
            );
            final meta = parsed.toMetaJson();
            metaList.add(meta);
            if (parsed.id.isNotEmpty) {
              prefs.setString(gamePgnKey(parsed.id), parsed.pgn);
            }
            games.add(
              SavedGame.fromJson(
                meta,
                pgnResolver: parsed.id.isEmpty
                    ? null
                    : () => prefs.getString(gamePgnKey(parsed.id)) ?? '',
              ),
            );
          } catch (_) {}
        }
        // One-time migration from legacy `_kGames` into lazy v2 storage.
        prefs.setString(_kGamesMetaIndex, jsonEncode(metaList));
        prefs.remove(_kGames);
      }
    }

    final activity = <String, int>{};
    final rawAct = prefs.getString(_kDailyActivity);
    if (rawAct != null && rawAct.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawAct) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final v = entry.value;
          if (v is int) activity[entry.key] = v;
        }
      } catch (_) {}
    }

    final mistakeCards = <String, PersonalMistakeCard>{};
    final rawCards = prefs.getString(_kMistakeCards);
    if (rawCards != null && rawCards.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCards) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is Map<String, dynamic>) {
            final card = PersonalMistakeCard.fromJson(
              entry.value as Map<String, dynamic>,
            );
            mistakeCards[card.canonicalKey] = card;
          }
        }
      } catch (_) {}
    }

    final bossProgress = <String, BossStageProgress>{};
    final rawBoss = prefs.getString(_kBossProgress);
    if (rawBoss != null && rawBoss.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawBoss) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is Map<String, dynamic>) {
            bossProgress[entry.key] = BossStageProgress.fromJson(
              entry.value as Map<String, dynamic>,
            );
          }
        }
      } catch (_) {}
    }
    bossProgress.putIfAbsent(
      'hex_king',
      () => const BossStageProgress(unlocked: true),
    );

    final puzzleSrs = <String, PuzzleSrsEntry>{};
    final rawSrs = prefs.getString(_kPuzzleSrs);
    if (rawSrs != null && rawSrs.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSrs) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is Map<String, dynamic>) {
            final parsed = PuzzleSrsEntry.fromJson(
              entry.value as Map<String, dynamic>,
            );
            if (parsed.puzzleId.isNotEmpty) {
              puzzleSrs[parsed.puzzleId] = parsed;
            }
          }
        }
      } catch (_) {}
    }

    final endgameMastery = <String, EndgameMasteryRecord>{};
    final rawEndgameMastery = prefs.getString(_kEndgameMastery);
    if (rawEndgameMastery != null && rawEndgameMastery.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawEndgameMastery) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is Map<String, dynamic>) {
            final rec = EndgameMasteryRecord.fromJson(
              entry.value as Map<String, dynamic>,
            );
            if (rec.id.isNotEmpty) {
              endgameMastery[rec.id] = rec;
            }
          }
        }
      } catch (_) {}
    }

    return UserStats(
      puzzleElo: prefs.getInt(_kElo) ?? 200,
      puzzleStreak: prefs.getInt(_kStreak) ?? 0,
      bestStreak: prefs.getInt(_kBestStreak) ?? 0,
      puzzlesSolvedIds: (prefs.getStringList(_kSolved) ?? const []).toSet(),
      puzzleSrs: puzzleSrs,
      completedEndgameIds:
          (prefs.getStringList(_kEndgames) ?? const []).toSet(),
      endgameMastery: endgameMastery,
      priorityEndgameDrillIds:
          prefs.getStringList(_kPriorityEndgameDrills) ?? const [],
      savedGames: games,
      xp: prefs.getInt(_kXp) ?? 0,
      dailyActivity: activity,
      completedLessonIds:
          (prefs.getStringList(_kLessonsDone) ?? const []).toSet(),
      completedCheckpointIds:
          (prefs.getStringList(_kCheckpointsDone) ?? const []).toSet(),
      puzzleRushBest: prefs.getInt(_kPuzzleRushBest) ?? 0,
      gamesReviewedCount: prefs.getInt(_kGamesReviewed) ?? 0,
      flashReviewsCompleted: prefs.getInt(_kFlashReviews) ?? 0,
      repertoireLinesCount: prefs.getInt(_kRepertoireCount) ?? 0,
      streakScore: prefs.getInt(_kStreakScore) ?? 0,
      lastTrainedDate: prefs.getString(_kLastTrainedDate),
      lastStreakRecoveryDate: prefs.getString(_kLastStreakRecovery),
      trainedDates: prefs.getStringList(_kTrainedDates) ?? const [],
      mistakeCards: mistakeCards,
      placementCompleted: prefs.getBool(_kPlacementDone) ?? false,
      placementScore: prefs.getInt(_kPlacementScore),
      placementEstimatedElo: prefs.getInt(_kPlacementElo),
      bestVisionScore: prefs.getInt(_kBestVision) ?? 0,
      passedRankTests: prefs.getInt(_kPassedRankTests) ?? 0,
      bossProgress: bossProgress,
      bossDailyReplayDate: prefs.getString(_kBossDailyReplayDate),
      bossDailyReplayXpCount: prefs.getInt(_kBossDailyReplayCount) ?? 0,
      pendingSyncDirty: prefs.getBool(_kSyncDirty) ?? false,
      lastSyncIso: prefs.getString(_kLastSyncIso),
      dailyPuzzlesDateKey: prefs.getString(_kDailyPuzzlesDate),
      dailyPuzzlesSolvedCount: prefs.getInt(_kDailyPuzzlesCount) ?? 0,
    );
  }

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  String _ensureDeviceId() {
    var id = _prefs.getString(_kSyncDeviceId);
    if (id == null || id.isEmpty) {
      id = 'flutter-${DateTime.now().millisecondsSinceEpoch}';
      _prefs.setString(_kSyncDeviceId, id);
    }
    return id;
  }

  void _markDirty() {
    _prefs.setBool(_kSyncDirty, true);
    if (!state.pendingSyncDirty) {
      state = state.copyWith(pendingSyncDirty: true);
    }
  }

  ({
    Map<String, int> activity,
    int streakScore,
    String lastTrained,
    List<String> trainedDates,
  }) _recordTodayActivity(UserStats cur, [int delta = 1]) {
    final key = UserStats.dateKey(DateTime.now());
    final nextAct = Map<String, int>.from(cur.dailyActivity);
    nextAct[key] = (nextAct[key] ?? 0) + delta;
    _prefs.setString(_kDailyActivity, jsonEncode(nextAct));

    final streakRes = PlayerRarityCalculator.recordActiveDay(
      currentScore: cur.streakScore,
      lastTrainedDateKey: cur.lastTrainedDate,
      todayDateKey: key,
    );
    _prefs.setInt(_kStreakScore, streakRes.score);
    _prefs.setString(_kLastTrainedDate, streakRes.lastDate);

    final datesSet = {...cur.trainedDates, key}.toList()..sort();
    final trimmedDates = datesSet.length > 90
        ? datesSet.sublist(datesSet.length - 90)
        : datesSet;
    _prefs.setStringList(_kTrainedDates, trimmedDates);

    return (
      activity: nextAct,
      streakScore: streakRes.score,
      lastTrained: streakRes.lastDate,
      trainedDates: trimmedDates,
    );
  }

  /// Recovers yesterday's missed training day under the forgiving `+1 / -1`
  /// streak system (allowed at most once per day).
  bool recoverYesterdayStreak({DateTime? now}) {
    final targetNow = now ?? DateTime.now();
    if (!state.canRecoverYesterdayAt(targetNow)) return false;

    final todayKey = UserStats.dateKey(targetNow);
    final yesterdayKey =
        UserStats.dateKey(targetNow.subtract(const Duration(days: 1)));

    final nextAct = Map<String, int>.from(state.dailyActivity);
    nextAct[yesterdayKey] = (nextAct[yesterdayKey] ?? 0) + 1;
    _prefs.setString(_kDailyActivity, jsonEncode(nextAct));

    final restoredScore = math.max(
      state.streakScore,
      PlayerRarityCalculator.computeForgivingStreak(
            currentScore: state.streakScore,
            lastTrainedDateKey: state.lastTrainedDate,
            todayDateKey: yesterdayKey,
          ) +
          1,
    );
    final nextLastTrained =
        state.lastTrainedDate == todayKey ? todayKey : yesterdayKey;

    final datesSet = {...state.trainedDates, yesterdayKey}.toList()..sort();
    final trimmedDates = datesSet.length > 90
        ? datesSet.sublist(datesSet.length - 90)
        : datesSet;

    _prefs.setInt(_kStreakScore, restoredScore);
    _prefs.setString(_kLastTrainedDate, nextLastTrained);
    _prefs.setString(_kLastStreakRecovery, todayKey);
    _prefs.setStringList(_kTrainedDates, trimmedDates);

    state = state.copyWith(
      dailyActivity: nextAct,
      streakScore: restoredScore,
      lastTrainedDate: nextLastTrained,
      lastStreakRecoveryDate: todayKey,
      trainedDates: trimmedDates,
      pendingSyncDirty: true,
    );
    _markDirty();
    return true;
  }

  void addXp(int amount, {bool countActivity = true}) {
    final nextXp = state.xp + amount;
    if (countActivity) {
      final act = _recordTodayActivity(state);
      state = state.copyWith(
        xp: nextXp,
        dailyActivity: act.activity,
        streakScore: act.streakScore,
        lastTrainedDate: act.lastTrained,
        trainedDates: act.trainedDates,
        pendingSyncDirty: true,
      );
    } else {
      state = state.copyWith(xp: nextXp, pendingSyncDirty: true);
    }
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  void recordPuzzleResult({
    required String puzzleId,
    required int puzzleRating,
    required bool solvedCleanly,
  }) {
    final alreadySolved = state.puzzlesSolvedIds.contains(puzzleId);
    final expected =
        1.0 / (1.0 + _pow10((puzzleRating - state.puzzleElo) / 400.0));
    final score = solvedCleanly ? 1.0 : 0.0;
    final rawDelta = (28 * (score - expected)).round();
    final delta = (solvedCleanly && alreadySolved) ? 0 : rawDelta;
    final newElo = (state.puzzleElo + delta).clamp(100, 2800);
    final newStreak = solvedCleanly ? state.puzzleStreak + 1 : 0;
    final newBest = newStreak > state.bestStreak ? newStreak : state.bestStreak;
    final newSolved = solvedCleanly
        ? {...state.puzzlesSolvedIds, puzzleId}
        : state.puzzlesSolvedIds;
    final newXp = state.xp +
        (solvedCleanly ? (alreadySolved ? 2 : 15) : 0);
    // Only a clean solve counts as daily streak activity or daily puzzle goal;
    // wrong attempts or revealed solutions must never pop a celebration.
    final act = solvedCleanly ? _recordTodayActivity(state) : null;
    final todayKey = UserStats.dateKey(DateTime.now());
    final nextDailyDate = solvedCleanly ? todayKey : state.dailyPuzzlesDateKey;
    final nextDailyCount = solvedCleanly
        ? (state.dailyPuzzlesDateKey == todayKey
            ? state.dailyPuzzlesSolvedCount + 1
            : 1)
        : state.dailyPuzzlesSolvedCount;

    state = state.copyWith(
      puzzleElo: newElo,
      puzzleStreak: newStreak,
      bestStreak: newBest,
      puzzlesSolvedIds: newSolved,
      xp: newXp,
      dailyActivity: act?.activity ?? state.dailyActivity,
      streakScore: act?.streakScore ?? state.streakScore,
      lastTrainedDate: act?.lastTrained ?? state.lastTrainedDate,
      trainedDates: act?.trainedDates ?? state.trainedDates,
      dailyPuzzlesDateKey: nextDailyDate,
      dailyPuzzlesSolvedCount: nextDailyCount,
      pendingSyncDirty: true,
    );
    _prefs.setInt(_kElo, newElo);
    _prefs.setString(
      _kPuzzleEloUpdatedAt,
      DateTime.now().toUtc().toIso8601String(),
    );
    _prefs.setInt(_kStreak, newStreak);
    _prefs.setInt(_kBestStreak, newBest);
    _prefs.setStringList(_kSolved, newSolved.toList());
    _prefs.setInt(_kXp, newXp);
    if (solvedCleanly) {
      _prefs.setString(_kDailyPuzzlesDate, todayKey);
      _prefs.setInt(_kDailyPuzzlesCount, nextDailyCount);
    }
    _markDirty();
  }

  void recordPuzzleSrsOutcome(
    String puzzleId, {
    required bool solvedCleanly,
    DateTime? now,
  }) {
    if (puzzleId.isEmpty) return;
    final ts = (now ?? DateTime.now()).toUtc();
    final nextMap = Map<String, PuzzleSrsEntry>.from(state.puzzleSrs);
    final existing = nextMap[puzzleId];

    if (!solvedCleanly) {
      nextMap[puzzleId] = PuzzleSrsEntry(
        puzzleId: puzzleId,
        intervalDays: 1,
        dueAtIso: ts.add(const Duration(days: 1)).toIso8601String(),
        lapses: (existing?.lapses ?? 0) + 1,
      );
    } else if (existing != null) {
      final int? nextDays = switch (existing.intervalDays) {
        <= 1 => 3,
        <= 3 => 7,
        <= 7 => 14,
        _ => null,
      };
      if (nextDays == null) {
        nextMap.remove(puzzleId);
      } else {
        nextMap[puzzleId] = existing.copyWith(
          intervalDays: nextDays,
          dueAtIso: ts.add(Duration(days: nextDays)).toIso8601String(),
        );
      }
    } else {
      return;
    }

    _prefs.setString(
      _kPuzzleSrs,
      jsonEncode({
        for (final e in nextMap.entries) e.key: e.value.toJson(),
      }),
    );
    state = state.copyWith(puzzleSrs: nextMap);
  }

  List<String> duePuzzleSrsIds({DateTime? now}) {
    final ts = (now ?? DateTime.now()).toUtc();
    final due = state.puzzleSrs.values
        .where((e) => e.isDue(ts))
        .toList(growable: false)
      ..sort((a, b) => a.dueAtIso.compareTo(b.dueAtIso));
    return due.map((e) => e.puzzleId).toList(growable: false);
  }

  void addPriorityEndgameDrill(String drillId) {
    if (drillId.isEmpty) return;
    final next = <String>[
      drillId,
      ...state.priorityEndgameDrillIds.where((id) => id != drillId),
    ].take(8).toList(growable: false);
    _prefs.setStringList(_kPriorityEndgameDrills, next);
    state = state.copyWith(priorityEndgameDrillIds: next);
  }

  void clearPriorityEndgameDrill(String drillId) {
    if (!state.priorityEndgameDrillIds.contains(drillId)) return;
    final next = state.priorityEndgameDrillIds
        .where((id) => id != drillId)
        .toList(growable: false);
    _prefs.setStringList(_kPriorityEndgameDrills, next);
    state = state.copyWith(priorityEndgameDrillIds: next);
  }

  void applyCalibratedPuzzleElo(int targetElo) {
    final clamped = targetElo.clamp(200, 2600);
    if (clamped == state.puzzleElo) return;
    _prefs.setInt(_kElo, clamped);
    _prefs.setString(
      _kPuzzleEloUpdatedAt,
      DateTime.now().toUtc().toIso8601String(),
    );
    state = state.copyWith(puzzleElo: clamped);
    _markDirty();
  }

  void markEndgameMastered(String id) =>
      recordEndgameAttempt(id, clean: true, mistakeCount: 0);

  void recordEndgameAttempt(
    String id, {
    required bool clean,
    int mistakeCount = 0,
  }) {
    final prevRec =
        state.endgameMastery[id] ?? EndgameMasteryRecord(id: id);
    final nextRec = prevRec.recordOutcome(
      clean: clean,
      mistakeCount: mistakeCount,
    );
    final nextMastery = {
      ...state.endgameMastery,
      id: nextRec,
    };
    final nextCompleted = clean
        ? {...state.completedEndgameIds, id}
        : state.completedEndgameIds;
    final newlyMastered = clean && !state.completedEndgameIds.contains(id);
    final nextXp = state.xp + (clean ? (newlyMastered ? 30 : 5) : 0);
    // Only a clean endgame solve counts as daily streak activity; mistakes or
    // hint reveals must never pop a "Daily streak started!" celebration.
    final act = clean ? _recordTodayActivity(state) : null;
    state = state.copyWith(
      completedEndgameIds: nextCompleted,
      endgameMastery: nextMastery,
      xp: nextXp,
      dailyActivity: act?.activity ?? state.dailyActivity,
      streakScore: act?.streakScore ?? state.streakScore,
      lastTrainedDate: act?.lastTrained ?? state.lastTrainedDate,
      trainedDates: act?.trainedDates ?? state.trainedDates,
      pendingSyncDirty: true,
    );
    if (clean) {
      _prefs.setStringList(_kEndgames, nextCompleted.toList());
    }
    _prefs.setString(
      _kEndgameMastery,
      jsonEncode({
        for (final e in nextMastery.entries) e.key: e.value.toJson(),
      }),
    );
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  void markLessonCompleted(String lessonId, {int xpReward = 25}) {
    final isNew = !state.completedLessonIds.contains(lessonId);
    final next = {...state.completedLessonIds, lessonId};
    // Replaying a finished lesson is practice: no XP (it was farmable).
    final nextXp = state.xp + (isNew ? xpReward : 0);
    final act = _recordTodayActivity(state);
    state = state.copyWith(
      completedLessonIds: next,
      xp: nextXp,
      dailyActivity: act.activity,
      streakScore: act.streakScore,
      lastTrainedDate: act.lastTrained,
      trainedDates: act.trainedDates,
      pendingSyncDirty: true,
    );
    _prefs.setStringList(_kLessonsDone, next.toList());
    _prefs.setString(
      _kCourseProgressUpdatedAt,
      DateTime.now().toUtc().toIso8601String(),
    );
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  void markCheckpointCompleted(String checkpointId, {int xpReward = 80}) {
    final isNew = !state.completedCheckpointIds.contains(checkpointId);
    final next = {...state.completedCheckpointIds, checkpointId};
    final nextXp = state.xp + (isNew ? xpReward : 15);
    final act = _recordTodayActivity(state, 2);
    state = state.copyWith(
      completedCheckpointIds: next,
      xp: nextXp,
      dailyActivity: act.activity,
      streakScore: act.streakScore,
      lastTrainedDate: act.lastTrained,
      trainedDates: act.trainedDates,
      pendingSyncDirty: true,
    );
    _prefs.setStringList(_kCheckpointsDone, next.toList());
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  void recordPuzzleRushScore(int score) {
    final safeScore = math.max(0, score);
    final nextBest =
        safeScore > state.puzzleRushBest ? safeScore : state.puzzleRushBest;
    final nextXp = state.xp + (safeScore * 8);
    // A 0-score rush attempt must never trigger a daily streak celebration.
    final act = safeScore > 0 ? _recordTodayActivity(state, 2) : null;
    state = state.copyWith(
      puzzleRushBest: nextBest,
      xp: nextXp,
      dailyActivity: act?.activity ?? state.dailyActivity,
      streakScore: act?.streakScore ?? state.streakScore,
      lastTrainedDate: act?.lastTrained ?? state.lastTrainedDate,
      trainedDates: act?.trainedDates ?? state.trainedDates,
      pendingSyncDirty: true,
    );
    _prefs.setInt(_kPuzzleRushBest, nextBest);
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  void recordGameReviewed({int xpReward = 20}) {
    final nextCount = state.gamesReviewedCount + 1;
    final nextXp = state.xp + xpReward;
    final act = _recordTodayActivity(state);
    state = state.copyWith(
      gamesReviewedCount: nextCount,
      xp: nextXp,
      dailyActivity: act.activity,
      streakScore: act.streakScore,
      lastTrainedDate: act.lastTrained,
      trainedDates: act.trainedDates,
      pendingSyncDirty: true,
    );
    _prefs.setInt(_kGamesReviewed, nextCount);
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  void recordFlashReview({required bool success, int xpReward = 10}) {
    final nextCount = state.flashReviewsCompleted + 1;
    final nextXp = state.xp + (success ? xpReward : 0);
    // Failed flash reviews must never trigger a daily streak celebration.
    final act = success ? _recordTodayActivity(state) : null;
    state = state.copyWith(
      flashReviewsCompleted: nextCount,
      xp: nextXp,
      dailyActivity: act?.activity ?? state.dailyActivity,
      streakScore: act?.streakScore ?? state.streakScore,
      lastTrainedDate: act?.lastTrained ?? state.lastTrainedDate,
      trainedDates: act?.trainedDates ?? state.trainedDates,
      pendingSyncDirty: true,
    );
    _prefs.setInt(_kFlashReviews, nextCount);
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  /// Clears online-derived Elo calibration (e.g. when unlinking online
  /// accounts or returning to guest without completing the placement test).
  void clearPlacementCalibration() {
    if (state.placementEstimatedElo == null) return;
    state = state.copyWith(
      clearPlacementEstimatedElo: true,
      pendingSyncDirty: true,
    );
    _prefs.remove(_kPlacementElo);
    _markDirty();
  }

  void setRepertoireLinesCount(int count) {
    if (state.repertoireLinesCount == count) return;
    state = state.copyWith(repertoireLinesCount: count);
    _prefs.setInt(_kRepertoireCount, count);
    _markDirty();
  }

  void upsertMistakeCard(PersonalMistakeCard card) {
    final updated = Map<String, PersonalMistakeCard>.from(state.mistakeCards);
    updated[card.canonicalKey] = card;
    _persistMistakeCards(updated);
    state = state.copyWith(mistakeCards: updated, pendingSyncDirty: true);
    _markDirty();
  }

  /// Inserts or updates a batch of mistake cards with a single persistence
  /// flush and a single provider state notification.
  void upsertMistakeCardsBatch(Iterable<PersonalMistakeCard> cards) {
    final list = cards.toList(growable: false);
    if (list.isEmpty) return;
    final updated = Map<String, PersonalMistakeCard>.from(state.mistakeCards);
    for (final card in list) {
      updated[card.canonicalKey] = card;
    }
    _persistMistakeCards(updated);
    state = state.copyWith(mistakeCards: updated, pendingSyncDirty: true);
    _markDirty();
  }

  void reviewMistakeCard(
    String canonicalKey, {
    required bool solvedCleanly,
    DateTime? now,
  }) {
    final existing = state.mistakeCards[canonicalKey];
    if (existing == null) return;
    final ts = (now ?? DateTime.now()).toUtc();
    final updatedCard = existing.recordAttempt(
      solvedCleanly,
      nowIso: ts.toIso8601String(),
    );
    final updated = Map<String, PersonalMistakeCard>.from(state.mistakeCards);
    updated[canonicalKey] = updatedCard;
    _persistMistakeCards(updated);
    final act = _recordTodayActivity(state);
    // XP once per card per day: re-solving the same (now known) card, or
    // failing it on purpose and solving it again, was an endless XP loop.
    final xpGain = mistakeReviewEarnsXp(existing, ts)
        ? (solvedCleanly ? 12 : 3)
        : 0;
    final nextXp = state.xp + xpGain;
    final nextCount = state.flashReviewsCompleted + 1;
    state = state.copyWith(
      mistakeCards: updated,
      xp: nextXp,
      flashReviewsCompleted: nextCount,
      dailyActivity: act.activity,
      streakScore: act.streakScore,
      lastTrainedDate: act.lastTrained,
      trainedDates: act.trainedDates,
      pendingSyncDirty: true,
    );
    _prefs.setInt(_kXp, nextXp);
    _prefs.setInt(_kFlashReviews, nextCount);
    _markDirty();
  }

  /// A mistake-card review earns XP only for a never-reviewed card or the
  /// first review of the card on a (UTC) day.
  static bool mistakeReviewEarnsXp(PersonalMistakeCard card, DateTime nowUtc) {
    final neverReviewed = card.repetitions == 0 &&
        card.points == 0 &&
        card.updatedAtIso == card.addedAtIso;
    if (neverReviewed) return true;
    final last = DateTime.tryParse(card.updatedAtIso)?.toUtc();
    if (last == null) return true;
    final n = nowUtc.toUtc();
    return last.year != n.year || last.month != n.month || last.day != n.day;
  }

  void _persistMistakeCards(Map<String, PersonalMistakeCard> cards) {
    final map = <String, dynamic>{};
    for (final entry in cards.entries) {
      map[entry.key] = entry.value.toLocalJson();
    }
    _prefs.setString(_kMistakeCards, jsonEncode(map));
  }

  void savePlacementResult({required int score, int? explicitElo}) {
    final clamped = score.clamp(0, kProficiencyQuestions.length);
    final estElo = explicitElo?.clamp(100, 2500) ??
        PlacementTestHelper.estimateElo(clamped);
    final act = _recordTodayActivity(state);
    // Placement XP only the first time; retakes re-estimate the level only.
    final nextXp = state.xp + (state.placementCompleted ? 0 : 40);
    state = state.copyWith(
      placementCompleted: true,
      placementScore: clamped,
      placementEstimatedElo: estElo,
      xp: nextXp,
      dailyActivity: act.activity,
      streakScore: act.streakScore,
      lastTrainedDate: act.lastTrained,
      trainedDates: act.trainedDates,
      pendingSyncDirty: true,
    );
    final nowUtc = DateTime.now().toUtc().toIso8601String();
    _prefs.setBool(_kPlacementDone, true);
    _prefs.setInt(_kPlacementScore, clamped);
    _prefs.setInt(_kPlacementElo, estElo);
    _prefs.setString(_kPlacementCompletedAt, nowUtc);
    _prefs.setString(_kTrainingPlanUpdatedAt, nowUtc);
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  /// Persists the player's verified Elo from Lichess / Chess.com so the Snake
  /// Path and 90-day roadmap start at their true level (skipping beginner basics).
  void saveOnlineCalibrationElo(int elo) {
    final clamped = elo.clamp(100, 3500);
    final nowUtc = DateTime.now().toUtc().toIso8601String();
    state = state.copyWith(
      placementCompleted: true,
      placementEstimatedElo: clamped,
      pendingSyncDirty: true,
    );
    _prefs.setBool(_kPlacementDone, true);
    _prefs.setInt(_kPlacementElo, clamped);
    _prefs.setString(_kPlacementCompletedAt, nowUtc);
    _prefs.setString(_kTrainingPlanUpdatedAt, nowUtc);
    _markDirty();
  }

  void recordBoardVisionScore(int score) {
    final nextBest =
        score > state.bestVisionScore ? score : state.bestVisionScore;
    final nextXp = state.xp + (score * 2).clamp(4, 50);
    final act = _recordTodayActivity(state);
    state = state.copyWith(
      bestVisionScore: nextBest,
      xp: nextXp,
      dailyActivity: act.activity,
      streakScore: act.streakScore,
      lastTrainedDate: act.lastTrained,
      trainedDates: act.trainedDates,
      pendingSyncDirty: true,
    );
    _prefs.setInt(_kBestVision, nextBest);
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  static const _kRankTestLastRewardIso = 'stats_rank_test_last_reward_iso';

  /// Records a passed rank test. XP is granted at most once every 20 hours —
  /// previously every pass (always the same 10 positions) paid +60 XP, so
  /// the test could be farmed in minutes.
  void recordRankTestPassed({int xpReward = 60, DateTime? now}) {
    final nowUtc0 = (now ?? DateTime.now()).toUtc();
    final last =
        DateTime.tryParse(_prefs.getString(_kRankTestLastRewardIso) ?? '');
    final rewardable =
        last == null || nowUtc0.difference(last.toUtc()).inHours >= 20;
    if (!rewardable) return;
    _prefs.setString(_kRankTestLastRewardIso, nowUtc0.toIso8601String());
    final nextPassed = state.passedRankTests + 1;
    final nextXp = state.xp + xpReward;
    final act = _recordTodayActivity(state, 2);
    state = state.copyWith(
      passedRankTests: nextPassed,
      xp: nextXp,
      dailyActivity: act.activity,
      streakScore: act.streakScore,
      lastTrainedDate: act.lastTrained,
      trainedDates: act.trainedDates,
      pendingSyncDirty: true,
    );
    final nowUtc = DateTime.now().toUtc().toIso8601String();
    _prefs.setInt(_kPassedRankTests, nextPassed);
    _prefs.setString(_kRankUpdatedAt, nowUtc);
    _prefs.setString(_kRarityUpdatedAt, nowUtc);
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  /// Records a Boss Battle outcome under ADR-0009 & Q13 rules:
  /// - First-time star XP: +100 (easy), +200 (medium), +350 (hard)
  /// - Replay win XP: +15 capped at 3 replays per calendar day
  /// - Completing a Boss Battle counts toward today's Streak Score
  /// - Winning Stage N unlocks Stage N+1
  BossRewardResult recordBossBattleResult({
    required String stageId,
    required String difficulty,
    required bool won,
    required int turns,
  }) {
    const stageOrder = [
      'hex_king',
      'alien_pawn',
      'arcane_boss',
      'alien_ufo',
      'the_wall',
    ];
    final todayKey = UserStats.dateKey(DateTime.now());
    final nextProgress = Map<String, BossStageProgress>.from(state.bossProgress);
    final current = nextProgress[stageId] ??
        BossStageProgress(unlocked: stageId == 'hex_king');

    var xpAwarded = 0;
    var isNewStar = false;
    String? unlockedNext;
    var replayDate = state.bossDailyReplayDate;
    var replayCount =
        replayDate == todayKey ? state.bossDailyReplayXpCount : 0;

    if (won) {
      final normDiff = difficulty.trim().toLowerCase();
      var easyWon = current.easyWon;
      var mediumWon = current.mediumWon;
      var hardWon = current.hardWon;

      if (normDiff == 'hard') {
        if (!hardWon) {
          hardWon = true;
          isNewStar = true;
          xpAwarded = 350;
        }
      } else if (normDiff == 'medium') {
        if (!mediumWon) {
          mediumWon = true;
          isNewStar = true;
          xpAwarded = 200;
        }
      } else {
        if (!easyWon) {
          easyWon = true;
          isNewStar = true;
          xpAwarded = 100;
        }
      }

      if (!isNewStar && replayCount < 3) {
        xpAwarded = 15;
        replayCount++;
        replayDate = todayKey;
      }

      final bestTurns = current.bestTurns == 0
          ? turns
          : math.min(current.bestTurns, turns);
      nextProgress[stageId] = current.copyWith(
        unlocked: true,
        easyWon: easyWon,
        mediumWon: mediumWon,
        hardWon: hardWon,
        bestTurns: bestTurns,
      );

      final idx = stageOrder.indexOf(stageId);
      if (idx >= 0 && idx + 1 < stageOrder.length) {
        final nextId = stageOrder[idx + 1];
        final nextStage = nextProgress[nextId] ?? const BossStageProgress();
        if (!nextStage.unlocked) {
          unlockedNext = nextId;
          nextProgress[nextId] = nextStage.copyWith(unlocked: true);
        }
      }
    }

    final act = (won || turns >= 3) ? _recordTodayActivity(state) : null;
    final nextXp = state.xp + xpAwarded;
    final encoded = <String, dynamic>{
      for (final e in nextProgress.entries) e.key: e.value.toJson(),
    };
    _prefs.setString(_kBossProgress, jsonEncode(encoded));
    if (replayDate != null) {
      _prefs.setString(_kBossDailyReplayDate, replayDate);
    }
    _prefs.setInt(_kBossDailyReplayCount, replayCount);
    _prefs.setInt(_kXp, nextXp);

    state = state.copyWith(
      xp: nextXp,
      bossProgress: nextProgress,
      bossDailyReplayDate: replayDate,
      bossDailyReplayXpCount: replayCount,
      dailyActivity: act?.activity ?? state.dailyActivity,
      streakScore: act?.streakScore ?? state.streakScore,
      lastTrainedDate: act?.lastTrained ?? state.lastTrainedDate,
      trainedDates: act?.trainedDates ?? state.trainedDates,
      pendingSyncDirty: true,
    );
    _markDirty();

    return BossRewardResult(
      xpAwarded: xpAwarded,
      isNewStar: isNewStar,
      unlockedNextStageId: unlockedNext,
      totalStars: state.totalBossStars,
    );
  }

  Map<String, String> _loadDeletedGameTombstones() {
    final raw = _prefs.getString(_kDeletedGameTombstones);
    if (raw == null || raw.isEmpty) return <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, String>{};
      final cutoff = DateTime.now()
          .toUtc()
          .subtract(const Duration(days: _tombstoneRetentionDays));
      final out = <String, String>{};
      var pruned = false;
      for (final entry in decoded.entries) {
        final id = entry.key.toString();
        final iso = entry.value?.toString() ?? '';
        final dt = DateTime.tryParse(iso)?.toUtc();
        if (id.isEmpty || dt == null || dt.isBefore(cutoff)) {
          pruned = true;
          continue;
        }
        out[id] = dt.toIso8601String();
      }
      if (pruned) _saveDeletedGameTombstones(out);
      return out;
    } catch (_) {
      return <String, String>{};
    }
  }

  void _saveDeletedGameTombstones(Map<String, String> map) {
    if (map.isEmpty) {
      _prefs.remove(_kDeletedGameTombstones);
    } else {
      _prefs.setString(_kDeletedGameTombstones, jsonEncode(map));
    }
  }

  void _recordDeletedGameTombstone(String id) {
    if (id.isEmpty) return;
    final map = _loadDeletedGameTombstones();
    map[id] = DateTime.now().toUtc().toIso8601String();
    _saveDeletedGameTombstones(map);
  }

  void _removeDeletedGameTombstones(Iterable<String> ids) {
    final map = _loadDeletedGameTombstones();
    if (map.isEmpty) return;
    var changed = false;
    for (final id in ids) {
      if (map.remove(id) != null) changed = true;
    }
    if (changed) _saveDeletedGameTombstones(map);
  }

  /// Resolves the PGN body for [game], hitting the per-game v2 storage blob
  /// on demand if not already cached in memory.
  String resolveGamePgn(SavedGame game) {
    final direct = game.pgn;
    if (direct.isNotEmpty) return direct;
    if (game.id.isEmpty) return '';
    return _prefs.getString(gamePgnKey(game.id)) ?? '';
  }

  void _persistGamesV2(
    List<SavedGame> games, {
    Iterable<SavedGame> previousGames = const [],
    Iterable<SavedGame> updatedGames = const [],
  }) {
    final keepIds = <String>{for (final g in games) g.id};
    _prefs.setString(
      _kGamesMetaIndex,
      jsonEncode([for (final g in games) g.toMetaJson()]),
    );
    _prefs.remove(_kGames);
    for (final g in updatedGames) {
      if (g.id.isEmpty || !keepIds.contains(g.id)) continue;
      _prefs.setString(gamePgnKey(g.id), g.pgn);
    }
    for (final old in previousGames) {
      if (old.id.isNotEmpty && !keepIds.contains(old.id)) {
        _prefs.remove(gamePgnKey(old.id));
      }
    }
  }

  Future<void> _persistGamesV2Async(
    List<SavedGame> games, {
    Iterable<SavedGame> previousGames = const [],
    Iterable<SavedGame> updatedGames = const [],
  }) async {
    final keepIds = <String>{for (final g in games) g.id};
    await _prefs.setString(
      _kGamesMetaIndex,
      jsonEncode([for (final g in games) g.toMetaJson()]),
    );
    await _prefs.remove(_kGames);
    for (final g in updatedGames) {
      if (g.id.isEmpty || !keepIds.contains(g.id)) continue;
      await _prefs.setString(gamePgnKey(g.id), g.pgn);
    }
    for (final old in previousGames) {
      if (old.id.isNotEmpty && !keepIds.contains(old.id)) {
        await _prefs.remove(gamePgnKey(old.id));
      }
    }
  }

  void saveGame(SavedGame game, {bool countActivity = true}) {
    _removeDeletedGameTombstones([game.id]);
    final nowUtc = DateTime.now().toUtc().toIso8601String();
    final stamped = SavedGame(
      id: game.id,
      title: game.title,
      white: game.white,
      black: game.black,
      result: game.result,
      pgn: game.pgn,
      playedAtIso: normalizeUtcIso(game.playedAtIso, fallback: nowUtc),
      mode: normalizeGameModeWire(game.mode),
      moveCount: game.moveCount,
      updatedAtIso: normalizeUtcIso(game.updatedAtIso, fallback: nowUtc),
    );
    // Re-saving the same game (Undo after the game ended, then finishing again)
    // updates the record but must not award XP again — otherwise
    // "resign → undo → resign" farms unlimited XP.
    final previousGames = state.savedGames;
    final alreadySaved = previousGames.any((g) => g.id == game.id);
    final updated = [stamped, ...previousGames.where((g) => g.id != game.id)];
    final trimmed = updated.take(60).toList();
    final award = !alreadySaved && countActivity;
    final nextXp = award ? state.xp + 15 : state.xp;
    final act = award ? _recordTodayActivity(state) : null;
    state = state.copyWith(
      savedGames: trimmed,
      xp: nextXp,
      dailyActivity: act?.activity ?? state.dailyActivity,
      streakScore: act?.streakScore ?? state.streakScore,
      lastTrainedDate: act?.lastTrained ?? state.lastTrainedDate,
      trainedDates: act?.trainedDates ?? state.trainedDates,
      pendingSyncDirty: true,
    );
    _persistGamesV2(
      trimmed,
      previousGames: previousGames,
      updatedGames: [stamped],
    );
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  /// Atomically merges a batch of imported online games (Lichess / Chess.com)
  /// without inflating XP or writing SharedPreferences per game.
  void saveImportedGamesBatch(List<SavedGame> imported) {
    if (imported.isEmpty) return;
    _removeDeletedGameTombstones(
      imported.map((g) => g.id).where((id) => id.isNotEmpty),
    );
    final nowUtc = DateTime.now().toUtc().toIso8601String();
    final previousGames = state.savedGames;
    final byId = <String, SavedGame>{
      for (final existing in previousGames) existing.id: existing,
    };
    final updatedGames = <SavedGame>[];
    for (final game in imported) {
      if (game.id.isEmpty || game.pgn.trim().isEmpty) continue;
      final stamped = SavedGame(
        id: game.id,
        title: game.title,
        white: game.white,
        black: game.black,
        result: game.result,
        pgn: game.pgn,
        playedAtIso: normalizeUtcIso(game.playedAtIso, fallback: nowUtc),
        mode: normalizeGameModeWire(game.mode),
        moveCount: game.moveCount,
        updatedAtIso: normalizeUtcIso(game.updatedAtIso, fallback: nowUtc),
      );
      byId[game.id] = stamped;
      updatedGames.add(stamped);
    }
    final merged = byId.values.toList()
      ..sort((a, b) => b.playedAtIso.compareTo(a.playedAtIso));
    final trimmed = merged.take(60).toList();
    state = state.copyWith(
      savedGames: trimmed,
      pendingSyncDirty: true,
    );
    _persistGamesV2(
      trimmed,
      previousGames: previousGames,
      updatedGames: updatedGames,
    );
    _markDirty();
  }

  void deleteGame(String id) {
    _recordDeletedGameTombstone(id);
    final previousGames = state.savedGames;
    final updated = previousGames.where((g) => g.id != id).toList();
    state = state.copyWith(savedGames: updated, pendingSyncDirty: true);
    _persistGamesV2(updated, previousGames: previousGames);
    _prefs.remove(gamePgnKey(id));
    _markDirty();
  }

  /// Builds the unified `/v1/sync` state payload matching `shared/contracts/openapi.json`,
  /// preserving peer-populated fields (e.g., MAUI Lotus SRS timestamps) from the last server snapshot.
  Map<String, dynamic> buildSyncStatePayload() {
    const epochIso = SettingsNotifier.epochFallbackIso;
    final today = UserStats.dateKey(DateTime.now());
    final settings = ref.read(settingsProvider);
    final settingsUpdatedAt = normalizeUtcIso(
      ref.read(settingsProvider.notifier).updatedAtIso,
      fallback: epochIso,
    );

    Map<String, dynamic> peerSnapshot = const {};
    final rawPeer = _prefs.getString(_kPeerSyncSnapshot);
    if (rawPeer != null && rawPeer.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPeer);
        if (decoded is Map<String, dynamic>) peerSnapshot = decoded;
      } catch (_) {}
    }

    final peerLearned =
        (peerSnapshot['learned_lines'] as Map<String, dynamic>?) ?? const {};
    final learnedLines = <String, dynamic>{};
    for (final entry in peerLearned.entries) {
      if (entry.value is Map<String, dynamic>) {
        final copy = Map<String, dynamic>.from(entry.value as Map<String, dynamic>);
        copy['line_id'] = copy['line_id'] ?? entry.key;
        learnedLines[entry.key] = copy;
      }
    }

    final rawSm2 = _prefs.getString('openings_sm2_cards');
    if (rawSm2 != null && rawSm2.isNotEmpty) {
      try {
        final sm2Map = jsonDecode(rawSm2) as Map<String, dynamic>;
        for (final entry in sm2Map.entries) {
          if (entry.value is! Map<String, dynamic>) continue;
          final c = entry.value as Map<String, dynamic>;
          final existingPeer =
              (learnedLines[entry.key] as Map<String, dynamic>?) ?? const {};
          final dueIso = c['dueAtIso'] as String?;
          final dueDt = dueIso != null && dueIso.isNotEmpty
              ? DateTime.tryParse(dueIso)?.toUtc()
              : null;
          final dueUtcSec = dueDt != null
              ? (dueDt.millisecondsSinceEpoch ~/ 1000)
              : ((existingPeer['next_due_utc'] as num?)?.toInt() ?? 0);
          final sm2Updated = normalizeUtcIso(
            c['updatedAtIso'] as String? ??
                existingPeer['sm2_updated_at'] as String? ??
                dueIso,
            fallback: epochIso,
          );
          final lotusUpdated = existingPeer['lotus_updated_at'] as String?;
          final lineUpdated = (lotusUpdated != null &&
                  lotusUpdated.compareTo(sm2Updated) > 0)
              ? normalizeUtcIso(lotusUpdated, fallback: sm2Updated)
              : sm2Updated;

          learnedLines[entry.key] = {
            'line_id': entry.key,
            'mastery_points': existingPeer['mastery_points'] ?? 0,
            'streak': existingPeer['streak'] ?? 0,
            'next_due_utc': dueUtcSec,
            'mistake_count': existingPeer['mistake_count'] ?? 0,
            'bucket': existingPeer['bucket'] ?? 0,
            'mastered': existingPeer['mastered'] ?? false,
            'repetitions': c['repetitions'] ?? 0,
            'interval_days': c['intervalDays'] ?? 0,
            'ease_factor': c['easeFactor'] ?? 2.5,
            'total_reviews': c['totalReviews'] ?? 0,
            'correct_reviews': c['correctReviews'] ?? 0,
            'note': existingPeer['note'],
            if (lotusUpdated != null)
              'lotus_updated_at': normalizeUtcIso(lotusUpdated, fallback: epochIso),
            'sm2_updated_at': sm2Updated,
            'updated_at': lineUpdated,
            'deleted': existingPeer['deleted'] as bool? ?? false,
          };
        }
      } catch (_) {}
    }

    // Serialize custom opening lines (`openings_custom_lines`)
    final customLinesWire = <Map<String, dynamic>>[];
    final rawCustomLines = _prefs.getString('openings_custom_lines');
    if (rawCustomLines != null && rawCustomLines.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCustomLines);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is! Map<String, dynamic>) continue;
            final id = item['id'] as String? ?? '';
            if (id.isEmpty) continue;
            final rawCat = (item['category'] as String? ?? 'custom').trim();
            final catWire = rawCat == 'semiOpen'
                ? 'semi_open'
                : (const {'open', 'semi_open', 'closed', 'indian', 'flank', 'custom'}
                        .contains(rawCat)
                    ? rawCat
                    : 'custom');
            final sideWire = (item['side'] as String? ??
                        item['player_side'] as String? ??
                        'w') ==
                    'b'
                ? 'b'
                : 'w';
            customLinesWire.add({
              'id': id,
              'eco': item['eco'] as String? ?? 'A00',
              'name_ar': item['nameAr'] as String? ??
                  item['name_ar'] as String? ??
                  'خط مخصص',
              'name_en': item['nameEn'] as String? ??
                  item['name_en'] as String? ??
                  'Custom Line',
              'player_side': sideWire,
              'category': catWire,
              'moves_uci': List<String>.from(
                item['movesUci'] as List? ??
                    item['moves_uci'] as List? ??
                    const [],
              ),
              'moves_san': List<String>.from(
                item['movesSan'] as List? ??
                    item['moves_san'] as List? ??
                    const [],
              ),
              'idea_ar':
                  item['ideaAr'] as String? ?? item['idea_ar'] as String? ?? '',
              'idea_en':
                  item['ideaEn'] as String? ?? item['idea_en'] as String? ?? '',
              'key_trap_ar': item['keyTrapAr'] as String? ??
                  item['key_trap_ar'] as String? ??
                  '',
              'key_trap_en': item['keyTrapEn'] as String? ??
                  item['key_trap_en'] as String? ??
                  '',
              'difficulty': ((item['difficulty'] as num?)?.toInt() ?? 1).clamp(1, 3),
              'is_custom': true,
              'updated_at': normalizeUtcIso(
                item['updatedAtIso'] as String? ?? item['updated_at'] as String?,
                fallback: epochIso,
              ),
              'deleted': item['deleted'] as bool? ?? false,
            });
          }
        }
      } catch (_) {}
    }

    // Serialize line notes (`LineNoteEntry {text, updated_at, deleted}`), preserving peer notes
    final lineNotesWire = <String, dynamic>{};
    final peerNotes = peerSnapshot['line_notes'];
    if (peerNotes is Map<String, dynamic>) {
      for (final e in peerNotes.entries) {
        if (e.value is Map<String, dynamic>) {
          lineNotesWire[e.key] = e.value;
        }
      }
    }
    final rawLineNotes = _prefs.getString(_kLineNotes);
    if (rawLineNotes != null && rawLineNotes.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawLineNotes);
        if (decoded is Map<String, dynamic>) {
          for (final e in decoded.entries) {
            if (e.value is Map<String, dynamic>) {
              final m = e.value as Map<String, dynamic>;
              lineNotesWire[e.key] = {
                'text': m['text'] as String? ?? '',
                'updated_at': normalizeUtcIso(
                  m['updated_at'] as String?,
                  fallback: epochIso,
                ),
                'deleted': m['deleted'] as bool? ?? false,
              };
            } else if (e.value is String) {
              lineNotesWire[e.key] = {
                'text': e.value as String,
                'updated_at': epochIso,
                'deleted': false,
              };
            }
          }
        }
      } catch (_) {}
    }

    final mistakeMap = <String, dynamic>{};
    for (final entry in state.mistakeCards.entries) {
      final json = entry.value.toSyncJson();
      json['added_at'] = normalizeUtcIso(
        json['added_at'] as String?,
        fallback: epochIso,
      );
      json['updated_at'] = normalizeUtcIso(
        json['updated_at'] as String?,
        fallback: epochIso,
      );
      mistakeMap[entry.value.canonicalKey] = json;
    }

    final peerEndgames =
        (peerSnapshot['endgame_progress'] as Map<String, dynamic>?) ?? const {};
    final endgameMap = <String, dynamic>{};
    for (final id in state.completedEndgameIds) {
      final peerEntry = peerEndgames[id] as Map<String, dynamic>?;
      endgameMap[id] = {
        'mastered': true,
        'attempts': (peerEntry?['attempts'] as num?)?.toInt() ?? 1,
        'updated_at': normalizeUtcIso(
          peerEntry?['updated_at'] as String?,
          fallback: epochIso,
        ),
      };
    }

    final rank = rankForXp(state.xp);
    final rankIndex = kChessRanks.indexOf(rank).clamp(0, kChessRanks.length - 1);
    const rankSlugs = [
      'beginner',
      'novice',
      'apprentice',
      'adept',
      'graduate',
      'expert',
      'master',
      'grandmaster',
      'legend',
    ];
    final rarity = state.playerRarity;
    final projection = SkillCalibrator.computeEloProjection(
      currentElo: state.effectiveElo,
      completedItems: state.completedLessonIds.length,
      totalItems: 162,
      lessonsPerDay: 2,
    );

    final puzzleEloUpdatedAt = normalizeUtcIso(
      _prefs.getString(_kPuzzleEloUpdatedAt),
      fallback: epochIso,
    );
    final courseUpdatedAt = normalizeUtcIso(
      _prefs.getString(_kCourseProgressUpdatedAt),
      fallback: epochIso,
    );
    final rankUpdatedAt = normalizeUtcIso(
      _prefs.getString(_kRankUpdatedAt),
      fallback: epochIso,
    );
    final rarityUpdatedAt = normalizeUtcIso(
      _prefs.getString(_kRarityUpdatedAt),
      fallback: epochIso,
    );
    final trainingPlanUpdatedAt = normalizeUtcIso(
      _prefs.getString(_kTrainingPlanUpdatedAt),
      fallback: epochIso,
    );
    final placementCompletedAt = state.placementCompleted
        ? normalizeUtcIso(
            _prefs.getString(_kPlacementCompletedAt),
            fallback: epochIso,
          )
        : null;

    final preferredMovesWire = <String, String>{};
    final rawPreferred = _prefs.getString('openings_preferred_moves');
    if (rawPreferred != null && rawPreferred.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawPreferred);
        if (decoded is Map<String, dynamic>) {
          for (final e in decoded.entries) {
            if (e.value is String && (e.value as String).isNotEmpty) {
              preferredMovesWire[e.key] = e.value as String;
            }
          }
        }
      } catch (_) {}
    }

    return {
      'xp': state.xp,
      'streak_score': state.streakScore,
      'last_trained_date': state.lastTrainedDate,
      'last_streak_recovery_date': state.lastStreakRecoveryDate,
      'trained_dates': state.trainedDates,
      'daily_activity': state.dailyActivity,
      'preferred_moves': preferredMovesWire,
      'accent_theme': settings.accentTheme.name,
      'app_icon': settings.appIcon.name,
      'daily_checklist': {
        'date': today,
        'opening_done': state.repertoireLinesCount > 0,
        'puzzle_done': state.puzzlesSolvedIds.isNotEmpty,
        'play_done': state.savedGames.isNotEmpty,
      },
      'learned_lines': learnedLines,
      'repertoire_ids':
          _prefs.getStringList('openings_repertoire_ids') ?? const <String>[],
      'custom_lines': customLinesWire,
      'custom_repertoire_moves':
          (peerSnapshot['custom_repertoire_moves'] as Map<String, dynamic>?) ??
              <String, dynamic>{},
      'line_notes': lineNotesWire,
      'mistake_cards': mistakeMap,
      'course_progress': {
        'completed_lessons': state.completedLessonIds.toList(),
        'completed_checkpoints': state.completedCheckpointIds.toList(),
        'completed_foundations': const <String>[],
        'completed_cups': const <String>[],
        'lesson_steps': <String, int>{},
        'updated_at': courseUpdatedAt,
      },
      'endgame_progress': endgameMap,
      'boss_progress': {
        for (final entry in state.bossProgress.entries)
          entry.key: {
            'unlocked': entry.value.unlocked,
            'easy_won': entry.value.easyWon,
            'medium_won': entry.value.mediumWon,
            'hard_won': entry.value.hardWon,
            'best_turns': entry.value.bestTurns,
          },
      },
      'solved_puzzles': state.puzzlesSolvedIds.toList(),
      'profile_stats': {
        'puzzle_elo': state.puzzleElo,
        'puzzle_elo_updated_at': puzzleEloUpdatedAt,
        'puzzle_streak': state.puzzleStreak,
        'best_streak': state.bestStreak,
        'puzzle_rush_best': state.puzzleRushBest,
        'best_vision_score': state.bestVisionScore,
        'games_reviewed_count': state.gamesReviewedCount,
        'flash_reviews_completed': state.flashReviewsCompleted,
        'opening_xp': 0,
        'theme_stats': <String, dynamic>{},
        'online_profile': null,
        'saved_games': [
          ...state.savedGames.map((g) => {
                'id': g.id,
                'title': g.title,
                'white': g.white,
                'black': g.black,
                'result': const {'1-0', '0-1', '1/2-1/2', '*'}.contains(g.result)
                    ? g.result
                    : '*',
                'pgn': g.pgn,
                'played_at': normalizeUtcIso(
                  g.playedAtIso,
                  fallback: epochIso,
                ),
                'mode': normalizeGameModeWire(g.mode),
                'move_count': g.moveCount,
                'updated_at': normalizeUtcIso(
                  g.updatedAtIso,
                  fallback: normalizeUtcIso(g.playedAtIso, fallback: epochIso),
                ),
                'deleted': false,
              }),
          for (final entry in _loadDeletedGameTombstones().entries)
            if (!state.savedGames.any((g) => g.id == entry.key))
              {
                'id': entry.key,
                'title': '',
                'white': '',
                'black': '',
                'result': '*',
                'pgn': '',
                'played_at': entry.value,
                'mode': 'ai',
                'move_count': 0,
                'updated_at': entry.value,
                'deleted': true,
              },
        ],
      },
      // Exact 27 OpenAPI UserSettings keys (additionalProperties: false, zero secrets)
      'settings': {
        'updated_at': settingsUpdatedAt,
        'locale': settings.isArabic ? 'ar' : 'en',
        'theme_preference': settings.themeMode == ThemeMode.light
            ? 'light'
            : (settings.themeMode == ThemeMode.system ? 'system' : 'dark'),
        'board_theme': _mapBoardThemeWire(settings.boardTheme),
        'piece_style': settings.pieceSet.name,
        'text_size': 'normal',
        'sound_enabled': settings.soundEnabled,
        'haptics_enabled': settings.hapticsEnabled,
        'show_coordinates': settings.showCoordinates,
        'show_eval_bar': settings.showEvalBarInPlay,
        'puzzle_retry_after_mistake': settings.puzzleRetryAfterMistake,
        'voice_coach_enabled': settings.voiceCoachEnabled,
        'voice_auto_read': settings.voiceAutoRead,
        'reduce_motion': settings.reduceVisualEffects,
        'blindfold_training': settings.blindfoldTrainingEnabled,
        'adaptive_puzzles': true,
        'cloud_eval_enabled': settings.cloudEvalEnabled,
        'daily_reminder_enabled': settings.dailyReminderEnabled,
        'daily_reminder_hour': settings.dailyReminderHour,
        'has_completed_onboarding':
            settings.hasCompletedOnboarding || state.placementCompleted || state.xp > 0,
        'preferred_focus': settings.preferredFocus,
        'active_online_platform': settings.lichessUsername.isNotEmpty
            ? 'lichess'
            : (settings.chessComUsername.isNotEmpty ? 'chesscom' : ''),
        'lichess_username': settings.lichessUsername,
        'chesscom_username': settings.chessComUsername,
        'ai_provider': settings.aiProvider.wireName,
        'ai_model': settings.aiModel,
        'ai_custom_endpoint': settings.aiCustomEndpoint,
        'play_mode': settings.playMode,
        'display_name': settings.displayName,
      },
      'rank_progress': {
        'current_rank': rankSlugs[rankIndex],
        'rank_index': rankIndex,
        'passed_rank_tests': state.passedRankTests,
        'completed_cups': const <String>[],
        'updated_at': rankUpdatedAt,
      },
      'player_card_rarity': {
        'tier_key': rarity.key,
        'tier_index': rarity.tierIndex,
        'updated_at': rarityUpdatedAt,
      },
      'training_plan': {
        'preferred_focus': settings.preferredFocus,
        'effective_elo': state.effectiveElo,
        'skill_tier': SkillCalibrator.classifySkillTierSlug(state.effectiveElo),
        'focus_domain': 'balanced',
        'daily_puzzle_goal': 5,
        'target_daily_minutes': 15,
        'target_daily_lessons': 2,
        'projected_elo_90d': projection.projectedElo90d,
        'updated_at': trainingPlanUpdatedAt,
      },
      'placement_result': {
        'completed': state.placementCompleted,
        'score': state.placementScore,
        'max_score': kProficiencyQuestions.length,
        'estimated_elo': state.placementEstimatedElo,
        'starting_section': PlacementTestHelper.startingSectionForElo(
          state.effectiveElo,
        ),
        'completed_at': placementCompletedAt,
      },
    };
  }

  // Wire names live on the enum (lib/core/theme/app_theme.dart) so new board
  // palettes sync without touching this file.
  static String _mapBoardThemeWire(BoardThemeOption opt) => opt.wireName;

  /// Registers a permanent ChessMind Email + Password account and losslessly
  /// merges current local/guest progress into it.
  Future<ChessMindApiResult<ApiAuthResponse>> registerAccount({
    required String email,
    required String password,
    String displayName = '',
  }) async {
    final client = ref.read(chessMindApiClientProvider);
    final settings = ref.read(settingsProvider);
    final guestToken =
        settings.accountType == 'guest' && settings.serverApiKey.isNotEmpty
            ? settings.serverApiKey
            : null;
    final res = await client.registerAccount(
      email: email,
      password: password,
      displayName: displayName,
      deviceId: _ensureDeviceId(),
      guestToken: guestToken,
      clientState: buildSyncStatePayload(),
    );
    if (res.success && res.data != null) {
      final settingsNotifier = ref.read(settingsProvider.notifier);
      settingsNotifier.applyAuthSession(res.data!);
      settingsNotifier.completeOnboarding();
      if (res.data!.mergedState != null) {
        await applyMergedServerState(
          res.data!.mergedState!,
          res.data!.serverUpdatedAt,
        );
      }
    }
    return res;
  }

  /// Signs into an existing ChessMind account and losslessly union-merges any
  /// local/guest progress on this device with the account's cloud state.
  Future<ChessMindApiResult<ApiAuthResponse>> loginAccount({
    required String email,
    required String password,
  }) async {
    final client = ref.read(chessMindApiClientProvider);
    final settings = ref.read(settingsProvider);
    final guestToken =
        settings.accountType == 'guest' && settings.serverApiKey.isNotEmpty
            ? settings.serverApiKey
            : null;
    final res = await client.loginAccount(
      email: email,
      password: password,
      deviceId: _ensureDeviceId(),
      guestToken: guestToken,
      clientState: buildSyncStatePayload(),
    );
    if (res.success && res.data != null) {
      final settingsNotifier = ref.read(settingsProvider.notifier);
      settingsNotifier.applyAuthSession(res.data!);
      settingsNotifier.completeOnboarding();
      if (res.data!.mergedState != null) {
        await applyMergedServerState(
          res.data!.mergedState!,
          res.data!.serverUpdatedAt,
        );
      }
    }
    return res;
  }

  /// Recovers an account password using the one-time `CM-XXXX-XXXX-XXXX` code.
  Future<ChessMindApiResult<ApiAuthResponse>> recoverAccountPassword({
    required String email,
    required String recoveryCode,
    required String newPassword,
  }) async {
    final client = ref.read(chessMindApiClientProvider);
    final res = await client.recoverPassword(
      email: email,
      recoveryCode: recoveryCode,
      newPassword: newPassword,
      deviceId: _ensureDeviceId(),
    );
    if (res.success && res.data != null) {
      ref.read(settingsProvider.notifier).applyAuthSession(res.data!);
      await syncNow();
    }
    return res;
  }

  Future<ChessMindApiResult<ApiAuthResponse>> confirmEmailPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final client = ref.read(chessMindApiClientProvider);
    final res = await client.confirmPasswordReset(
      email: email,
      code: code,
      newPassword: newPassword,
      deviceId: _ensureDeviceId(),
    );
    if (res.success && res.data != null) {
      ref.read(settingsProvider.notifier).applyAuthSession(res.data!);
      ref.read(settingsProvider.notifier).completeOnboarding();
      await syncNow();
    }
    return res;
  }

  Future<ChessMindApiResult<ApiAuthResponse>> signInWithOAuth({
    required String provider,
    required String idToken,
    String? displayName,
  }) async {
    final client = ref.read(chessMindApiClientProvider);
    final settings = ref.read(settingsProvider);
    final guestToken =
        settings.accountType == 'guest' && settings.serverApiKey.isNotEmpty
            ? settings.serverApiKey
            : null;
    final payload = buildSyncStatePayload();
    final res = provider == 'apple'
        ? await client.loginWithAppleToken(
            identityToken: idToken,
            displayName: displayName,
            deviceId: _ensureDeviceId(),
            guestToken: guestToken,
            clientState: payload,
          )
        : await client.loginWithGoogleIdToken(
            idToken: idToken,
            deviceId: _ensureDeviceId(),
            guestToken: guestToken,
            clientState: payload,
          );
    if (res.success && res.data != null) {
      final settingsNotifier = ref.read(settingsProvider.notifier);
      settingsNotifier.applyAuthSession(res.data!);
      settingsNotifier.completeOnboarding();
      if (res.data!.mergedState != null) {
        await applyMergedServerState(
          res.data!.mergedState!,
          res.data!.serverUpdatedAt,
        );
      } else {
        await syncNow();
      }
    }
    return res;
  }

  Future<ChessMindApiResult<bool>> changeAccountPassword({
    required String currentPassword,
    required String newPassword,
  }) {
    return ref.read(chessMindApiClientProvider).changePassword(
          currentPassword: currentPassword,
          newPassword: newPassword,
        );
  }

  /// Logs out of the registered account back to an automatic Guest Session.
  /// When [clearLocalData] is true, wipes local stats, games, and account
  /// handles so another user can start cleanly on this device.
  Future<void> logoutAccount({bool clearLocalData = false}) async {
    final client = ref.read(chessMindApiClientProvider);
    await client.logout();
    ref.read(settingsProvider.notifier).clearAuthToGuest();
    if (clearLocalData) {
      resetAll();
      ref.read(settingsProvider.notifier).clearAccountIdentityAndOnboarding();
    }
    await client.ensureSession();
  }

  /// Permanently deletes the server account (store-policy in-app deletion),
  /// then wipes local progress so the next session starts as a fresh guest.
  /// Returns false if the server call failed, in which case nothing local is
  /// removed.
  Future<bool> deleteAccountAndData() async {
    final client = ref.read(chessMindApiClientProvider);
    final res = await client.deleteAccount();
    if (!res.success) return false;
    resetAll();
    ref.read(settingsProvider.notifier).clearAuthToGuest();
    return true;
  }

  /// Pushes local state to `/v1/sync` and merges the authoritative server state.
  /// On `401`/`403` or offline errors, local `SharedPreferences` state is preserved untouched.
  Future<ChessMindApiResult<ApiSyncResponse>> syncNow() async {
    final inflight = _syncInFlight;
    if (inflight != null) return inflight;
    final run = _doSyncNow();
    _syncInFlight = run;
    try {
      return await run;
    } finally {
      if (identical(_syncInFlight, run)) {
        _syncInFlight = null;
      }
    }
  }

  Future<ChessMindApiResult<ApiSyncResponse>> _doSyncNow() async {
    final client = ref.read(chessMindApiClientProvider);
    final res = await client.pushSync(
      deviceId: _ensureDeviceId(),
      statePayload: buildSyncStatePayload(),
    );
    if (!res.success || res.data == null) {
      return res;
    }

    await applyMergedServerState(res.data!.state, res.data!.serverUpdatedAt);
    return res;
  }

  Future<ChessMindApiResult<ApiSyncResponse>> pullFromServer() async {
    final client = ref.read(chessMindApiClientProvider);
    final res = await client.pullSync();
    if (!res.success || res.data == null) {
      return res;
    }
    if (res.data!.initialized) {
      await applyMergedServerState(res.data!.state, res.data!.serverUpdatedAt);
    }
    return res;
  }

  Future<void> applyMergedServerState(
    Map<String, dynamic> serverState,
    String? serverUpdatedAt,
  ) async {
    await _prefs.setString(_kPeerSyncSnapshot, jsonEncode(serverState));

    final nextXp = math.max(state.xp, (serverState['xp'] as num?)?.toInt() ?? 0);
    final nextStreakScore = math.max(
      state.streakScore,
      (serverState['streak_score'] as num?)?.toInt() ?? 0,
    );
    final lastDate = serverState['last_trained_date'] as String? ??
        state.lastTrainedDate;
    final lastRecovery = serverState['last_streak_recovery_date'] as String? ??
        state.lastStreakRecoveryDate;
    final srvPrefMoves = serverState['preferred_moves'];
    if (srvPrefMoves is Map) {
      final mergedPref = <String, String>{};
      final rawLocalPref = _prefs.getString('openings_preferred_moves');
      if (rawLocalPref != null && rawLocalPref.isNotEmpty) {
        try {
          final dec = jsonDecode(rawLocalPref);
          if (dec is Map<String, dynamic>) {
            for (final e in dec.entries) {
              if (e.value is String) mergedPref[e.key] = e.value as String;
            }
          }
        } catch (_) {}
      }
      for (final e in srvPrefMoves.entries) {
        if (e.value is String && (e.value as String).isNotEmpty) {
          mergedPref[e.key.toString()] = e.value as String;
        }
      }
      await _prefs.setString('openings_preferred_moves', jsonEncode(mergedPref));
    }
    final trainedDates = <String>{
      ...state.trainedDates,
      ...((serverState['trained_dates'] as List?)?.whereType<String>() ??
          const <String>[]),
    }.toList()
      ..sort();

    final nextActivity = Map<String, int>.from(state.dailyActivity);
    final srvAct = serverState['daily_activity'];
    if (srvAct is Map) {
      for (final e in srvAct.entries) {
        final k = e.key.toString();
        final v = (e.value as num?)?.toInt() ?? 0;
        nextActivity[k] = math.max(nextActivity[k] ?? 0, v);
      }
    }

    // Apply repertoire_ids union
    final localRep =
        _prefs.getStringList('openings_repertoire_ids') ?? const <String>[];
    final mergedRep = <String>{
      ...localRep,
      ...((serverState['repertoire_ids'] as List?)?.whereType<String>() ??
          const <String>[]),
    }.toList();
    if (mergedRep.isNotEmpty) {
      await _prefs.setStringList('openings_repertoire_ids', mergedRep);
    }

    // Apply learned_lines back into openings_sm2_cards
    final srvLearned = serverState['learned_lines'];
    if (srvLearned is Map) {
      final sm2Map = <String, dynamic>{};
      final rawExistingSm2 = _prefs.getString('openings_sm2_cards');
      if (rawExistingSm2 != null && rawExistingSm2.isNotEmpty) {
        try {
          final dec = jsonDecode(rawExistingSm2);
          if (dec is Map<String, dynamic>) sm2Map.addAll(dec);
        } catch (_) {}
      }
      for (final e in srvLearned.entries) {
        if (e.value is! Map<String, dynamic>) continue;
        final m = e.value as Map<String, dynamic>;
        final lineId = e.key.toString();
        if (m['deleted'] == true) {
          sm2Map.remove(lineId);
          continue;
        }
        final nextDueSec = (m['next_due_utc'] as num?)?.toInt() ?? 0;
        final dueAtIso = nextDueSec > 0
            ? DateTime.fromMillisecondsSinceEpoch(
                nextDueSec * 1000,
                isUtc: true,
              ).toIso8601String()
            : '';
        sm2Map[lineId] = {
          'lineId': lineId,
          'repetitions': (m['repetitions'] as num?)?.toInt() ?? 0,
          'intervalDays': (m['interval_days'] as num?)?.toInt() ?? 0,
          'easeFactor': (m['ease_factor'] as num?)?.toDouble() ?? 2.5,
          'dueAtIso': dueAtIso,
          'totalReviews': (m['total_reviews'] as num?)?.toInt() ?? 0,
          'correctReviews': (m['correct_reviews'] as num?)?.toInt() ?? 0,
          if (m['sm2_updated_at'] != null)
            'updatedAtIso': m['sm2_updated_at'],
        };
      }
      await _prefs.setString('openings_sm2_cards', jsonEncode(sm2Map));
    }

    // Apply custom_lines (excluding deleted tombstones)
    final srvCustomLines = serverState['custom_lines'];
    if (srvCustomLines is List) {
      final activeLines = <Map<String, dynamic>>[];
      for (final item in srvCustomLines) {
        if (item is! Map<String, dynamic>) continue;
        if (item['deleted'] == true) continue;
        final id = item['id'] as String? ?? '';
        if (id.isEmpty) continue;
        final rawCat = item['category'] as String? ?? 'custom';
        activeLines.add({
          'id': id,
          'eco': item['eco'] as String? ?? 'A00',
          'nameAr': item['name_ar'] as String? ?? 'خط مخصص',
          'nameEn': item['name_en'] as String? ?? 'Custom Line',
          'side': (item['player_side'] as String?) == 'b' ? 'b' : 'w',
          'category': rawCat == 'semi_open' ? 'semiOpen' : rawCat,
          'movesUci': List<String>.from(item['moves_uci'] as List? ?? const []),
          'movesSan': List<String>.from(item['moves_san'] as List? ?? const []),
          'ideaAr': item['idea_ar'] as String? ?? '',
          'ideaEn': item['idea_en'] as String? ?? '',
          'keyTrapAr': item['key_trap_ar'] as String? ?? '',
          'keyTrapEn': item['key_trap_en'] as String? ?? '',
          'difficulty': (item['difficulty'] as num?)?.toInt() ?? 1,
          'isCustom': true,
          if (item['updated_at'] != null) 'updatedAtIso': item['updated_at'],
        });
      }
      await _prefs.setString('openings_custom_lines', jsonEncode(activeLines));
    }

    // Apply line_notes
    final srvNotes = serverState['line_notes'];
    if (srvNotes is Map<String, dynamic>) {
      await _prefs.setString(_kLineNotes, jsonEncode(srvNotes));
    }

    final solved = <String>{
      ...state.puzzlesSolvedIds,
      ...((serverState['solved_puzzles'] as List?)?.whereType<String>() ??
          const <String>[]),
    };

    final courseProg = serverState['course_progress'] as Map<String, dynamic>?;
    final lessons = <String>{
      ...state.completedLessonIds,
      ...((courseProg?['completed_lessons'] as List?)?.whereType<String>() ??
          const <String>[]),
    };
    final checkpoints = <String>{
      ...state.completedCheckpointIds,
      ...((courseProg?['completed_checkpoints'] as List?)
              ?.whereType<String>() ??
          const <String>[]),
    };

    final endgames = <String>{...state.completedEndgameIds};
    final srvEndgames = serverState['endgame_progress'];
    if (srvEndgames is Map) {
      for (final e in srvEndgames.entries) {
        if (e.value is Map && (e.value as Map)['mastered'] == true) {
          endgames.add(e.key.toString());
        }
      }
    }

    // Apply mistake_cards and remove `deleted: true` tombstones
    final nextCards = Map<String, PersonalMistakeCard>.from(state.mistakeCards);
    final srvCards = serverState['mistake_cards'];
    if (srvCards is Map) {
      for (final e in srvCards.entries) {
        if (e.value is Map<String, dynamic>) {
          final card =
              PersonalMistakeCard.fromJson(e.value as Map<String, dynamic>);
          if (card.deleted) {
            nextCards.remove(card.canonicalKey);
          } else {
            nextCards[card.canonicalKey] = card;
          }
        }
      }
    }

    final pStats = serverState['profile_stats'] as Map<String, dynamic>?;
    final nextPuzzleElo =
        (pStats?['puzzle_elo'] as num?)?.toInt().clamp(100, 2800) ??
            state.puzzleElo;
    final nextPuzzleStreak =
        (pStats?['puzzle_streak'] as num?)?.toInt().clamp(0, 10000) ??
            state.puzzleStreak;
    final nextBestStreak = math.max(
      state.bestStreak,
      (pStats?['best_streak'] as num?)?.toInt() ?? 0,
    );
    final nextRushBest = math.max(
      state.puzzleRushBest,
      (pStats?['puzzle_rush_best'] as num?)?.toInt() ?? 0,
    );
    final nextVision = math.max(
      state.bestVisionScore,
      (pStats?['best_vision_score'] as num?)?.toInt() ?? 0,
    );
    final nextReviewed = math.max(
      state.gamesReviewedCount,
      (pStats?['games_reviewed_count'] as num?)?.toInt() ?? 0,
    );
    final nextFlash = math.max(
      state.flashReviewsCompleted,
      (pStats?['flash_reviews_completed'] as num?)?.toInt() ?? 0,
    );

    // Apply profile_stats.saved_games (filtering deleted tombstones)
    var nextSavedGames = List<SavedGame>.from(state.savedGames);
    final srvGames = pStats?['saved_games'];
    if (srvGames is List) {
      final previousGames = List<SavedGame>.from(nextSavedGames);
      final byId = <String, SavedGame>{
        for (final g in nextSavedGames) g.id: g,
      };
      final updatedGames = <SavedGame>[];
      for (final raw in srvGames) {
        if (raw is! Map<String, dynamic>) continue;
        final id = raw['id'] as String? ?? '';
        if (id.isEmpty) continue;
        if (raw['deleted'] == true) {
          byId.remove(id);
          _recordDeletedGameTombstone(id);
          continue;
        }
        _removeDeletedGameTombstones([id]);
        final g = SavedGame.fromJson(raw);
        final stamped = SavedGame(
          id: g.id,
          title: g.title,
          white: g.white,
          black: g.black,
          result: g.result,
          pgn: g.pgn,
          playedAtIso: normalizeUtcIso(g.playedAtIso),
          mode: normalizeGameModeWire(g.mode),
          moveCount: g.moveCount,
          updatedAtIso: normalizeUtcIso(g.updatedAtIso),
        );
        byId[id] = stamped;
        updatedGames.add(stamped);
      }
      nextSavedGames = byId.values.toList()
        ..sort((a, b) => b.playedAtIso.compareTo(a.playedAtIso));
      if (nextSavedGames.length > 100) {
        nextSavedGames = nextSavedGames.take(100).toList();
      }
      await _persistGamesV2Async(
        nextSavedGames,
        previousGames: previousGames,
        updatedGames: updatedGames,
      );
    }

    // Apply portable settings while strictly preserving local secrets
    final srvSettings = serverState['settings'];
    if (srvSettings is Map<String, dynamic>) {
      await ref.read(settingsProvider.notifier).applySyncedSettings(srvSettings);
    }
    await ref.read(settingsProvider.notifier).applySyncedAppearance(
          accentTheme: serverState['accent_theme'] as String?,
          appIcon: serverState['app_icon'] as String?,
        );

    final rankProg = serverState['rank_progress'] as Map<String, dynamic>?;
    final nextPassedRankTests = math.max(
      state.passedRankTests,
      (rankProg?['passed_rank_tests'] as num?)?.toInt() ?? 0,
    );

    final nextBossProgress =
        Map<String, BossStageProgress>.from(state.bossProgress);
    final srvBoss = serverState['boss_progress'];
    if (srvBoss is Map) {
      for (final entry in srvBoss.entries) {
        if (entry.value is! Map) continue;
        final raw = Map<String, dynamic>.from(entry.value as Map);
        final cur = nextBossProgress[entry.key] ??
            BossStageProgress(unlocked: entry.key == 'hex_king');
        final srvBest = (raw['best_turns'] as num?)?.toInt() ?? 0;
        final mergedBest = (cur.bestTurns > 0 && srvBest > 0)
            ? math.min(cur.bestTurns, srvBest)
            : math.max(cur.bestTurns, srvBest);
        nextBossProgress[entry.key.toString()] = BossStageProgress(
          unlocked: cur.unlocked || (raw['unlocked'] == true),
          easyWon: cur.easyWon || (raw['easy_won'] == true),
          mediumWon: cur.mediumWon || (raw['medium_won'] == true),
          hardWon: cur.hardWon || (raw['hard_won'] == true),
          bestTurns: mergedBest,
        );
      }
    }
    nextBossProgress.putIfAbsent(
      'hex_king',
      () => const BossStageProgress(unlocked: true),
    );
    const bossOrder = [
      'hex_king',
      'alien_pawn',
      'arcane_boss',
      'alien_ufo',
      'the_wall',
    ];
    for (var i = 0; i + 1 < bossOrder.length; i++) {
      final st = nextBossProgress[bossOrder[i]];
      if (st != null && (st.easyWon || st.mediumWon || st.hardWon)) {
        final nextKey = bossOrder[i + 1];
        final nextVal = nextBossProgress[nextKey] ?? const BossStageProgress();
        if (!nextVal.unlocked) {
          nextBossProgress[nextKey] = nextVal.copyWith(unlocked: true);
        }
      }
    }

    final placement = serverState['placement_result'] as Map<String, dynamic>?;
    final srvPlacementDone = placement?['completed'] == true;
    final nextPlacementDone = state.placementCompleted || srvPlacementDone;
    final nextPlacementScore = state.placementScore ??
        (srvPlacementDone ? (placement?['score'] as num?)?.toInt() : null);
    final nextPlacementElo = state.placementEstimatedElo ??
        (srvPlacementDone
            ? (placement?['estimated_elo'] as num?)?.toInt()
            : null);

    final syncStamp =
        serverUpdatedAt ?? DateTime.now().toUtc().toIso8601String();
    final nextRepCount = math.max(state.repertoireLinesCount, mergedRep.length);

    await _prefs.setInt(_kXp, nextXp);
    await _prefs.setInt(_kStreakScore, nextStreakScore);
    if (lastDate != null) await _prefs.setString(_kLastTrainedDate, lastDate);
    if (lastRecovery != null) {
      await _prefs.setString(_kLastStreakRecovery, lastRecovery);
    }
    await _prefs.setStringList(_kTrainedDates, trainedDates);
    await _prefs.setString(_kDailyActivity, jsonEncode(nextActivity));
    await _prefs.setStringList(_kSolved, solved.toList());
    await _prefs.setStringList(_kLessonsDone, lessons.toList());
    await _prefs.setStringList(_kCheckpointsDone, checkpoints.toList());
    await _prefs.setStringList(_kEndgames, endgames.toList());
    await _prefs.setInt(_kRepertoireCount, nextRepCount);
    _persistMistakeCards(nextCards);
    await _prefs.setInt(_kElo, nextPuzzleElo);
    await _prefs.setInt(_kStreak, nextPuzzleStreak);
    if (pStats?['puzzle_elo_updated_at'] is String) {
      await _prefs.setString(
        _kPuzzleEloUpdatedAt,
        pStats!['puzzle_elo_updated_at'] as String,
      );
    }
    await _prefs.setInt(_kBestStreak, nextBestStreak);
    await _prefs.setInt(_kPuzzleRushBest, nextRushBest);
    await _prefs.setInt(_kBestVision, nextVision);
    await _prefs.setInt(_kGamesReviewed, nextReviewed);
    await _prefs.setInt(_kFlashReviews, nextFlash);
    await _prefs.setInt(_kPassedRankTests, nextPassedRankTests);
    await _prefs.setString(
      _kBossProgress,
      jsonEncode({
        for (final e in nextBossProgress.entries) e.key: e.value.toJson(),
      }),
    );
    await _prefs.setBool(_kPlacementDone, nextPlacementDone);
    if (nextPlacementScore != null) {
      await _prefs.setInt(_kPlacementScore, nextPlacementScore);
    }
    if (nextPlacementElo != null) {
      await _prefs.setInt(_kPlacementElo, nextPlacementElo);
    }
    if (placement?['completed_at'] is String) {
      await _prefs.setString(
        _kPlacementCompletedAt,
        placement!['completed_at'] as String,
      );
    }
    await _prefs.setBool(_kSyncDirty, false);
    await _prefs.setString(_kLastSyncIso, syncStamp);

    state = state.copyWith(
      xp: nextXp,
      streakScore: nextStreakScore,
      lastTrainedDate: lastDate,
      lastStreakRecoveryDate: lastRecovery,
      trainedDates: trainedDates,
      dailyActivity: nextActivity,
      puzzlesSolvedIds: solved,
      completedLessonIds: lessons,
      completedCheckpointIds: checkpoints,
      completedEndgameIds: endgames,
      savedGames: nextSavedGames,
      repertoireLinesCount: nextRepCount,
      mistakeCards: nextCards,
      puzzleElo: nextPuzzleElo,
      puzzleStreak: nextPuzzleStreak,
      bestStreak: nextBestStreak,
      puzzleRushBest: nextRushBest,
      bestVisionScore: nextVision,
      gamesReviewedCount: nextReviewed,
      flashReviewsCompleted: nextFlash,
      passedRankTests: nextPassedRankTests,
      bossProgress: nextBossProgress,
      placementCompleted: nextPlacementDone,
      placementScore: nextPlacementScore,
      placementEstimatedElo: nextPlacementElo,
      pendingSyncDirty: false,
      lastSyncIso: syncStamp,
    );
  }

  String exportBackupJson() {
    final payload = <String, dynamic>{
      'schema': 1,
      'app': 'ChessMind',
      'exportedAtIso': DateTime.now().toUtc().toIso8601String(),
      'stats': {
        'puzzleElo': state.puzzleElo,
        'puzzleStreak': state.puzzleStreak,
        'bestStreak': state.bestStreak,
        'puzzlesSolvedIds': state.puzzlesSolvedIds.toList(),
        'completedEndgameIds': state.completedEndgameIds.toList(),
        'savedGames': state.savedGames.map((g) => g.toJson()).toList(),
        'xp': state.xp,
        'dailyActivity': state.dailyActivity,
        'completedLessonIds': state.completedLessonIds.toList(),
        'completedCheckpointIds': state.completedCheckpointIds.toList(),
        'puzzleRushBest': state.puzzleRushBest,
        'gamesReviewedCount': state.gamesReviewedCount,
        'flashReviewsCompleted': state.flashReviewsCompleted,
        'repertoireLinesCount': state.repertoireLinesCount,
        'mistakeCards': state.mistakeCards.map(
          (k, v) => MapEntry(k, v.toLocalJson()),
        ),
        'placementCompleted': state.placementCompleted,
        'placementScore': state.placementScore,
        'placementEstimatedElo': state.placementEstimatedElo,
        'streakScore': state.streakScore,
        'lastTrainedDate': state.lastTrainedDate,
        'lastStreakRecoveryDate': state.lastStreakRecoveryDate,
        'trainedDates': state.trainedDates,
        'bestVisionScore': state.bestVisionScore,
        'passedRankTests': state.passedRankTests,
        'bossProgress': {
          for (final e in state.bossProgress.entries) e.key: e.value.toJson(),
        },
        'bossDailyReplayDate': state.bossDailyReplayDate,
        'bossDailyReplayXpCount': state.bossDailyReplayXpCount,
      },
      'openings': {
        'repertoireIds': _prefs.getStringList('openings_repertoire_ids'),
        'sm2Cards': _prefs.getString('openings_sm2_cards'),
        'customLines': _prefs.getString('openings_custom_lines'),
        'preferredMoves': _prefs.getString('openings_preferred_moves'),
        'lineNotes': _prefs.getString(_kLineNotes),
      },
      'settings': {
        'locale': _prefs.getString('settings_locale'),
        'theme': _prefs.getInt('settings_theme'),
        'board': _prefs.getInt('settings_board'),
        'piece': _prefs.getInt('settings_piece'),
        'lichessUsername': _prefs.getString('settings_lichess_user'),
        'chessComUsername': _prefs.getString('settings_chesscom_user'),
      },
    };
    return jsonEncode(payload);
  }

  Future<bool> importBackupJson(String rawJson) async {
    try {
      final decoded = jsonDecode(rawJson.trim());
      if (decoded is! Map<String, dynamic>) return false;
      if (decoded['schema'] != 1 || decoded['app'] != 'ChessMind') return false;
      final statsMap = decoded['stats'];
      if (statsMap is! Map<String, dynamic>) return false;

      if (statsMap['puzzleElo'] is int) {
        await _prefs.setInt(
          _kElo,
          (statsMap['puzzleElo'] as int).clamp(100, 2800),
        );
      }
      if (statsMap['puzzleStreak'] is int) {
        await _prefs.setInt(_kStreak, statsMap['puzzleStreak'] as int);
      }
      if (statsMap['bestStreak'] is int) {
        await _prefs.setInt(_kBestStreak, statsMap['bestStreak'] as int);
      }
      if (statsMap['puzzlesSolvedIds'] is List) {
        await _prefs.setStringList(
          _kSolved,
          List<String>.from(statsMap['puzzlesSolvedIds'] as List),
        );
      }
      if (statsMap['completedEndgameIds'] is List) {
        await _prefs.setStringList(
          _kEndgames,
          List<String>.from(statsMap['completedEndgameIds'] as List),
        );
      }
      if (statsMap['savedGames'] is List) {
        final imported = (statsMap['savedGames'] as List)
            .whereType<Map<String, dynamic>>()
            .map(SavedGame.fromJson)
            .toList();
        await _persistGamesV2Async(
          imported,
          previousGames: state.savedGames,
          updatedGames: imported,
        );
      }
      if (statsMap['xp'] is int) {
        await _prefs.setInt(_kXp, statsMap['xp'] as int);
      }
      if (statsMap['dailyActivity'] is Map) {
        await _prefs.setString(
          _kDailyActivity,
          jsonEncode(statsMap['dailyActivity']),
        );
      }
      if (statsMap['completedLessonIds'] is List) {
        await _prefs.setStringList(
          _kLessonsDone,
          List<String>.from(statsMap['completedLessonIds'] as List),
        );
      }
      if (statsMap['completedCheckpointIds'] is List) {
        await _prefs.setStringList(
          _kCheckpointsDone,
          List<String>.from(statsMap['completedCheckpointIds'] as List),
        );
      }
      if (statsMap['puzzleRushBest'] is int) {
        await _prefs.setInt(
          _kPuzzleRushBest,
          statsMap['puzzleRushBest'] as int,
        );
      }
      if (statsMap['gamesReviewedCount'] is int) {
        await _prefs.setInt(
          _kGamesReviewed,
          statsMap['gamesReviewedCount'] as int,
        );
      }
      if (statsMap['flashReviewsCompleted'] is int) {
        await _prefs.setInt(
          _kFlashReviews,
          statsMap['flashReviewsCompleted'] as int,
        );
      }
      if (statsMap['repertoireLinesCount'] is int) {
        await _prefs.setInt(
          _kRepertoireCount,
          statsMap['repertoireLinesCount'] as int,
        );
      }
      if (statsMap['mistakeCards'] is Map) {
        final cardsMap = <String, dynamic>{};
        for (final entry in (statsMap['mistakeCards'] as Map).entries) {
          if (entry.value is Map) {
            cardsMap[entry.key.toString()] =
                Map<String, dynamic>.from(entry.value as Map);
          }
        }
        await _prefs.setString(_kMistakeCards, jsonEncode(cardsMap));
      }
      if (statsMap['placementCompleted'] is bool) {
        await _prefs.setBool(
          _kPlacementDone,
          statsMap['placementCompleted'] as bool,
        );
      }
      if (statsMap['placementScore'] is int) {
        await _prefs.setInt(
          _kPlacementScore,
          statsMap['placementScore'] as int,
        );
      }
      if (statsMap['placementEstimatedElo'] is int) {
        await _prefs.setInt(
          _kPlacementElo,
          (statsMap['placementEstimatedElo'] as int).clamp(100, 2800),
        );
      }
      if (statsMap['streakScore'] is int) {
        await _prefs.setInt(_kStreakScore, statsMap['streakScore'] as int);
      }
      if (statsMap['lastTrainedDate'] is String) {
        await _prefs.setString(
          _kLastTrainedDate,
          statsMap['lastTrainedDate'] as String,
        );
      }
      if (statsMap['lastStreakRecoveryDate'] is String) {
        await _prefs.setString(
          _kLastStreakRecovery,
          statsMap['lastStreakRecoveryDate'] as String,
        );
      }
      if (statsMap['trainedDates'] is List) {
        await _prefs.setStringList(
          _kTrainedDates,
          (statsMap['trainedDates'] as List).map((e) => e.toString()).toList(),
        );
      }
      if (statsMap['bestVisionScore'] is int) {
        await _prefs.setInt(_kBestVision, statsMap['bestVisionScore'] as int);
      }
      if (statsMap['passedRankTests'] is int) {
        await _prefs.setInt(
          _kPassedRankTests,
          statsMap['passedRankTests'] as int,
        );
      }
      if (statsMap['bossProgress'] is Map) {
        await _prefs.setString(
          _kBossProgress,
          jsonEncode(statsMap['bossProgress']),
        );
      }
      if (statsMap['bossDailyReplayDate'] is String) {
        await _prefs.setString(
          _kBossDailyReplayDate,
          statsMap['bossDailyReplayDate'] as String,
        );
      }
      if (statsMap['bossDailyReplayXpCount'] is int) {
        await _prefs.setInt(
          _kBossDailyReplayCount,
          statsMap['bossDailyReplayXpCount'] as int,
        );
      }

      final openings = decoded['openings'];
      if (openings is Map<String, dynamic>) {
        if (openings['repertoireIds'] is List) {
          await _prefs.setStringList(
            'openings_repertoire_ids',
            List<String>.from(openings['repertoireIds'] as List),
          );
        }
        if (openings['sm2Cards'] is String) {
          await _prefs.setString(
            'openings_sm2_cards',
            openings['sm2Cards'] as String,
          );
        }
        if (openings['customLines'] is String) {
          await _prefs.setString(
            'openings_custom_lines',
            openings['customLines'] as String,
          );
        }
        if (openings['preferredMoves'] is String) {
          await _prefs.setString(
            'openings_preferred_moves',
            openings['preferredMoves'] as String,
          );
        }
        if (openings['lineNotes'] is String) {
          await _prefs.setString(_kLineNotes, openings['lineNotes'] as String);
        }
      }

      final settingsMap = decoded['settings'];
      if (settingsMap is Map<String, dynamic>) {
        if (settingsMap['locale'] is String) {
          await _prefs.setString(
            'settings_locale',
            settingsMap['locale'] as String,
          );
        }
        if (settingsMap['theme'] is int) {
          await _prefs.setInt('settings_theme', settingsMap['theme'] as int);
        }
        if (settingsMap['board'] is int) {
          await _prefs.setInt('settings_board', settingsMap['board'] as int);
        }
        if (settingsMap['piece'] is int) {
          await _prefs.setInt('settings_piece', settingsMap['piece'] as int);
        }
        if (settingsMap['lichessUsername'] is String) {
          await _prefs.setString(
            'settings_lichess_user',
            settingsMap['lichessUsername'] as String,
          );
        }
        if (settingsMap['chessComUsername'] is String) {
          await _prefs.setString(
            'settings_chesscom_user',
            settingsMap['chessComUsername'] as String,
          );
        }
        ref.invalidate(settingsProvider);
      }

      _markDirty();
      ref.invalidateSelf();
      return true;
    } catch (_) {
      return false;
    }
  }

  void resetAll() {
    state = const UserStats(
      bossProgress: {'hex_king': BossStageProgress(unlocked: true)},
    );
    _prefs.remove(_kElo);
    _prefs.remove(_kStreak);
    _prefs.remove(_kBestStreak);
    _prefs.remove(_kSolved);
    _prefs.remove(_kEndgames);
    _prefs.remove(_kGames);
    _prefs.remove(_kGamesMetaIndex);
    for (final k in _prefs.getKeys().where((k) => k.startsWith(kGamePgnKeyPrefix)).toList()) {
      _prefs.remove(k);
    }
    _prefs.remove(_kXp);
    _prefs.remove(_kDailyActivity);
    _prefs.remove(_kLessonsDone);
    _prefs.remove(_kCheckpointsDone);
    _prefs.remove(_kPuzzleRushBest);
    _prefs.remove(_kGamesReviewed);
    _prefs.remove(_kFlashReviews);
    _prefs.remove(_kRepertoireCount);
    _prefs.remove(_kStreakScore);
    _prefs.remove(_kLastTrainedDate);
    _prefs.remove(_kLastStreakRecovery);
    _prefs.remove(_kTrainedDates);
    _prefs.remove(_kMistakeCards);
    _prefs.remove(_kPlacementDone);
    _prefs.remove(_kPlacementScore);
    _prefs.remove(_kPlacementElo);
    _prefs.remove(_kBestVision);
    _prefs.remove(_kPassedRankTests);
    _prefs.remove(_kBossProgress);
    _prefs.remove(_kBossDailyReplayDate);
    _prefs.remove(_kBossDailyReplayCount);
    _prefs.remove(_kPeerSyncSnapshot);
    _prefs.remove(_kLineNotes);
    _prefs.remove(_kDeletedGameTombstones);
    _prefs.remove(_kPuzzleEloUpdatedAt);
    _prefs.remove(_kPlacementCompletedAt);
    _prefs.remove(_kCourseProgressUpdatedAt);
    _prefs.remove(_kRankUpdatedAt);
    _prefs.remove(_kRarityUpdatedAt);
    _prefs.remove(_kTrainingPlanUpdatedAt);
    _prefs.remove(_kPuzzleSrs);
    _prefs.remove(_kPriorityEndgameDrills);
    _prefs.remove(_kDailyPuzzlesDate);
    _prefs.remove(_kDailyPuzzlesCount);
    _prefs.remove('puzzles_rated_attempt_ids');
    _prefs.remove(_kSyncDirty);
    _prefs.remove(_kLastSyncIso);
  }

  double _pow10(double exp) => math.pow(10, exp).toDouble();
}

final userStatsProvider = NotifierProvider<UserStatsNotifier, UserStats>(
  UserStatsNotifier.new,
);
