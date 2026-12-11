import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/app_edition.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/engine/nnue_asset_loader.dart';
import '../../core/native/chessmind_rust_bridge.dart';
import '../../core/platform/platform_compat.dart';
import '../../core/services/app_update_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/storage/local_chess_db.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lotus_components.dart';
import '../../data/binary_opening_book.dart';

class AppDiagnosticsScreen extends ConsumerStatefulWidget {
  const AppDiagnosticsScreen({super.key});

  @override
  ConsumerState<AppDiagnosticsScreen> createState() =>
      _AppDiagnosticsScreenState();
}

class _AppDiagnosticsScreenState extends ConsumerState<AppDiagnosticsScreen> {
  static const String _bigNnueFileName = 'nn-1a298aa575a0.nnue';

  NnueHealthInfo? _nnueHealth;
  int _dbPuzzleCount = 0;
  int _bookPositions = 0;
  bool _rustAvailable = false;
  Map<String, int> _rustCacheStats = const {'entries': 0, 'hits': 0, 'misses': 0};
  bool _loadingHealth = true;

  bool _checkingUpdate = false;
  AppUpdateCheckResult? _updateResult;
  String? _updateError;
  bool _downloadingNnue = false;
  double _nnueProgress = 0.0;

  @override
  void initState() {
    super.initState();
    _loadHealth();
  }

