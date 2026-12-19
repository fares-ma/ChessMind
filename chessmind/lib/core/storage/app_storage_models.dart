part of 'app_storage.dart';

class SavedGame {
  const SavedGame({
    required this.id,
    required this.title,
    required this.white,
    required this.black,
    required this.result,
    String pgn = '',
    required this.playedAtIso,
    required this.mode,
    required this.moveCount,
    this.updatedAtIso,
    this.pgnResolver,
    // ignore: prefer_initializing_formals
  }) : _pgn = pgn;

  static final Expando<String> _resolvedPgnCache = Expando<String>('savedGamePgn');

  final String id;
  final String title;
  final String white;
  final String black;
  final String result;
  final String _pgn;
  final String Function()? pgnResolver;
  final String playedAtIso;
  final String mode;
  final int moveCount;
  final String? updatedAtIso;

  /// Lazily loads and caches the PGN body on first access when backed by v2
  /// metadata-only storage.
  String get pgn {
    if (_pgn.isNotEmpty) return _pgn;
    if (pgnResolver == null) return '';
    final cached = _resolvedPgnCache[this];
    if (cached != null) return cached;
    final loaded = pgnResolver!();
    _resolvedPgnCache[this] = loaded;
    return loaded;
  }

  /// True when the PGN body is already in memory (inline or resolved once).
  bool get isPgnLoaded =>
      _pgn.isNotEmpty || pgnResolver == null || _resolvedPgnCache[this] != null;

  /// Compact metadata JSON WITHOUT the PGN body (stored in `_kGamesMetaIndex`).
  Map<String, dynamic> toMetaJson() => {
        'id': id,
        'title': title,
        'white': white,
        'black': black,
        'result': result,
        'playedAtIso': playedAtIso,
        'mode': mode,
        'moveCount': moveCount,
        if (updatedAtIso != null) 'updatedAtIso': updatedAtIso,
      };

  Map<String, dynamic> toJson() => {
        ...toMetaJson(),
        'pgn': pgn,
      };

  /// Fast-path factory for compact v2 metadata index entries (no fallback key
  /// probing or PGN decoding).
  factory SavedGame.fromMetaJson(
    Map<String, dynamic> json, {
    String Function()? pgnResolver,
  }) =>
      SavedGame(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? 'Chess Game',
        white: json['white'] as String? ?? 'White',
        black: json['black'] as String? ?? 'Black',
        result: json['result'] as String? ?? '*',
        playedAtIso: json['playedAtIso'] as String? ?? '',
        mode: json['mode'] as String? ?? 'ai',
        moveCount: (json['moveCount'] as int?) ?? 0,
        updatedAtIso: json['updatedAtIso'] as String?,
        pgnResolver: pgnResolver,
      );

  factory SavedGame.fromJson(
    Map<String, dynamic> json, {
    String Function()? pgnResolver,
  }) =>
      SavedGame(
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
        pgnResolver: pgnResolver,
      );
}

class AppSettings {
  const AppSettings({
    this.locale = const Locale('ar'),
    this.themeMode = ThemeMode.system,
    this.accentTheme = AppAccentTheme.lotusAtelier,
    this.appIcon = AppIconOption.classic,
    this.boardTheme = BoardThemeOption.walnut,
    this.pieceSet = PieceSetOption.chessnut,
    this.soundEnabled = true,
    this.hapticsEnabled = true,
    this.showCoordinates = true,
    this.showEvalBarInPlay = false,
    this.voiceCoachEnabled = false,
    this.voiceAutoRead = false,
    this.coachEgyptian = false,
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
    this.playMode = 'match',
    this.reduceVisualEffects = false,
    this.puzzleRetryAfterMistake = true,
    this.showPossibleMoves = true,
    this.fastMoves = false,
    this.zenMode = false,
    this.colorBlindMode = false,
    this.autoCoachEnabled = true,
    this.cloudAiCoachEnabled = true,
    this.smartBrakeEnabled = true,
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

  /// Coach text register: true = Egyptian colloquial, false = simplified Fusha.
  final bool coachEgyptian;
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
  final bool smartBrakeEnabled;

  bool get isArabic => locale.languageCode == 'ar';
  bool get isRegisteredAccount =>
      accountType == 'registered' &&
      (accountEmail.isNotEmpty || displayName.isNotEmpty);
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
    bool? coachEgyptian,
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
    bool? smartBrakeEnabled,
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
        coachEgyptian: coachEgyptian ?? this.coachEgyptian,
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
        smartBrakeEnabled: smartBrakeEnabled ?? this.smartBrakeEnabled,
      );
}

class BossStageProgress {
  const BossStageProgress({
    this.unlocked = false,
    this.easyWon = false,
    this.mediumWon = false,
    this.hardWon = false,
    this.bestTurns = 0,
  });

