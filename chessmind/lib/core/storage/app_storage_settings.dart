part of 'app_storage.dart';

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
  static const _kCoachEgyptian = 'settings_coach_egyptian';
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
  static const _kSmartBrake = 'settings_smart_brake';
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
    final secrets = ref.watch(secureSecretsProvider);
    final lang = prefs.getString(_kLocale) ?? 'ar';
    final themeIdx = prefs.getInt(_kTheme) ?? ThemeMode.system.index;
    final accentIdx = prefs.getInt(_kAccentTheme) ?? AppAccentTheme.lotusAtelier.index;
    final appIconIdx = prefs.getInt(_kAppIcon) ?? AppIconOption.classic.index;
    final boardIdx = prefs.getInt(_kBoard) ?? BoardThemeOption.walnut.index;
    final pieceIdx = prefs.getInt(_kPiece) ?? PieceSetOption.chessnut.index;
    final baseUrl =
        prefs.getString(_kServerBaseUrl) ?? ChessMindApiClient.defaultBaseUrl;
    final legacyApiKey = prefs.getString(_kServerApiKey) ?? '';
    final secretApiKey = secrets.get(SecureSecretsStore.kServerApiKey);
    final apiKey = secretApiKey.isNotEmpty ? secretApiKey : legacyApiKey;
    final legacyLichess = prefs.getString(_kLichessToken) ?? '';
    final secretLichess = secrets.get(SecureSecretsStore.kLichessToken);
    final lichessToken =
        secretLichess.isNotEmpty ? secretLichess : legacyLichess;
    final legacyAi = prefs.getString(_kAiApiKey) ?? '';
    final secretAi = secrets.get(SecureSecretsStore.kAiApiKey);
    final aiApiKey = secretAi.isNotEmpty ? secretAi : legacyAi;
    final deviceId = _ensureDeviceId(prefs);
    final deviceSecret = secrets.getOrCreateDeviceSecret();

    final api = ref.read(chessMindApiClientProvider);
    api.configure(
      baseUrl: baseUrl,
      apiKey: apiKey,
      deviceId: deviceId,
      deviceSecret: deviceSecret,
    );
    api.onSessionAutoProvisioned = (auth) {
      applyAuthSession(auth);
    };
    api.onDeviceIdRotated = (newDeviceId) {
      prefs.setString(_kDeviceId, newDeviceId);
      secrets.remove(SecureSecretsStore.kDeviceSecret);
    };
    api.onUnauthorized = () {
      clearAuthToGuest();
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
      showEvalBarInPlay: prefs.getBool(_kEvalBar) ?? false,
      voiceCoachEnabled: prefs.getBool(_kVoiceCoach) ?? false,
      voiceAutoRead: prefs.getBool(_kVoiceAutoRead) ?? false,
      coachEgyptian: prefs.getBool(_kCoachEgyptian) ?? false,
      lichessUsername: prefs.getString(_kLichessUser) ?? '',
      chessComUsername: prefs.getString(_kChessComUser) ?? '',
      cloudEvalEnabled: prefs.getBool(_kCloudEval) ?? true,
      lichessApiToken: lichessToken,
      serverBaseUrl: baseUrl,
      serverApiKey: apiKey,
      useCloudServer: prefs.getBool(_kUseCloudServer) ?? false,
      blindfoldTrainingEnabled: prefs.getBool(_kBlindfold) ?? false,
      dailyReminderEnabled: prefs.getBool(_kReminderEnabled) ?? false,
      dailyReminderHour: (prefs.getInt(_kReminderHour) ?? 20).clamp(0, 23),
      dailyReminderMinute: (prefs.getInt(_kReminderMinute) ?? 0).clamp(0, 59),
      aiProvider: ExternalAiProvider.fromWire(prefs.getString(_kAiProvider)),
      aiApiKey: aiApiKey,
      aiModel: prefs.getString(_kAiModel) ?? '',
      aiCustomEndpoint: prefs.getString(_kAiEndpoint) ?? '',
      preferredFocus: prefs.getString(_kPreferredFocus) ?? 'openings',
      hasCompletedOnboarding: prefs.getBool(_kOnboardingDone) ?? false,
      accountType: prefs.getString(_kAccountType) ?? 'guest',
      accountEmail: prefs.getString(_kAccountEmail) ?? '',
      displayName: prefs.getString(_kDisplayName) ?? '',
      playMode: prefs.getString(_kPlayMode) ?? 'match',
      reduceVisualEffects: prefs.getBool(_kReduceEffects) ?? false,
      puzzleRetryAfterMistake: prefs.getBool(_kPuzzleRetry) ?? true,
      showPossibleMoves: prefs.getBool(_kShowPossibleMoves) ?? true,
      fastMoves: prefs.getBool(_kFastMoves) ?? false,
      zenMode: prefs.getBool(_kZenMode) ?? false,
      colorBlindMode: prefs.getBool(_kColorBlind) ?? false,
      autoCoachEnabled: prefs.getBool(_kAutoCoach) ?? true,
      cloudAiCoachEnabled: prefs.getBool(_kCloudAiCoach) ?? true,
      smartBrakeEnabled: prefs.getBool(_kSmartBrake) ?? true,
    );
  }

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);
  SecureSecretsStore get _secrets => ref.read(secureSecretsProvider);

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

  void setCoachEgyptian(bool val) {
    state = state.copyWith(coachEgyptian: val);
    _prefs.setBool(_kCoachEgyptian, val);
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
    if (trimmed.isEmpty &&
        state.chessComUsername.trim().isEmpty &&
        !ref.read(userStatsProvider).placementCompleted) {
      ref.read(userStatsProvider.notifier).clearPlacementCalibration();
    }
  }

  void setChessComUsername(String username) {
    final trimmed = username.trim();
    state = state.copyWith(chessComUsername: trimmed);
    _prefs.setString(_kChessComUser, trimmed);
    _touchSettings();
    if (trimmed.isEmpty &&
        state.lichessUsername.trim().isEmpty &&
        !ref.read(userStatsProvider).placementCompleted) {
      ref.read(userStatsProvider.notifier).clearPlacementCalibration();
    }
  }

  void setCloudEvalEnabled(bool val) {
    state = state.copyWith(cloudEvalEnabled: val);
    _prefs.setBool(_kCloudEval, val);
    _touchSettings();
  }

  void setLichessApiToken(String token) {
    final trimmed = token.trim();
    state = state.copyWith(lichessApiToken: trimmed);
    _secrets.set(SecureSecretsStore.kLichessToken, trimmed);
    _prefs.remove(_kLichessToken);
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
    _secrets.set(SecureSecretsStore.kServerApiKey, cleanKey);
    _prefs.remove(_kServerApiKey);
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
    _secrets.set(SecureSecretsStore.kAiApiKey, cleanKey);
    _prefs.remove(_kAiApiKey);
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

  void setSmartBrakeEnabled(bool val) {
    state = state.copyWith(smartBrakeEnabled: val);
    _prefs.setBool(_kSmartBrake, val);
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

  /// Removes the personal identity kept in settings (display name and linked
  /// Chess.com / Lichess usernames + token). Used after a successful account
  /// deletion, whose confirmation promises the data leaves this device too.
  void clearAccountIdentity() {
    state = state.copyWith(
      displayName: '',
      lichessUsername: '',
      chessComUsername: '',
      lichessApiToken: '',
    );
    _prefs.setString(_kDisplayName, '');
    _prefs.setString(_kLichessUser, '');
    _prefs.setString(_kChessComUser, '');
    _secrets.remove(SecureSecretsStore.kLichessToken);
    _prefs.remove(_kLichessToken);
    _touchSettings();
  }

  void clearAccountIdentityAndOnboarding() {
    clearAccountIdentity();
    state = state.copyWith(hasCompletedOnboarding: false);
    _prefs.setBool(_kOnboardingDone, false);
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
    _secrets.set(SecureSecretsStore.kServerApiKey, auth.sessionToken);
    _prefs.remove(_kServerApiKey);
    if (auth.deviceSecret != null && auth.deviceSecret!.isNotEmpty) {
      _secrets.set(SecureSecretsStore.kDeviceSecret, auth.deviceSecret!);
    }
    _prefs.setString(_kAccountType, auth.accountType);
    _prefs.setString(_kAccountEmail, cleanEmail);
    if (cleanName.isNotEmpty) {
      _prefs.setString(_kDisplayName, cleanName);
    }
    ref.read(chessMindApiClientProvider).configure(
          baseUrl: state.serverBaseUrl,
          apiKey: auth.sessionToken,
          deviceSecret: _secrets.getOrCreateDeviceSecret(),
        );
  }

  void clearAuthToGuest() {
    state = state.copyWith(
      serverApiKey: '',
      accountType: 'guest',
      accountEmail: '',
    );
    _secrets.remove(SecureSecretsStore.kServerApiKey);
    _prefs.remove(_kServerApiKey);
    _prefs.setString(_kAccountType, 'guest');
    _prefs.remove(_kAccountEmail);
    ref.read(chessMindApiClientProvider).configure(
          baseUrl: state.serverBaseUrl,
          apiKey: '',
          deviceSecret: _secrets.getOrCreateDeviceSecret(),
        );
    final stats = ref.read(userStatsProvider);
    if (!stats.placementCompleted &&
        state.lichessUsername.trim().isEmpty &&
        state.chessComUsername.trim().isEmpty) {
      ref.read(userStatsProvider.notifier).clearPlacementCalibration();
    }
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
    final nextReduceEffects =
        srv['reduce_motion'] as bool? ?? state.reduceVisualEffects;
    final nextPuzzleRetry =
        srv['puzzle_retry_after_mistake'] as bool? ??
            state.puzzleRetryAfterMistake;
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
      reduceVisualEffects: nextReduceEffects,
      puzzleRetryAfterMistake: nextPuzzleRetry,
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
    await _prefs.setBool(_kReduceEffects, nextReduceEffects);
    await _prefs.setBool(_kPuzzleRetry, nextPuzzleRetry);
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

  /// Board wire names live on [BoardThemeOption.wireName]; legacy aliases
  /// (`green`, `brown`, `walnut`, `wood2`, `blue`) are still accepted.
  static BoardThemeOption? _parseBoardThemeWire(String? raw) =>
      BoardThemeOption.fromWire(raw);

  @visibleForTesting
  static BoardThemeOption? parseBoardThemeWireForTest(String? raw) =>
      _parseBoardThemeWire(raw);

  @visibleForTesting
  static PieceSetOption? parsePieceSetWireForTest(String? raw) =>
      _parsePieceSetWire(raw);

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

