import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/app_storage.dart';
import '../../core/storage/secure_secrets_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lotus_components.dart';
import 'chess_accounts_service.dart';
import 'player_calibration_service.dart';

/// Pure Lotus modal sheet for connecting Lichess (OAuth 2.0 PKCE) and
/// Chess.com (In-App Login + instant live profile verification) with
/// silent 50-game background sync (`Q3 -> A`, `Q8 -> A`).
class ConnectAccountsSheet extends ConsumerStatefulWidget {
  const ConnectAccountsSheet({super.key, this.initialPlatform = 'lichess'});

  final String initialPlatform;

  static Future<void> show(
    BuildContext context, {
    String initialPlatform = 'lichess',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ConnectAccountsSheet(initialPlatform: initialPlatform),
    );
  }

  @override
  ConsumerState<ConnectAccountsSheet> createState() =>
      _ConnectAccountsSheetState();
}

class _ConnectAccountsSheetState extends ConsumerState<ConnectAccountsSheet> {
  late int _tab; // 0: Lichess, 1: Chess.com
  LichessPkceSession? _pkceSession;
  final _oauthCodeCtrl = TextEditingController();
  final _handleCtrl = TextEditingController();

  bool _busy = false;
  bool _awaitingLichessCallback = false;
  bool _openedChessComLogin = false;
  VerifiedChessProfile? _verifiedProfile;
  String? _statusText;
  bool _isError = false;
  StreamSubscription<String>? _oauthSub;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialPlatform == 'chesscom' ? 1 : 0;
    final restored =
        ChessAccountsService.loadPkceSession(ref.read(secureSecretsProvider));
    if (restored != null) {
      _pkceSession = restored;
      _awaitingLichessCallback = true;
    }
    _oauthSub =
        OAuthDeepLinkBridge.instance.callbacks.listen(_handleIncomingOAuthUri);
    unawaited(_consumeInitialPendingCallback());
  }

  Future<void> _consumeInitialPendingCallback() async {
    final pending = await OAuthDeepLinkBridge.instance.consumePendingCallback();
    if (!mounted || pending == null || pending.isEmpty) return;
    _pkceSession ??=
        ChessAccountsService.loadPkceSession(ref.read(secureSecretsProvider));
    if (_pkceSession == null) return;
    _awaitingLichessCallback = true;
    _handleIncomingOAuthUri(pending);
  }

  void _handleIncomingOAuthUri(String callbackUri) {
    if (!mounted || !_awaitingLichessCallback || _pkceSession == null || _busy) {
      return;
    }
    _oauthCodeCtrl.text = callbackUri;
    final isAr = ref.read(settingsProvider).isArabic;
    _completeLichessOAuth(isAr);
  }

  @override
  void dispose() {
    _oauthSub?.cancel();
    _oauthCodeCtrl.dispose();
    _handleCtrl.dispose();
    super.dispose();
  }

  Future<void> _startLichessOAuth(bool isAr) async {
    setState(() {
      _busy = true;
      _isError = false;
      _statusText = isAr
          ? 'جارٍ فتح صفحة تفويض Lichess OAuth 2.0...'
          : 'Opening Lichess OAuth 2.0 authorization...';
    });
    final svc = ref.read(chessAccountsServiceProvider);
    final session = ChessAccountsService.createLichessPkceSession();
    _pkceSession = session;
    ChessAccountsService.persistPkceSession(
      ref.read(secureSecretsProvider),
      session,
    );
    final launched = await svc.launchLichessOAuth(session);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _awaitingLichessCallback = true;
      _isError = !launched;
      _statusText = launched
          ? (isAr
              ? 'بعد الموافقة في Lichess سيعود التطبيق تلقائياً على الهاتف، أو الصق رابط العودة / الرمز هنا لإتمام الربط.'
              : 'After approving on Lichess, mobile returns automatically — or paste the redirect URL / code below to finish.')
          : (isAr
              ? 'تعذّر فتح المتصفح — يمكنك التحقق باسم المستخدم أدناه.'
              : 'Could not launch browser — you can verify by username below.');
    });
  }

  Future<void> _completeLichessOAuth(bool isAr) async {
    final session = _pkceSession;
    final raw = _oauthCodeCtrl.text.trim();
    if (session == null || raw.isEmpty) return;
    setState(() {
      _busy = true;
      _isError = false;
      _statusText = isAr
          ? 'جارٍ التحقق من رمز Lichess وتأكيد الحساب...'
          : 'Verifying Lichess OAuth token...';
    });
    try {
      final svc = ref.read(chessAccountsServiceProvider);
      final result = await svc.exchangeLichessCode(
        session: session,
        codeOrUrl: raw,
      );
      if (!mounted) return;
      if (result == null) {
        setState(() {
          _busy = false;
          _isError = true;
          _statusText = isAr
              ? 'الرمز غير صالح أو منتهي الصلاحية. جرّب فتح Lichess مرة أخرى.'
              : 'Invalid or expired authorization code. Try launching Lichess again.';
        });
        return;
      }

      final settingsCtrl = ref.read(settingsProvider.notifier);
      ChessAccountsService.clearPkceSession(ref.read(secureSecretsProvider));
      _pkceSession = null;
      settingsCtrl.setLichessApiToken(result.token);
      settingsCtrl.setLichessUsername(result.profile.username);
      final elo = PlayerCalibrationService.representativeEloFromProfile(
        result.profile,
      );
      if (elo != null) {
        ref.read(userStatsProvider.notifier).saveOnlineCalibrationElo(elo);
      }
      setState(() {
        _verifiedProfile = result.profile;
        _awaitingLichessCallback = false;
        _busy = true;
        _isError = false;
        _statusText = isAr
            ? 'تم تسجيل الدخول كـ ${result.profile.username} — جارٍ جلب آخر 50 مباراة وضبط مستواك...'
            : 'Signed in as ${result.profile.username} — syncing 50 games & calibrating your level...';
      });
      final count =
          await ref.read(accountSyncProvider.notifier).syncNow(maxGames: 50);
      if (!mounted) return;
      final placedElo = ref.read(userStatsProvider).effectiveElo;
      final placedCh =
          PlayerCalibrationService.recommendedChapterIndexForElo(placedElo) + 1;
      setState(() {
        _busy = false;
        _statusText = isAr
            ? 'تم بنجاح! جُلبَت $count مباراة وضُبط سلم التدريب على المرحلة $placedCh (Elo $placedElo).'
            : 'Done! Synced $count games & placed your ladder at Stage $placedCh (Elo $placedElo).';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _isError = true;
        _statusText = isAr
            ? 'تعذّر إتمام الاتصال مع Lichess حالياً.'
            : 'Could not complete Lichess OAuth right now.';
      });
    }
  }

  Future<void> _startChessComLogin(bool isAr) async {
    setState(() {
      _busy = true;
      _isError = false;
      _statusText = isAr
          ? 'جارٍ فتح صفحة تسجيل دخول Chess.com...'
          : 'Opening Chess.com sign-in...';
    });
    final svc = ref.read(chessAccountsServiceProvider);
    final launched = await svc.launchChessComLogin();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _openedChessComLogin = true;
      _isError = !launched;
      _statusText = launched
          ? (isAr
              ? 'أتمِم الدخول في Chess.com ثم أكّد اسم حسابك أدناه للتحقق الفوري وجلب آخر 50 مباراة.'
              : 'Complete sign-in on Chess.com, then confirm your username below to verify and sync your last 50 games.')
          : (isAr
              ? 'تعذّر فتح المتصفح — يمكنك البحث عن حسابك أدناه مباشرة.'
              : 'Could not launch browser — search your account below directly.');
    });
  }

  Future<void> _verifyAndPreviewHandle(bool isAr) async {
    final handle = _handleCtrl.text.trim();
    if (handle.isEmpty) {
      setState(() {
        _isError = true;
        _verifiedProfile = null;
        _statusText = isAr
            ? 'يرجى إدخال اسم المستخدم أولاً.'
            : 'Please enter a username first.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _isError = false;
      _verifiedProfile = null;
      _statusText = isAr ? 'جارٍ التحقق من الحساب...' : 'Verifying profile...';
    });
    try {
      final svc = ref.read(chessAccountsServiceProvider);
      final profile = _tab == 0
          ? await svc.verifyLichessProfile(handle)
          : await svc.verifyChessComProfile(handle);
      if (!mounted) return;
      if (profile == null) {
        setState(() {
          _busy = false;
          _isError = true;
          _statusText = isAr
              ? 'لم يتم العثور على هذا الحساب. تأكد من كتابة الاسم بدقة.'
              : 'Account not found. Please check the username spelling.';
        });
        return;
      }
      setState(() {
        _busy = false;
        _isError = false;
        _verifiedProfile = profile;
        _statusText = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _isError = true;
        _statusText = isAr
            ? 'تعذّر الوصول للإنترنت للتحقق من الحساب.'
            : 'Network error while verifying account.';
      });
    }
  }

  Future<void> _linkVerifiedProfile(bool isAr) async {
    final profile = _verifiedProfile;
    if (profile == null) return;
    final settingsCtrl = ref.read(settingsProvider.notifier);
    if (profile.platform == 'lichess') {
      settingsCtrl.setLichessUsername(profile.username);
    } else {
      settingsCtrl.setChessComUsername(profile.username);
    }
    final profileElo =
        PlayerCalibrationService.representativeEloFromProfile(profile);
    if (profileElo != null) {
      ref.read(userStatsProvider.notifier).saveOnlineCalibrationElo(profileElo);
    }
    setState(() {
      _busy = true;
      _isError = false;
      _statusText = isAr
          ? 'تم ربط ${profile.username} — جارٍ جلب آخر 50 مباراة وضبط مستواك...'
          : 'Linked ${profile.username} — fetching 50 games & calibrating your level...';
    });
    var count = 0;
    try {
      count = await ref.read(accountSyncProvider.notifier).syncNow(maxGames: 50);
    } catch (_) {
      count = 0;
    } finally {
      if (mounted && _busy) {
        setState(() => _busy = false);
      }
    }
    if (!mounted) return;
    final syncErr = ref.read(accountSyncProvider).errorMessage;
    final placedElo = ref.read(userStatsProvider).effectiveElo;
    final placedCh =
        PlayerCalibrationService.recommendedChapterIndexForElo(placedElo) + 1;
    setState(() {
      _busy = false;
      _isError = count == 0 && syncErr != null;
      _statusText = count > 0
          ? (isAr
              ? 'تم! جُلبَت $count مباراة وضُبط السلم على المرحلة $placedCh (Elo $placedElo).'
              : 'Synced $count games & placed your ladder at Stage $placedCh (Elo $placedElo).')
          : (syncErr != null
              ? (isAr
                  ? 'تم ربط الحساب وضبط المرحلة $placedCh (تعذّر جلب المباريات مؤقتاً: $syncErr).'
                  : 'Account linked & placed at Stage $placedCh (game fetch failed: $syncErr).')
              : (isAr
                  ? 'تم ربط الحساب وضبط السلم على المرحلة $placedCh (لا توجد مباريات عامة حديثة).'
                  : 'Account linked & placed at Stage $placedCh (no recent public games).'));
    });
    if (count > 0 && mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (mounted) Navigator.of(context).pop();
    }
  }

  void _disconnectCurrent(bool isAr) {
    final settings = ref.read(settingsProvider);
    final settingsCtrl = ref.read(settingsProvider.notifier);
    if (_tab == 0) {
      final token = settings.lichessApiToken;
      if (token.isNotEmpty) {
        unawaited(
          ref.read(chessAccountsServiceProvider).revokeLichessToken(token),
        );
      }
      ChessAccountsService.clearPkceSession(ref.read(secureSecretsProvider));
      _pkceSession = null;
      _awaitingLichessCallback = false;
      settingsCtrl.setLichessUsername('');
      settingsCtrl.setLichessApiToken('');
    } else {
      settingsCtrl.setChessComUsername('');
    }
    setState(() {
      _verifiedProfile = null;
      _statusText = isAr ? 'تم فصل الحساب.' : 'Account disconnected.';
      _isError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final syncState = ref.watch(accountSyncProvider);
    final isAr = settings.isArabic;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    final isLichess = _tab == 0;
    final connectedUser = isLichess
        ? settings.lichessUsername.trim()
        : settings.chessComUsername.trim();
    final hasOAuth = isLichess && settings.lichessApiToken.trim().isNotEmpty;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isAr ? 'ربط حسابات الشطرنج' : 'Connect Chess Accounts',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isAr
                  ? 'سجّل الدخول لمزامنة آخر 50 مباراة وتقييمك وافتتاحياتك تلقائياً.'
                  : 'Sign in to silently sync your last 50 games, ratings, and openings.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 16),

            LotusSegmentedTabs(
              labels: const ['Lichess', 'Chess.com'],
              selectedIndex: _tab,
              onChanged: (idx) {
                setState(() {
                  _tab = idx;
                  _verifiedProfile = null;
                  _statusText = null;
                  _isError = false;
                  _handleCtrl.clear();
                });
              },
            ),
            const SizedBox(height: 18),

            // Currently Connected Card
            if (connectedUser.isNotEmpty) ...[
              LotusElevatedCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.check_circle_rounded,
                          size: 20,
                          color: AppColors.emerald,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            connectedUser,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (hasOAuth)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.emerald.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Text(
                              'OAuth 2.0',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.emerald,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: syncState.isSyncing
                                ? null
                                : () async {
                                    final count = await ref
                                        .read(accountSyncProvider.notifier)
                                        .syncNow(maxGames: 50);
                                    if (!mounted) return;
                                    final err =
                                        ref.read(accountSyncProvider).errorMessage;
                                    setState(() {
                                      _isError = count == 0 && err != null;
                                      _statusText = count > 0
                                          ? (isAr
                                              ? 'تمت مزامنة $count مباراة حديثة بنجاح.'
                                              : 'Synced $count recent games.')
                                          : (err != null
                                              ? (isAr
                                                  ? 'تعذّرت المزامنة حالياً ($err).'
                                                  : 'Sync failed ($err).')
                                              : (isAr
                                                  ? 'لا توجد مباريات عامة جديدة.'
                                                  : 'No new public games found.'));
                                    });
                                  },
                            icon: syncState.isSyncing
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.sync_rounded, size: 18),
                            label: Text(
                              syncState.isSyncing
                                  ? (isAr ? 'جارٍ المزامنة...' : 'Syncing...')
                                  : (isAr
                                      ? 'مزامنة 50 مباراة'
                                      : 'Sync 50 Games'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton(
                          onPressed: () => _disconnectCurrent(isAr),
                          child: Text(isAr ? 'فصل' : 'Unlink'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Primary Connection Flow
            if (isLichess) ...[
              FilledButton.icon(
                onPressed: _busy ? null : () => _startLichessOAuth(isAr),
                icon: const Icon(Icons.login_rounded, size: 19),
                label: Text(
                  isAr
                      ? 'تسجيل الدخول عبر Lichess (OAuth 2.0)'
                      : 'Sign in with Lichess (OAuth 2.0)',
                ),
              ),
              if (_awaitingLichessCallback) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _oauthCodeCtrl,
                  decoration: InputDecoration(
                    labelText: isAr
                        ? 'رمز التفويض أو رابط العودة (إن لم يعد تلقائياً)'
                        : 'Authorization code or callback URL',
                    hintText: 'chessmind://auth/lichess?code=...',
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _completeLichessOAuth(isAr),
                  icon: const Icon(Icons.verified_user_outlined, size: 18),
                  label: Text(
                    isAr ? 'تأكيد تسجيل الدخول' : 'Complete Sign-In',
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  const Expanded(child: Divider()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      isAr
                          ? 'أو البحث المباشر باسم الحساب'
                          : 'Or verify by username',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                  const Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 12),
            ] else ...[
              Text(
                isAr
                    ? 'أدخل اسم حسابك على Chess.com للتحقق المباشر من التقييم وجلب آخر 50 مباراة (لا يتطلب كلمة مرور — لأن Chess.com يوفّر واجهة عامة بدون OAuth).'
                    : 'Enter your Chess.com username to verify live ratings and sync your last 50 games (no password needed — Chess.com uses a public API without third-party OAuth).',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: muted,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
            ],

            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _handleCtrl,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _verifyAndPreviewHandle(isAr),
                    decoration: InputDecoration(
                      hintText: isLichess
                          ? (isAr ? 'اسم حساب Lichess' : 'Lichess username')
                          : (isAr
                              ? 'اسم حساب Chess.com (مثال: hikaru)'
                              : 'Chess.com username (e.g. hikaru)'),
                      prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _busy ? null : () => _verifyAndPreviewHandle(isAr),
                  child: Text(isAr ? 'تحقق' : 'Verify'),
                ),
              ],
            ),

            if (!isLichess && _verifiedProfile == null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _busy ? null : () => _startChessComLogin(isAr),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: Text(
                    _openedChessComLogin
                        ? (isAr
                            ? 'أعد فتح Chess.com لمعرفة اسم حسابك'
                            : 'Reopen Chess.com to check your username')
                        : (isAr
                            ? 'لا تتذكر اسم حسابك؟ افتح Chess.com'
                            : 'Need to check your username? Open Chess.com'),
                  ),
                ),
              ),
            ],

            if (_verifiedProfile != null) ...[
              const SizedBox(height: 14),
              LotusElevatedCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: isDark
                              ? AppColors.darkSurfaceElevated
                              : AppColors.lightSurfaceElevated,
                          backgroundImage: _verifiedProfile!.avatarUrl != null &&
                                  _verifiedProfile!.avatarUrl!.isNotEmpty
                              ? NetworkImage(_verifiedProfile!.avatarUrl!)
                              : null,
                          child: (_verifiedProfile!.avatarUrl == null ||
                                  _verifiedProfile!.avatarUrl!.isEmpty)
                              ? const Icon(Icons.person_rounded, size: 20)
                              : null,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                [
                                  if (_verifiedProfile!.title != null &&
                                      _verifiedProfile!.title!.isNotEmpty)
                                    _verifiedProfile!.title!,
                                  _verifiedProfile!.username,
                                ].join(' '),
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                [
                                  if (_verifiedProfile!.rapidRating != null)
                                    'Rapid ${_verifiedProfile!.rapidRating}',
                                  if (_verifiedProfile!.blitzRating != null)
                                    'Blitz ${_verifiedProfile!.blitzRating}',
                                  if (_verifiedProfile!.bulletRating != null)
                                    'Bullet ${_verifiedProfile!.bulletRating}',
                                ].join(' • '),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.verified_rounded,
                          size: 18,
                          color: AppColors.emerald,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _busy ? null : () => _linkVerifiedProfile(isAr),
                      icon: _busy
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync_rounded, size: 18),
                      label: Text(
                        _busy
                            ? (isAr
                                ? 'جارٍ جلب آخر 50 مباراة...'
                                : 'Fetching last 50 games...')
                            : (isAr
                                ? 'ربط الحساب ومزامنة آخر 50 مباراة'
                                : 'Link & Sync Last 50 Games'),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (_statusText != null) ...[
              const SizedBox(height: 12),
              Text(
                _statusText!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _isError ? AppColors.coral : muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
