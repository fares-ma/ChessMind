import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/profile/player_rarity.dart';
import '../../features/profile/ranks_and_badges.dart';
import '../../features/train/mistake_flashcards_service.dart';
import '../../features/train/placement_and_roadmap.dart';
import '../audio/chess_sound_service.dart';
import '../network/chessmind_api_client.dart';
import '../services/app_icon_service.dart';
import '../services/external_ai_coach_service.dart';
import '../theme/app_theme.dart';

class SavedGame {
  const SavedGame({
    required this.id,
    required this.title,
    required this.white,
    required this.black,
    required this.result,
    required this.pgn,
    required this.playedAtIso,
    required this.mode,
    required this.moveCount,
    this.updatedAtIso,
  });

  final String id;
  final String title;
  final String white;
  final String black;
  final String result;
  final String pgn;
  final String playedAtIso;
  final String mode;
  final int moveCount;
  final String? updatedAtIso;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'white': white,
        'black': black,
        'result': result,
        'pgn': pgn,
        'playedAtIso': playedAtIso,
        'mode': mode,
        'moveCount': moveCount,
        if (updatedAtIso != null) 'updatedAtIso': updatedAtIso,
      };

  factory SavedGame.fromJson(Map<String, dynamic> json) => SavedGame(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? 'Chess Game',
        white: json['white'] as String? ?? 'White',
        black: json['black'] as String? ?? 'Black',
        result: json['result'] as String? ?? '*',
        pgn: json['pgn'] as String? ?? '',
        playedAtIso: json['playedAtIso'] as String? ??
            (json['played_at'] as String? ?? ''),
        mode: json['mode'] as String? ?? 'ai',
        moveCount:
            (json['moveCount'] as int?) ?? (json['move_count'] as int? ?? 0),
        updatedAtIso:
            json['updatedAtIso'] as String? ?? json['updated_at'] as String?,
      );
}

class AppSettings {
  const AppSettings({
    this.locale = const Locale('ar'),
    this.themeMode = ThemeMode.system,
    this.accentTheme = AppAccentTheme.appleObsidian,
    this.appIcon = AppIconOption.classic,
    this.boardTheme = BoardThemeOption.walnut,
    this.pieceSet = PieceSetOption.chessnut,
    this.soundEnabled = true,
    this.hapticsEnabled = true,
    this.showCoordinates = true,
    this.showEvalBarInPlay = true,
    this.voiceCoachEnabled = true,
    this.voiceAutoRead = false,
    this.lichessUsername = '',
    this.chessComUsername = '',
    this.cloudEvalEnabled = true,
    this.lichessApiToken = '',
    this.serverBaseUrl = ChessMindApiClient.defaultBaseUrl,
    this.serverApiKey = '',
    this.useCloudServer = false,
    this.blindfoldTrainingEnabled = false,
    this.dailyReminderEnabled = false,
    this.dailyReminderHour = 20,
    this.dailyReminderMinute = 0,
    this.aiProvider = ExternalAiProvider.none,
    this.aiApiKey = '',
    this.aiModel = '',
    this.aiCustomEndpoint = '',
    this.preferredFocus = 'openings',
    this.hasCompletedOnboarding = false,
    this.accountType = 'guest',
    this.accountEmail = '',
    this.displayName = '',
    this.playMode = 'coaching',
    this.reduceVisualEffects = false,
    this.puzzleRetryAfterMistake = true,
    this.showPossibleMoves = true,
    this.fastMoves = false,
    this.zenMode = false,
    this.colorBlindMode = false,
    this.autoCoachEnabled = true,
    this.cloudAiCoachEnabled = true,
  });

  final Locale locale;
  final ThemeMode themeMode;
  final AppAccentTheme accentTheme;
  final AppIconOption appIcon;
  final BoardThemeOption boardTheme;
  final PieceSetOption pieceSet;
  final bool soundEnabled;
  final bool hapticsEnabled;
  final bool showCoordinates;
  final bool showEvalBarInPlay;
  final bool voiceCoachEnabled;
  final bool voiceAutoRead;
  final String lichessUsername;
  final String chessComUsername;
  final bool cloudEvalEnabled;
  final String lichessApiToken;
  final String serverBaseUrl;
  final String serverApiKey;
  final bool useCloudServer;
  final bool blindfoldTrainingEnabled;
  final bool dailyReminderEnabled;
  final int dailyReminderHour;
  final int dailyReminderMinute;
  final ExternalAiProvider aiProvider;
  final String aiApiKey;
  final String aiModel;
  final String aiCustomEndpoint;
  final String preferredFocus;
  final bool hasCompletedOnboarding;
  final String accountType; // 'guest' | 'registered'
  final String accountEmail;
  final String displayName;
  final String playMode; // 'coaching' | 'match'
  final bool reduceVisualEffects;
  final bool puzzleRetryAfterMistake;
  final bool showPossibleMoves;
  final bool fastMoves;
  final bool zenMode;
  final bool colorBlindMode;
  final bool autoCoachEnabled;
  final bool cloudAiCoachEnabled;

  bool get isArabic => locale.languageCode == 'ar';
  bool get isRegisteredAccount => accountType == 'registered' && accountEmail.isNotEmpty;
  bool get isCoachingMode => playMode != 'match';