  Future<void> _loadHealth() async {
    final nnue = await NnueAssetLoader.inspectHealth(fileName: _bigNnueFileName);
    var puzzles = 0;
    if (!kIsWeb && !isFlutterTestEnv) {
      try {
        puzzles = await LocalChessDb.instance
            .totalPuzzlesCount()
            .timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    final bookCount = BinaryOpeningBook.instance.positionCount;
    final rust = ChessMindRustBridge.instance;

    if (!mounted) return;
    setState(() {
      _nnueHealth = nnue;
      _dbPuzzleCount = puzzles;
      _bookPositions = bookCount;
      _rustAvailable = rust.isAvailable;
      _rustCacheStats = rust.cacheStats();
      _loadingHealth = false;
    });
  }

  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) return;
    final settings = ref.read(settingsProvider);
    final isAr = settings.isArabic;
    setState(() {
      _checkingUpdate = true;
      _updateError = null;
    });

    final result = await AppUpdateService.checkForUpdate(
      baseUrl: settings.serverBaseUrl,
    );
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      if (result == null) {
        _updateResult = null;
        _updateError = isAr
            ? 'تعذّر الاتصال بسيرفر التحديثات. تحقق من الإنترنت وحاول لاحقاً.'
            : 'Could not reach update server. Check connection and try again.';
      } else {
        _updateResult = result;
      }
    });
  }

  Future<void> _copyReport(bool isAr) async {
    final engine = ref.read(chessEngineProvider);
    final nnue = _nnueHealth;
    final summary = StringBuffer()
      ..writeln('ChessMind Diagnostics')
      ..writeln(
        'Version: ${AppEditionConfig.appVersionName}+${AppEditionConfig.appVersionCode} (${AppEditionConfig.slug})',
      )
      ..writeln('Engine: ${engine.engineDisplayName}')
      ..writeln(
        'Big NNUE: bundled=${nnue?.bundled ?? AppEditionConfig.bundleBigNnue}, extracted=${nnue?.extracted ?? false}, mb=${nnue?.sizeMb.toStringAsFixed(1) ?? "0.0"}',
      )
      ..writeln('SQLite Puzzles: $_dbPuzzleCount')
      ..writeln('Opening Book Positions: $_bookPositions')
      ..writeln('Rust FFI: $_rustAvailable (cache=$_rustCacheStats)');

    var copied = true;
    try {
      await Clipboard.setData(ClipboardData(text: summary.toString()));
    } catch (_) {
      copied = false; // browsers may block clipboard writes
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          copied
              ? (isAr ? 'تم نسخ تقرير التشخيص' : 'Diagnostics snapshot copied')
              : (isAr
                  ? 'لم يسمح المتصفح بالنسخ — حاول مرة أخرى.'
                  : 'The browser blocked copying — please try again.'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final engine = ref.watch(chessEngineProvider);
    final isAr = settings.isArabic;
    final theme = Theme.of(context);
    final muted = theme.hintColor;
    final nnue = _nnueHealth;

    final nnueSubtitle = (nnue?.extracted == true)
        ? (isAr
              ? 'مستخرج وجاهز (${nnue!.sizeMb.toStringAsFixed(1)} MB)'
              : 'Extracted & ready (${nnue!.sizeMb.toStringAsFixed(1)} MB)')
        : (!AppEditionConfig.bundleBigNnue
              ? (isAr
                    ? 'غير مدمج في النسخة الخفيفة (Lite) — يمكنك تنزيله أدناه أو استخدام Cloud Turbo'
                    : 'Not bundled in Lite — download on-demand below or use Cloud Turbo')
              : (nnue == null || _loadingHealth)
                  ? (isAr ? 'جارٍ الفحص...' : 'Inspecting...')
                  : (isAr
                        ? 'مدمج بالأصول وسيُستخرج عند تشغيل المحرك'
                        : 'Bundled in APK; extracts lazily on engine start'));

    return Scaffold(
      appBar: AppBar(
        leading: const LotusBackOrHomeButton(),
        title: Text(isAr ? 'صحة التطبيق والتحديثات' : 'App Health & Updates'),
        actions: [
          IconButton(
            tooltip: isAr ? 'تحديث الفحص' : 'Refresh',
            onPressed: _loadHealth,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: isAr ? 'نسخ التقرير' : 'Copy snapshot',
            onPressed: () => _copyReport(isAr),
            icon: const Icon(Icons.copy_all_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          LotusElevatedCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.system_update_rounded,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppEditionConfig.label(isAr),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'v${AppEditionConfig.appVersionName} (build ${AppEditionConfig.appVersionCode})',
                            style: TextStyle(fontSize: 12.5, color: muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.colorScheme.primary,
                      foregroundColor: theme.colorScheme.onPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _checkingUpdate ? null : _checkForUpdates,
                    icon: _checkingUpdate
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.colorScheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.cloud_download_outlined, size: 19),
                    label: Text(
                      isAr
                          ? 'فحص التحديثات لهذه النسخة'
                          : 'Check for updates for this edition',
                    ),
                  ),
                ),
                if (_updateError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _updateError!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.coral,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (_updateResult != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: (_updateResult!.hasUpdate
                              ? theme.colorScheme.primary
                              : AppColors.emerald)
                          .withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: (_updateResult!.hasUpdate
                                ? theme.colorScheme.primary
                                : AppColors.emerald)
                            .withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _updateResult!.hasUpdate
                              ? (isAr
                                    ? 'يتوفر تحديث جديد: v${_updateResult!.latestVersion}'
                                    : 'New version available: v${_updateResult!.latestVersion}')
                              : (isAr
                                    ? 'تطبيقك على أحدث إصدار (v${_updateResult!.latestVersion})'
                                    : 'You are up to date (v${_updateResult!.latestVersion})'),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: _updateResult!.hasUpdate
                                ? theme.colorScheme.primary
                                : AppColors.emerald,
                          ),
                        ),
                        if (_updateResult!.filename.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            '${_updateResult!.filename}${_updateResult!.sizeMb.isNotEmpty ? ' • ${_updateResult!.sizeMb} MB' : ''}',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                        if (_updateResult!.hasUpdate && !isIosPlatform) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: () {
                              final uri =
                                  Uri.tryParse(_updateResult!.downloadUrl);
                              if (uri != null) {
                                launchUrl(
                                  uri,
                                  mode: LaunchMode.externalApplication,
                                );
                              }
                            },
                            icon: const Icon(Icons.open_in_new_rounded, size: 16),
                            label: Text(
                              isAr ? 'تنزيل التحديث المطابق' : 'Download Matching APK',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(
              isAr ? 'مكونات المحرك والبيانات الأوفلاين' : 'Engine & Offline Assets',
              style: theme.textTheme.labelLarge?.copyWith(
                color: muted,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          LotusGroupedList(
            children: [
              LotusListRow(
                icon: Icons.memory_rounded,
                title: isAr ? 'محرك الشطرنج' : 'Chess Engine',
                subtitle: engine.engineDisplayName,
                trailingText: engine.isNativeStockfish
                    ? (isAr ? 'جاهز' : 'Active')
                    : (isAr ? 'يعمل عند الحاجة' : 'Loads on demand'),
              ),
              LotusListRow(
                icon: Icons.psychology_outlined,
                title: isAr ? 'شبكة Big NNUE' : 'Big NNUE Network',
                subtitle: nnueSubtitle,
                trailingText: (nnue?.extracted == true)
                    ? 'OK'
                    : (AppEditionConfig.bundleBigNnue ? 'Full' : 'Lite'),
              ),
              if (!AppEditionConfig.bundleBigNnue && nnue?.extracted != true)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_downloadingNnue) ...[
                        LinearProgressIndicator(
                          value: _nnueProgress > 0 ? _nnueProgress : null,
                          minHeight: 6,
                          color: AppColors.emerald,
                        ),
                        const SizedBox(height: 6),
                      ],
                      OutlinedButton.icon(
                        onPressed: _downloadingNnue
                            ? null
                            : () async {
                                setState(() {
                                  _downloadingNnue = true;
                                  _nnueProgress = 0.0;
                                });
                                final base = AppUpdateService.resolveBaseUrl(
                                  settings.serverBaseUrl,
                                );
                                String? expectedSha;
                                try {
                                  final mResp = await http
                                      .get(Uri.parse('$base/v1/nnue/manifest'))
                                      .timeout(const Duration(seconds: 5));
                                  if (mResp.statusCode == 200) {
                                    final mJson = jsonDecode(mResp.body);
                                    if (mJson is Map) {
                                      final files = mJson['files'] ?? mJson['networks'];
                                      if (files is Map && files[_bigNnueFileName] is Map) {
                                        expectedSha = (files[_bigNnueFileName] as Map)['sha256']?.toString();
                                      } else if (mJson['sha256'] is String &&
                                          mJson['filename']?.toString() == _bigNnueFileName) {
                                        expectedSha = mJson['sha256'] as String;
                                      }
                                    }
                                  }
                                } catch (_) {}
                                final ok = await NnueAssetLoader
                                    .downloadBigNnueFromServer(
                                  downloadUrl:
                                      '$base/download/nnue/$_bigNnueFileName',
                                  fileName: _bigNnueFileName,
                                  expectedSha256: expectedSha,
                                  onProgress: (v) {
                                    if (mounted) {
                                      setState(() => _nnueProgress = v);
                                    }
                                  },
                                );
                                if (ok) {
                                  await ref.read(chessEngineProvider).reload();
                                }
                                if (!mounted) return;
                                setState(() => _downloadingNnue = false);
                                await _loadHealth();
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? (isAr
                                                ? 'تم تنزيل وتفعيل Big NNUE على جهازك!'
                                                : 'Big NNUE downloaded & activated locally!')
                                          : (isAr
                                                ? 'تعذّر تنزيل Big NNUE حالياً من السيرفر.'
                                                : 'Could not download Big NNUE from server.'),
                                    ),
                                  ),
                                );
                              },
                        icon: const Icon(Icons.download_for_offline_outlined, size: 18),
                        label: Text(
                          _downloadingNnue
                              ? (isAr
                                    ? 'جارٍ التنزيل (${(_nnueProgress * 100).round()}%)'
                                    : 'Downloading (${(_nnueProgress * 100).round()}%)')
                              : (isAr
                                    ? 'ترقية Lite: تنزيل Big NNUE (94 MB)'
                                    : 'Upgrade Lite: Download Big NNUE (94 MB)'),
                        ),
                      ),
                    ],
                  ),
                ),
              LotusListRow(
                icon: Icons.extension_outlined,
                title: isAr ? 'قاعدة الألغاز SQLite' : 'Offline Puzzles DB',
                subtitle: _loadingHealth
                    ? (isAr ? 'جارٍ العد...' : 'Counting...')
                    : (_dbPuzzleCount > 0
                          ? (isAr
                                ? '$_dbPuzzleCount لغز مفهرس محلياً'
                                : '$_dbPuzzleCount locally indexed puzzles')
                          : (isAr
                                ? 'يُفك ضغطها بالخلفية عند الطلب'
                                : 'Decompresses lazily in background Isolate')),
              ),
              LotusListRow(
                icon: Icons.menu_book_rounded,
                title: isAr ? 'كتاب الافتتاحيات الثنائي' : 'Binary Opening Book',
                subtitle: _bookPositions > 0
                    ? (isAr
                          ? '$_bookPositions وضعية محفوظة بأربع شرائح إيلو'
                          : '$_bookPositions positions across 4 Elo bands')
                    : (isAr
                          ? 'سيُفتح تلقائياً عند تصفح الافتتاحيات'
                          : 'Opens lazily on Openings & Play'),
              ),
              LotusListRow(
                icon: Icons.bolt_rounded,
                title: isAr ? 'ذاكرة Rust Native FFI' : 'Rust Native FFI Cache',
                subtitle: _rustAvailable
                    ? (isAr
                          ? 'نشط • ${_rustCacheStats['entries'] ?? 0} وضعية • ${_rustCacheStats['hits'] ?? 0} ضربة ناجحة'
                          : 'Active • ${_rustCacheStats['entries'] ?? 0} entries • ${_rustCacheStats['hits'] ?? 0} hits')
                    : (isAr
                          ? 'غير متاح في هذه البيئة (وضع آمن)'
                          : 'Unavailable in this environment (safe fallback)'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
