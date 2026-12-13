/// Unified Full Edition configuration for ChessMind.
///
/// ChessMind ships as a single unified `arm64-v8a` edition bundling
/// Stockfish 19 Full Big NNUE (`93.95 MB`) and all offline databases.
enum AppEdition { full }

class AppEditionConfig {
  const AppEditionConfig._();

  static const String rawEdition = String.fromEnvironment(
    'APP_EDITION',
    defaultValue: 'full',
  );

  static const String appVersionName = '9.1.0';
  static const int appVersionCode = 19;

  static AppEdition parse(String raw) => AppEdition.full;

  static AppEdition get current => AppEdition.full;

  static bool get isFull => true;

  static bool get isLite => false;

  /// The unified edition always bundles the 93.95 MB Stockfish Big NNUE asset.
  static bool get bundleBigNnue => true;

  static String get slug => 'full';

  static String label(bool isArabic, {AppEdition? edition}) =>
      isArabic ? 'النسخة الكاملة (Full)' : 'Full Edition';
}
