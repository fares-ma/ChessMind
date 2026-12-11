import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/app_edition.dart';
import '../platform/platform_compat.dart';
import '../storage/app_storage.dart';

class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    required this.latestVersion,
    required this.latestVersionCode,
    required this.currentVersionCode,
    required this.hasUpdate,
    required this.editionSlug,
    required this.downloadUrl,
    this.filename = '',
    this.sizeMb = '',
    this.notesAr = '',
    this.notesEn = '',
    this.updatedAt = '',
  });

  final String latestVersion;
  final int latestVersionCode;
  final int currentVersionCode;
  final bool hasUpdate;
  final String editionSlug;
  final String downloadUrl;
  final String filename;
  final String sizeMb;
  final String notesAr;
  final String notesEn;
  final String updatedAt;
}

/// Checks `https://chess.digitbox.tech/v1/release` and matches the download
/// target strictly to the running [AppEditionConfig.current] (`full` vs `lite`).
class AppUpdateService {
  const AppUpdateService._();

  static const String defaultReleaseBaseUrl = 'https://chess.digitbox.tech';

  static String resolveBaseUrl(String? configuredServerUrl) {
    final trimmed = (configuredServerUrl ?? '').trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed.replaceAll(RegExp(r'/+$'), '');
    }
    return defaultReleaseBaseUrl;
  }

  static AppUpdateCheckResult? parseReleaseJson(
    String rawBody, {
    required String baseUrl,
    AppEdition? edition,
    int? currentVersionCode,
  }) {
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map<String, dynamic>) return null;

      final targetEdition = edition ?? AppEditionConfig.current;
      final slug = targetEdition == AppEdition.lite ? 'lite' : 'full';
      final localVc = currentVersionCode ?? AppEditionConfig.appVersionCode;

      final latestVersion =
          (decoded['version'] as String?)?.trim() ?? AppEditionConfig.appVersionName;
      final latestVc = (decoded['version_code'] as num?)?.toInt() ?? 0;

      final editionsRaw = decoded['editions'];
      Map<String, dynamic>? edMap;
      if (editionsRaw is Map<String, dynamic>) {
        final candidate = editionsRaw[slug];
        if (candidate is Map<String, dynamic>) {
          edMap = candidate;
        }
      }

      final hasApk = decoded['has_apk'] as bool?;
      final editionAvailable = edMap?['available'] as bool? ?? hasApk ?? true;
      final relPath = (edMap?['download_path'] as String?)?.trim();
      final fallbackPath =
          slug == 'lite' ? '/download/chessmind-lite.apk' : '/download/chessmind-full.apk';
      final chosenPath = (relPath != null && relPath.isNotEmpty) ? relPath : fallbackPath;
      final normalizedBase = baseUrl.replaceAll(RegExp(r'/+$'), '');
      final downloadUrl = chosenPath.startsWith('http')
          ? chosenPath
          : '$normalizedBase${chosenPath.startsWith('/') ? '' : '/'}$chosenPath';

      return AppUpdateCheckResult(
        latestVersion: latestVersion,
        latestVersionCode: latestVc,
        currentVersionCode: localVc,
        hasUpdate: latestVc > localVc && editionAvailable,
        editionSlug: slug,
        downloadUrl: downloadUrl,
        filename: (edMap?['filename'] as String?)?.trim() ??
            (decoded['filename'] as String?)?.trim() ??
            '',
        sizeMb: (edMap?['size_mb'] as String?)?.trim() ??
            (decoded['size_mb'] as String?)?.trim() ??
            '',
        notesAr: (decoded['notes_ar'] as String?)?.trim() ?? '',
        notesEn: (decoded['notes_en'] as String?)?.trim() ?? '',
        updatedAt: (decoded['updated_at'] as String?)?.trim() ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  static Future<AppUpdateCheckResult?> checkForUpdate({
    String? baseUrl,
    http.Client? client,
  }) async {
    final effectiveBase = resolveBaseUrl(baseUrl);
    final httpClient = client ?? http.Client();
    final ownsClient = client == null;
    try {
      final resp = await httpClient
          .get(Uri.parse('$effectiveBase/v1/release'))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return null;
      return parseReleaseJson(resp.body, baseUrl: effectiveBase);
    } catch (_) {
      return null;
    } finally {
      if (ownsClient) {
        httpClient.close();
      }
    }
  }
}

class AvailableUpdateNotifier extends Notifier<AppUpdateCheckResult?> {
  static const _kLastUpdateCheckIso = 'app_last_update_check_iso';

  @override
  AppUpdateCheckResult? build() => null;

  Future<AppUpdateCheckResult?> checkSilentlyIfDue({
    Duration minInterval = const Duration(hours: 24),
    http.Client? client,
    bool force = false,
  }) async {
    if ((isFlutterTestEnv || isIosPlatform) && client == null) return null;
    final prefs = ref.read(sharedPreferencesProvider);
    if (!force) {
      final lastRaw = prefs.getString(_kLastUpdateCheckIso);
      final lastDt = lastRaw != null ? DateTime.tryParse(lastRaw) : null;
      if (lastDt != null &&
          DateTime.now().toUtc().difference(lastDt.toUtc()) < minInterval) {
        return state;
      }
    }

    final settings = ref.read(settingsProvider);
    final res = await AppUpdateService.checkForUpdate(
      baseUrl: settings.serverBaseUrl,
      client: client,
    );
    if (res != null) {
      await prefs.setString(
        _kLastUpdateCheckIso,
        DateTime.now().toUtc().toIso8601String(),
      );
      if (res.hasUpdate) {
        state = res;
      }
    }
    return res;
  }

  void dismiss() {
    state = null;
  }
}

final availableUpdateProvider =
    NotifierProvider<AvailableUpdateNotifier, AppUpdateCheckResult?>(
      AvailableUpdateNotifier.new,
    );
