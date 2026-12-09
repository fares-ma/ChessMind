import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/chessmind_api_client.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/lotus_components.dart';
import '../account/auto_blunder_service.dart';
import '../account/chess_accounts_service.dart';
import '../account/connect_accounts_sheet.dart';
import '../account/guided_coach_plan.dart';
import '../account/player_calibration_service.dart';
import '../review/online_import_service.dart';
import '../train/placement_and_roadmap.dart';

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
  int _step = 0; // 0: Connect or Start, 1: Calibrated Reveal, 2: Optional Email Auth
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
            ? 'اكتب اسم حسابك أولاً، أو ابدأ كمبتدئ بالأسفل.'
            : 'Enter your username first, or start from Stage 1 below.';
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
            ? 'تم ربط الحساب (${verified.username}) لكن تعذّر سحب المباريات الآن (حد المعدل أو الشبكة) — سنحاول المزامنة لاحقاً.'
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
          for (final c in cards) {
            statsCtrl.upsertMistakeCard(c);
          }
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
    if (!email.contains('@') || password.length < 6) {
      setState(() {
        _isError = true;
        _statusMessage = isAr
            ? 'يرجى إدخال بريد إلكتروني صحيح وكلمة مرور من 6 أحرف على الأقل.'
            : 'Enter a valid email and a password of at least 6 characters.';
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
        _statusMessage = res.error?.message ??
            (isAr
                ? 'تعذّر الاتصال بالسيرفر — تم حفظ الاسم محلياً ويمكنك المتابعة فوراً أوفلاين.'
                : 'Server unreachable — saved locally and you can start offline right away.');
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

    return Scaffold(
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
                                  _step = 0;
                                }),
                        icon: const Icon(Icons.arrow_back_rounded, size: 21),
                        visualDensity: VisualDensity.compact,
                      )
                    else
                      const SizedBox(width: 8),
                    const Spacer(),
                    LotusPressable(
                      onTap: _busy ? null : settingsCtrl.toggleLocale,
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: ChessMindBrandLogo(size: 58)),
        const SizedBox(height: 18),
        Text(
          isAr
              ? 'ابدأ من مستواك الحقيقي، لا من الصفر.'
              : 'Start at your real level, not square one.',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            fontSize: 25,
            height: 1.25,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          isAr
              ? 'اربط حسابك لنقرأ تقييمك وآخر 50 مباراة ونضعك في مرحلتك المناسبة تلقائياً — أو ابدأ مباشرة.'
              : 'Link your account to read your rating and last 50 games and jump straight to your stage — or start right away.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: muted,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 24),

        // Primary Account Calibration Surface
        LotusElevatedCard(
          padding: const EdgeInsets.all(18),
          radius: 22,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LotusSegmentedTabs(
                labels: const ['Chess.com', 'Lichess'],
                selectedIndex: _platform == 'lichess' ? 1 : 0,
                onChanged: (idx) => setState(() {
                  _platform = idx == 1 ? 'lichess' : 'chesscom';
                  _statusMessage = null;
                  _isError = false;
                }),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _handleCtrl,
                textInputAction: TextInputAction.go,
                onChanged: (_) => setState(() {
                  if (_isError) {
                    _isError = false;
                    _statusMessage = null;
                  }
                }),
                onSubmitted: (_) {
                  if (!_busy) _linkOnlineHandle(isAr);
                },
                decoration: InputDecoration(
                  hintText: _platform == 'lichess'
                      ? (isAr ? 'اسم المستخدم على Lichess' : 'Lichess username')
                      : (isAr
                          ? 'اسم المستخدم على Chess.com'
                          : 'Chess.com username'),
                  prefixIcon: const Icon(Icons.person_search_rounded, size: 20),
                ),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _statusMessage!,
                  style: TextStyle(
                    color: _isError ? AppColors.coral : AppColors.emerald,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        if (hasTypedHandle) {
                          await _linkOnlineHandle(isAr);
                        } else if (_platform == 'lichess') {
                          await ConnectAccountsSheet.show(
                            context,
                            initialPlatform: 'lichess',
                          );
                          if (!mounted) return;
                          final s = ref.read(settingsProvider);
                          final st = ref.read(userStatsProvider);
                          if (s.lichessUsername.isNotEmpty ||
                              s.chessComUsername.isNotEmpty) {
                            setState(() {
                              _estimatedElo = st.effectiveElo;
                              _importedGamesCount = st.savedGames.length;
                              _step = 1;
                            });
                          }
                        } else {
                          await _linkOnlineHandle(isAr);
                        }
                      },
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        _platform == 'lichess' && !hasTypedHandle
                            ? Icons.login_rounded
                            : Icons.auto_graph_rounded,
                        size: 19,
                      ),
                label: Text(
                  _busy
                      ? (isAr
                          ? 'جارٍ معايرة مستواك ومبارياتك...'
                          : 'Calibrating your level & games...')
                      : (hasTypedHandle
                          ? (isAr
                              ? 'ربط الحساب وضبط مستواي تلقائياً'
                              : 'Link & Auto-Calibrate Path')
                          : (_platform == 'lichess'
                              ? (isAr
                                  ? 'تسجيل الدخول عبر Lichess (OAuth 2.0)'
                                  : 'Sign in with Lichess (OAuth 2.0)')
                              : (isAr
                                  ? 'ربط حساب Chess.com'
                                  : 'Link Chess.com Account'))),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Direct 1-tap alternatives (Zero survey friction!)
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _busy
                    ? null
                    : () {
                        ref
                            .read(userStatsProvider.notifier)
                            .saveOnlineCalibrationElo(100);
                        _continueAsGuest();
                      },
                child: Text(
                  isAr ? 'مبتدئ من الصفر (المرحلة 1)' : 'Start from Zero (Stage 1)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : () => context.go('/placement'),
                icon: const Icon(Icons.bolt_rounded, size: 17),
                label: Text(
                  isAr ? 'اختبر مستواي' : 'Placement Test',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _statusMessage = null;
                      _isLoginTab = false;
                      _step = 2;
                    }),
            child: Text(
              isAr
                  ? 'حساب جديد أو تسجيل الدخول بالبريد الإلكتروني'
                  : 'Create account or Sign in with Email',
              style: TextStyle(fontSize: 12.5, color: muted),
            ),
          ),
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
                  ? 'تخطّينا أول $startChapterIdx مراحل أساسية لتبدأ مباشرة من مستواك الفعلي.'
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
                CircleAvatar(
                  radius: 26,
                  backgroundColor: isDark
                      ? AppColors.darkSurfaceElevated
                      : AppColors.lightSurfaceElevated,
                  backgroundImage: (profile.avatarUrl != null &&
                          profile.avatarUrl!.isNotEmpty)
                      ? NetworkImage(profile.avatarUrl!)
                      : null,
                  child: (profile.avatarUrl == null ||
                          profile.avatarUrl!.isEmpty)
                      ? const Icon(Icons.person_rounded, size: 26)
                      : null,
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
            onPressed: _busy ? null : () => context.go('/placement'),
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: Text(
              isAr
                  ? 'اختبر مستواي وأسلوبي أولاً (موصى به)'
                  : 'Take Level & Style Assessment First',
            ),
          ),
          const SizedBox(height: 6),
        ],
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                    _statusMessage = null;
                    _isLoginTab = false;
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
                      isAr ? 'كلمة المرور (6 أحرف+)' : 'Password (6+ characters)',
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
                  isAr ? 'نسيت كلمة المرور؟' : 'Forgot Password?',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
              const Divider(height: 22),
              _OAuthButtonsRow(busy: _busy, isAr: isAr),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_verifiedProfile == null) ...[
          OutlinedButton.icon(
            onPressed: _busy ? null : () => context.go('/placement'),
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
  const AccountAuthScreen({super.key});

  @override
  ConsumerState<AccountAuthScreen> createState() => _AccountAuthScreenState();
}

class _AccountAuthScreenState extends ConsumerState<AccountAuthScreen> {
  int _mode = 0; // 0: login, 1: register, 2: recover
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _recoveryCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _nameCtrl.dispose();
    _recoveryCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit(bool isAr) async {
    setState(() {
      _busy = true;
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
    setState(() => _busy = false);

    if (!res.success || res.data == null) {
      setState(() => _error = res.error?.message ?? 'Auth failed');
      return;
    }

    if (res.data!.recoveryCode != null && res.data!.recoveryCode!.isNotEmpty) {
      await _showRecoveryCodeDialog(context, res.data!.recoveryCode!, isAr);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'تم تفعيل الحساب ومزامنة تقدمك بنجاح ✓'
                : 'Account signed in & progress merged ✓',
          ),
        ),
      );
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(userStatsProvider);
    final isAr = settings.isArabic;

    return Scaffold(
      appBar: AppBar(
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
                                ? settings.accountEmail
                                : (isAr
                                    ? 'أنشئ حساباً اختيارياً إذا أردت نقل تقدمك بين الهاتف والتابلت'
                                    : 'Optional account to keep progress synced across phone & tablet'),
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).hintColor,
                            ),
                          ),
                          if (stats.lastSyncIso != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                '${isAr ? 'آخر مزامنة' : 'Last sync'}: ${stats.lastSyncIso!.substring(0, 16).replaceFirst('T', ' ')}',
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
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.coral,
                    side: const BorderSide(color: AppColors.coral),
                  ),
                  onPressed: () async {
                    await ref.read(userStatsProvider.notifier).logoutAccount();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isAr
                                ? 'تم تسجيل الخروج مع الاحتفاظ بجميع بياناتك المحلية.'
                                : 'Signed out — all local offline progress preserved.',
                          ),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.logout_rounded),
                  label: Text(isAr ? 'تسجيل الخروج' : 'Sign Out'),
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
                        icon: _busy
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
                      const Divider(height: 22),
                      _OAuthButtonsRow(busy: _busy, isAr: isAr),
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
          onPressed: () {
            Clipboard.setData(ClipboardData(text: recoveryCode));
            ScaffoldMessenger.of(ctx).showSnackBar(
              SnackBar(
                content: Text(isAr ? 'تم نسخ الكود ✓' : 'Code copied ✓'),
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
  ApiAuthProviders _providers = const ApiAuthProviders(
    googleEnabled: false,
    appleEnabled: false,
    emailResetEnabled: false,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final api = ref.read(chessMindApiClientProvider);
      if (!api.isConfigured) return;
      final res = await api.getAuthProviders();
      if (mounted && res.success && res.data != null) {
        setState(() => _providers = res.data!);
      }
    });
  }

  Future<void> _handleOAuthTap(String provider) async {
    final isAr = widget.isAr;
    final enabled = provider == 'apple'
        ? _providers.appleEnabled
        : _providers.googleEnabled;
    if (!enabled) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            provider == 'apple'
                ? (isAr ? 'تسجيل الدخول عبر Apple' : 'Sign in with Apple')
                : (isAr ? 'تسجيل الدخول عبر Google' : 'Continue with Google'),
          ),
          content: Text(
            isAr
                ? 'نقطة التحقق جاهزة على السيرفر، وتعمل تلقائياً فور إضافة ${provider == 'apple' ? 'APPLE_CLIENT_ID' : 'GOOGLE_OAUTH_CLIENT_ID'} في إعدادات السيرفر (.env).'
                : 'Backend OAuth verification is ready and activates automatically once ${provider == 'apple' ? 'APPLE_CLIENT_ID' : 'GOOGLE_OAUTH_CLIENT_ID'} is configured in server .env.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(isAr ? 'حسناً' : 'OK'),
            ),
          ],
        ),
      );
      return;
    }

    final tokenCtrl = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          provider == 'apple'
              ? (isAr ? 'رمز تحقق Apple' : 'Apple Identity Token')
              : (isAr ? 'رمز تحقق Google ID' : 'Google ID Token'),
        ),
        content: TextField(
          controller: tokenCtrl,
          decoration: InputDecoration(
            hintText: isAr ? 'ألصق الـ ID Token هنا' : 'Paste ID token',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isAr ? 'متابعة' : 'Continue'),
          ),
        ],
      ),
    );
    if (submitted != true || tokenCtrl.text.trim().isEmpty || !mounted) return;
    final res = await ref.read(userStatsProvider.notifier).signInWithOAuth(
          provider: provider,
          idToken: tokenCtrl.text.trim(),
        );
    if (!mounted) return;
    if (!res.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.error?.message ?? 'OAuth failed')),
      );
    } else if (mounted) {
      context.go('/train');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: widget.busy ? null : () => _handleOAuthTap('google'),
            icon: const Icon(Icons.g_mobiledata_rounded, size: 22),
            label: Text(
              isAr ? 'Google' : 'Google',
              maxLines: 1,
              softWrap: false,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: widget.busy ? null : () => _handleOAuthTap('apple'),
            icon: const Icon(Icons.apple_rounded, size: 19),
            label: Text(
              isAr ? 'Apple' : 'Apple',
              maxLines: 1,
              softWrap: false,
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> showForgotPasswordSheet(
  BuildContext context,
  WidgetRef ref,
  bool isAr, {
  String initialEmail = '',
}) async {
  final emailCtrl = TextEditingController(text: initialEmail);
  final codeCtrl = TextEditingController();
  final passCtrl = TextEditingController();
  var step = 0; // 0 = email, 1 = verify code + new password
  var busy = false;
  String? error;
  String? notice;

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
                isAr ? 'استعادة كلمة المرور بالإيميل' : 'Email Password Reset',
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
                    hintText: isAr ? 'كلمة المرور الجديدة (6+ أحرف)' : 'New Password (6+ chars)',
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
              const SizedBox(height: 16),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        final email = emailCtrl.text.trim();
                        if (step == 0) {
                          if (!email.contains('@')) {
                            setSheet(() => error = isAr ? 'أدخل بريداً صحيحاً' : 'Enter a valid email');
                            return;
                          }
                          setSheet(() {
                            busy = true;
                            error = null;
                          });
                          final res = await ref
                              .read(chessMindApiClientProvider)
                              .requestPasswordReset(email: email);
                          if (!ctx.mounted) return;
                          setSheet(() => busy = false);
                          if (!res.success || res.data == null) {
                            setSheet(() => error = res.error?.message ?? 'Failed');
                            return;
                          }
                          final data = res.data!;
                          if (data.devCode != null && data.devCode!.isNotEmpty) {
                            codeCtrl.text = data.devCode!;
                          }
                          setSheet(() {
                            step = 1;
                            notice = data.emailSent
                                ? (isAr
                                    ? 'تم إرسال الكود إلى بريدك الإلكتروني.'
                                    : 'Verification code sent to your email.')
                                : (data.devCode != null
                                    ? (isAr ? 'تم إنشاء كود التحقق.' : 'Verification code generated.')
                                    : (isAr
                                        ? 'السيرفر أنشأ الطلب؛ استخدم كود الاستعادة إذا لم يكن SMTP مفعّلاً.'
                                        : 'Request created (if SMTP is off, use your Recovery Code tab).'));
                          });
                        } else {
                          if (codeCtrl.text.trim().length < 4 ||
                              passCtrl.text.length < 6) {
                            setSheet(() => error = isAr
                                ? 'تحقق من الكود وكلمة المرور (6+ أحرف)'
                                : 'Enter code and 6+ char password');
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
                            setSheet(() => error = res.error?.message ?? 'Reset failed');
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
}
