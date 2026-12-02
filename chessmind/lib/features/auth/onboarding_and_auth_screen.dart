import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/chessmind_api_client.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_widgets.dart';
import '../../core/widgets/responsive_layout.dart';
import '../review/online_import_service.dart';
import '../train/placement_and_roadmap.dart';

/// 4-Step Lotus-inspired Onboarding:
/// 1. Language & Training Focus
/// 2. Link Chess.com / Lichess Handle (auto-imports games & ratings) or Placement Test
/// 3. Personalized Player Card & 90-Day Plan Reveal
/// 4. Create Email+Password Account / Sign In (lossless merge) / Start Instantly as Guest
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0;
  String _platform = 'chesscom';
  final _handleCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  bool _isLoginTab = false;
  bool _busy = false;
  String? _statusMessage;
  int _importedGamesCount = 0;
  int _estimatedElo = 1000;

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
      setState(() => _step = 2);
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = isAr ? 'جارٍ جلب مبارياتك وتقييمك...' : 'Fetching your games & ratings...';
    });
    try {
      final settingsCtrl = ref.read(settingsProvider.notifier);
      final svc = OnlineImportService();
      List<OnlineImportedGame> games = const [];
      if (_platform == 'lichess') {
        settingsCtrl.setLichessUsername(handle);
        games = await svc.fetchLichessGames(handle, maxGames: 20);
      } else {
        settingsCtrl.setChessComUsername(handle);
        games = await svc.fetchChessComGames(handle, maxGames: 20);
      }

      if (games.isNotEmpty) {
        final statsCtrl = ref.read(userStatsProvider.notifier);
        for (final g in games.take(15)) {
          statsCtrl.saveGame(g.toSavedGame());
        }
        // Estimate Elo from the player's latest rated game
        final lower = handle.toLowerCase();
        for (final g in games) {
          final isWhite = g.white.toLowerCase() == lower;
          final r = isWhite ? g.whiteRating : g.blackRating;
          if (r != null && r >= 400 && r <= 3000) {
            _estimatedElo = r;
            break;
          }
        }
        _importedGamesCount = games.length;
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _statusMessage = null;
          _step = 2;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusMessage = isAr
              ? 'تم حفظ اسم الحساب — يمكنك استيراد المباريات لاحقاً عند توفر الإنترنت.'
              : 'Handle saved — games will sync once you are online.';
          _step = 2;
        });
      }
    }
  }

  Future<void> _continueAsGuest() async {
    setState(() => _busy = true);
    ref.read(settingsProvider.notifier).completeOnboarding();
    await ref.read(chessMindApiClientProvider).ensureSession();
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).playVoiceClip(
          'welcome_coach',
          isArabic: settings.isArabic,
          voiceEnabled: settings.voiceCoachEnabled,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    context.go('/home');
  }

  Future<void> _submitEmailAuth(bool isAr) async {
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    if (!email.contains('@') || password.length < 6) {
      setState(() {
        _statusMessage = isAr
            ? 'يرجى إدخال بريد إلكتروني صحيح وكلمة مرور (6 أحرف على الأقل).'
            : 'Please enter a valid email and password (at least 6 characters).';
      });
      return;
    }

    setState(() {
      _busy = true;
      _statusMessage = null;
    });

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
        _statusMessage = res.error?.message ??
            (isAr ? 'تعذر الاتصال بالسيرفر، يمكنك المتابعة كضيف أوفلاين.' : 'Server unreachable — you can continue as Guest offline.');
      });
      return;
    }

    final recovery = res.data!.recoveryCode;
    if (recovery != null && recovery.isNotEmpty) {
      await _showRecoveryCodeDialog(context, recovery, isAr);
    }
    if (mounted) {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final settingsCtrl = ref.read(settingsProvider.notifier);
    final isAr = settings.isArabic;

    return Scaffold(
      body: SafeArea(
        child: ResponsiveContentBox(
          maxWidth: 680,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              children: [
                // Top progress bar + skip
                Row(
                  children: [
                    const ChessMindBrandLogo(size: 38),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: (_step + 1) / 4,
                          minHeight: 7,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    TextButton(
                      onPressed: _busy ? null : _continueAsGuest,
                      child: Text(isAr ? 'تخطي' : 'Skip'),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Expanded(
                  child: SingleChildScrollView(
                    child: switch (_step) {
                      0 => _buildStep1LanguageFocus(context, settings, settingsCtrl, isAr),
                      1 => _buildStep2LinkAccount(context, isAr),
                      2 => _buildStep3PlanReveal(context, settings, isAr),
                      _ => _buildStep4AuthOrGuest(context, isAr),
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStep1LanguageFocus(
    BuildContext context,
    AppSettings settings,
    SettingsNotifier ctrl,
    bool isAr,
  ) {
    final focuses = [
      ('openings', isAr ? 'الافتتاحيات والمخزون' : 'Openings & Repertoire', Icons.menu_book_rounded),
      ('tactics', isAr ? 'التكتيك والألغاز' : 'Tactics & Puzzles', Icons.extension_rounded),
      ('endgames', isAr ? 'النهايات الدقيقة' : 'Endgame Mastery', Icons.flag_rounded),
      ('balanced', isAr ? 'تطوير شامل متوازن' : 'Balanced Full Plan', Icons.auto_awesome_rounded),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isAr ? 'أهلاً بك في عقل الشطرنج' : 'Welcome to ChessMind',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          isAr
              ? 'مدربك الشخصي الاحترافي: يعمل أوفلاين بالكامل ويتصل بالسحابة تلقائياً بلا أي مفاتيح.'
              : 'Your personal chess trainer: 100% offline-first with automatic cloud sync.',
          style: TextStyle(color: Theme.of(context).hintColor),
        ),
        const SizedBox(height: 22),
        Text(isAr ? 'اختر اللغة' : 'Choose Language', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'ar', label: Text('العربية')),
            ButtonSegment(value: 'en', label: Text('English')),
          ],
          selected: {settings.locale.languageCode},
          onSelectionChanged: (v) => ctrl.setLocale(Locale(v.first)),
        ),
        const SizedBox(height: 22),
        Text(
          isAr ? 'ما هدفك التدريبي الأهم؟' : 'What is your primary training focus?',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 10),
        ...focuses.map((f) {
          final selected = settings.preferredFocus == f.$1;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: selected ? AppColors.emerald : Theme.of(context).dividerColor,
                  width: selected ? 1.8 : 1,
                ),
              ),
              child: ListTile(
                leading: Icon(f.$3, color: selected ? AppColors.emerald : null),
                title: Text(f.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                trailing: selected
                    ? const Icon(Icons.check_circle_rounded, color: AppColors.emerald)
                    : null,
                onTap: () => ctrl.setPreferredFocus(f.$1),
              ),
            ),
          );
        }),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: () => setState(() => _step = 1),
          icon: const Icon(Icons.arrow_forward_rounded),
          label: Text(isAr ? 'التالي' : 'Next'),
        ),
      ],
    );
  }

  Widget _buildStep2LinkAccount(BuildContext context, bool isAr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isAr ? 'اربط حسابك في Chess.com أو Lichess' : 'Link Your Chess.com or Lichess Handle',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          isAr
              ? 'نستورد مبارياتك تلقائياً لنستخرج أقوى وأضعف افتتاحياتك وخصومك وأخطاءك الحقيقية.'
              : 'We automatically import your recent games to analyze your openings, rivals, and real mistakes.',
          style: TextStyle(color: Theme.of(context).hintColor),
        ),
        const SizedBox(height: 18),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'chesscom', label: Text('Chess.com')),
            ButtonSegment(value: 'lichess', label: Text('Lichess')),
          ],
          selected: {_platform},
          onSelectionChanged: (v) => setState(() => _platform = v.first),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _handleCtrl,
          decoration: InputDecoration(
            labelText: isAr ? 'اسم المستخدم (مثال: Hikaru)' : 'Username (e.g. Hikaru)',
            prefixIcon: const Icon(Icons.person_search_rounded),
            border: const OutlineInputBorder(),
          ),
        ),
        if (_statusMessage != null) ...[
          const SizedBox(height: 10),
          Text(_statusMessage!, style: const TextStyle(color: AppColors.emerald, fontSize: 12.5)),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _busy ? null : () => _linkOnlineHandle(isAr),
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.cloud_download_rounded),
          label: Text(
            _handleCtrl.text.trim().isEmpty
                ? (isAr ? 'استيراد ومتابعة' : 'Import & Continue')
                : (isAr ? 'استيراد مبارياتي الآن' : 'Import My Games Now'),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () {
                  ref.read(settingsProvider.notifier).completeOnboarding();
                  context.go('/placement');
                },
          icon: const Icon(Icons.quiz_outlined),
          label: Text(isAr ? 'أو اختبر مستواك (5 مواقف سريعة)' : 'Or Take 5-Position Placement Test'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _busy ? null : () => setState(() => _step = 2),
          child: Text(isAr ? 'تخطي الربط حالياً' : 'Skip for now'),
        ),
      ],
    );
  }

  Widget _buildStep3PlanReveal(BuildContext context, AppSettings settings, bool isAr) {
    final projection = SkillCalibrator.computeEloProjection(
      currentElo: _estimatedElo,
      completedItems: 0,
      totalItems: 162,
      lessonsPerDay: 2,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isAr ? 'خطتك التدريبية المخصصة جاهزة!' : 'Your Personalized Training Plan is Ready!',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppColors.emerald.withValues(alpha: 0.22),
                AppColors.amber.withValues(alpha: 0.14),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.emerald.withValues(alpha: 0.5)),
          ),
          child: Column(
            children: [
              const ChessMindBrandLogo(size: 56),
              const SizedBox(height: 10),
              Text(
                isAr ? 'بطاقة اللاعب المبدئية' : 'Starter Player Card',
                style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12),
              ),
              const SizedBox(height: 4),
              Text(
                'Elo $_estimatedElo → ${projection.projectedElo90d}',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: AppColors.emerald,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isAr
                    ? 'النمو المتوقع خلال 90 يوماً (15 دقيقة يومياً)'
                    : 'Projected 90-day growth (15 min/day)',
                style: const TextStyle(fontSize: 12.5),
              ),
              if (_importedGamesCount > 0) ...[
                const SizedBox(height: 10),
                Chip(
                  avatar: const Icon(Icons.check_circle_rounded, color: AppColors.emerald, size: 18),
                  label: Text(
                    isAr
                        ? 'تم استيراد $_importedGamesCount مباراة من حسابك'
                        : 'Imported $_importedGamesCount games from your account',
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: () => setState(() => _step = 3),
          icon: const Icon(Icons.arrow_forward_rounded),
          label: Text(isAr ? 'الخطوة الأخيرة: حفظ تقدمك' : 'Final Step: Save Your Progress'),
        ),
      ],
    );
  }

  Widget _buildStep4AuthOrGuest(BuildContext context, bool isAr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isAr ? 'احفظ تقدمك عبر كل أجهزتك' : 'Save Your Progress Across Devices',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          isAr
              ? 'أنشئ حساب ChessMind مجاني بالبريد وكلمة المرور، أو ابدأ فوراً كضيف مع مزامنة تلقائية.'
              : 'Create a free ChessMind account with Email + Password, or start immediately as a synced Guest.',
          style: TextStyle(color: Theme.of(context).hintColor),
        ),
        const SizedBox(height: 14),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(isAr ? 'حساب جديد' : 'Create Account')),
            ButtonSegment(value: true, label: Text(isAr ? 'تسجيل الدخول' : 'Sign In')),
          ],
          selected: {_isLoginTab},
          onSelectionChanged: (v) => setState(() {
            _isLoginTab = v.first;
            _statusMessage = null;
          }),
        ),
        const SizedBox(height: 14),
        if (!_isLoginTab) ...[
          TextField(
            controller: _nameCtrl,
            decoration: InputDecoration(
              labelText: isAr ? 'الاسم المعروض (اختياري)' : 'Display Name (optional)',
              prefixIcon: const Icon(Icons.badge_outlined),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: _emailCtrl,
          keyboardType: TextInputType.emailAddress,
          decoration: InputDecoration(
            labelText: isAr ? 'البريد الإلكتروني' : 'Email Address',
            prefixIcon: const Icon(Icons.email_outlined),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _passwordCtrl,
          obscureText: true,
          decoration: InputDecoration(
            labelText: isAr ? 'كلمة المرور (6 أحرف+)' : 'Password (6+ chars)',
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            border: const OutlineInputBorder(),
          ),
        ),
        if (_statusMessage != null) ...[
          const SizedBox(height: 10),
          Text(_statusMessage!, style: const TextStyle(color: AppColors.coral, fontSize: 12.5)),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : () => _submitEmailAuth(isAr),
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(_isLoginTab ? Icons.login_rounded : Icons.person_add_alt_1_rounded),
          label: Text(
            _isLoginTab
                ? (isAr ? 'تسجيل الدخول ودمج التقدم' : 'Sign In & Merge Progress')
                : (isAr ? 'إنشاء الحساب والبدء' : 'Create Account & Start'),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy ? null : _continueAsGuest,
          icon: const Icon(Icons.flash_on_rounded, color: AppColors.emerald),
          label: Text(isAr ? 'ابدأ فوراً كضيف (بلا تسجيل)' : 'Start Instantly as Guest'),
        ),
      ],
    );
  }
}