  final bool unlocked;
  final bool easyWon;
  final bool mediumWon;
  final bool hardWon;
  final int bestTurns;

  int get stars {
    var count = 0;
    if (easyWon) count++;
    if (mediumWon) count++;
    if (hardWon) count++;
    return count;
  }

  BossStageProgress copyWith({
    bool? unlocked,
    bool? easyWon,
    bool? mediumWon,
    bool? hardWon,
    int? bestTurns,
  }) =>
      BossStageProgress(
        unlocked: unlocked ?? this.unlocked,
        easyWon: easyWon ?? this.easyWon,
        mediumWon: mediumWon ?? this.mediumWon,
        hardWon: hardWon ?? this.hardWon,
        bestTurns: bestTurns ?? this.bestTurns,
      );

  Map<String, dynamic> toJson() => {
        'unlocked': unlocked,
        'easyWon': easyWon,
        'mediumWon': mediumWon,
        'hardWon': hardWon,
        'bestTurns': bestTurns,
      };

  factory BossStageProgress.fromJson(Map<String, dynamic> json) =>
      BossStageProgress(
        unlocked: json['unlocked'] as bool? ?? false,
        easyWon: (json['easyWon'] as bool?) ?? (json['easy_won'] as bool?) ?? false,
        mediumWon:
            (json['mediumWon'] as bool?) ?? (json['medium_won'] as bool?) ?? false,
        hardWon: (json['hardWon'] as bool?) ?? (json['hard_won'] as bool?) ?? false,
        bestTurns: ((json['bestTurns'] ?? json['best_turns']) as num?)?.toInt() ?? 0,
      );
}

class BossRewardResult {
  const BossRewardResult({
    required this.xpAwarded,
    required this.isNewStar,
    required this.unlockedNextStageId,
    required this.totalStars,
  });

  final int xpAwarded;
  final bool isNewStar;
  final String? unlockedNextStageId;
  final int totalStars;
}

class PuzzleSrsEntry {
  const PuzzleSrsEntry({
    required this.puzzleId,
    this.intervalDays = 1,
    required this.dueAtIso,
    this.lapses = 0,
  });

  final String puzzleId;
  final int intervalDays;
  final String dueAtIso;
  final int lapses;

  DateTime? get dueAt => DateTime.tryParse(dueAtIso)?.toUtc();

  bool isDue([DateTime? now]) {
    final target = (now ?? DateTime.now()).toUtc();
    final due = dueAt;
    if (due == null) return true;
    return !due.isAfter(target);
  }

  PuzzleSrsEntry copyWith({
    int? intervalDays,
    String? dueAtIso,
    int? lapses,
  }) =>
      PuzzleSrsEntry(
        puzzleId: puzzleId,
        intervalDays: intervalDays ?? this.intervalDays,
        dueAtIso: dueAtIso ?? this.dueAtIso,
        lapses: lapses ?? this.lapses,
      );

  Map<String, dynamic> toJson() => {
        'puzzleId': puzzleId,
        'intervalDays': intervalDays,
        'dueAtIso': dueAtIso,
        'lapses': lapses,
      };

