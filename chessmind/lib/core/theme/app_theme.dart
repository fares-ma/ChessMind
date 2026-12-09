import 'package:chessground/chessground.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// The 4 primary Lotus training pillars, each with its own signature color.
enum LotusSection { foundations, openings, puzzles, endgames }

/// Curated accent palettes selectable in Settings.
/// Default (`appleObsidian`) delivers the crisp Blue signature accent while
/// preserving full user customizability (`lotusOrange`, `lotusMonochrome`, Emerald, Violet, Crimson, Warm Slate).
enum AppAccentTheme {
  lotusOrange(
    'لوتس برتقالي',
    'Lotus Orange',
    Color(0xFFFF6A00),
    Color(0xFF4BBA3A),
    Color(0xFFFF5500),
    Colors.white,
  ),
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
    Colors.white,
  ),
  lotusViolet(
    'بنفسجي',
    'Violet',
    Color(0xFF7C6CF6),
    Color(0xFF30D158),
    Color(0xFF6D28D9),
    Colors.white,
  ),
  lotusCrimson(
    'قرمزي',
    'Crimson',
    Color(0xFFE11D48),
    Color(0xFF30D158),
    Color(0xFFC8143C),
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

  bool get isUnifiedNeutral =>
      this == AppAccentTheme.lotusMonochrome ||
      this == AppAccentTheme.imperialGold;

  LinearGradient activeGradient({required bool isDark}) {
    if (this == AppAccentTheme.lotusOrange) {
      return const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppColors.lotusOrangeLight, AppColors.lotusOrangeDeep],
      );
    }
    final top = isDark ? primary : primaryDark;
    final bottom = Color.lerp(top, Colors.black, 0.18) ?? top;
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [top, bottom],
    );
  }

  Color sectionColor(LotusSection section, {required bool isDark}) {
    if (isUnifiedNeutral) {
      return isDark ? const Color(0xFF38414F) : const Color(0xFF232830);
    }
    return switch (section) {
      LotusSection.foundations => AppColors.sectionFoundations,
      LotusSection.openings => AppColors.sectionOpenings,
      LotusSection.puzzles => AppColors.sectionPuzzles,
      LotusSection.endgames => AppColors.sectionEndgames,
    };
  }

  Color sectionColorDeep(LotusSection section, {required bool isDark}) {
    if (isUnifiedNeutral) {
      return isDark ? const Color(0xFF2B3340) : const Color(0xFF161A20);
    }
    return switch (section) {
      LotusSection.foundations => AppColors.sectionFoundationsDeep,
      LotusSection.openings => AppColors.sectionOpeningsDeep,
      LotusSection.puzzles => AppColors.sectionPuzzlesDeep,
      LotusSection.endgames => AppColors.sectionEndgamesDeep,
    };
  }
}

class AppColors {
  AppColors._();

  // Refined Dark Palette (deep obsidian slate matching warm Lotus identity)
  static const darkBg = Color(0xFF101419);
  static const darkSurface = Color(0xFF192028);
  static const darkSurfaceElevated = Color(0xFF232C37);
  static const darkBorder = Color(0xFF2D3846);
  static const darkText = Color(0xFFF6F4F1);
  static const darkTextMuted = Color(0xFF94A0B0);

  // Warm Lotus Light Palette (#F6F4F1 cream canvas + #0A1219 deep ink)
  static const lightBg = Color(0xFFF6F4F1);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceElevated = Color(0xFFECE9E4);
  static const lightBorder = Color(0xFFE5E1DA);
  static const lightText = Color(0xFF0A1219);
  static const lightTextMuted = Color(0xFF6B7280);

  // Lotus Brand & Section Tokens
  static const lotusOrange = Color(0xFFFF6A00);
  static const lotusOrangeLight = Color(0xFFFF8500);
  static const lotusOrangeDeep = Color(0xFFFF4E00);
  static const lotusExplanationBarLight = Color(0xFFE8E7EC);
  static const lotusExplanationBarDark = Color(0xFF1E2630);

