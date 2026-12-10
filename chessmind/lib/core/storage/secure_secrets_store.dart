import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../platform/platform_compat.dart';

/// Encrypted key-value store backed by Android Keystore (`EncryptedSharedPreferences`)
/// and iOS/macOS Keychain via `flutter_secure_storage`, with an in-memory mirror
/// for synchronous Riverpod state initialization and widget-test isolation.
class SecureSecretsStore {
  SecureSecretsStore._(
    Map<String, String> initialCache,
    this._storage,
  ) : _cache = Map<String, String>.from(initialCache);

  factory SecureSecretsStore.inMemory([Map<String, String>? seed]) {
    return SecureSecretsStore._(seed ?? const <String, String>{}, null);
  }

  static const String kServerApiKey = 'settings_server_api_key';
  static const String kLichessToken = 'settings_lichess_token';
  static const String kAiApiKey = 'settings_ai_api_key';
  static const String kDeviceSecret = 'settings_device_secret';
  static const String kLichessPkceSession = 'lichess_pkce_session';

  static const List<String> managedKeys = <String>[
    kServerApiKey,
    kLichessToken,
    kAiApiKey,
    kDeviceSecret,
    kLichessPkceSession,
  ];

  final Map<String, String> _cache;
  final FlutterSecureStorage? _storage;

  static String generateDeviceSecret() {
    final rng = math.Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static FlutterSecureStorage _createPlatformStorage() {
    return const FlutterSecureStorage(
      aOptions: AndroidOptions(),
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.first_unlock_this_device,
      ),
    );
  }

  /// Loads persisted secrets from OS secure storage and performs a one-time
  /// migration of any legacy plaintext secrets found in [SharedPreferences].
  static Future<SecureSecretsStore> loadAndMigrate(
    SharedPreferences prefs,
  ) async {
    final FlutterSecureStorage? storage =
        isFlutterTestEnv ? null : _createPlatformStorage();
    final cache = <String, String>{};

    for (final key in managedKeys) {
      String? val;
      if (storage != null) {
        try {
          val = await storage.read(key: key);
        } catch (_) {}
      }

      if (val == null || val.isEmpty) {
        final legacy = prefs.getString(key);
        if (legacy != null && legacy.isNotEmpty) {
          val = legacy;
          var migrated = storage == null;
          if (storage != null) {
            try {
              await storage.write(key: key, value: legacy);
              migrated = true;
            } catch (_) {}
          }
          if (migrated) {
            await prefs.remove(key);
          }
        }
      } else if (prefs.containsKey(key)) {
        await prefs.remove(key);
      }

      if (val != null && val.isNotEmpty) {
        cache[key] = val;
      }
    }

    if ((cache[kDeviceSecret] ?? '').isEmpty) {
      final generated = generateDeviceSecret();
      cache[kDeviceSecret] = generated;
      if (storage != null) {
        try {
          await storage.write(key: kDeviceSecret, value: generated);
        } catch (_) {}
      }
    }

    return SecureSecretsStore._(cache, storage);
  }

  String get(String key) => _cache[key] ?? '';

  String getOrCreateDeviceSecret() {
    final existing = _cache[kDeviceSecret] ?? '';
    if (existing.isNotEmpty) return existing;
    final generated = generateDeviceSecret();
    set(kDeviceSecret, generated);
    return generated;
  }

  void set(String key, String value) {
    final clean = value.trim();
    if (clean.isEmpty) {
      remove(key);
      return;
    }
    _cache[key] = clean;
    final storage = _storage;
    if (storage != null) {
      unawaited(_writeAsync(storage, key, clean));
    }
  }

  void remove(String key) {
    _cache.remove(key);
    final storage = _storage;
    if (storage != null) {
      unawaited(_deleteAsync(storage, key));
    }
  }

  static Future<void> _writeAsync(
    FlutterSecureStorage storage,
    String key,
    String value,
  ) async {
    try {
      await storage.write(key: key, value: value);
    } catch (_) {}
  }

  static Future<void> _deleteAsync(
    FlutterSecureStorage storage,
    String key,
  ) async {
    try {
      await storage.delete(key: key);
    } catch (_) {}
  }
}

final secureSecretsProvider = Provider<SecureSecretsStore>(
  (ref) => SecureSecretsStore.inMemory(),
);