  AppSettings copyWith({
    Locale? locale,
    ThemeMode? themeMode,
    AppAccentTheme? accentTheme,
    AppIconOption? appIcon,
    BoardThemeOption? boardTheme,
    PieceSetOption? pieceSet,
    bool? soundEnabled,
    bool? hapticsEnabled,
    bool? showCoordinates,
    bool? showEvalBarInPlay,
    bool? voiceCoachEnabled,
    bool? voiceAutoRead,
    String? lichessUsername,
    String? chessComUsername,
    bool? cloudEvalEnabled,
    String? lichessApiToken,
    String? serverBaseUrl,
    String? serverApiKey,
    bool? useCloudServer,
    bool? blindfoldTrainingEnabled,
    bool? dailyReminderEnabled,
    int? dailyReminderHour,
    int? dailyReminderMinute,
    ExternalAiProvider? aiProvider,
    String? aiApiKey,
    String? aiModel,
    String? aiCustomEndpoint,
    String? preferredFocus,
    bool? hasCompletedOnboarding,
    String? accountType,
    String? accountEmail,
    String? displayName,
    String? playMode,
    bool? reduceVisualEffects,
    bool? puzzleRetryAfterMistake,
    bool? showPossibleMoves,
    bool? fastMoves,
    bool? zenMode,
    bool? colorBlindMode,
    bool? autoCoachEnabled,
    bool? cloudAiCoachEnabled,
  }) =>
      AppSettings(
        locale: locale ?? this.locale,
        themeMode: themeMode ?? this.themeMode,
        accentTheme: accentTheme ?? this.accentTheme,
        appIcon: appIcon ?? this.appIcon,
        boardTheme: boardTheme ?? this.boardTheme,
        pieceSet: pieceSet ?? this.pieceSet,
        soundEnabled: soundEnabled ?? this.soundEnabled,
        hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
        showCoordinates: showCoordinates ?? this.showCoordinates,
        showEvalBarInPlay: showEvalBarInPlay ?? this.showEvalBarInPlay,
        voiceCoachEnabled: voiceCoachEnabled ?? this.voiceCoachEnabled,
        voiceAutoRead: voiceAutoRead ?? this.voiceAutoRead,
        lichessUsername: lichessUsername ?? this.lichessUsername,
        chessComUsername: chessComUsername ?? this.chessComUsername,
        cloudEvalEnabled: cloudEvalEnabled ?? this.cloudEvalEnabled,
        lichessApiToken: lichessApiToken ?? this.lichessApiToken,
        serverBaseUrl: serverBaseUrl ?? this.serverBaseUrl,
        serverApiKey: serverApiKey ?? this.serverApiKey,
        useCloudServer: useCloudServer ?? this.useCloudServer,
        blindfoldTrainingEnabled:
            blindfoldTrainingEnabled ?? this.blindfoldTrainingEnabled,
        dailyReminderEnabled:
            dailyReminderEnabled ?? this.dailyReminderEnabled,
        dailyReminderHour: dailyReminderHour ?? this.dailyReminderHour,
        dailyReminderMinute: dailyReminderMinute ?? this.dailyReminderMinute,
        aiProvider: aiProvider ?? this.aiProvider,
        aiApiKey: aiApiKey ?? this.aiApiKey,
        aiModel: aiModel ?? this.aiModel,
        aiCustomEndpoint: aiCustomEndpoint ?? this.aiCustomEndpoint,
        preferredFocus: preferredFocus ?? this.preferredFocus,
        hasCompletedOnboarding:
            hasCompletedOnboarding ?? this.hasCompletedOnboarding,
        accountType: accountType ?? this.accountType,
        accountEmail: accountEmail ?? this.accountEmail,
        displayName: displayName ?? this.displayName,
        playMode: playMode ?? this.playMode,
        reduceVisualEffects: reduceVisualEffects ?? this.reduceVisualEffects,
        puzzleRetryAfterMistake:
            puzzleRetryAfterMistake ?? this.puzzleRetryAfterMistake,
        showPossibleMoves: showPossibleMoves ?? this.showPossibleMoves,
        fastMoves: fastMoves ?? this.fastMoves,
        zenMode: zenMode ?? this.zenMode,
        colorBlindMode: colorBlindMode ?? this.colorBlindMode,
        autoCoachEnabled: autoCoachEnabled ?? this.autoCoachEnabled,
        cloudAiCoachEnabled: cloudAiCoachEnabled ?? this.cloudAiCoachEnabled,
      );
}

class UserStats {
  const UserStats({
    this.puzzleElo = 200,
    this.puzzleStreak = 0,
    this.bestStreak = 0,
    this.puzzlesSolvedIds = const {},
    this.completedEndgameIds = const {},
    this.savedGames = const [],
    this.xp = 0,
    this.dailyActivity = const {},
    this.completedLessonIds = const {},
    this.completedCheckpointIds = const {},
    this.puzzleRushBest = 0,
    this.gamesReviewedCount = 0,
    this.flashReviewsCompleted = 0,
    this.repertoireLinesCount = 0,
    this.streakScore = 0,
    this.lastTrainedDate,
    this.lastStreakRecoveryDate,
    this.trainedDates = const [],
    this.mistakeCards = const {},
    this.placementCompleted = false,
    this.placementScore,
    this.placementEstimatedElo,
    this.bestVisionScore = 0,
    this.passedRankTests = 0,
    this.pendingSyncDirty = false,
    this.lastSyncIso,
  });

  final int puzzleElo;
  final int puzzleStreak;
  final int bestStreak;
  final Set<String> puzzlesSolvedIds;
  final Set<String> completedEndgameIds;
  final List<SavedGame> savedGames;
  final int xp;
  final Map<String, int> dailyActivity;
  final Set<String> completedLessonIds;
  final Set<String> completedCheckpointIds;
  final int puzzleRushBest;
  final int gamesReviewedCount;
  final int flashReviewsCompleted;
  final int repertoireLinesCount;
  final int streakScore;
  final String? lastTrainedDate;
  final String? lastStreakRecoveryDate;
  final List<String> trainedDates;
  final Map<String, PersonalMistakeCard> mistakeCards;
  final bool placementCompleted;
  final int? placementScore;
  final int? placementEstimatedElo;
  final int bestVisionScore;
  final int passedRankTests;
  final bool pendingSyncDirty;
  final String? lastSyncIso;

  static String dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime? _parseDayUtc(String key) {
    final parts = key.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime.utc(y, m, d);
  }

