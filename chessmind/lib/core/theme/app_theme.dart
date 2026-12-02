import 'package:chessground/chessground.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Four curated accent palettes selectable in Settings (default: Apple Obsidian Blue).
enum AppAccentTheme {
  appleObsidian(
    'آبل أوبسيديان (iOS الأزرق)',
    'Apple Obsidian (iOS Blue)',
    Color(0xFF0A84FF),
    Color(0xFF30D158),
    Color(0xFF007AFF),
    Colors.white,
  ),
  lotusAtelier(
    'لوتس أتيليه (ذهبي وزمردي)',
    'Lotus Atelier (Gold & Emerald)',
    Color(0xFF10B981),
    Color(0xFFE5C07B),
    Color(0xFF059669),
    Color(0xFF071A12),
  ),
  lotusViolet(
    'لوتس البنفسجي',
    'Lotus Indigo',
    Color(0xFF7C6CF6),
    Color(0xFF30D158),
    Color(0xFF5B4BDB),
    Colors.white,
  ),
  imperialGold(
    'ذهبي ملكي',
    'Sovereign Gold',
    Color(0xFFE5C07B),
    Color(0xFF0A84FF),
    Color(0xFFB68B40),
    Color(0xFF141008),
  );

  const AppAccentTheme(
    this.labelAr,
    this.labelEn,
    this.primary,
    this.secondary,
    this.primaryDark,
    this.onPrimary,
  );

  final String labelAr;
  final String labelEn;
  final Color primary;
  final Color secondary;
  final Color primaryDark;
  final Color onPrimary;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

class AppColors {
  AppColors._();

  // Apple Obsidian OLED Dark Palette (Authentic iPhone/iPad Pro dark surfaces)
  static const darkBg = Color(0xFF000000);
  static const darkSurface = Color(0xFF1C1C1E);
  static const darkSurfaceElevated = Color(0xFF2C2C2E);
  static const darkBorder = Color(0xFF38383A);
  static const darkText = Color(0xFFF5F5F7);
  static const darkTextMuted = Color(0xFF8E8E93);

  // Apple iOS Grouped Light Palette
  static const lightBg = Color(0xFFF2F2F7);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceElevated = Color(0xFFE5E5EA);
  static const lightBorder = Color(0xFFC6C6C8);
  static const lightText = Color(0xFF000000);
  static const lightTextMuted = Color(0xFF6E6E73);

  // Signature Accents (Apple HIG + Chess Semantics)
  static const iosBlue = Color(0xFF0A84FF);
  static const emerald = Color(0xFF10B981);
  static const emeraldNeon = Color(0xFF30D158);
  static const emeraldDark = Color(0xFF059669);
  static const gold = Color(0xFFE5C07B);
  static const amber = Color(0xFFFF9F0A);
  static const sky = Color(0xFF38BDF8);
  static const coral = Color(0xFFFF453A);
  static const orange = Color(0xFFFF9F0A);
  static const teal = Color(0xFF14B8A6);
  static const violet = Color(0xFFBF5AF2);
}

enum BoardThemeOption {
  walnut('جوز وعاج (أتيليه)', 'Walnut & Ivory', ChessboardColorScheme.wood2),
  green('أخضر كلاسيكي', 'Classic Green', ChessboardColorScheme.green),
  brown('خشبي دافئ', 'Classic Wood', ChessboardColorScheme.brown),
  blue('أزرق محيطي', 'Ocean Blue', ChessboardColorScheme.blue),
  olive('زيتوني', 'Olive', ChessboardColorScheme.olive),
  marble('رخام أزرق', 'Blue Marble', ChessboardColorScheme.blueMarble);

  const BoardThemeOption(this.labelAr, this.labelEn, this.scheme);

  final String labelAr;
  final String labelEn;
  final ChessboardColorScheme scheme;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

enum PieceSetOption {
  chessnut('شيسنوت (Lotus)', 'Chessnut (Lotus)', PieceSet.chessnut),
  cburnett('كلاسيكي (CBurnett)', 'CBurnett', PieceSet.cburnett),
  staunty('ستاونتي (Staunty)', 'Staunty', PieceSet.staunty),
  merida('ميريدا (Merida)', 'Merida', PieceSet.merida),
  california('كاليفورنيا', 'California', PieceSet.california),
  maestro('مايسترو (Maestro)', 'Maestro', PieceSet.maestro);

  const PieceSetOption(this.labelAr, this.labelEn, this.pieceSet);

  final String labelAr;
  final String labelEn;
  final PieceSet pieceSet;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

class AppTheme {
  AppTheme._();

  static const _tabularFeatures = [FontFeature.tabularFigures()];