  static const sectionFoundations = Color(0xFF8B5CF6);
  static const sectionFoundationsDeep = Color(0xFF6D28D9);
  static const sectionOpenings = Color(0xFFC8143C);
  static const sectionOpeningsDeep = Color(0xFF9F0E2E);
  static const sectionPuzzles = Color(0xFF3B6EF5);
  static const sectionPuzzlesDeep = Color(0xFF2451CC);
  static const sectionEndgames = Color(0xFF16A34A);
  static const sectionEndgamesDeep = Color(0xFF0F7A36);

  // Semantic Chess Signals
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

/// 7 selectable launcher & in-app ChessMind icon colors.
enum AppIconOption {
  classic(
    'كلاسيكي',
    'Classic',
    Color(0xFF16181C),
    Color(0xFF0A1219),
    '.MainActivityAliasClassic',
  ),
  lotus(
    'لوتس',
    'Lotus',
    Color(0xFFFF8500),
    Color(0xFFFF4E00),
    '.MainActivityAliasLotus',
  ),
  blue(
    'أزرق',
    'Blue',
    Color(0xFF0A84FF),
    Color(0xFF1D4ED8),
    '.MainActivityAliasBlue',
  ),
  emerald(
    'زمردي',
    'Emerald',
    Color(0xFF10B981),
    Color(0xFF047857),
    '.MainActivityAliasEmerald',
  ),
  violet(
    'بنفسجي',
    'Violet',
    Color(0xFF8B5CF6),
    Color(0xFF6D28D9),
    '.MainActivityAliasViolet',
  ),
  gold(
    'ذهبي',
    'Gold',
    Color(0xFFF59E0B),
    Color(0xFFB45309),
    '.MainActivityAliasGold',
  ),
  crimson(
    'قرمزي',
    'Crimson',
    Color(0xFFE11D48),
    Color(0xFF9F1239),
    '.MainActivityAliasCrimson',
  );

  const AppIconOption(
    this.labelAr,
    this.labelEn,
    this.primary,
    this.secondary,
    this.androidAlias,
  );

  final String labelAr;
  final String labelEn;
  final Color primary;
  final Color secondary;
  final String androidAlias;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

class AppTheme {
  AppTheme._();

  static const _tabularFeatures = [FontFeature.tabularFigures()];