  int currentStreakAt(DateTime now) {
    var cursor = DateTime.utc(now.year, now.month, now.day);
    final todayKey = dateKey(cursor);
    if ((dailyActivity[todayKey] ?? 0) <= 0) {
      cursor = cursor.subtract(const Duration(days: 1));
      if ((dailyActivity[dateKey(cursor)] ?? 0) <= 0) {
        return 0;
      }
    }
    var count = 0;
    while ((dailyActivity[dateKey(cursor)] ?? 0) > 0) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  int get currentDailyStreak => currentStreakAt(DateTime.now());

  int get effectiveForgivingStreak {
    final today = dateKey(DateTime.now());
    final computed = PlayerRarityCalculator.computeForgivingStreak(
      currentScore: streakScore,
      lastTrainedDateKey: lastTrainedDate,
      todayDateKey: today,
    );
    return math.max(computed, currentDailyStreak);
  }

  bool canRecoverYesterdayAt(DateTime now) =>
      PlayerRarityCalculator.canRecoverYesterday(
        streakScore: streakScore,
        lastTrainedDateKey: lastTrainedDate,
        todayDateKey: dateKey(now),
        dailyActivity: dailyActivity,
        lastRecoveryDateKey: lastStreakRecoveryDate,
      );

  bool get canRecoverYesterdayStreak => canRecoverYesterdayAt(DateTime.now());

  int get effectiveElo =>
      placementEstimatedElo ?? puzzleElo;

  int get masteryPointsTotal =>
      repertoireLinesCount * 2 +
      completedLessonIds.length +
      completedEndgameIds.length * 2 +
      mistakeCards.values
          .where((c) => !c.deleted && c.bucket == MistakeBucket.mastered)
          .length;

  PlayerRarityInfo get playerRarity => PlayerRarityCalculator.compute(
        totalGames: savedGames.length + gamesReviewedCount,
        streakScore: effectiveForgivingStreak,
        masteryPointsTotal: masteryPointsTotal,
      );

  int get activeMistakeCardsCount =>
      mistakeCards.values
          .where((c) => !c.deleted && c.bucket != MistakeBucket.mastered)
          .length;

  int get longestDailyStreak {
    final days = dailyActivity.entries
        .where((e) => e.value > 0)
        .map((e) => _parseDayUtc(e.key))
        .whereType<DateTime>()
        .toList()
      ..sort();
    if (days.isEmpty) return 0;
    var best = 1;
    var run = 1;
    for (var i = 1; i < days.length; i++) {
      final diff = days[i].difference(days[i - 1]).inDays;
      if (diff == 1) {
        run++;
        if (run > best) best = run;
      } else if (diff > 1) {
        run = 1;
      }
    }
    return best;
  }

  int get activeDaysCount =>
      dailyActivity.values.where((v) => v > 0).length;

  UserStats copyWith({
    int? puzzleElo,
    int? puzzleStreak,
    int? bestStreak,
    Set<String>? puzzlesSolvedIds,
    Set<String>? completedEndgameIds,
    List<SavedGame>? savedGames,
    int? xp,
    Map<String, int>? dailyActivity,
    Set<String>? completedLessonIds,
    Set<String>? completedCheckpointIds,
    int? puzzleRushBest,
    int? gamesReviewedCount,
    int? flashReviewsCompleted,
    int? repertoireLinesCount,
    int? streakScore,
    String? lastTrainedDate,
    String? lastStreakRecoveryDate,
    List<String>? trainedDates,
    Map<String, PersonalMistakeCard>? mistakeCards,
    bool? placementCompleted,
    int? placementScore,
    int? placementEstimatedElo,
    int? bestVisionScore,
    int? passedRankTests,
    bool? pendingSyncDirty,
    String? lastSyncIso,
  }) =>
      UserStats(
        puzzleElo: puzzleElo ?? this.puzzleElo,
        puzzleStreak: puzzleStreak ?? this.puzzleStreak,
        bestStreak: bestStreak ?? this.bestStreak,
        puzzlesSolvedIds: puzzlesSolvedIds ?? this.puzzlesSolvedIds,
        completedEndgameIds: completedEndgameIds ?? this.completedEndgameIds,
        savedGames: savedGames ?? this.savedGames,
        xp: xp ?? this.xp,
        dailyActivity: dailyActivity ?? this.dailyActivity,
        completedLessonIds: completedLessonIds ?? this.completedLessonIds,
        completedCheckpointIds:
            completedCheckpointIds ?? this.completedCheckpointIds,
        puzzleRushBest: puzzleRushBest ?? this.puzzleRushBest,
        gamesReviewedCount: gamesReviewedCount ?? this.gamesReviewedCount,
        flashReviewsCompleted:
            flashReviewsCompleted ?? this.flashReviewsCompleted,
        repertoireLinesCount: repertoireLinesCount ?? this.repertoireLinesCount,
        streakScore: streakScore ?? this.streakScore,
        lastTrainedDate: lastTrainedDate ?? this.lastTrainedDate,
        lastStreakRecoveryDate:
            lastStreakRecoveryDate ?? this.lastStreakRecoveryDate,
        trainedDates: trainedDates ?? this.trainedDates,
        mistakeCards: mistakeCards ?? this.mistakeCards,
        placementCompleted: placementCompleted ?? this.placementCompleted,
        placementScore: placementScore ?? this.placementScore,
        placementEstimatedElo:
            placementEstimatedElo ?? this.placementEstimatedElo,
        bestVisionScore: bestVisionScore ?? this.bestVisionScore,
        passedRankTests: passedRankTests ?? this.passedRankTests,
        pendingSyncDirty: pendingSyncDirty ?? this.pendingSyncDirty,
        lastSyncIso: lastSyncIso ?? this.lastSyncIso,
      );
}

final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('SharedPreferences must be overridden'),
);

final soundServiceProvider = Provider<ChessSoundService>((ref) {
  final service = ChessSoundService();
  ref.onDispose(service.dispose);
  return service;
});

class SettingsNotifier extends Notifier<AppSettings> {
  static const _kLocale = 'settings_locale';
  static const _kTheme = 'settings_theme';
  static const _kBoard = 'settings_board';
  static const _kPiece = 'settings_piece';
  static const _kSound = 'settings_sound';
  static const _kHaptics = 'settings_haptics';
  static const _kCoords = 'settings_coords';
  static const _kEvalBar = 'settings_eval_bar';
  static const _kVoiceCoach = 'settings_voice_coach';
  static const _kVoiceAutoRead = 'settings_voice_auto_read';
  static const _kLichessUser = 'settings_lichess_user';
  static const _kChessComUser = 'settings_chesscom_user';
  static const _kCloudEval = 'settings_cloud_eval';
  static const _kLichessToken = 'settings_lichess_token';
  static const _kServerBaseUrl = 'settings_server_base_url';
  static const _kServerApiKey = 'settings_server_api_key';
  static const _kUseCloudServer = 'settings_use_cloud_server';
  static const _kBlindfold = 'settings_blindfold';
  static const _kReminderEnabled = 'settings_reminder_enabled';
  static const _kReminderHour = 'settings_reminder_hour';
  static const _kReminderMinute = 'settings_reminder_minute';
  static const _kAiProvider = 'settings_ai_provider';
  static const _kAiApiKey = 'settings_ai_api_key';
  static const _kAiModel = 'settings_ai_model';
  static const _kAiEndpoint = 'settings_ai_endpoint';
  static const _kPreferredFocus = 'settings_preferred_focus';
  static const _kSettingsUpdatedAt = 'settings_updated_at_iso';
  static const _kOnboardingDone = 'settings_onboarding_done';
  static const _kAccountType = 'settings_account_type';
  static const _kAccountEmail = 'settings_account_email';
  static const _kDisplayName = 'settings_display_name';
  static const _kAccentTheme = 'settings_accent_theme';
  static const _kAppIcon = 'settings_app_icon';
  static const _kPlayMode = 'settings_play_mode';
  static const _kReduceEffects = 'settings_reduce_visual_effects';
  static const _kPuzzleRetry = 'settings_puzzle_retry_after_mistake';
  static const _kShowPossibleMoves = 'settings_show_possible_moves';
  static const _kFastMoves = 'settings_fast_moves';
  static const _kZenMode = 'settings_zen_mode';
  static const _kColorBlind = 'settings_color_blind_mode';
  static const _kAutoCoach = 'settings_auto_coach_enabled';
  static const _kCloudAiCoach = 'settings_cloud_ai_coach_enabled';
  static const _kDeviceId = 'sync_device_id';

  static const String epochFallbackIso = '1970-01-01T00:00:00Z';

  String get updatedAtIso =>
      _prefs.getString(_kSettingsUpdatedAt) ?? epochFallbackIso;

  void _touchSettings() {
    _prefs.setString(_kSettingsUpdatedAt, DateTime.now().toUtc().toIso8601String());
  }

  String _ensureDeviceId(SharedPreferences prefs) {
    var id = prefs.getString(_kDeviceId) ?? '';
    if (id.isEmpty) {
      id = 'fl_${DateTime.now().millisecondsSinceEpoch}_${math.Random().nextInt(999999)}';
      prefs.setString(_kDeviceId, id);
    }
    return id;
  }