  static TextTheme _buildTextTheme(TextTheme base, Color textColor, Color mutedColor) {
    return base.apply(
      fontFamily: 'Cairo',
      fontFamilyFallback: const ['Inter', 'sans-serif'],
      bodyColor: textColor,
      displayColor: textColor,
    ).copyWith(
      headlineSmall: base.headlineSmall?.copyWith(
        fontFamily: 'Cairo',
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: textColor,
      ),
      titleLarge: base.titleLarge?.copyWith(
        fontFamily: 'Cairo',
        fontWeight: FontWeight.w700,
        color: textColor,
      ),
      titleMedium: base.titleMedium?.copyWith(
        fontFamily: 'Cairo',
        fontWeight: FontWeight.w700,
        color: textColor,
      ),
      titleSmall: base.titleSmall?.copyWith(
        fontFamily: 'Cairo',
        fontWeight: FontWeight.w600,
        color: textColor,
      ),
      bodyMedium: base.bodyMedium?.copyWith(
        fontFamily: 'Cairo',
        fontWeight: FontWeight.w400,
        fontFeatures: _tabularFeatures,
        color: textColor,
      ),
      bodySmall: base.bodySmall?.copyWith(
        fontFamily: 'Cairo',
        fontWeight: FontWeight.w400,
        fontFeatures: _tabularFeatures,
        color: mutedColor,
      ),
      labelLarge: base.labelLarge?.copyWith(
        fontFamily: 'Cairo',
        fontWeight: FontWeight.w700,
        fontFeatures: _tabularFeatures,
        color: textColor,
      ),
    );
  }

  static const _iosPageTransitions = PageTransitionsTheme(
    builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
      TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
    },
  );

  static ThemeData dark({AppAccentTheme accent = AppAccentTheme.appleObsidian}) {
    final scheme = ColorScheme.dark(
      primary: accent.primary,
      onPrimary: accent.onPrimary,
      secondary: accent.secondary,
      onSecondary: const Color(0xFF061B0D),
      surface: AppColors.darkSurface,
      onSurface: AppColors.darkText,
      error: AppColors.coral,
      outline: AppColors.darkBorder,
    );
    final base = ThemeData.dark(useMaterial3: true);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'Cairo',
      pageTransitionsTheme: _iosPageTransitions,
      textTheme: _buildTextTheme(base.textTheme, AppColors.darkText, AppColors.darkTextMuted),
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.darkBg,
      cardTheme: CardThemeData(
        color: AppColors.darkSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.darkBorder, width: 0.6),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.darkSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.darkBorder,
        thickness: 0.5,
        space: 0.5,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.darkBg,
        foregroundColor: AppColors.darkText,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        height: 64,
        indicatorColor: accent.primary.withValues(alpha: 0.16),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? accent.primary : AppColors.darkTextMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? accent.primary : AppColors.darkTextMuted,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.darkSurface,
        indicatorColor: accent.primary.withValues(alpha: 0.16),
        selectedIconTheme: IconThemeData(color: accent.primary),
        unselectedIconTheme: const IconThemeData(color: AppColors.darkTextMuted),
        selectedLabelTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w700,
          color: accent.primary,
        ),
        unselectedLabelTextStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w500,
          color: AppColors.darkTextMuted,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent.primary,
          foregroundColor: accent.onPrimary,
          textStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.darkText,
          side: const BorderSide(color: AppColors.darkBorder, width: 0.8),
          textStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.darkSurfaceElevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.darkBorder, width: 0.6),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.darkBorder, width: 0.6),
        ),
      ),
      dividerColor: AppColors.darkBorder,
    );
  }

  static ThemeData light({AppAccentTheme accent = AppAccentTheme.appleObsidian}) {
    final scheme = ColorScheme.light(
      primary: accent.primaryDark,
      onPrimary: Colors.white,
      secondary: accent.secondary,
      onSecondary: const Color(0xFF061B0D),
      surface: AppColors.lightSurface,
      onSurface: AppColors.lightText,
      error: AppColors.coral,
      outline: AppColors.lightBorder,
    );
    final base = ThemeData.light(useMaterial3: true);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: 'Cairo',
      pageTransitionsTheme: _iosPageTransitions,
      textTheme: _buildTextTheme(base.textTheme, AppColors.lightText, AppColors.lightTextMuted),
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.lightBg,
      cardTheme: CardThemeData(
        color: AppColors.lightSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.lightBorder, width: 0.5),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.lightSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.lightBorder,
        thickness: 0.5,
        space: 0.5,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.lightBg,
        foregroundColor: AppColors.lightText,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        height: 64,
        indicatorColor: accent.primaryDark.withValues(alpha: 0.14),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? accent.primaryDark : AppColors.lightTextMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? accent.primaryDark : AppColors.lightTextMuted,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.lightSurface,
        indicatorColor: accent.primaryDark.withValues(alpha: 0.14),
        selectedIconTheme: IconThemeData(color: accent.primaryDark),
        unselectedIconTheme: const IconThemeData(color: AppColors.lightTextMuted),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent.primaryDark,
          foregroundColor: Colors.white,
          textStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.lightText,
          side: const BorderSide(color: AppColors.lightBorder),
          textStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.lightSurfaceElevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.lightBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.lightBorder),
        ),
      ),
      dividerColor: AppColors.lightBorder,
    );
  }
}
