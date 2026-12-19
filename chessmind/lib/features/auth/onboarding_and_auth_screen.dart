import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/network/chessmind_api_client.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/lotus_components.dart';
import '../account/auto_blunder_service.dart';
import '../account/chess_accounts_service.dart';
import '../account/guided_coach_plan.dart';
import '../account/player_calibration_service.dart';
import '../review/online_import_service.dart';
import '../train/placement_and_roadmap.dart';
import 'auth_error_text.dart';

/// Impeccable Pure Lotus First-Launch Onboarding:
/// - Step 0: Direct Welcome + Instant Chess.com / Lichess Calibration (or 1-tap Stage 1 / 8-position Placement Test).
/// - Step 1: Personalized Path Reveal (verified avatar, calibrated Stage 1..14, skipped stages, icon-based Elo target with zero missing glyphs, and 1-tap Start).
/// - Step 2: Optional Email + Password Cloud Account (only if explicitly requested).
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0; // 0: Connect, 1: Calibrated Reveal, 2: Optional Email Auth, 3: Start choice
  int _stepBeforeAuth = 0; // where "back" returns to from the email step
  String _platform = 'chesscom';
  final _handleCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  bool _isLoginTab = false;
  bool _busy = false;
  bool _isError = false;
  String? _statusMessage;
  VerifiedChessProfile? _verifiedProfile;
  int _importedGamesCount = 0;
  int _estimatedElo = 200;

  @override
  void dispose() {
    _handleCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _linkOnlineHandle(bool isAr) async {
    final handle = _handleCtrl.text.trim();
    if (handle.isEmpty) {
      setState(() {
        _isError = true;
        _statusMessage = isAr
            ? 'اكتب اسم المستخدم أولاً، أو اختر طريقة أخرى للبدء بالأسفل.'
            : 'Type your username first, or choose another way to start below.';
      });
      return;
    }

    setState(() {
      _busy = true;
      _isError = false;
      _statusMessage = isAr
          ? 'جارٍ التحقق من الحساب وجلب آخر 50 مباراة...'
          : 'Verifying profile & pulling last 50 games...';
    });

    try {
      final settingsCtrl = ref.read(settingsProvider.notifier);
      final accountsSvc = ref.read(chessAccountsServiceProvider);
      final svc = OnlineImportService();

      VerifiedChessProfile? verified;
      if (_platform == 'lichess') {
        verified = await accountsSvc.verifyLichessProfile(handle);
      } else {
        verified = await accountsSvc.verifyChessComProfile(handle);
      }

      if (verified == null) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _isError = true;
          _statusMessage = isAr
              ? 'لم نعثر على الحساب «$handle» — تأكد من تهجئة الاسم.'
              : 'Could not find "$handle" — check the spelling.';
        });
        return;
      }

      if (_platform == 'lichess') {
        settingsCtrl.setLichessUsername(verified.username);
      } else {
        settingsCtrl.setChessComUsername(verified.username);
      }

      List<OnlineImportedGame> games = const [];
      String? gamesImportWarning;
      try {
        games = _platform == 'lichess'
            ? await svc.fetchLichessGames(verified.username, maxGames: 50)
            : await svc.fetchChessComGames(verified.username, maxGames: 50);
      } catch (_) {
        gamesImportWarning = isAr
            ? 'تم ربط الحساب (${verified.username}) لكن تعذّر سحب المباريات الآن (ضعف الاتصال المؤقت) — سنحاول المزامنة لاحقاً.'
            : 'Linked ${verified.username}, but recent games could not be fetched right now (rate limit or network) — we will sync later.';
      }

      final statsCtrl = ref.read(userStatsProvider.notifier);
      if (games.isNotEmpty) {
        final savedBatch = games.map((g) => g.toSavedGame()).toList();
        statsCtrl.saveImportedGamesBatch(savedBatch);
        _importedGamesCount = games.length;
        // Auto-extract real blunders & strengths immediately during onboarding!
        try {
          final cards = await AutoBlunderExtractor.extractAsync(
            savedBatch,
            usernames: {verified.username},
            maxCards: 6,
            maxGamesToScan: math.min(savedBatch.length, 10),
          );
          if (!mounted) return;
          statsCtrl.upsertMistakeCardsBatch(cards);
          final digest = AutoBlunderExtractor.buildStudyDigest(
            analyzedGames: savedBatch,
            extractedCards: cards,
            usernames: {verified.username},
          );
          await ref.read(sharedPreferencesProvider).setString(
                'coach_latest_digest_json',
                jsonEncode(digest.toJson()),
              );
          ref.invalidate(accountSyncProvider);
        } catch (_) {}
      }

      int? calibratedElo =
          PlayerCalibrationService.representativeEloFromProfile(verified);
      if (calibratedElo == null && games.isNotEmpty) {
        final lower = verified.username.toLowerCase();
        for (final g in games) {
          final isWhite = g.white.toLowerCase() == lower;
          final r = isWhite ? g.whiteRating : g.blackRating;
          if (r != null && r >= 400 && r <= 3500) {
            calibratedElo = r;
            break;
          }
        }
      }
      if (calibratedElo != null) {
        _estimatedElo = calibratedElo;
        statsCtrl.saveOnlineCalibrationElo(calibratedElo);
      }

      if (!mounted) return;
      setState(() {
        _verifiedProfile = verified;
        _busy = false;
        _isError = false;
        _statusMessage = gamesImportWarning;
        _step = 1;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _isError = true;
        _statusMessage = isAr
            ? 'تعذّر الاتصال حالياً — يمكنك البدء فوراً أوفلاين وسنزامن لاحقاً.'
            : 'Network unavailable — start offline now and sync later.';
      });
    }
  }

  /// "Let me pick my level": a short self-assessment for players who neither
  /// want to link an account nor take the placement test.
  Future<void> _pickLevelManually(bool isAr) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isAr ? 'ما الذي يصفك أكثر؟' : 'Which describes you best?',
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                isAr
                    ? 'يمكنك تغيير مستواك لاحقاً من أي قسم في المسار.'
                    : 'You can switch sections on the path at any time.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              for (final level in kSelfAssessedLevels) ...[
                _StartPathTile(
                  key: ValueKey('self_level_${level.elo}'),
                  icon: level.icon,
                  title: level.title(isAr),
                  subtitle: isAr
                      ? 'تقييم تقريبي ${level.elo}'
                      : 'Approx. rating ${level.elo}',
                  enabled: true,
                  onTap: () => Navigator.of(ctx).pop(level.elo),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    ref.read(userStatsProvider.notifier).saveOnlineCalibrationElo(picked);
    setState(() {
      _estimatedElo = picked;
      _statusMessage = null;
      _isError = false;
      _step = 1;
    });
  }

  Future<void> _continueAsGuest() async {
    setState(() => _busy = true);
    ref.read(settingsProvider.notifier).completeOnboarding();
    final settings = ref.read(settingsProvider);
    if (settings.useCloudServer) {
      ref.read(chessMindApiClientProvider).ensureSession().ignore();
    }
    ref.read(soundServiceProvider).playVoiceClip(
          'welcome_coach',
          isArabic: settings.isArabic,
          voiceEnabled: settings.voiceCoachEnabled,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    context.go('/train');
  }

  Future<void> _submitEmailAuth(bool isAr) async {
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    if (!email.contains('@') || password.length < 8) {
      setState(() {
        _isError = true;
        _statusMessage = isAr
            ? 'يرجى إدخال بريد إلكتروني صحيح وكلمة مرور من 8 أحرف على الأقل.'
            : 'Enter a valid email and a password of at least 8 characters.';
      });
      return;
    }

    setState(() {
      _busy = true;
      _isError = false;
      _statusMessage = null;
    });

    if (!_isLoginTab && _nameCtrl.text.trim().isNotEmpty) {
      ref.read(settingsProvider.notifier).setDisplayName(_nameCtrl.text.trim());
    }

    final statsCtrl = ref.read(userStatsProvider.notifier);
    final res = _isLoginTab
        ? await statsCtrl.loginAccount(email: email, password: password)
        : await statsCtrl.registerAccount(
            email: email,
            password: password,
            displayName: _nameCtrl.text.trim(),
          );

    if (!mounted) return;
    setState(() => _busy = false);

    if (!res.success || res.data == null) {
      setState(() {
        _isError = true;
        _statusMessage = authErrorText(
          res.error,
          isAr: isAr,
          action: _isLoginTab ? AuthAction.login : AuthAction.register,
        );
      });
      return;
    }

    ref.read(settingsProvider.notifier).completeOnboarding();
    final recovery = res.data!.recoveryCode;
    if (recovery != null && recovery.isNotEmpty) {
      await _showRecoveryCodeDialog(context, recovery, isAr);
    }
    if (!mounted) return;
    if (_isLoginTab) {
      context.go('/train');
    } else {
      // Newly registered email account: invite immediate calibration or straight into Guided Plan!
      final hasGames = ref.read(userStatsProvider).savedGames.isNotEmpty;
      if (hasGames) {
        context.go('/train');
      } else {
        setState(() {
          _estimatedElo = ref.read(userStatsProvider).effectiveElo;
          _step = 1;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final settingsCtrl = ref.read(settingsProvider.notifier);
    final isAr = settings.isArabic;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    // System / browser back inside onboarding steps returns one step instead
    // of leaving the app.
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _busy) return;
        setState(() {
          _statusMessage = null;
          _isError = false;
          _step = _step == 2 ? _stepBeforeAuth : 0;
        });
      },
      child: Scaffold(
      body: SafeArea(
        child: WideReadingColumn(
          maxWidth: 560,
          horizontalPadding: 22,
          child: Column(
            children: [
              // Calm utility top bar: Back / Brand on start, Language + Skip on end
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 8),
                child: Row(
                  children: [
                    if (_step > 0)
                      IconButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _statusMessage = null;
                                  _isError = false;
                                  // From the email step, go back to wherever
                                  // the player came from (start or reveal).
                                  _step = _step == 2 ? _stepBeforeAuth : 0;
                                }),
                        icon: const Icon(Icons.arrow_back_rounded, size: 21),
                        visualDensity: VisualDensity.compact,
                      )
                    else
                      const SizedBox(width: 8),
                    const Spacer(),
                    LotusPressable(
                      onTap: _busy
                          ? null
                          : () {
                              setState(() {
                                _statusMessage = null;
                                _isError = false;
                              });
                              settingsCtrl.toggleLocale();
                            },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkSurface
                              : AppColors.lightSurface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isDark
                                ? AppColors.darkBorder
                                : AppColors.lightBorder,
                            width: 0.75,
                          ),
                        ),
                        child: Text(
                          isAr ? 'English' : 'العربية',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: _busy ? null : _continueAsGuest,
                      child: Text(
                        isAr ? 'تخطي' : 'Skip',
                        style: TextStyle(color: muted),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: KeyedSubtree(
                        key: ValueKey(_step),
                        child: switch (_step) {
                          0 => _buildStep0ConnectOrStart(
                              context,
                              isAr,
                              theme,
                              isDark,
                              muted,
                            ),
                          3 => _buildStep3StartChoice(
                              context,
                              isAr,
                              theme,
                              muted,
                            ),
                          1 => _buildStep1CalibratedReveal(
                              context,
                              settings,
                              isAr,
                              theme,
                              isDark,
                              muted,
                            ),
                          _ => _buildStep2EmailAuth(
                              context,
                              isAr,
                              theme,
                              muted,
                            ),
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildStep0ConnectOrStart(
    BuildContext context,
    bool isAr,
    ThemeData theme,
    bool isDark,
    Color muted,
  ) {
    final hasTypedHandle = _handleCtrl.text.trim().isNotEmpty;

    // Minimal, Lotus-style first screen: one sentence, one field, the
    // platform switch, one primary action and a small sign-in link.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 40),
        Text(
          isAr
              ? 'أدخل اسم حسابك على الإنترنت،\nونحن نتولّى الباقي.'
              : 'Just enter your online account,\nwe\u2019ll take care of the rest.',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            fontSize: 24,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 28),
        TextField(
          key: const ValueKey('onboarding_handle_field'),
          controller: _handleCtrl,
          textInputAction: TextInputAction.go,
          onChanged: (_) => setState(() {
            if (_isError) {
              _isError = false;
              _statusMessage = null;
            }
          }),
          onSubmitted: (_) {
            if (!_busy && _handleCtrl.text.trim().isNotEmpty) {
              _linkOnlineHandle(isAr);
            }
          },
          decoration: InputDecoration(
            labelText: isAr ? 'اسم المستخدم' : 'Username',
          ),
        ),
        const SizedBox(height: 12),
        LotusSegmentedTabs(
          labels: const ['Chess.com', 'Lichess'],
          selectedIndex: _platform == 'lichess' ? 1 : 0,
          onChanged: (idx) => setState(() {
            _platform = idx == 1 ? 'lichess' : 'chesscom';
            _statusMessage = null;
            _isError = false;
          }),
        ),
        if (_statusMessage != null) ...[
          const SizedBox(height: 12),
          Text(
            _statusMessage!,
            style: TextStyle(
              color: _isError ? AppColors.coral : muted,
              fontSize: 13,
            ),
          ),
        ],
        const SizedBox(height: 28),
        FilledButton(
          key: const ValueKey('onboarding_primary'),
          onPressed: (_busy || !hasTypedHandle)
              ? null
              : () => _linkOnlineHandle(isAr),
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(isAr ? 'متابعة' : 'Continue'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          key: const ValueKey('onboarding_skip_no_account'),
          onPressed: _busy
              ? null
              : () => setState(() {
                    _statusMessage = null;
                    _isError = false;
                    _step = 3;
                  }),
          child: Text(
            isAr
                ? 'تخطي والبدء بدون ربط حساب'
                : 'Skip & start without linking',
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: TextButton(
            key: const ValueKey('onboarding_sign_in_link'),
            onPressed: _busy
                ? null
                : () => setState(() {
                      _statusMessage = null;
                      _isLoginTab = true;
                      _stepBeforeAuth = 0;
                      _step = 2;
                    }),
            child: Text.rich(
              TextSpan(
                text: isAr
                    ? 'استخدمت ChessMind من قبل؟ '
                    : 'Used ChessMind before? ',
                style: TextStyle(fontSize: 13, color: muted),
                children: [
                  TextSpan(
                    text: isAr ? 'تسجيل الدخول' : 'Sign in',
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// "No account" → where to start. Three calm choices, nothing else.
  Widget _buildStep3StartChoice(
    BuildContext context,
    bool isAr,
    ThemeData theme,
    Color muted,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Text(
          isAr ? 'من أين تحب أن تبدأ؟' : 'Where would you like to start?',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            fontSize: 24,
          ),
        ),
        const SizedBox(height: 24),
        _StartPathTile(
          key: const ValueKey('onboarding_path_beginner'),
          icon: Icons.school_outlined,
          title: isAr ? 'مبتدئ من الصفر (المرحلة 1)' : 'Complete beginner (Stage 1)',
          subtitle: isAr
              ? 'ابدأ بالدرس الأول: كيف تتحرك القطع'
              : 'Begin with lesson one: how the pieces move',
          enabled: !_busy,
          onTap: () {
            ref.read(userStatsProvider.notifier).saveOnlineCalibrationElo(100);
            _continueAsGuest();
          },
        ),
        const SizedBox(height: 10),
        _StartPathTile(
          key: const ValueKey('onboarding_path_placement'),
          icon: Icons.quiz_outlined,
          title: isAr ? 'اختبر مستواي' : 'Test my level',
          subtitle: isAr
              ? '8 مواقف قصيرة تحدد نقطة بدايتك'
              : '8 short positions set your starting point',
          enabled: !_busy,
          onTap: () => context.push('/placement'),
        ),
        const SizedBox(height: 10),
        _StartPathTile(
          key: const ValueKey('onboarding_path_pick_level'),
          icon: Icons.tune_rounded,
          title: isAr ? 'سأختار مستواي بنفسي' : 'Let me pick my level',
          subtitle: isAr
              ? 'اختر ما يصفك ونضبط البداية'
              : 'Pick what describes you',
          enabled: !_busy,
          onTap: () => _pickLevelManually(isAr),
        ),
      ],
    );
  }

  Widget _buildStep1CalibratedReveal(
    BuildContext context,
    AppSettings settings,
    bool isAr,
    ThemeData theme,
    bool isDark,
    Color muted,
  ) {
    final stats = ref.watch(userStatsProvider);
    final activeElo = stats.placementEstimatedElo ?? _estimatedElo;
    final projection = SkillCalibrator.computeEloProjection(
      currentElo: activeElo,
      completedItems: 0,
      totalItems: 162,
      lessonsPerDay: 2,
    );
    final targetElo = math.max(activeElo + 75, projection.projectedElo90d);
    final startChapterIdx =
        PlayerCalibrationService.recommendedChapterIndexForElo(activeElo);
    final startStage = startChapterIdx + 1;
    final summary = PlayerCalibrationService.analyzeSavedGames(
      stats.savedGames,
      usernames: {
        settings.lichessUsername,
        settings.chessComUsername,
      },
    );
    final profile = _verifiedProfile;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isAr ? 'مسارك المخصّص جاهز.' : 'Your Personalized Path is Ready.',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            fontSize: 25,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          startChapterIdx > 0
              ? (isAr
                  ? (startChapterIdx == 1
                      ? 'تخطّينا المرحلة الأولى الأساسية لتبدأ مباشرة من مستواك الفعلي.'
                      : startChapterIdx == 2
                          ? 'تخطّينا أول مرحلتين أساسيتين لتبدأ مباشرة من مستواك الفعلي.'
                          : startChapterIdx <= 10
                              ? 'تخطّينا أول $startChapterIdx مراحل أساسية لتبدأ مباشرة من مستواك الفعلي.'
                              : 'تخطّينا أول $startChapterIdx مرحلةً أساسيةً لتبدأ مباشرة من مستواك الفعلي.')
                  : 'We skipped the first $startChapterIdx basic stages so you start right at your level.')
              : (isAr
                  ? 'سنبدأ معاً من المرحلة الأولى بخطوات تفاعلية هادئة.'
                  : 'We will begin at Stage 1 with calm, interactive lessons.'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: muted, height: 1.4),
        ),
        const SizedBox(height: 20),
        LotusElevatedCard(
          padding: const EdgeInsets.all(22),
          radius: 22,
          child: Column(
            children: [
              if (profile != null) ...[
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isDark
                        ? AppColors.darkSurfaceElevated
                        : AppColors.lightSurfaceElevated,
                    border: Border.all(
                      color: AppColors.emerald.withValues(alpha: 0.35),
                      width: 1.5,
                    ),
                  ),
                  child: ClipOval(
                    child: (profile.avatarUrl != null &&
                            profile.avatarUrl!.isNotEmpty)
                        ? Image.network(
                            profile.avatarUrl!,
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Icon(
                              Icons.person_rounded,
                              size: 28,
                              color: AppColors.emerald,
                            ),
                            loadingBuilder: (_, child, progress) =>
                                progress == null
                                    ? child
                                    : const Center(
                                        child: Icon(
                                          Icons.person_rounded,
                                          size: 26,
                                          color: AppColors.emerald,
                                        ),
                                      ),
                          )
                        : const Icon(
                            Icons.person_rounded,
                            size: 28,
                            color: AppColors.emerald,
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  [
                    if (profile.title != null && profile.title!.isNotEmpty)
                      profile.title!,
                    profile.username,
                  ].join(' '),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
              ] else ...[
                const ChessMindBrandLogo(size: 52),
                const SizedBox(height: 12),
              ],
              Text(
                isAr
                    ? 'المرحلة $startStage من 14'
                    : 'Stage $startStage of 14',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              // Use explicit Flutter Icon instead of Unicode '→' so zero missing-glyph boxes ever appear!
              if (activeElo >= 2500)
                Text(
                  isAr
                      ? 'Elo $activeElo · مستوى الأساتذة'
                      : 'Elo $activeElo · Master Tier',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.emerald,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                )
              else
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Elo $activeElo',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(
                          Icons.trending_flat_rounded,
                          size: 20,
                          color: AppColors.emerald,
                        ),
                      ),
                      Text(
                        '$targetElo',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.emerald,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              if (activeElo < 2500) ...[
                const SizedBox(height: 4),
                Text(
                  isAr
                      ? 'الهدف المتوقع خلال 90 يوماً (15 دقيقة يومياً)'
                      : 'Projected 90-day target (15 min/day)',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
              if (_importedGamesCount > 0 || (summary?.totalGames ?? 0) > 0) ...[
                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    Chip(
                      avatar: const Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.emerald,
                        size: 16,
                      ),
                      label: Text(
                        isAr
                            ? '${summary?.totalGames ?? _importedGamesCount} مباراة محلّلة'
                            : '${summary?.totalGames ?? _importedGamesCount} games analyzed',
                      ),
                    ),
                    if (summary != null)
                      Chip(
                        label: Text(
                          isAr
                              ? 'نسبة الفوز ${summary.winRate}%'
                              : '${summary.winRate}% Win Rate',
                        ),
                      ),
                  ],
                ),
                if (summary?.weakestOpening != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    isAr
                        ? 'أولوية التدريب: ${summary!.weakestOpening!.name} (${summary.weakestOpening!.winRate}% فوز)'
                        : 'Focus opening: ${summary!.weakestOpening!.name} (${summary.weakestOpening!.winRate}% win)',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.amber,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                Builder(
                  builder: (context) {
                    final plan = ref.watch(playerGuidedPlanProvider);
                    return Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: (isDark
                                  ? AppColors.darkSurfaceElevated
                                  : AppColors.lightSurfaceElevated)
                              .withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (plan.strengths(isAr).isNotEmpty)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    Icons.check_circle_rounded,
                                    color: AppColors.emerald,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      plan.strengths(isAr).first,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            if (plan.weaknesses(isAr).isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    Icons.warning_amber_rounded,
                                    color: AppColors.amber,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      plan.weaknesses(isAr).first,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 8),
                            Text(
                              plan.coachDecision(isAr),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (_statusMessage != null && _statusMessage!.trim().isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (_isError ? AppColors.coral : AppColors.amber)
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: (_isError ? AppColors.coral : AppColors.amber)
                    .withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _statusMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: _isError ? AppColors.coral : null,
                  ),
                ),
                if (profile != null &&
                    _importedGamesCount == 0 &&
                    (summary?.totalGames ?? 0) == 0) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    key: const ValueKey('onboarding_retry_games_import'),
                    onPressed: _busy ? null : () => _linkOnlineHandle(isAr),
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: Text(
                      isAr
                          ? 'إعادة محاولة سحب المباريات'
                          : 'Retry Fetching Games',
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        FilledButton.icon(
          onPressed: _busy ? null : _continueAsGuest,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.play_arrow_rounded, size: 20),
          label: Text(
            isAr ? 'ابدأ خطتي المتكاملة الآن' : 'Start My Guided Plan Now',
          ),
        ),
        const SizedBox(height: 8),
        if (_verifiedProfile == null && _importedGamesCount == 0) ...[
          OutlinedButton.icon(
            onPressed: _busy ? null : () => context.push('/placement'),
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: Text(
              isAr
                  ? 'اختبر مستواي وأسلوبي أولاً (موصى به)'
                  : 'Take Level & Style Assessment First',
            ),
          ),
          const SizedBox(height: 6),
        ],
        if (!settings.isRegisteredAccount)
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _statusMessage = null;
                      _isLoginTab = false;
                      _stepBeforeAuth = 1;
                      _step = 2;
                    }),
            child: Text(
              isAr
                  ? 'أو احفظ تقدمك عبر الأجهزة ببريد إلكتروني (اختياري)'
                  : 'Or save progress across devices with Email (optional)',
              style: TextStyle(fontSize: 12.5, color: muted),
            ),
          ),
      ],
    );
  }

  Widget _buildStep2EmailAuth(
    BuildContext context,
    bool isAr,
    ThemeData theme,
    Color muted,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isAr
              ? 'حفظ التقدم عبر جميع أجهزتك'
              : 'Sync Progress Across Your Devices',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          isAr
              ? 'أنشئ حساباً مجانياً لمزامنة مستواك بين الهاتف والتابلت، أو ابدأ مباشرة أوفلاين.'
              : 'Create a free cloud account to sync between phone and tablet, or start right away.',
          style: theme.textTheme.bodyMedium?.copyWith(color: muted),
        ),
        const SizedBox(height: 18),
        LotusElevatedCard(
          padding: const EdgeInsets.all(18),
          radius: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LotusSegmentedTabs(
                labels: isAr
                    ? const ['حساب جديد', 'تسجيل الدخول']
                    : const ['Create Account', 'Sign In'],
                selectedIndex: _isLoginTab ? 1 : 0,
                onChanged: (idx) => setState(() {
                  _isLoginTab = idx == 1;
                  _statusMessage = null;
                }),
              ),
              const SizedBox(height: 14),
              if (!_isLoginTab) ...[
                TextField(
                  controller: _nameCtrl,
                  decoration: InputDecoration(
                    hintText: isAr
                        ? 'الاسم المعروض (اختياري)'
                        : 'Display name (optional)',
                    prefixIcon: const Icon(Icons.badge_outlined, size: 19),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  hintText: isAr ? 'البريد الإلكتروني' : 'Email address',
                  prefixIcon: const Icon(Icons.email_outlined, size: 19),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _passwordCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  hintText:
                      isAr ? 'كلمة المرور (8 أحرف+)' : 'Password (8+ characters)',
                  prefixIcon: const Icon(Icons.lock_outline_rounded, size: 19),
                ),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _statusMessage!,
                  style: const TextStyle(
                    color: AppColors.coral,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _busy ? null : () => _submitEmailAuth(isAr),
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        _isLoginTab
                            ? Icons.login_rounded
                            : Icons.person_add_alt_1_rounded,
                        size: 19,
                      ),
                label: Text(
                  _isLoginTab
                      ? (isAr ? 'تسجيل الدخول ودمج التقدم' : 'Sign In & Merge')
                      : (isAr ? 'إنشاء الحساب والبدء' : 'Create Account & Start'),
                ),
              ),
              if (_isLoginTab) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => showForgotPasswordSheet(
                            context,
                            ref,
                            isAr,
                            initialEmail: _emailCtrl.text.trim(),
                            onResetSignedIn: () {
                              ref
                                  .read(settingsProvider.notifier)
                                  .completeOnboarding();
                              if (context.mounted) context.go('/train');
                            },
                          ),
                  child: Text(
                    isAr ? 'نسيت كلمة المرور؟' : 'Forgot Password?',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
              _OAuthButtonsRow(busy: _busy, isAr: isAr),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_verifiedProfile == null) ...[
          OutlinedButton.icon(
            onPressed: _busy ? null : () => context.push('/placement'),
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: Text(
              isAr
                  ? 'اختبر مستواي لتحديد خطتي بدقة'
                  : 'Take Level & Style Test First',
            ),
          ),
          const SizedBox(height: 8),
        ],
        OutlinedButton(
          onPressed: _busy ? null : _continueAsGuest,
          child: Text(isAr ? 'الدخول للتدريب الآن بدون بريد' : 'Enter Training Locally Now'),
        ),
      ],
    );
  }
}

/// Dedicated Account & Cloud Sync Management Screen (`/account-auth`).
class AccountAuthScreen extends ConsumerStatefulWidget {
  const AccountAuthScreen({super.key, this.initialMode = 0});

  /// 0: sign in, 1: register, 2: recover with the one-time recovery code.
  final int initialMode;

  @override
  ConsumerState<AccountAuthScreen> createState() => _AccountAuthScreenState();
}

class _AccountAuthScreenState extends ConsumerState<AccountAuthScreen> {
  late int _mode = widget.initialMode.clamp(0, 2); // 0: login, 1: register, 2: recover
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _recoveryCtrl = TextEditingController();
  bool _syncing = false;
  bool _loggingOut = false;
  bool _submitting = false;
  bool get _busy => _syncing || _loggingOut || _submitting;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _nameCtrl.dispose();
    _recoveryCtrl.dispose();
    super.dispose();
  }

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  Future<void> _syncNow(bool isAr) async {
    setState(() => _syncing = true);
    final res = await ref.read(userStatsProvider.notifier).syncNow();
    if (!mounted) return;
    setState(() => _syncing = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            res.success
                ? (isAr
                    ? 'تمت مزامنة تقدّمك مع حسابك ✓'
                    : 'Your progress is synced ✓')
                : authErrorText(res.error, isAr: isAr, action: AuthAction.sync),
          ),
        ),
      );
  }

  Future<void> _deleteAccount(bool isAr) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'حذف الحساب نهائياً؟' : 'Delete account permanently?'),
        content: Text(
          isAr
              ? 'سيتم حذف حسابك وكل بياناتك المتزامنة (التقدم، المباريات، الأصدقاء، الأندية) من الخادم ومن هذا الجهاز. لا يمكن التراجع عن ذلك.'
              : 'Your account and all synced data (progress, games, friends, clubs) will be deleted from the server and this device. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.coral,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isAr ? 'حذف نهائياً' : 'Delete forever'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _loggingOut = true);
    final ok = await ref.read(userStatsProvider.notifier).deleteAccountAndData();
    if (!mounted) return;
    if (ok) {
      // The dialog promised the data leaves this device too: also drop the
      // account identity that lives in settings (name, linked usernames).
      ref.read(settingsProvider.notifier).clearAccountIdentity();
    }
    setState(() => _loggingOut = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? (isAr ? 'تم حذف الحساب وكل بياناته.' : 'Account and all its data deleted.')
                : (isAr
                    ? 'تعذّر حذف الحساب — لم يتغيّر شيء. تحقّق من الاتصال وحاول مجدداً.'
                    : 'Could not delete the account — nothing was changed. Check your connection and try again.'),
          ),
        ),
      );
  }

  Future<void> _submit(bool isAr) async {
    final wasOnboarding = !ref.read(settingsProvider).hasCompletedOnboarding;
    final email = _emailCtrl.text.trim();
    final password = _passCtrl.text;
    if (!_emailPattern.hasMatch(email)) {
      setState(() {
        _error = isAr
            ? 'يرجى إدخال بريد إلكتروني صحيح.'
            : 'Please enter a valid email address.';
      });
      return;
    }
    if (_mode == 0 && password.isEmpty) {
      setState(() {
        _error = isAr
            ? 'يرجى إدخال كلمة المرور.'
            : 'Please enter your password.';
      });
      return;
    }
    if (_mode != 0 && password.length < 8) {
      setState(() {
        _error = isAr
            ? 'يجب أن تكون كلمة المرور 8 أحرف على الأقل.'
            : 'Password must be at least 8 characters.';
      });
      return;
    }
    if (_mode == 2 && _recoveryCtrl.text.trim().isEmpty) {
      setState(() {
        _error = isAr
            ? 'يرجى إدخال رمز الاسترداد.'
            : 'Please enter your recovery code.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    final statsCtrl = ref.read(userStatsProvider.notifier);
    ChessMindApiResult<ApiAuthResponse> res;
    if (_mode == 0) {
      res = await statsCtrl.loginAccount(
        email: _emailCtrl.text.trim(),
        password: _passCtrl.text,
      );
    } else if (_mode == 1) {
      res = await statsCtrl.registerAccount(
        email: _emailCtrl.text.trim(),
        password: _passCtrl.text,
        displayName: _nameCtrl.text.trim(),
      );
    } else {
      res = await statsCtrl.recoverAccountPassword(
        email: _emailCtrl.text.trim(),
        recoveryCode: _recoveryCtrl.text.trim(),
        newPassword: _passCtrl.text,
      );
    }

    if (!mounted) return;
    setState(() => _submitting = false);

    if (!res.success || res.data == null) {
      setState(
        () => _error = authErrorText(
          res.error,
          isAr: isAr,
          action: switch (_mode) {
            0 => AuthAction.login,
            1 => AuthAction.register,
            _ => AuthAction.recover,
          },
        ),
      );
      return;
    }

    if (res.data!.recoveryCode != null && res.data!.recoveryCode!.isNotEmpty) {
      await _showRecoveryCodeDialog(context, res.data!.recoveryCode!, isAr);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            switch (_mode) {
              0 => isAr
                  ? 'تم تسجيل الدخول ودمج تقدّمك ✓'
                  : 'Signed in — your progress is merged ✓',
              1 => isAr
                  ? 'تم إنشاء حسابك وحفظ تقدّمك ✓'
                  : 'Account created — your progress is saved ✓',
              _ => isAr
                  ? 'تم تعيين كلمة المرور الجديدة وتسجيل دخولك ✓'
                  : 'New password set — you are signed in ✓',
            },
          ),
        ),
      );
      ref.read(settingsProvider.notifier).completeOnboarding();
      // Reached from first-run onboarding: popping would land back on the
      // welcome flow although the player is now signed in.
      if (!wasOnboarding && context.canPop()) {
        context.pop();
      } else {
        context.go('/train');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(userStatsProvider);
    final isAr = settings.isArabic;

    return Scaffold(
      appBar: AppBar(
        leading: const LotusBackOrHomeButton(),
        title: Text(
          isAr ? 'المزامنة السحابية عبر الأجهزة' : 'Cross-Device Cloud Sync',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: WideReadingColumn(
          maxWidth: 560,
          horizontalPadding: 20,
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 14),
            children: [
              LotusElevatedCard(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const ChessMindBrandLogo(size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            settings.isRegisteredAccount
                                ? (settings.displayName.isNotEmpty
                                    ? settings.displayName
                                    : settings.accountEmail)
                                : (isAr
                                    ? 'وضع الضيف المحلي (أوفلاين بالكامل)'
                                    : 'Local Offline-First Guest'),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            settings.isRegisteredAccount
                                ? (settings.accountEmail.isNotEmpty
                                    ? settings.accountEmail
                                    : settings.displayName)
                                : (isAr
                                    ? 'أنشئ حساباً اختيارياً إذا أردت نقل تقدمك بين الهاتف والتابلت'
                                    : 'Optional account to keep progress synced across phone & tablet'),
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).hintColor,
                            ),
                          ),
                          if (settings.isRegisteredAccount &&
                              formatLocalSyncTime(stats.lastSyncIso) != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                '${isAr ? 'آخر مزامنة' : 'Last sync'}: ${formatLocalSyncTime(stats.lastSyncIso)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.emerald,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (settings.isRegisteredAccount) ...[
                FilledButton.icon(
                  key: const ValueKey('account_sync_now'),
                  onPressed: _busy ? null : () => _syncNow(isAr),
                  icon: _syncing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded, size: 19),
                  label: Text(isAr ? 'مزامنة الآن' : 'Sync now'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.coral,
                    side: const BorderSide(color: AppColors.coral),
                  ),
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() => _loggingOut = true);
                          await ref
                              .read(userStatsProvider.notifier)
                              .logoutAccount();
                          if (!mounted) return;
                          setState(() => _loggingOut = false);
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isAr
                                    ? 'تم تسجيل الخروج مع الاحتفاظ بجميع بياناتك المحلية.'
                                    : 'Signed out — all local offline progress preserved.',
                              ),
                            ),
                          );
                        },
                  icon: _loggingOut
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.logout_rounded),
                  label: Text(isAr ? 'تسجيل الخروج' : 'Sign Out'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('account_switch_user'),
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() => _loggingOut = true);
                          await ref
                              .read(userStatsProvider.notifier)
                              .logoutAccount(clearLocalData: true);
                          if (!mounted) return;
                          setState(() => _loggingOut = false);
                          this.context.go('/onboarding');
                        },
                  icon: const Icon(Icons.switch_account_outlined, size: 19),
                  label: Text(
                    isAr
                        ? 'تبديل المستخدم (حساب جديد على هذا الجهاز)'
                        : 'Switch User (Fresh Device Profile)',
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: AppColors.coral),
                  onPressed: _busy ? null : () => _deleteAccount(isAr),
                  icon: const Icon(Icons.delete_forever_rounded),
                  label: Text(isAr ? 'حذف الحساب' : 'Delete Account'),
                ),
              ] else ...[
                LotusSegmentedTabs(
                  labels: isAr
                      ? const ['دخول', 'حساب جديد', 'استعادة']
                      : const ['Sign In', 'Register', 'Recover'],
                  selectedIndex: _mode,
                  onChanged: (idx) => setState(() {
                    _mode = idx;
                    _error = null;
                  }),
                ),
                const SizedBox(height: 14),
                LotusElevatedCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_mode == 1) ...[
                        TextField(
                          controller: _nameCtrl,
                          decoration: InputDecoration(
                            hintText: isAr ? 'الاسم المعروض' : 'Display Name',
                            prefixIcon:
                                const Icon(Icons.badge_outlined, size: 19),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          hintText: isAr ? 'البريد الإلكتروني' : 'Email',
                          prefixIcon:
                              const Icon(Icons.email_outlined, size: 19),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (_mode == 2) ...[
                        TextField(
                          controller: _recoveryCtrl,
                          decoration: InputDecoration(
                            hintText: isAr
                                ? 'كود الاستعادة (CM-XXXX-XXXX-XXXX)'
                                : 'Recovery Code (CM-XXXX-XXXX-XXXX)',
                            prefixIcon:
                                const Icon(Icons.key_outlined, size: 19),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      TextField(
                        controller: _passCtrl,
                        obscureText: true,
                        decoration: InputDecoration(
                          hintText: _mode == 2
                              ? (isAr ? 'كلمة المرور الجديدة' : 'New Password')
                              : (isAr ? 'كلمة المرور' : 'Password'),
                          prefixIcon:
                              const Icon(Icons.lock_outline_rounded, size: 19),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _error!,
                          style: const TextStyle(
                            color: AppColors.coral,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _submit(isAr),
                        icon: _submitting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.verified_user_rounded, size: 19),
                        label: Text(
                          _mode == 0
                              ? (isAr
                                  ? 'تسجيل الدخول ودمج التقدم'
                                  : 'Sign In & Merge Progress')
                              : (_mode == 1
                                  ? (isAr
                                      ? 'إنشاء الحساب وحفظ تقدمي'
                                      : 'Create Account & Save')
                                  : (isAr
                                      ? 'تعيين كلمة المرور الجديدة'
                                      : 'Reset Password')),
                        ),
                      ),
                      if (_mode != 1) ...[
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => showForgotPasswordSheet(
                                  context,
                                  ref,
                                  isAr,
                                  initialEmail: _emailCtrl.text.trim(),
                                ),
                        child: Text(
                          isAr
                              ? 'استعادة كلمة المرور بكود البريد الإلكتروني'
                              : 'Forgot Password? Reset via Email Code',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      ],
                      const SizedBox(height: 4),
                      TextButton(
                        onPressed: () => launchUrl(
                          Uri.parse('https://chess.digitbox.tech/privacy'),
                          mode: LaunchMode.externalApplication,
                        ),
                        child: Text(
                          isAr ? 'سياسة الخصوصية وحذف الحساب' : 'Privacy Policy & Account Deletion',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).hintColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showRecoveryCodeDialog(
  BuildContext context,
  String recoveryCode,
  bool isAr,
) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.key_rounded, color: AppColors.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isAr ? 'احتفظ بكود الاستعادة!' : 'Save Your Recovery Code!',
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            isAr
                ? 'هذا الكود يظهر مرة واحدة فقط لاستعادة كلمة المرور دون الحاجة لرسائل بريد:'
                : 'This one-time code lets you recover your password without email:',
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.amber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.amber),
            ),
            child: SelectableText(
              recoveryCode,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                letterSpacing: 1.1,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: () async {
            var copied = true;
            try {
              await Clipboard.setData(ClipboardData(text: recoveryCode));
            } catch (_) {
              // Browsers can refuse clipboard access; the code stays
              // selectable in the dialog so the player can copy it by hand.
              copied = false;
            }
            if (!ctx.mounted) return;
            ScaffoldMessenger.of(ctx).showSnackBar(
              SnackBar(
                content: Text(
                  copied
                      ? (isAr ? 'تم نسخ الكود ✓' : 'Code copied ✓')
                      : (isAr
                          ? 'تعذّر النسخ تلقائياً — حدّد الكود وانسخه يدوياً.'
                          : 'Couldn’t copy automatically — select the code and copy it.'),
                ),
              ),
            );
          },
          icon: const Icon(Icons.copy_rounded, size: 18),
          label: Text(isAr ? 'نسخ' : 'Copy'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(isAr ? 'تم الحفظ' : 'Saved'),
        ),
      ],
    ),
  );
}

class _OAuthButtonsRow extends ConsumerStatefulWidget {
  const _OAuthButtonsRow({required this.busy, required this.isAr});

  final bool busy;
  final bool isAr;

  @override
  ConsumerState<_OAuthButtonsRow> createState() => _OAuthButtonsRowState();
}

class _OAuthButtonsRowState extends ConsumerState<_OAuthButtonsRow> {
  // Hidden until native Google Sign-In / Sign in with Apple SDK packages are wired;
  // avoids exposing server .env setup notes or raw token-paste dialogs to end users.
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

Future<void> showForgotPasswordSheet(
  BuildContext context,
  WidgetRef ref,
  bool isAr, {
  String initialEmail = '',
  VoidCallback? onResetSignedIn,
}) async {
  final emailCtrl = TextEditingController(text: initialEmail);
  final codeCtrl = TextEditingController();
  final passCtrl = TextEditingController();
  var step = 0; // 0 = email, 1 = verify code + new password
  var busy = false;
  var offerRecoveryCode = false;
  String? error;
  String? notice;

  try {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            24 + MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isAr ? 'استعادة كلمة المرور بالبريد الإلكتروني' : 'Email Password Reset',
                  style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  step == 0
                      ? (isAr
                          ? 'أدخل بريدك الإلكتروني لإرسال كود التحقق المكوّن من 6 أرقام.'
                          : 'Enter your email to receive a 6-digit verification code.')
                      : (isAr
                          ? 'أدخل الكود المكوّن من 6 أرقام وكلمة المرور الجديدة.'
                          : 'Enter the 6-digit code and your new password.'),
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: emailCtrl,
                  enabled: step == 0,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    hintText: isAr ? 'البريد الإلكتروني' : 'Email',
                    prefixIcon: const Icon(Icons.email_outlined, size: 19),
                  ),
                ),
                if (step == 1) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: codeCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      hintText: isAr ? 'كود التحقق (6 أرقام)' : '6-digit code',
                      prefixIcon: const Icon(Icons.pin_outlined, size: 19),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      hintText: isAr ? 'كلمة المرور الجديدة (8+ أحرف)' : 'New Password (8+ chars)',
                      prefixIcon: const Icon(Icons.lock_reset_rounded, size: 19),
                    ),
                  ),
                ],
                if (notice != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    notice!,
                    style: const TextStyle(color: AppColors.emerald, fontSize: 12.5),
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    error!,
                    style: const TextStyle(color: AppColors.coral, fontSize: 12.5),
                  ),
                ],
                if (offerRecoveryCode) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('use_recovery_code'),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      if (context.mounted) {
                        context.push('/account-auth?mode=recover');
                      }
                    },
                    icon: const Icon(Icons.key_rounded, size: 18),
                    label: Text(isAr ? 'استخدم كود الاستعادة' : 'Use my recovery code'),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final email = emailCtrl.text.trim();
                          if (step == 0) {
                            if (!email.contains('@')) {
                              setSheet(() => error = isAr ? 'أدخل بريداً إلكترونياً صحيحاً' : 'Enter a valid email');
                              return;
                            }
                            setSheet(() {
                              busy = true;
                              error = null;
                              notice = null;
                            });
                            final res = await ref
                                .read(chessMindApiClientProvider)
                                .requestPasswordReset(email: email);
                            if (!ctx.mounted) return;
                            setSheet(() => busy = false);
                            if (!res.success || res.data == null) {
                              setSheet(
                                () => error = authErrorText(
                                  res.error,
                                  isAr: isAr,
                                  action: AuthAction.emailReset,
                                ),
                              );
                              return;
                            }
                            final data = res.data!;
                            if (data.devCode != null && data.devCode!.isNotEmpty) {
                              codeCtrl.text = data.devCode!;
                            }
                            if (!data.emailSent && (data.devCode == null || data.devCode!.isEmpty)) {
                              setSheet(() {
                                offerRecoveryCode = true;
                                error = isAr
                                    ? 'إرسال كود البريد غير متاح حالياً. استخدم كود الاستعادة الذي حفظته عند إنشاء الحساب.'
                                    : 'Email codes are unavailable right now. Use the recovery code you saved when you created your account.';
                              });
                              return;
                            }
                            setSheet(() {
                              step = 1;
                              notice = data.emailSent
                                  ? (isAr
                                      ? 'تم إرسال الكود إلى بريدك الإلكتروني.'
                                      : 'Verification code sent to your email.')
                                  : (isAr ? 'تم إنشاء كود التحقق.' : 'Verification code generated.');
                            });
                          } else {
                            if (codeCtrl.text.trim().length < 4 ||
                                passCtrl.text.length < 8) {
                              setSheet(() => error = isAr
                                  ? 'تحقق من الكود وكلمة المرور (8+ أحرف)'
                                  : 'Enter code and 8+ char password');
                              return;
                            }
                            setSheet(() {
                              busy = true;
                              error = null;
                            });
                            final res = await ref
                                .read(userStatsProvider.notifier)
                                .confirmEmailPasswordReset(
                                  email: email,
                                  code: codeCtrl.text.trim(),
                                  newPassword: passCtrl.text,
                                );
                            if (!ctx.mounted) return;
                            setSheet(() => busy = false);
                            if (!res.success) {
                              setSheet(
                                () => error = authErrorText(
                                  res.error,
                                  isAr: isAr,
                                  action: AuthAction.emailReset,
                                ),
                              );
                              return;
                            }
                            Navigator.of(ctx).pop();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    isAr
                                        ? 'تم تحديث كلمة المرور وتسجيل الدخول ✓'
                                        : 'Password updated & signed in ✓',
                                  ),
                                ),
                              );
                            }
                            onResetSignedIn?.call();
                          }
                        },
                  child: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          step == 0
                              ? (isAr ? 'إرسال الكود' : 'Send Code')
                              : (isAr ? 'تأكيد وتغيير كلمة المرور' : 'Confirm & Reset'),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  } finally {
    emailCtrl.dispose();
    codeCtrl.dispose();
    passCtrl.dispose();
  }
}

/// Self-assessed starting levels for the "Let me pick my level" path.
class SelfAssessedLevel {
  const SelfAssessedLevel({
    required this.elo,
    required this.titleAr,
    required this.titleEn,
    required this.icon,
  });

  final int elo;
  final String titleAr;
  final String titleEn;
  final IconData icon;

  String title(bool isAr) => isAr ? titleAr : titleEn;
}

const kSelfAssessedLevels = <SelfAssessedLevel>[
  SelfAssessedLevel(
    elo: 400,
    titleAr: 'أعرف كيف تتحرك القطع فقط',
    titleEn: 'I only know how the pieces move',
    icon: Icons.extension_rounded,
  ),
  SelfAssessedLevel(
    elo: 800,
    titleAr: 'ألعب أحياناً مع العائلة والأصدقاء',
    titleEn: 'I play now and then with friends',
    icon: Icons.groups_rounded,
  ),
  SelfAssessedLevel(
    elo: 1200,
    titleAr: 'ألعب أونلاين بانتظام',
    titleEn: 'I play online regularly',
    icon: Icons.public_rounded,
  ),
  SelfAssessedLevel(
    elo: 1600,
    titleAr: 'لاعب نادٍ أو بطولات',
    titleEn: 'I play in a club or tournaments',
    icon: Icons.emoji_events_outlined,
  ),
  SelfAssessedLevel(
    elo: 2000,
    titleAr: 'لاعب متقدّم ودارس للنظرية',
    titleEn: 'Advanced player who studies theory',
    icon: Icons.workspace_premium_outlined,
  ),
];

/// Full-width, two-line choice row used for the onboarding start paths.
/// Text wraps instead of truncating, so long Arabic labels stay readable.
class _StartPathTile extends StatelessWidget {
  const _StartPathTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    return OutlinedButton(
      onPressed: enabled ? onTap : null,
      style: OutlinedButton.styleFrom(
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        side: BorderSide(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          width: 0.8,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 19, color: theme.colorScheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: muted,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          LotusChevron(color: muted.withValues(alpha: 0.7)),
        ],
      ),
    );
  }
}

/// Formats a stored UTC ISO-8601 sync timestamp in the device's local time
/// (`YYYY-MM-DD HH:MM`), or returns null when it is missing / unparseable.
String? formatLocalSyncTime(String? iso) {
  if (iso == null || iso.trim().isEmpty) return null;
  final parsed = DateTime.tryParse(iso.trim());
  if (parsed == null) return null;
  final local = parsed.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}