  @override
  AppSettings build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final lang = prefs.getString(_kLocale) ?? 'ar';
    final themeIdx = prefs.getInt(_kTheme) ?? ThemeMode.system.index;
    final accentIdx = prefs.getInt(_kAccentTheme) ?? AppAccentTheme.appleObsidian.index;
    final appIconIdx = prefs.getInt(_kAppIcon) ?? AppIconOption.classic.index;
    final boardIdx = prefs.getInt(_kBoard) ?? BoardThemeOption.walnut.index;
    final pieceIdx = prefs.getInt(_kPiece) ?? PieceSetOption.chessnut.index;
    final baseUrl =
        prefs.getString(_kServerBaseUrl) ?? ChessMindApiClient.defaultBaseUrl;
    final apiKey = prefs.getString(_kServerApiKey) ?? '';
    final deviceId = _ensureDeviceId(prefs);

    final api = ref.read(chessMindApiClientProvider);
    api.configure(
      baseUrl: baseUrl,
      apiKey: apiKey,
      deviceId: deviceId,
    );
    api.onSessionAutoProvisioned = (auth) {
      applyAuthSession(auth);
    };

    return AppSettings(
      locale: Locale(lang == 'en' ? 'en' : 'ar'),
      themeMode:
          ThemeMode.values[themeIdx.clamp(0, ThemeMode.values.length - 1)],
      accentTheme: AppAccentTheme.values[
          accentIdx.clamp(0, AppAccentTheme.values.length - 1)],
      appIcon: AppIconOption.values[
          appIconIdx.clamp(0, AppIconOption.values.length - 1)],
      boardTheme:
          BoardThemeOption.values[boardIdx.clamp(
            0,
            BoardThemeOption.values.length - 1,
          )],
      pieceSet:
          PieceSetOption.values[pieceIdx.clamp(
            0,
            PieceSetOption.values.length - 1,
          )],
      soundEnabled: prefs.getBool(_kSound) ?? true,
      hapticsEnabled: prefs.getBool(_kHaptics) ?? true,
      showCoordinates: prefs.getBool(_kCoords) ?? true,
      showEvalBarInPlay: prefs.getBool(_kEvalBar) ?? true,
      voiceCoachEnabled: prefs.getBool(_kVoiceCoach) ?? true,
      voiceAutoRead: prefs.getBool(_kVoiceAutoRead) ?? false,
      lichessUsername: prefs.getString(_kLichessUser) ?? '',
      chessComUsername: prefs.getString(_kChessComUser) ?? '',
      cloudEvalEnabled: prefs.getBool(_kCloudEval) ?? true,
      lichessApiToken: prefs.getString(_kLichessToken) ?? '',
      serverBaseUrl: baseUrl,
      serverApiKey: apiKey,
      useCloudServer: prefs.getBool(_kUseCloudServer) ?? false,
      blindfoldTrainingEnabled: prefs.getBool(_kBlindfold) ?? false,
      dailyReminderEnabled: prefs.getBool(_kReminderEnabled) ?? false,
      dailyReminderHour: (prefs.getInt(_kReminderHour) ?? 20).clamp(0, 23),
      dailyReminderMinute: (prefs.getInt(_kReminderMinute) ?? 0).clamp(0, 59),
      aiProvider: ExternalAiProvider.fromWire(prefs.getString(_kAiProvider)),
      aiApiKey: prefs.getString(_kAiApiKey) ?? '',
      aiModel: prefs.getString(_kAiModel) ?? '',
      aiCustomEndpoint: prefs.getString(_kAiEndpoint) ?? '',
      preferredFocus: prefs.getString(_kPreferredFocus) ?? 'openings',
      hasCompletedOnboarding: prefs.getBool(_kOnboardingDone) ?? false,
      accountType: prefs.getString(_kAccountType) ?? 'guest',
      accountEmail: prefs.getString(_kAccountEmail) ?? '',
      displayName: prefs.getString(_kDisplayName) ?? '',
      playMode: prefs.getString(_kPlayMode) ?? 'coaching',
      reduceVisualEffects: prefs.getBool(_kReduceEffects) ?? false,
      puzzleRetryAfterMistake: prefs.getBool(_kPuzzleRetry) ?? true,
      showPossibleMoves: prefs.getBool(_kShowPossibleMoves) ?? true,
      fastMoves: prefs.getBool(_kFastMoves) ?? false,
      zenMode: prefs.getBool(_kZenMode) ?? false,
      colorBlindMode: prefs.getBool(_kColorBlind) ?? false,
      autoCoachEnabled: prefs.getBool(_kAutoCoach) ?? true,
      cloudAiCoachEnabled: prefs.getBool(_kCloudAiCoach) ?? true,
    );
  }

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  void toggleLocale() {
    setLocale(state.isArabic ? const Locale('en') : const Locale('ar'));
  }

  void setLocale(Locale locale) {
    state = state.copyWith(locale: locale);
    _prefs.setString(_kLocale, locale.languageCode);
    _touchSettings();
  }

  void setThemeMode(ThemeMode mode) {
    state = state.copyWith(themeMode: mode);
    _prefs.setInt(_kTheme, mode.index);
    _touchSettings();
  }

  void setBoardTheme(BoardThemeOption option) {
    state = state.copyWith(boardTheme: option);
    _prefs.setInt(_kBoard, option.index);
    _touchSettings();
  }

  void setPieceSet(PieceSetOption option) {
    state = state.copyWith(pieceSet: option);
    _prefs.setInt(_kPiece, option.index);
    _touchSettings();
  }

  void setSoundEnabled(bool val) {
    state = state.copyWith(soundEnabled: val);
    _prefs.setBool(_kSound, val);
    _touchSettings();
  }

  void setHapticsEnabled(bool val) {
    state = state.copyWith(hapticsEnabled: val);
    _prefs.setBool(_kHaptics, val);
    _touchSettings();
  }

  void setShowCoordinates(bool val) {
    state = state.copyWith(showCoordinates: val);
    _prefs.setBool(_kCoords, val);
    _touchSettings();
  }

  void setShowEvalBarInPlay(bool val) {
    state = state.copyWith(showEvalBarInPlay: val);
    _prefs.setBool(_kEvalBar, val);
    _touchSettings();
  }

  void setVoiceCoachEnabled(bool val) {
    state = state.copyWith(voiceCoachEnabled: val);
    _prefs.setBool(_kVoiceCoach, val);
    _touchSettings();
  }

  void setVoiceAutoRead(bool val) {
    state = state.copyWith(voiceAutoRead: val);
    _prefs.setBool(_kVoiceAutoRead, val);
    _touchSettings();
  }

  void setLichessUsername(String username) {
    final trimmed = username.trim();
    state = state.copyWith(lichessUsername: trimmed);
    _prefs.setString(_kLichessUser, trimmed);
    _touchSettings();
  }

  void setChessComUsername(String username) {
    final trimmed = username.trim();
    state = state.copyWith(chessComUsername: trimmed);
    _prefs.setString(_kChessComUser, trimmed);
    _touchSettings();
  }

  void setCloudEvalEnabled(bool val) {
    state = state.copyWith(cloudEvalEnabled: val);
    _prefs.setBool(_kCloudEval, val);
    _touchSettings();
  }

  void setLichessApiToken(String token) {
    final trimmed = token.trim();
    state = state.copyWith(lichessApiToken: trimmed);
    _prefs.setString(_kLichessToken, trimmed);
  }

  void setUseCloudServer(bool enabled) {
    state = state.copyWith(useCloudServer: enabled);
    _prefs.setBool(_kUseCloudServer, enabled);
    _touchSettings();
  }

  void setServerConfig({required String baseUrl, required String apiKey}) {
    final cleanUrl = baseUrl.trim().isEmpty
        ? ChessMindApiClient.defaultBaseUrl
        : baseUrl.trim();
    final cleanKey = apiKey.trim();
    state = state.copyWith(serverBaseUrl: cleanUrl, serverApiKey: cleanKey);
    _prefs.setString(_kServerBaseUrl, cleanUrl);
    _prefs.setString(_kServerApiKey, cleanKey);
    ref.read(chessMindApiClientProvider).configure(
          baseUrl: cleanUrl,
          apiKey: cleanKey,
        );
  }

  void setBlindfoldTrainingEnabled(bool val) {
    state = state.copyWith(blindfoldTrainingEnabled: val);
    _prefs.setBool(_kBlindfold, val);
    _touchSettings();
  }

  void setDailyReminder({
    required bool enabled,
    int? hour,
    int? minute,
  }) {
    final nextHour = (hour ?? state.dailyReminderHour).clamp(0, 23);
    final nextMin = (minute ?? state.dailyReminderMinute).clamp(0, 59);
    state = state.copyWith(
      dailyReminderEnabled: enabled,
      dailyReminderHour: nextHour,
      dailyReminderMinute: nextMin,
    );
    _prefs.setBool(_kReminderEnabled, enabled);
    _prefs.setInt(_kReminderHour, nextHour);
    _prefs.setInt(_kReminderMinute, nextMin);
    _touchSettings();
  }

  void setExternalAiConfig({
    required ExternalAiProvider provider,
    required String apiKey,
    String? model,
    String? customEndpoint,
  }) {
    final cleanKey = apiKey.trim();
    final cleanModel = (model ?? '').trim();
    final cleanEp = (customEndpoint ?? '').trim();
    state = state.copyWith(
      aiProvider: provider,
      aiApiKey: cleanKey,
      aiModel: cleanModel,
      aiCustomEndpoint: cleanEp,
    );
    _prefs.setString(_kAiProvider, provider.wireName);
    _prefs.setString(_kAiApiKey, cleanKey);
    _prefs.setString(_kAiModel, cleanModel);
    _prefs.setString(_kAiEndpoint, cleanEp);
    _touchSettings();
  }

  void setPreferredFocus(String focus) {
    state = state.copyWith(preferredFocus: focus);
    _prefs.setString(_kPreferredFocus, focus);
    _touchSettings();
  }

  void setAccentTheme(AppAccentTheme accent) {
    state = state.copyWith(accentTheme: accent);
    _prefs.setInt(_kAccentTheme, accent.index);
    _touchSettings();
  }

  Future<bool> setAppIcon(AppIconOption icon) async {
    state = state.copyWith(appIcon: icon);
    await _prefs.setInt(_kAppIcon, icon.index);
    _touchSettings();
    return AppIconService.applyIcon(icon);
  }

  void setReduceVisualEffects(bool val) {
    state = state.copyWith(reduceVisualEffects: val);
    _prefs.setBool(_kReduceEffects, val);
    _touchSettings();
  }

  void setPuzzleRetryAfterMistake(bool val) {
    state = state.copyWith(puzzleRetryAfterMistake: val);
    _prefs.setBool(_kPuzzleRetry, val);
    _touchSettings();
  }

  void setShowPossibleMoves(bool val) {
    state = state.copyWith(showPossibleMoves: val);
    _prefs.setBool(_kShowPossibleMoves, val);
    _touchSettings();
  }

  void setFastMoves(bool val) {
    state = state.copyWith(fastMoves: val);
    _prefs.setBool(_kFastMoves, val);
    _touchSettings();
  }

  void setZenMode(bool val) {
    state = state.copyWith(zenMode: val);
    _prefs.setBool(_kZenMode, val);
    _touchSettings();
  }

  void setColorBlindMode(bool val) {
    state = state.copyWith(colorBlindMode: val);
    _prefs.setBool(_kColorBlind, val);
    _touchSettings();
  }

  void setAutoCoachEnabled(bool val) {
    state = state.copyWith(autoCoachEnabled: val);
    _prefs.setBool(_kAutoCoach, val);
    _touchSettings();
  }

  void setCloudAiCoachEnabled(bool val) {
    state = state.copyWith(cloudAiCoachEnabled: val);
    _prefs.setBool(_kCloudAiCoach, val);
    _touchSettings();
  }

  void setPlayMode(String mode) {
    final clean = mode == 'match' ? 'match' : 'coaching';
    state = state.copyWith(playMode: clean);
    _prefs.setString(_kPlayMode, clean);
    _touchSettings();
  }

  void setDisplayName(String name) {
    final clean = name.trim();
    state = state.copyWith(displayName: clean);
    _prefs.setString(_kDisplayName, clean);
    _touchSettings();
  }

  void completeOnboarding() {
    state = state.copyWith(hasCompletedOnboarding: true);
    _prefs.setBool(_kOnboardingDone, true);
    _touchSettings();
  }

  void applyAuthSession(ApiAuthResponse auth) {
    final cleanEmail = auth.email?.trim() ?? '';
    final cleanName = (auth.displayName ?? '').trim().isNotEmpty
        ? auth.displayName!.trim()
        : state.displayName;
    state = state.copyWith(
      serverApiKey: auth.sessionToken,
      accountType: auth.accountType,
      accountEmail: cleanEmail,
      displayName: cleanName,
    );
    _prefs.setString(_kServerApiKey, auth.sessionToken);
    _prefs.setString(_kAccountType, auth.accountType);
    _prefs.setString(_kAccountEmail, cleanEmail);
    if (cleanName.isNotEmpty) {
      _prefs.setString(_kDisplayName, cleanName);
    }
    ref.read(chessMindApiClientProvider).configure(
          baseUrl: state.serverBaseUrl,
          apiKey: auth.sessionToken,
        );
  }

  void clearAuthToGuest() {
    state = state.copyWith(
      serverApiKey: '',
      accountType: 'guest',
      accountEmail: '',
    );
    _prefs.remove(_kServerApiKey);
    _prefs.setString(_kAccountType, 'guest');
    _prefs.remove(_kAccountEmail);
    ref.read(chessMindApiClientProvider).configure(
          baseUrl: state.serverBaseUrl,
          apiKey: '',
        );
  }

  /// Applies portable settings merged by `/v1/sync`, strictly preserving local
  /// secrets (`lichessApiToken`, `aiApiKey`, `serverApiKey`, `serverBaseUrl`).
  Future<void> applySyncedSettings(Map<String, dynamic> srv) async {
    final localeStr = srv['locale'] as String?;
    final nextLocale = localeStr == 'en'
        ? const Locale('en')
        : (localeStr == 'ar' ? const Locale('ar') : state.locale);

    final themeStr = srv['theme_preference'] as String?;
    final nextTheme = switch (themeStr) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      'dark' => ThemeMode.dark,
      _ => state.themeMode,
    };

    final nextBoard = _parseBoardThemeWire(srv['board_theme'] as String?) ??
        state.boardTheme;
    final nextPiece = _parsePieceSetWire(srv['piece_style'] as String?) ??
        state.pieceSet;

    final nextSound = srv['sound_enabled'] as bool? ?? state.soundEnabled;
    final nextHaptics = srv['haptics_enabled'] as bool? ?? state.hapticsEnabled;
    final nextCoords =
        srv['show_coordinates'] as bool? ?? state.showCoordinates;
    final nextEvalBar = srv['show_eval_bar'] as bool? ??
        srv['show_eval_bar_in_play'] as bool? ??
        state.showEvalBarInPlay;
    final nextVoice =
        srv['voice_coach_enabled'] as bool? ?? state.voiceCoachEnabled;
    final nextVoiceAuto =
        srv['voice_auto_read'] as bool? ?? state.voiceAutoRead;
    final nextCloudEval =
        srv['cloud_eval_enabled'] as bool? ?? state.cloudEvalEnabled;
    final nextBlindfold = srv['blindfold_training'] as bool? ??
        srv['blindfold_training_enabled'] as bool? ??
        state.blindfoldTrainingEnabled;
    final nextReminderEnabled =
        srv['daily_reminder_enabled'] as bool? ?? state.dailyReminderEnabled;
    final nextReminderHour =
        ((srv['daily_reminder_hour'] as num?)?.toInt() ??
                state.dailyReminderHour)
            .clamp(0, 23);
    final nextFocus = (srv['preferred_focus'] as String?)?.trim().isNotEmpty ==
            true
        ? (srv['preferred_focus'] as String).trim()
        : state.preferredFocus;
    final nextLichessUser =
        srv['lichess_username'] as String? ?? state.lichessUsername;
    final nextChessComUser =
        srv['chesscom_username'] as String? ?? state.chessComUsername;
    final nextAiProvider = srv['ai_provider'] is String
        ? ExternalAiProvider.fromWire(srv['ai_provider'] as String)
        : state.aiProvider;
    final nextAiModel = srv['ai_model'] as String? ?? state.aiModel;
    final nextAiEndpoint =
        srv['ai_custom_endpoint'] as String? ?? state.aiCustomEndpoint;
    final nextPlayMode = srv['play_mode'] == 'match'
        ? 'match'
        : (srv['play_mode'] == 'coaching' ? 'coaching' : state.playMode);
    final nextDisplayName =
        (srv['display_name'] as String?)?.trim().isNotEmpty == true
            ? (srv['display_name'] as String).trim()
            : state.displayName;
    final nextOnboardingDone = state.hasCompletedOnboarding ||
        (srv['has_completed_onboarding'] == true);
    final updatedAt = srv['updated_at'] as String?;

    state = state.copyWith(
      locale: nextLocale,
      themeMode: nextTheme,
      boardTheme: nextBoard,
      pieceSet: nextPiece,
      soundEnabled: nextSound,
      hapticsEnabled: nextHaptics,
      showCoordinates: nextCoords,
      showEvalBarInPlay: nextEvalBar,
      voiceCoachEnabled: nextVoice,
      voiceAutoRead: nextVoiceAuto,
      cloudEvalEnabled: nextCloudEval,
      blindfoldTrainingEnabled: nextBlindfold,
      dailyReminderEnabled: nextReminderEnabled,
      dailyReminderHour: nextReminderHour,
      preferredFocus: nextFocus,
      lichessUsername: nextLichessUser,
      chessComUsername: nextChessComUser,
      aiProvider: nextAiProvider,
      aiModel: nextAiModel,
      aiCustomEndpoint: nextAiEndpoint,
      playMode: nextPlayMode,
      displayName: nextDisplayName,
      hasCompletedOnboarding: nextOnboardingDone,
    );

    await _prefs.setString(_kLocale, nextLocale.languageCode);
    await _prefs.setInt(_kTheme, nextTheme.index);
    await _prefs.setInt(_kBoard, nextBoard.index);
    await _prefs.setInt(_kPiece, nextPiece.index);
    await _prefs.setBool(_kSound, nextSound);
    await _prefs.setBool(_kHaptics, nextHaptics);
    await _prefs.setBool(_kCoords, nextCoords);
    await _prefs.setBool(_kEvalBar, nextEvalBar);
    await _prefs.setBool(_kVoiceCoach, nextVoice);
    await _prefs.setBool(_kVoiceAutoRead, nextVoiceAuto);
    await _prefs.setBool(_kCloudEval, nextCloudEval);
    await _prefs.setBool(_kBlindfold, nextBlindfold);
    await _prefs.setBool(_kReminderEnabled, nextReminderEnabled);
    await _prefs.setInt(_kReminderHour, nextReminderHour);
    await _prefs.setString(_kPreferredFocus, nextFocus);
    await _prefs.setString(_kLichessUser, nextLichessUser);
    await _prefs.setString(_kChessComUser, nextChessComUser);
    await _prefs.setString(_kAiProvider, nextAiProvider.wireName);
    await _prefs.setString(_kAiModel, nextAiModel);
    await _prefs.setString(_kAiEndpoint, nextAiEndpoint);
    await _prefs.setString(_kPlayMode, nextPlayMode);
    if (nextDisplayName.isNotEmpty) {
      await _prefs.setString(_kDisplayName, nextDisplayName);
    }
    if (nextOnboardingDone) {
      await _prefs.setBool(_kOnboardingDone, true);
    }
    if (updatedAt != null && updatedAt.isNotEmpty) {
      await _prefs.setString(_kSettingsUpdatedAt, updatedAt);
    }
  }

  Future<void> applySyncedAppearance({
    String? accentTheme,
    String? appIcon,
  }) async {
    final nextAccent = _parseAccentThemeWire(accentTheme) ?? state.accentTheme;
    final nextAppIcon = _parseAppIconWire(appIcon) ?? state.appIcon;
    if (nextAccent == state.accentTheme && nextAppIcon == state.appIcon) {
      return;
    }
    final iconChanged = nextAppIcon != state.appIcon;
    state = state.copyWith(accentTheme: nextAccent, appIcon: nextAppIcon);
    await _prefs.setInt(_kAccentTheme, nextAccent.index);
    await _prefs.setInt(_kAppIcon, nextAppIcon.index);
    if (iconChanged) {
      await AppIconService.applyIcon(nextAppIcon);
    }
  }

  static BoardThemeOption? _parseBoardThemeWire(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'classic_green':
      case 'green':
        return BoardThemeOption.green;
      case 'classic_wood':
      case 'brown':
        return BoardThemeOption.brown;
      case 'walnut_ivory':
      case 'walnut':
      case 'wood2':
        return BoardThemeOption.walnut;
      case 'ocean_blue':
      case 'blue':
        return BoardThemeOption.blue;
      case 'olive':
        return BoardThemeOption.olive;
      case 'marble':
        return BoardThemeOption.marble;
      default:
        return null;
    }
  }

  static PieceSetOption? _parsePieceSetWire(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase();
    for (final p in PieceSetOption.values) {
      if (p.name.toLowerCase() == norm) return p;
    }
    return null;
  }

  static AppAccentTheme? _parseAccentThemeWire(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase();
    for (final a in AppAccentTheme.values) {
      if (a.name.toLowerCase() == norm) return a;
    }
    return null;
  }

  static AppIconOption? _parseAppIconWire(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase();
    for (final i in AppIconOption.values) {
      if (i.name.toLowerCase() == norm) return i;
    }
    return null;
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

class UserStatsNotifier extends Notifier<UserStats> {
  static const _kElo = 'stats_puzzle_elo';
  static const _kStreak = 'stats_puzzle_streak';
  static const _kBestStreak = 'stats_best_streak';
  static const _kSolved = 'stats_puzzles_solved';
  static const _kEndgames = 'stats_endgames_done';
  static const _kGames = 'stats_saved_games';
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
    if (const {'local', 'ai', 'lichess'}.contains(lower)) return lower;
    return 'ai';
  }

  @override
  UserStats build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final rawGames = prefs.getStringList(_kGames) ?? const <String>[];
    final games = <SavedGame>[];
    for (final raw in rawGames) {
      try {
        games.add(SavedGame.fromJson(jsonDecode(raw) as Map<String, dynamic>));
      } catch (_) {}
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

    return UserStats(
      puzzleElo: prefs.getInt(_kElo) ?? 200,
      puzzleStreak: prefs.getInt(_kStreak) ?? 0,
      bestStreak: prefs.getInt(_kBestStreak) ?? 0,
      puzzlesSolvedIds: (prefs.getStringList(_kSolved) ?? const []).toSet(),
      completedEndgameIds:
          (prefs.getStringList(_kEndgames) ?? const []).toSet(),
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
      pendingSyncDirty: prefs.getBool(_kSyncDirty) ?? false,
      lastSyncIso: prefs.getString(_kLastSyncIso),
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
    final expected =
        1.0 / (1.0 + _pow10((puzzleRating - state.puzzleElo) / 400.0));
    final score = solvedCleanly ? 1.0 : 0.0;
    final delta = (28 * (score - expected)).round();
    final newElo = (state.puzzleElo + delta).clamp(100, 2800);
    final newStreak = solvedCleanly ? state.puzzleStreak + 1 : 0;
    final newBest = newStreak > state.bestStreak ? newStreak : state.bestStreak;
    final newSolved = solvedCleanly
        ? {...state.puzzlesSolvedIds, puzzleId}
        : state.puzzlesSolvedIds;
    final newXp = state.xp + (solvedCleanly ? 15 : 2);
    final act = _recordTodayActivity(state);

    state = state.copyWith(
      puzzleElo: newElo,
      puzzleStreak: newStreak,
      bestStreak: newBest,
      puzzlesSolvedIds: newSolved,
      xp: newXp,
      dailyActivity: act.activity,
      streakScore: act.streakScore,
      lastTrainedDate: act.lastTrained,
      trainedDates: act.trainedDates,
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
    _markDirty();
  }

  void markEndgameMastered(String id) {
    final next = {...state.completedEndgameIds, id};
    final newlyMastered = !state.completedEndgameIds.contains(id);
    final nextXp = state.xp + (newlyMastered ? 30 : 5);
    final act = _recordTodayActivity(state);
    state = state.copyWith(
      completedEndgameIds: next,
      xp: nextXp,
      dailyActivity: act.activity,
      streakScore: act.streakScore,
      lastTrainedDate: act.lastTrained,
      trainedDates: act.trainedDates,
      pendingSyncDirty: true,
    );
    _prefs.setStringList(_kEndgames, next.toList());
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  void markLessonCompleted(String lessonId, {int xpReward = 25}) {
    final isNew = !state.completedLessonIds.contains(lessonId);
    final next = {...state.completedLessonIds, lessonId};
    final nextXp = state.xp + (isNew ? xpReward : 5);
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
    final nextBest = score > state.puzzleRushBest ? score : state.puzzleRushBest;
    final nextXp = state.xp + (score * 8);
    final act = _recordTodayActivity(state, score > 0 ? 2 : 1);
    state = state.copyWith(
      puzzleRushBest: nextBest,
      xp: nextXp,
      dailyActivity: act.activity,
      streakScore: act.streakScore,
      lastTrainedDate: act.lastTrained,
      trainedDates: act.trainedDates,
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
    final nextXp = state.xp + (success ? xpReward : 3);
    final act = _recordTodayActivity(state);
    state = state.copyWith(
      flashReviewsCompleted: nextCount,
      xp: nextXp,
      dailyActivity: act.activity,
      streakScore: act.streakScore,
      lastTrainedDate: act.lastTrained,
      trainedDates: act.trainedDates,
      pendingSyncDirty: true,
    );
    _prefs.setInt(_kFlashReviews, nextCount);
    _prefs.setInt(_kXp, nextXp);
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

  void reviewMistakeCard(String canonicalKey, {required bool solvedCleanly}) {
    final existing = state.mistakeCards[canonicalKey];
    if (existing == null) return;
    final updatedCard = existing.recordAttempt(solvedCleanly);
    final updated = Map<String, PersonalMistakeCard>.from(state.mistakeCards);
    updated[canonicalKey] = updatedCard;
    _persistMistakeCards(updated);
    final act = _recordTodayActivity(state);
    final nextXp = state.xp + (solvedCleanly ? 12 : 3);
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
    final nextXp = state.xp + 40;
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

  void recordRankTestPassed({int xpReward = 60}) {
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

  void saveGame(SavedGame game) {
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
    final updated = [stamped, ...state.savedGames.where((g) => g.id != game.id)];
    final trimmed = updated.take(60).toList();
    final nextXp = state.xp + 15;
    final act = _recordTodayActivity(state);
    state = state.copyWith(
      savedGames: trimmed,
      xp: nextXp,
      dailyActivity: act.activity,
      streakScore: act.streakScore,
      lastTrainedDate: act.lastTrained,
      trainedDates: act.trainedDates,
      pendingSyncDirty: true,
    );
    _prefs.setStringList(
      _kGames,
      trimmed.map((g) => jsonEncode(g.toJson())).toList(),
    );
    _prefs.setInt(_kXp, nextXp);
    _markDirty();
  }

  /// Atomically merges a batch of imported online games (Lichess / Chess.com)
  /// without inflating XP or writing SharedPreferences per game.
  void saveImportedGamesBatch(List<SavedGame> imported) {
    if (imported.isEmpty) return;
    final nowUtc = DateTime.now().toUtc().toIso8601String();
    final byId = <String, SavedGame>{
      for (final existing in state.savedGames) existing.id: existing,
    };
    for (final game in imported) {
      if (game.id.isEmpty || game.pgn.trim().isEmpty) continue;
      byId[game.id] = SavedGame(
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
    }
    final merged = byId.values.toList()
      ..sort((a, b) => b.playedAtIso.compareTo(a.playedAtIso));
    final trimmed = merged.take(60).toList();
    state = state.copyWith(
      savedGames: trimmed,
      pendingSyncDirty: true,
    );
    _prefs.setStringList(
      _kGames,
      trimmed.map((g) => jsonEncode(g.toJson())).toList(),
    );
    _markDirty();
  }

  void deleteGame(String id) {
    final updated = state.savedGames.where((g) => g.id != id).toList();
    state = state.copyWith(savedGames: updated, pendingSyncDirty: true);
    _prefs.setStringList(
      _kGames,
      updated.map((g) => jsonEncode(g.toJson())).toList(),
    );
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
        'saved_games': state.savedGames
            .map((g) => {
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
                })
            .toList(),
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
        'puzzle_retry_after_mistake': true,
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

  static String _mapBoardThemeWire(BoardThemeOption opt) {
    switch (opt) {
      case BoardThemeOption.green:
        return 'classic_green';
      case BoardThemeOption.brown:
        return 'classic_wood';
      case BoardThemeOption.blue:
        return 'ocean_blue';
      case BoardThemeOption.olive:
        return 'olive';
      case BoardThemeOption.walnut:
        return 'walnut_ivory';
      case BoardThemeOption.marble:
        return 'marble';
    }
  }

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
      await pullFromServer();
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
      await pullFromServer();
    }
    return res;
  }

  Future<ChessMindApiResult<ApiAuthResponse>> signInWithOAuth({
    required String provider,
    required String idToken,
    String? displayName,
  }) async {
    final client = ref.read(chessMindApiClientProvider);
    final res = provider == 'apple'
        ? await client.loginWithAppleToken(
            identityToken: idToken,
            displayName: displayName,
            deviceId: _ensureDeviceId(),
          )
        : await client.loginWithGoogleIdToken(
            idToken: idToken,
            deviceId: _ensureDeviceId(),
          );
    if (res.success && res.data != null) {
      ref.read(settingsProvider.notifier).applyAuthSession(res.data!);
      ref.read(settingsProvider.notifier).completeOnboarding();
      await pullFromServer();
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

  /// Logs out of the registered account back to an automatic Guest Session
  /// without wiping local offline data.
  Future<void> logoutAccount() async {
    final client = ref.read(chessMindApiClientProvider);
    await client.logout();
    ref.read(settingsProvider.notifier).clearAuthToGuest();
    await client.ensureSession();
  }

  /// Pushes local state to `/v1/sync` and merges the authoritative server state.
  /// On `401`/`403` or offline errors, local `SharedPreferences` state is preserved untouched.
  Future<ChessMindApiResult<ApiSyncResponse>> syncNow() async {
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
        (pStats?['puzzle_elo'] as num?)?.toInt().clamp(400, 2800) ??
            state.puzzleElo;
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
      final byId = <String, SavedGame>{
        for (final g in nextSavedGames) g.id: g,
      };
      for (final raw in srvGames) {
        if (raw is! Map<String, dynamic>) continue;
        final id = raw['id'] as String? ?? '';
        if (id.isEmpty) continue;
        if (raw['deleted'] == true) {
          byId.remove(id);
          continue;
        }
        final g = SavedGame.fromJson(raw);
        byId[id] = SavedGame(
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
      }
      nextSavedGames = byId.values.toList()
        ..sort((a, b) => b.playedAtIso.compareTo(a.playedAtIso));
      if (nextSavedGames.length > 100) {
        nextSavedGames = nextSavedGames.take(100).toList();
      }
      await _prefs.setStringList(
        _kGames,
        nextSavedGames.map((g) => jsonEncode(g.toJson())).toList(),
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

    final placement = serverState['placement_result'] as Map<String, dynamic>?;
    final nextPlacementDone =
        state.placementCompleted || (placement?['completed'] == true);
    final nextPlacementScore =
        state.placementScore ?? (placement?['score'] as num?)?.toInt();
    final nextPlacementElo =
        state.placementEstimatedElo ??
            (placement?['estimated_elo'] as num?)?.toInt();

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
      bestStreak: nextBestStreak,
      puzzleRushBest: nextRushBest,
      bestVisionScore: nextVision,
      gamesReviewedCount: nextReviewed,
      flashReviewsCompleted: nextFlash,
      passedRankTests: nextPassedRankTests,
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
      },
      'openings': {
        'repertoireIds': _prefs.getStringList('openings_repertoire_ids'),
        'sm2Cards': _prefs.getString('openings_sm2_cards'),
        'customLines': _prefs.getString('openings_custom_lines'),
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
        final rawList = (statsMap['savedGames'] as List)
            .whereType<Map<String, dynamic>>()
            .map(jsonEncode)
            .toList();
        await _prefs.setStringList(_kGames, rawList);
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

      ref.invalidateSelf();
      return true;
    } catch (_) {
      return false;
    }
  }

  void resetAll() {
    state = const UserStats();
    _prefs.remove(_kElo);
    _prefs.remove(_kStreak);
    _prefs.remove(_kBestStreak);
    _prefs.remove(_kSolved);
    _prefs.remove(_kEndgames);
    _prefs.remove(_kGames);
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
    _prefs.remove(_kTrainedDates);
    _prefs.remove(_kMistakeCards);
    _prefs.remove(_kPlacementDone);
    _prefs.remove(_kPlacementScore);
    _prefs.remove(_kPlacementElo);
    _prefs.remove(_kBestVision);
    _prefs.remove(_kPassedRankTests);
    _prefs.remove(_kSyncDirty);
    _prefs.remove(_kLastSyncIso);
  }

  double _pow10(double exp) {
    return _exp(exp * 2.302585092994046);
  }

  double _exp(double x) {
    var sum = 1.0;
    var term = 1.0;
    for (var i = 1; i <= 18; i++) {
      term *= x / i;
      sum += term;
    }
    return sum;
  }
}

final userStatsProvider = NotifierProvider<UserStatsNotifier, UserStats>(
  UserStatsNotifier.new,
);