  factory PuzzleSrsEntry.fromJson(Map<String, dynamic> json) => PuzzleSrsEntry(
        puzzleId: json['puzzleId'] as String? ?? '',
        intervalDays: (json['intervalDays'] as num?)?.toInt() ?? 1,
        dueAtIso: json['dueAtIso'] as String? ?? '',
        lapses: (json['lapses'] as num?)?.toInt() ?? 0,
      );
}

class UserStats {
  const UserStats({
    this.puzzleElo = 200,
    this.puzzleStreak = 0,
    this.bestStreak = 0,
    this.puzzlesSolvedIds = const {},
    this.puzzleSrs = const {},
    this.completedEndgameIds = const {},
    this.endgameMastery = const {},
    this.priorityEndgameDrillIds = const [],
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
    this.bossProgress = const {},
    this.bossDailyReplayDate,
    this.bossDailyReplayXpCount = 0,
    this.pendingSyncDirty = false,
    this.lastSyncIso,
    this.dailyPuzzlesDateKey,
    this.dailyPuzzlesSolvedCount = 0,
  });

  final int puzzleElo;
  final int puzzleStreak;
  final int bestStreak;
  final Set<String> puzzlesSolvedIds;
  final Map<String, PuzzleSrsEntry> puzzleSrs;
  final Set<String> completedEndgameIds;
  final Map<String, EndgameMasteryRecord> endgameMastery;
  final List<String> priorityEndgameDrillIds;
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
  final Map<String, BossStageProgress> bossProgress;
  final String? bossDailyReplayDate;
  final int bossDailyReplayXpCount;
  final bool pendingSyncDirty;
  final String? lastSyncIso;
  final String? dailyPuzzlesDateKey;
  final int dailyPuzzlesSolvedCount;

  int puzzlesSolvedOn(DateTime dt) =>
      dailyPuzzlesDateKey == dateKey(dt) ? dailyPuzzlesSolvedCount : 0;

  int get puzzlesSolvedToday => puzzlesSolvedOn(DateTime.now());

  int get totalBossStars {
    var total = 0;
    for (final p in bossProgress.values) {
      total += p.stars;
    }
    return total;
  }

  bool isBossStageUnlocked(String stageId) {
    if (stageId == 'hex_king') return true;
    return bossProgress[stageId]?.unlocked ?? false;
  }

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
    Map<String, PuzzleSrsEntry>? puzzleSrs,
    Set<String>? completedEndgameIds,
    Map<String, EndgameMasteryRecord>? endgameMastery,
    List<String>? priorityEndgameDrillIds,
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
    bool clearPlacementEstimatedElo = false,
    int? bestVisionScore,
    int? passedRankTests,
    Map<String, BossStageProgress>? bossProgress,
    String? bossDailyReplayDate,
    int? bossDailyReplayXpCount,
    bool? pendingSyncDirty,
    String? lastSyncIso,
    String? dailyPuzzlesDateKey,
    int? dailyPuzzlesSolvedCount,
  }) =>
      UserStats(
        puzzleElo: puzzleElo ?? this.puzzleElo,
        puzzleStreak: puzzleStreak ?? this.puzzleStreak,
        bestStreak: bestStreak ?? this.bestStreak,
        puzzlesSolvedIds: puzzlesSolvedIds ?? this.puzzlesSolvedIds,
        puzzleSrs: puzzleSrs ?? this.puzzleSrs,
        completedEndgameIds: completedEndgameIds ?? this.completedEndgameIds,
        endgameMastery: endgameMastery ?? this.endgameMastery,
        priorityEndgameDrillIds:
            priorityEndgameDrillIds ?? this.priorityEndgameDrillIds,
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
        placementEstimatedElo: clearPlacementEstimatedElo
            ? null
            : (placementEstimatedElo ?? this.placementEstimatedElo),
        bestVisionScore: bestVisionScore ?? this.bestVisionScore,
        passedRankTests: passedRankTests ?? this.passedRankTests,
        bossProgress: bossProgress ?? this.bossProgress,
        bossDailyReplayDate: bossDailyReplayDate ?? this.bossDailyReplayDate,
        bossDailyReplayXpCount:
            bossDailyReplayXpCount ?? this.bossDailyReplayXpCount,
        pendingSyncDirty: pendingSyncDirty ?? this.pendingSyncDirty,
        lastSyncIso: lastSyncIso ?? this.lastSyncIso,
        dailyPuzzlesDateKey: dailyPuzzlesDateKey ?? this.dailyPuzzlesDateKey,
        dailyPuzzlesSolvedCount:
            dailyPuzzlesSolvedCount ?? this.dailyPuzzlesSolvedCount,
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

