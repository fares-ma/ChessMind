import 'package:chessground/chessground.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Curated accent palettes selectable in Settings.
/// Default (`lotusMonochrome`) follows Q2 -> B: Pure Lotus Swiss/Apple
/// monochrome minimalism (zero gold clutter; high-contrast neutral ink).
enum AppAccentTheme {
  lotusMonochrome(
    'كلاسيكي',
    'Classic',
    Color(0xFFF3F4F6),
    Color(0xFF22C55E),
    Color(0xFF111214),
    Color(0xFF121316),
  ),
  appleObsidian(
    'أزرق',
    'Blue',
    Color(0xFF0A84FF),
    Color(0xFF30D158),
    Color(0xFF007AFF),
    Colors.white,
  ),
  lotusAtelier(
    'زمردي',
    'Emerald',
    Color(0xFF10B981),
    Color(0xFF38BDF8),
    Color(0xFF059669),
    Color(0xFF071A12),
  ),
  lotusViolet(
    'بنفسجي',
    'Violet',
    Color(0xFF7C6CF6),
    Color(0xFF30D158),
    Color(0xFF5B4BDB),
    Colors.white,
  ),
  imperialGold(
    'رمادي دافئ',
    'Warm Slate',
    Color(0xFFD4D4D8),
    Color(0xFF22C55E),
    Color(0xFF27272A),
    Color(0xFF121316),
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

  // Pure Lotus Swiss/Apple Dark Palette (soft obsidian charcoal — never harsh #000000)
  static const darkBg = Color(0xFF121316);
  static const darkSurface = Color(0xFF1C1E22);
  static const darkSurfaceElevated = Color(0xFF25282E);
  static const darkBorder = Color(0xFF2B2F37);
  static const darkText = Color(0xFFF3F4F6);
  static const darkTextMuted = Color(0xFF8E939E);

  // Pure Lotus Swiss/Apple Light Palette (clean neutral off-white + pure white cards)
  static const lightBg = Color(0xFFF5F5F7);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceElevated = Color(0xFFECEEF1);
  static const lightBorder = Color(0xFFE4E6EB);
  static const lightText = Color(0xFF111214);
  static const lightTextMuted = Color(0xFF6B7280);

  // Semantic Chess Signals (used strictly for move evaluation / check / streak meaning)
  static const iosBlue = Color(0xFF0A84FF);
  static const emerald = Color(0xFF22C55E);
  static const emeraldNeon = Color(0xFF30D158);
  static const emeraldDark = Color(0xFF16A34A);
  static const gold = Color(0xFFD4D4D8);
  static const amber = Color(0xFFF59E0B);
  static const sky = Color(0xFF38BDF8);
  static const coral = Color(0xFFEF4444);
  static const orange = Color(0xFFF97316);
  static const teal = Color(0xFF14B8A6);
  static const violet = Color(0xFF8B5CF6);
}

enum BoardThemeOption {
  walnut('خشب دافئ (Lotus)', 'Lotus Warm Wood', ChessboardColorScheme.brown),
  green('أخضر كلاسيكي', 'Classic Green', ChessboardColorScheme.green),
  brown('خشب الجوز', 'Walnut Texture', ChessboardColorScheme.wood2),
  blue('أزرق محيطي', 'Ocean Blue', ChessboardColorScheme.blue),
  olive('زيتوني', 'Olive', ChessboardColorScheme.olive),
  marble('رمادي رخامي', 'Slate Marble', ChessboardColorScheme.blueMarble);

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