  static TextTheme _buildTextTheme(
    TextTheme base,
    Color textColor,
    Color mutedColor, {
    required String fontFamily,
    required List<String> fontFamilyFallback,
  }) {
    return base
        .apply(
          fontFamily: fontFamily,
          fontFamilyFallback: fontFamilyFallback,
          bodyColor: textColor,
          displayColor: textColor,
        )
        .copyWith(
          headlineSmall: base.headlineSmall?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: textColor,
          ),
          titleLarge: base.titleLarge?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            color: textColor,
          ),
          titleMedium: base.titleMedium?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
          titleSmall: base.titleSmall?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
          bodyLarge: base.bodyLarge?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w500,
            fontFeatures: _tabularFeatures,
            color: textColor,
          ),
          bodyMedium: base.bodyMedium?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w400,
            fontFeatures: _tabularFeatures,
            color: textColor,
          ),
          bodySmall: base.bodySmall?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w400,
            fontFeatures: _tabularFeatures,
            color: mutedColor,
          ),
          labelLarge: base.labelLarge?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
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
    AppAccentTheme accent = AppAccentTheme.appleObsidian,
    bool isArabic = false,
  }) {
    final primaryFont = isArabic ? 'Cairo' : 'Inter';
    final fallbackFonts =
        isArabic ? const ['Inter', 'sans-serif'] : const ['Cairo', 'sans-serif'];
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
      fontFamily: primaryFont,
      fontFamilyFallback: fallbackFonts,
      pageTransitionsTheme: _iosPageTransitions,
      textTheme: _buildTextTheme(
        base.textTheme,
        AppColors.darkText,
        AppColors.darkTextMuted,
        fontFamily: primaryFont,
        fontFamilyFallback: fallbackFonts,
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
        indicatorColor: accent.primary.withValues(alpha: 0.14),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: primaryFont,
            fontFamilyFallback: fallbackFonts,
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? accent.primary : AppColors.darkTextMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? accent.primary : AppColors.darkTextMuted,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.darkBg,
        indicatorColor: accent.primary.withValues(alpha: 0.14),
        selectedIconTheme: IconThemeData(
          color: accent.primary,
          size: 22,
        ),
        unselectedIconTheme: const IconThemeData(
          color: AppColors.darkTextMuted,
          size: 21,
        ),
        selectedLabelTextStyle: TextStyle(
          fontFamily: primaryFont,
          fontFamilyFallback: fallbackFonts,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: accent.primary,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: primaryFont,
          fontFamilyFallback: fallbackFonts,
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
          textStyle: TextStyle(
            fontFamily: primaryFont,
            fontFamilyFallback: fallbackFonts,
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
          textStyle: TextStyle(
            fontFamily: primaryFont,
            fontFamilyFallback: fallbackFonts,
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
        selectedColor: accent.primary.withValues(alpha: 0.22),
        checkmarkColor: Colors.white,
        side: const BorderSide(color: AppColors.darkBorder, width: 0.7),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        labelStyle: TextStyle(
          fontFamily: primaryFont,
          fontFamilyFallback: fallbackFonts,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: AppColors.darkText,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: AppColors.darkSurfaceElevated,
          foregroundColor: AppColors.darkTextMuted,
          selectedBackgroundColor: accent.primary.withValues(alpha: 0.22),
          selectedForegroundColor: Colors.white,
          side: const BorderSide(color: AppColors.darkBorder, width: 0.7),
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
    AppAccentTheme accent = AppAccentTheme.appleObsidian,
    bool isArabic = false,
  }) {
    final primaryFont = isArabic ? 'Cairo' : 'Inter';
    final fallbackFonts =
        isArabic ? const ['Inter', 'sans-serif'] : const ['Cairo', 'sans-serif'];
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
      fontFamily: primaryFont,
      fontFamilyFallback: fallbackFonts,
      pageTransitionsTheme: _iosPageTransitions,
      textTheme: _buildTextTheme(
        base.textTheme,
        AppColors.lightText,
        AppColors.lightTextMuted,
        fontFamily: primaryFont,
        fontFamilyFallback: fallbackFonts,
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
        indicatorColor: accent.primaryDark.withValues(alpha: 0.12),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: primaryFont,
            fontFamilyFallback: fallbackFonts,
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? accent.primaryDark : AppColors.lightTextMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? accent.primaryDark : AppColors.lightTextMuted,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.lightBg,
        indicatorColor: accent.primaryDark.withValues(alpha: 0.12),
        selectedIconTheme: IconThemeData(
          color: accent.primaryDark,
          size: 22,
        ),
        unselectedIconTheme: const IconThemeData(
          color: AppColors.lightTextMuted,
          size: 21,
        ),
        selectedLabelTextStyle: TextStyle(
          fontFamily: primaryFont,
          fontFamilyFallback: fallbackFonts,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: accent.primaryDark,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: primaryFont,
          fontFamilyFallback: fallbackFonts,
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
          textStyle: TextStyle(
            fontFamily: primaryFont,
            fontFamilyFallback: fallbackFonts,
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
          textStyle: TextStyle(
            fontFamily: primaryFont,
            fontFamilyFallback: fallbackFonts,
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
        selectedColor: accent.primaryDark.withValues(alpha: 0.16),
        checkmarkColor: accent.primaryDark,
        side: const BorderSide(color: AppColors.lightBorder, width: 0.7),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        labelStyle: TextStyle(
          fontFamily: primaryFont,
          fontFamilyFallback: fallbackFonts,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: AppColors.lightText,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: AppColors.lightSurfaceElevated,
          foregroundColor: AppColors.lightTextMuted,
          selectedBackgroundColor: accent.primaryDark.withValues(alpha: 0.16),
          selectedForegroundColor: accent.primaryDark,
          side: const BorderSide(color: AppColors.lightBorder, width: 0.7),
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
