import 'dart:async';

import 'package:chessground/chessground.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'core/config/app_edition.dart';
import 'core/l10n/app_strings.dart';
import 'core/native/chessmind_rust_bridge.dart';
import 'core/network/chessmind_api_client.dart';
import 'core/platform/app_support_dir.dart';
import 'core/platform/platform_compat.dart';
import 'core/router/app_router.dart';
import 'core/services/app_update_service.dart';
import 'core/services/daily_reminder_service.dart';
import 'core/storage/app_storage.dart';
import 'core/storage/local_chess_db.dart';
import 'core/storage/secure_secrets_store.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/live_preview_frame.dart';
import 'data/binary_opening_book.dart';
import 'data/lotus_courses_loader.dart';
import 'features/account/chess_accounts_service.dart';
import 'features/puzzles/daily_puzzle_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final secrets = await SecureSecretsStore.loadAndMigrate(prefs);

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        secureSecretsProvider.overrideWithValue(secrets),
      ],
      child: const ChessMindApp(),
    ),
  );
}

class ChessMindApp extends ConsumerStatefulWidget {
  const ChessMindApp({super.key});

  @override
  ConsumerState<ChessMindApp> createState() => _ChessMindAppState();
}

class _ChessMindAppState extends ConsumerState<ChessMindApp>
    with WidgetsBindingObserver {
  StreamSubscription<String>? _notifRouteSub;
  Timer? _warmupTier1Timer;
  Timer? _warmupTier2Timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _notifRouteSub = ref
        .read(dailyReminderServiceProvider)
        .notificationRoutes
        .listen(_navigateNotificationRoute);
    // Low-spec tablet discipline:
    // NEVER spawn Stockfish at startup! Only preload lightweight piece SVGs,
    // native Android SoundPool SFX, Rust O(1) position cache, and local SQLite handle.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _bootstrapLightweightServices();
    });
  }

  void _navigateNotificationRoute(String route) {
    final normalized = route.trim();
    if (!mounted || normalized.isEmpty) return;
    try {
      final router = ref.read(appRouterProvider);
      if (normalized == '/train' ||
          normalized == '/puzzles' ||
          normalized == '/play' ||
          normalized == '/games' ||
          normalized == '/review') {
        router.go(normalized == '/review' ? '/games' : normalized);
      } else {
        router.push(normalized);
      }
    } catch (_) {}
  }

  Future<void> _bootstrapLightweightServices() async {
    // Immediate phase: piece SVGs, lightweight UI SFX, Rust position cache,
    // and any pending deep-link notification route.
    try {
      final settings = ref.read(settingsProvider);
      final dpr = WidgetsBinding
          .instance
          .platformDispatcher
          .implicitView
          ?.devicePixelRatio;
      ChessgroundImages.instance
          .loadAll(settings.pieceSet.pieceSet.assets, devicePixelRatio: dpr)
          .ignore();
    } catch (_) {}

    try {
      ref.read(soundServiceProvider).preloadCoreSfx().ignore();
    } catch (_) {}

    if (!kIsWeb && (isAndroidPlatform || isIosPlatform || isWindowsPlatform)) {
      try {
        final dirPath = await getAppSupportDirPath();
        if (dirPath != null && dirPath.isNotEmpty) {
          final cacheFile = p.join(dirPath, 'chessmind_pos_cache.bin');
          ChessMindRustBridge.instance.openPositionCache(cacheFile);
        }
      } catch (_) {}
    }

    if (mounted) {
      ref
          .read(dailyReminderServiceProvider)
          .consumePendingNotificationRoute()
          .then((route) {
            if (route != null && route.isNotEmpty) {
              _navigateNotificationRoute(route);
            }
          })
          .ignore();
    }

    // Never leave pending timers in widget tests.
    if (isFlutterTestEnv || !mounted) return;

    // Tier 1 (600ms after first frame): local DB handles & curriculum warmup.
    _warmupTier1Timer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      if (!kIsWeb && (isAndroidPlatform || isIosPlatform || isWindowsPlatform)) {
        LocalChessDb.instance.open().ignore();
        BinaryOpeningBook.instance.open().ignore();
      }
      ref.read(lotusCoursesDatabaseProvider.future).ignore();
      ref.read(dailyPuzzleProvider.future).ignore();
    });

    // Tier 2 (2500ms after first frame): network checks & background sync.
    _warmupTier2Timer = Timer(const Duration(milliseconds: 2500), () {
      if (!mounted) return;
      if (!kIsWeb && !isIosPlatform && AppEditionConfig.enableApkSelfUpdate) {
        ref.read(availableUpdateProvider.notifier).checkSilentlyIfDue().ignore();
      }
      ref
          .read(accountSyncProvider.notifier)
          .syncIfStale(minInterval: Duration.zero)
          .ignore();
      _runCloudBootstrapSync().ignore();
    });
  }

  Future<void> _runCloudBootstrapSync() async {
    // Cloud progress sync: when the optional server is enabled in Advanced
    // Settings, or when the player signed into an email account (creating an
    // account is an explicit request to keep progress synced). Pure guests
    // with the server off still make zero server calls.
    if (!mounted || !_cloudSyncWanted()) return;
    try {
      final api = ref.read(chessMindApiClientProvider);
      final ok = await api.ensureSession();
      if (ok && mounted) {
        final stats = ref.read(userStatsProvider);
        if (stats.pendingSyncDirty || (stats.lastSyncIso ?? '').isEmpty) {
          ref.read(userStatsProvider.notifier).syncNow().ignore();
        }
      }
    } catch (_) {}
  }

  bool _cloudSyncWanted() {
    final settings = ref.read(settingsProvider);
    return settings.useCloudServer || settings.isRegisteredAccount;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      ChessMindRustBridge.instance.flushPositionCache();
    } else if (state == AppLifecycleState.resumed && mounted) {
      // Automatically pull new Chess.com / Lichess games whenever the player returns.
      ref
          .read(accountSyncProvider.notifier)
          .syncIfStale(
            minInterval: const Duration(minutes: 5),
          )
          .ignore();
      if (_cloudSyncWanted()) {
        final stats = ref.read(userStatsProvider);
        if (stats.pendingSyncDirty) {
          ref.read(userStatsProvider.notifier).syncNow().ignore();
        }
      }
    }
  }

  @override
  void dispose() {
    _warmupTier1Timer?.cancel();
    _warmupTier2Timer?.cancel();
    _notifRouteSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    ChessMindRustBridge.instance.flushPositionCache();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(
      settingsProvider.select(
        (st) => (
          locale: st.locale,
          themeMode: st.themeMode,
          accentTheme: st.accentTheme,
          isArabic: st.isArabic,
          reduceVisualEffects: st.reduceVisualEffects,
        ),
      ),
    );
    final router = ref.watch(appRouterProvider);
    final s = AppStrings.of(ui.isArabic);

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: s.appTitle,
      locale: ui.locale,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.light(
        accent: ui.accentTheme,
        isArabic: ui.isArabic,
      ),
      darkTheme: AppTheme.dark(
        accent: ui.accentTheme,
        isArabic: ui.isArabic,
      ),
      themeMode: ui.themeMode,
      routerConfig: router,
      builder: (context, child) {
        final body = LivePreviewFrame(
          child: child ?? const SizedBox.shrink(),
        );
        if (!ui.reduceVisualEffects) return body;
        final mq = MediaQuery.of(context);
        if (mq.disableAnimations) return body;
        return MediaQuery(
          data: mq.copyWith(disableAnimations: true),
          child: body,
        );
      },
    );
  }
}
