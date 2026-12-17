/// Unified Edition configuration for ChessMind.
///
/// ChessMind bundles Stockfish 19 Light NNUE (~3100+ Elo) offline by default
/// so installs stay compact (~50 MB instead of 170+ MB), and allows optional
/// on-demand download of the Full Big NNUE (~3600+ Elo, 94 MB) from the server.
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

  /// False by default so the 93.95 MB Big NNUE weights are fetched on-demand
  /// instead of inflating the base APK; override with `--dart-define=BUNDLE_BIG_NNUE=true`.
  static const bool bundleBigNnue = bool.fromEnvironment(
    'BUNDLE_BIG_NNUE',
    defaultValue: false,
  );

  static String get slug => 'full';

  static String label(bool isArabic, {AppEdition? edition}) =>
      isArabic ? 'النسخة الكاملة (Full)' : 'Full Edition';
}
