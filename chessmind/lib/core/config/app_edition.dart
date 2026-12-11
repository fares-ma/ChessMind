/// Build-time app edition configuration (`Full` vs `Lite`).
///
/// Pass `--dart-define=APP_EDITION=lite` alongside `--flavor lite`,
/// or `--dart-define=APP_EDITION=full` alongside `--flavor full`.
enum AppEdition { full, lite }

class AppEditionConfig {
  const AppEditionConfig._();

  static const String rawEdition = String.fromEnvironment(
    'APP_EDITION',
    defaultValue: 'full',
  );

  static const String appVersionName = '9.0.0';
  static const int appVersionCode = 18;

  static AppEdition parse(String raw) {
    final normalized = raw.trim().toLowerCase();
    if (normalized == 'lite') {
      return AppEdition.lite;
    }
    return AppEdition.full;
  }

  static AppEdition get current => parse(rawEdition);

  static bool get isFull => current == AppEdition.full;

  static bool get isLite => current == AppEdition.lite;

  /// Only the Full edition bundles the 93.95 MB Stockfish Big NNUE asset.
  static bool get bundleBigNnue => isFull;

  static String get slug => isLite ? 'lite' : 'full';

  static String label(bool isArabic, {AppEdition? edition}) {
    final target = edition ?? current;
    if (target == AppEdition.lite) {
      return isArabic ? 'النسخة الخفيفة (Lite)' : 'Lite Edition';
    }
    return isArabic ? 'النسخة الكاملة (Full)' : 'Full Edition';
  }
}
