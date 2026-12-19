/// Unified Full Self-Contained Offline Edition configuration for ChessMind.
///
/// ChessMind bundles Stockfish 19 Full Big NNUE (~3600+ Elo, 93.95 MB),
/// all offline databases, and AR/AR_EG/EN offline voice packs right inside
/// the APK so the app needs zero server dependency for all solo & coach features.
/// The optional backend server is used only for online multiplayer/friend sync.
enum AppEdition { full }

class AppEditionConfig {
  const AppEditionConfig._();

  static const String rawEdition = String.fromEnvironment(
    'APP_EDITION',
    defaultValue: 'full',
  );

  static const String appVersionName = '9.2.1';
  static const int appVersionCode = 21;

  static AppEdition parse(String raw) => AppEdition.full;

  static AppEdition get current => AppEdition.full;

  static bool get isFull => true;

  static bool get isLite => false;

  /// True by default so the 93.95 MB Full Big NNUE weights are bundled directly
  /// in the APK for 100% offline grandmaster analysis without any server call.
  static const bool bundleBigNnue = bool.fromEnvironment(
    'BUNDLE_BIG_NNUE',
    defaultValue: true,
  );

  /// Disabled by default for Google Play builds (Play policy forbids in-app APK sideloading).
  /// Pass `--dart-define=ENABLE_APK_SELF_UPDATE=true` for direct sideload APK builds only.
  static const bool enableApkSelfUpdate = bool.fromEnvironment(
    'ENABLE_APK_SELF_UPDATE',
    defaultValue: false,
  );

  static String get slug => 'full';

  static String label(bool isArabic, {AppEdition? edition}) =>
      isArabic ? 'النسخة الكاملة (Full)' : 'Full Edition';
}
