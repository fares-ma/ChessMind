import 'dart:io';

import 'package:chessground/chessground.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/l10n/app_strings.dart';
import 'core/native/chessmind_rust_bridge.dart';
import 'core/network/chessmind_api_client.dart';
import 'core/router/app_router.dart';
import 'core/storage/app_storage.dart';
import 'core/storage/local_chess_db.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Low-spec tablet discipline:
    // NEVER spawn Stockfish at startup! Only preload lightweight piece SVGs,
    // native Android SoundPool SFX, Rust O(1) position cache, local SQLite handle,
    // and silently provision a zero-config Guest Session with chess.digitbox.tech.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _bootstrapLightweightServices();
    });
  }

  Future<void> _bootstrapLightweightServices() async {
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

    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isWindows)) {
      try {
        final dir = await getApplicationSupportDirectory();
        final cacheFile = p.join(dir.path, 'chessmind_pos_cache.bin');
        ChessMindRustBridge.instance.openPositionCache(cacheFile);
      } catch (_) {}
      LocalChessDb.instance.open().ignore();
    }

    // Zero-config direct server connection (auto-provisions Guest Session silently if offline/new)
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      ChessMindRustBridge.instance.flushPositionCache();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ChessMindRustBridge.instance.flushPositionCache();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final router = ref.watch(appRouterProvider);
    final s = AppStrings.of(settings.isArabic);

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: s.appTitle,
      locale: settings.locale,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.light(accent: settings.accentTheme),
      darkTheme: AppTheme.dark(accent: settings.accentTheme),
      themeMode: settings.themeMode,
      routerConfig: router,
    );
  }
}