  static TextTheme _buildTextTheme(
    TextTheme base,
    Color textColor,
    Color mutedColor,
  ) {
    return base
        .apply(
          fontFamily: 'Cairo',
          fontFamilyFallback: const ['Inter', 'sans-serif'],
          bodyColor: textColor,
          displayColor: textColor,
        )
        .copyWith(
          headlineSmall: base.headlineSmall?.copyWith(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: textColor,
          ),
          titleLarge: base.titleLarge?.copyWith(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            color: textColor,
          ),
          titleMedium: base.titleMedium?.copyWith(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
          titleSmall: base.titleSmall?.copyWith(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
          bodyLarge: base.bodyLarge?.copyWith(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.w500,
            fontFeatures: _tabularFeatures,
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
            fontWeight: FontWeight.w600,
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

  static ThemeData dark({
    AppAccentTheme accent = AppAccentTheme.lotusMonochrome,
  }) {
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
      textTheme: _buildTextTheme(
        base.textTheme,
        AppColors.darkText,
        AppColors.darkTextMuted,
      ),
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.darkBg,
      cardTheme: CardThemeData(
        color: AppColors.darkSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.darkBorder, width: 0.7),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.darkSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.darkBorder,
        thickness: 0.6,
        space: 0.6,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        linearTrackColor: AppColors.darkSurfaceElevated,
        circularTrackColor: AppColors.darkSurfaceElevated,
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
        height: 62,
        indicatorColor: AppColors.darkText.withValues(alpha: 0.10),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? AppColors.darkText : AppColors.darkTextMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? AppColors.darkText : AppColors.darkTextMuted,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.darkBg,
        indicatorColor: AppColors.darkSurfaceElevated,
        selectedIconTheme: const IconThemeData(
          color: AppColors.darkText,
          size: 22,
        ),
        unselectedIconTheme: const IconThemeData(
          color: AppColors.darkTextMuted,
          size: 21,
        ),
        selectedLabelTextStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: AppColors.darkText,
        ),
        unselectedLabelTextStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: AppColors.darkTextMuted,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent.primary,
          foregroundColor: accent.onPrimary,
          elevation: 0,
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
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
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.darkSurfaceElevated,
        selectedColor: AppColors.darkText.withValues(alpha: 0.16),
        side: const BorderSide(color: AppColors.darkBorder, width: 0.7),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        labelStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: AppColors.darkText,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.darkSurfaceElevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.darkBorder, width: 0.7),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.darkBorder, width: 0.7),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accent.primary, width: 1.2),
        ),
      ),
      dividerColor: AppColors.darkBorder,
    );
  }

  static ThemeData light({
    AppAccentTheme accent = AppAccentTheme.lotusMonochrome,
  }) {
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
      textTheme: _buildTextTheme(
        base.textTheme,
        AppColors.lightText,
        AppColors.lightTextMuted,
      ),
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.lightBg,
      cardTheme: CardThemeData(
        color: AppColors.lightSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.lightBorder, width: 0.75),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.lightSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.lightBorder,
        thickness: 0.6,
        space: 0.6,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        linearTrackColor: AppColors.lightSurfaceElevated,
        circularTrackColor: AppColors.lightSurfaceElevated,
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
        height: 62,
        indicatorColor: AppColors.lightText.withValues(alpha: 0.08),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? AppColors.lightText : AppColors.lightTextMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? AppColors.lightText : AppColors.lightTextMuted,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.lightBg,
        indicatorColor: AppColors.lightSurfaceElevated,
        selectedIconTheme: const IconThemeData(
          color: AppColors.lightText,
          size: 22,
        ),
        unselectedIconTheme: const IconThemeData(
          color: AppColors.lightTextMuted,
          size: 21,
        ),
        selectedLabelTextStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: AppColors.lightText,
        ),
        unselectedLabelTextStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: AppColors.lightTextMuted,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent.primaryDark,
          foregroundColor: Colors.white,
          elevation: 0,
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.lightText,
          side: const BorderSide(color: AppColors.lightBorder, width: 0.8),
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.lightSurfaceElevated,
        selectedColor: AppColors.lightText.withValues(alpha: 0.12),
        side: const BorderSide(color: AppColors.lightBorder, width: 0.7),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        labelStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: AppColors.lightText,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.lightSurfaceElevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.lightBorder, width: 0.7),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.lightBorder, width: 0.7),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accent.primaryDark, width: 1.2),
        ),
      ),
      dividerColor: AppColors.lightBorder,
    );
  }
}