/// Dedicated Account & Cloud Sync Management Screen (`/account`).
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
        title: Text(isAr ? 'حساب عقل الشطرنج والمزامنة' : 'ChessMind Account & Sync'),
      ),
      body: SafeArea(
        child: ResponsiveContentBox(
          maxWidth: 640,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Current Status Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const ChessMindBrandLogo(size: 46),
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
                                  : (isAr ? 'جلسة ضيف متصلة تلقائياً' : 'Auto-Connected Guest Session'),
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              settings.isRegisteredAccount
                                  ? settings.accountEmail
                                  : (isAr
                                      ? 'متصل بسيرفر chess.digitbox.tech • أنشئ حساباً لحفظ تقدمك للأبد'
                                      : 'Connected to chess.digitbox.tech • Register to keep progress forever'),
                              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
                            ),
                            if (stats.lastSyncIso != null)
                              Text(
                                '${isAr ? 'آخر مزامنة' : 'Last sync'}: ${stats.lastSyncIso!.substring(0, 16).replaceFirst('T', ' ')}',
                                style: const TextStyle(fontSize: 11, color: AppColors.emerald),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (settings.isRegisteredAccount) ...[
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final res = await ref.read(userStatsProvider.notifier).syncNow();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          res.success
                              ? (isAr ? 'تمت المزامنة السحابية ✓' : 'Cloud synced ✓')
                              : (res.error?.message ?? 'Offline'),
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.sync_rounded),
                  label: Text(isAr ? 'مزامنة سحابية الآن' : 'Sync Cloud Now'),
                ),
                const SizedBox(height: 10),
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
                                ? 'تم تسجيل الخروج إلى جلسة ضيف مع الحفاظ على بياناتك المحلية.'
                                : 'Signed out to Guest Session — local offline data preserved.',
                          ),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.logout_rounded),
                  label: Text(isAr ? 'تسجيل الخروج' : 'Sign Out'),
                ),
              ] else ...[
                SegmentedButton<int>(
                  segments: [
                    ButtonSegment(value: 0, label: Text(isAr ? 'دخول' : 'Sign In')),
                    ButtonSegment(value: 1, label: Text(isAr ? 'حساب جديد' : 'Register')),
                    ButtonSegment(value: 2, label: Text(isAr ? 'استعادة' : 'Recover')),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (v) => setState(() {
                    _mode = v.first;
                    _error = null;
                  }),
                ),
                const SizedBox(height: 14),
                if (_mode == 1) ...[
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(
                      labelText: isAr ? 'الاسم المعروض' : 'Display Name',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: isAr ? 'البريد الإلكتروني' : 'Email',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                if (_mode == 2) ...[
                  TextField(
                    controller: _recoveryCtrl,
                    decoration: InputDecoration(
                      labelText: isAr ? 'كود الاستعادة (CM-XXXX-XXXX-XXXX)' : 'Recovery Code (CM-XXXX-XXXX-XXXX)',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: _passCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: _mode == 2
                        ? (isAr ? 'كلمة المرور الجديدة' : 'New Password')
                        : (isAr ? 'كلمة المرور' : 'Password'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, style: const TextStyle(color: AppColors.coral, fontSize: 12.5)),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _submit(isAr),
                  icon: _busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.verified_user_rounded),
                  label: Text(
                    _mode == 0
                        ? (isAr ? 'تسجيل الدخول ودمج التقدم' : 'Sign In & Merge Progress')
                        : (_mode == 1
                            ? (isAr ? 'إنشاء الحساب وحفظ تقدمي' : 'Create Account & Save Progress')
                            : (isAr ? 'تعيين كلمة المرور الجديدة' : 'Reset Password')),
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
            child: Text(isAr ? 'احتفظ بكود الاستعادة!' : 'Save Your Recovery Code!'),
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
              SnackBar(content: Text(isAr ? 'تم نسخ الكود ✓' : 'Code copied ✓')),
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
