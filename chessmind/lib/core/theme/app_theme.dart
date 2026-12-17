import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart' show PieceKind, Side;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// The 4 primary Lotus training pillars, each with its own signature color.
enum LotusSection { foundations, openings, puzzles, endgames }

/// Curated accent palettes selectable in Settings.
/// Default (`appleObsidian`) delivers the crisp Blue signature accent while
/// preserving full user customizability (`lotusOrange`, `lotusMonochrome`, Emerald, Violet, Crimson, Warm Slate).
enum AppAccentTheme {
  lotusOrange(
    'برتقالي دافئ',
    'Warm Orange',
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
    'زمردي ملكي',
    'Royal Emerald',
    Color(0xFF10B981),
    Color(0xFF38BDF8),
    Color(0xFF0F8A65),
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
  ),
  graphite(
    'جرافيت (أسود ورمادي)',
    'Graphite',
    Color(0xFFEDEDED),
    Color(0xFF7DBE8A),
    Color(0xFF1C1C1E),
    Color(0xFF0B0B0C),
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

  /// Curated 3 signature themes exposed in Settings (preserving all enum
  /// indices and legacy wire names for existing sync compatibility).
  static const List<AppAccentTheme> curated = [
    AppAccentTheme.lotusAtelier,
    AppAccentTheme.graphite,
    AppAccentTheme.lotusOrange,
  ];

  bool get isUnifiedNeutral =>
      this == AppAccentTheme.lotusMonochrome ||
      this == AppAccentTheme.imperialGold ||
      this == AppAccentTheme.graphite;

  LinearGradient activeGradient({required bool isDark}) {
    if (this == AppAccentTheme.lotusOrange) {
      return const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppColors.lotusOrangeLight, AppColors.lotusOrangeDeep],
      );
    }
    if (this == AppAccentTheme.graphite) {
      // Premium monochrome: flat fills, no colour gradients.
      final c = isDark ? primary : primaryDark;
      return LinearGradient(colors: [c, c]);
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
    if (this == AppAccentTheme.lotusAtelier) {
      return isDark ? const Color(0xFF10B981) : const Color(0xFF0F8A65);
    }
    if (this == AppAccentTheme.lotusOrange) return AppColors.lotusOrangeLight;
    if (this == AppAccentTheme.graphite) {
      return isDark ? const Color(0xFF2C2C2F) : const Color(0xFF26262A);
    }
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
    if (this == AppAccentTheme.lotusAtelier) return const Color(0xFF0B6E50);
    if (this == AppAccentTheme.lotusOrange) return AppColors.lotusOrangeDeep;
    if (this == AppAccentTheme.graphite) {
      return isDark ? const Color(0xFF1F1F22) : const Color(0xFF161618);
    }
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

  // Refined Dark Palette (Royal Slate #0D1117 + elevated GitHub-slate panels)
  static const darkBg = Color(0xFF0D1117);
  static const darkSurface = Color(0xFF161B22);
  static const darkSurfaceElevated = Color(0xFF1F2630);
  static const darkBorder = Color(0xFF2B3440);
  static const darkText = Color(0xFFF3F4F6);
  static const darkTextMuted = Color(0xFF8B949E);

  // Warm Ivory Light Palette (#F7F6F3 warm paper canvas + #0E141B deep ink)
  static const lightBg = Color(0xFFF7F6F3);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceElevated = Color(0xFFEEEDE8);
  static const lightBorder = Color(0xFFE3E0D8);
  static const lightText = Color(0xFF0E141B);
  static const lightTextMuted = Color(0xFF5B6472);

  // Brand & Section Tokens (Royal Slate & Emerald identity)
  static const lotusOrange = Color(0xFFFF6A00);
  static const lotusOrangeLight = Color(0xFFFF8500);
  static const lotusOrangeDeep = Color(0xFFFF4E00);
  static const lotusExplanationBarLight = Color(0xFFEAEDF2);
  static const lotusExplanationBarDark = Color(0xFF161D26);

  static const sectionFoundations = Color(0xFF0F8A65);
  static const sectionFoundationsDeep = Color(0xFF0B6E50);
  static const sectionOpenings = Color(0xFF0F8A65);
  static const sectionOpeningsDeep = Color(0xFF0B6E50);
  static const sectionPuzzles = Color(0xFF0F8A65);
  static const sectionPuzzlesDeep = Color(0xFF0B6E50);
  static const sectionEndgames = Color(0xFF0F8A65);
  static const sectionEndgamesDeep = Color(0xFF0B6E50);

  // Semantic Chess Signals
  static const iosBlue = Color(0xFF0A84FF);
  static const emerald = Color(0xFF0F8A65);
  static const emeraldNeon = Color(0xFF10B981);
  static const emeraldDark = Color(0xFF0B6E50);
  static const gold = Color(0xFFD4D4D8);
  static const amber = Color(0xFFF59E0B);
  static const sky = Color(0xFF38BDF8);
  static const coral = Color(0xFFEF4444);
  static const orange = Color(0xFFF97316);
  static const teal = Color(0xFF14B8A6);
  static const violet = Color(0xFF8B5CF6);

  /// WCAG relative-luminance contrast ratio between two opaque colours.
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  /// Returns [bg] darkened (for light [fg]) or lightened (for dark [fg]) just
  /// enough to reach [minRatio] against [fg] — keeps the accent hue while
  /// making filled buttons / selected labels pass WCAG AA (4.5:1).
  static Color ensureContrast(Color bg, Color fg, {double minRatio = 4.5}) {
    if (contrast(bg, fg) >= minRatio) return bg;
    final towards = fg.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    var c = bg;
    for (var i = 1; i <= 25 && contrast(c, fg) < minRatio; i++) {
      c = Color.lerp(bg, towards, i * 0.04)!;
    }
    return c;
  }

  /// Ensures an accent foreground [fg] is readable on [surface] (WCAG AA 4.5:1).
  static Color ensureForegroundContrast(
    Color fg,
    Color surface, {
    double minRatio = 4.5,
  }) {
    if (contrast(fg, surface) >= minRatio) return fg;
    final towards = surface.computeLuminance() > 0.5
        ? const Color(0xFF0A1219)
        : Colors.white;
    var c = fg;
    for (var i = 1; i <= 25 && contrast(c, surface) < minRatio; i++) {
      c = Color.lerp(fg, towards, i * 0.04)!;
    }
    return c;
  }
}

/// Extra board palettes matching the Lotus Chess 4.0.6 `BoardPalette` names
/// (`lotus`, `coral`, `purple`) that chessground does not ship as-is.
/// Exact Lotus hex values live in compiled AOT code; these are calibrated
/// look-alikes (see assets/pieces/README.md for provenance notes).
class CmBoardSchemes {
  CmBoardSchemes._();

  static const _lotusLight = Color(0xFFEDE8E0);
  static const _lotusDark = Color(0xFFB9AE9F);
  static const _coralLight = Color(0xFFF6E3DA);
  static const _coralDark = Color(0xFFDB8B73);

  /// Calm sand/stone board — the default "Lotus" look (cream + warm grey).
  static const lotus = ChessboardColorScheme(
    lightSquare: _lotusLight,
    darkSquare: _lotusDark,
    background: SolidColorChessboardBackground(
      lightSquare: _lotusLight,
      darkSquare: _lotusDark,
    ),
    whiteCoordBackground: SolidColorChessboardBackground(
      lightSquare: _lotusLight,
      darkSquare: _lotusDark,
      coordinates: true,
    ),
    blackCoordBackground: SolidColorChessboardBackground(
      lightSquare: _lotusLight,
      darkSquare: _lotusDark,
      coordinates: true,
      orientation: Side.black,
    ),
    lastMove: HighlightDetails(solidColor: Color(0x66FFB020)),
    selected: HighlightDetails(solidColor: Color(0x55FF8500)),
    validMoves: Color(0x400A1219),
    validPremoves: Color(0x40203085),
  );

  /// Soft coral board (warm pink-orange dark squares).
  static const coral = ChessboardColorScheme(
    lightSquare: _coralLight,
    darkSquare: _coralDark,
    background: SolidColorChessboardBackground(
      lightSquare: _coralLight,
      darkSquare: _coralDark,
    ),
    whiteCoordBackground: SolidColorChessboardBackground(
      lightSquare: _coralLight,
      darkSquare: _coralDark,
      coordinates: true,
    ),
    blackCoordBackground: SolidColorChessboardBackground(
      lightSquare: _coralLight,
      darkSquare: _coralDark,
      coordinates: true,
      orientation: Side.black,
    ),
    lastMove: HighlightDetails(solidColor: Color(0x70FFD54A)),
    selected: HighlightDetails(solidColor: Color(0x60A23B1E)),
    validMoves: Color(0x405A1A0A),
    validPremoves: Color(0x40203085),
  );
}

enum BoardThemeOption {
  walnut('خشب دافئ', 'Warm Wood', ChessboardColorScheme.brown, 'walnut_ivory'),
  green('أخضر كلاسيكي', 'Classic Green', ChessboardColorScheme.green, 'classic_green'),
  brown('خشب الجوز', 'Walnut Texture', ChessboardColorScheme.wood2, 'classic_wood'),
  blue('أزرق محيطي', 'Ocean Blue', ChessboardColorScheme.blue, 'ocean_blue'),
  olive('زيتوني', 'Olive', ChessboardColorScheme.olive, 'olive'),
  marble('رمادي رخامي', 'Slate Marble', ChessboardColorScheme.blueMarble, 'marble'),
  // App board palettes (appended: persisted by index, never reorder).
  lotus('رملي هادئ', 'Warm Sand', CmBoardSchemes.lotus, 'lotus_sand'),
  coral('مرجاني', 'Coral', CmBoardSchemes.coral, 'coral'),
  purple('بنفسجي', 'Purple', ChessboardColorScheme.purple, 'purple'),
  maple('خشب القيقب', 'Maple Wood', ChessboardColorScheme.maple, 'maple');

  const BoardThemeOption(this.labelAr, this.labelEn, this.scheme, this.wireName);

  final String labelAr;
  final String labelEn;
  final ChessboardColorScheme scheme;

  /// Stable settings-sync identifier (`board_theme` in the server payload).
  final String wireName;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;

  /// Curated 3 signature themes exposed in Settings (preserving all enum
  /// indices and legacy wire names for existing sync compatibility).
  static const List<AppAccentTheme> curated = [
    AppAccentTheme.lotusAtelier,
    AppAccentTheme.graphite,
    AppAccentTheme.lotusOrange,
  ];

  /// Parses a synced `board_theme` value (wire name, enum name or legacy alias).
  static BoardThemeOption? fromWire(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase();
    if (norm.isEmpty) return null;
    for (final opt in values) {
      if (opt.wireName == norm || opt.name.toLowerCase() == norm) return opt;
    }
    return switch (norm) {
      'wood2' => BoardThemeOption.walnut,
      'lotus' => BoardThemeOption.lotus,
      _ => null,
    };
  }
}

/// Where a piece set's images come from: one of chessground's bundled sets or
/// a set rasterized from Lotus Chess 4.0.6 into `assets/pieces/<dir>/`.
///
/// Exposes the same `assets` getter as chessground's [PieceSet], so existing
/// call sites (`option.pieceSet.assets`) keep working unchanged.
@immutable
class PieceSetSource {
  const PieceSetSource(this.assets, {this.builtin});

  /// Images keyed by piece kind, ready for `ChessboardSettings.pieceAssets`.
  final PieceAssets assets;

  /// The chessground set when this is a bundled set; `null` for app assets.
  final PieceSet? builtin;

  bool get isAppAsset => builtin == null;
}

/// Piece images imported from Lotus Chess 4.0.6 (`assets/pieces/<set>/xX.webp`).
class CmPieceAssets {
  CmPieceAssets._();

  static const wood3d = <PieceKind, AssetImage>{
    PieceKind.whiteKing: AssetImage('assets/pieces/wood3d/wK.webp'),
    PieceKind.whiteQueen: AssetImage('assets/pieces/wood3d/wQ.webp'),
    PieceKind.whiteRook: AssetImage('assets/pieces/wood3d/wR.webp'),
    PieceKind.whiteBishop: AssetImage('assets/pieces/wood3d/wB.webp'),
    PieceKind.whiteKnight: AssetImage('assets/pieces/wood3d/wN.webp'),
    PieceKind.whitePawn: AssetImage('assets/pieces/wood3d/wP.webp'),
    PieceKind.blackKing: AssetImage('assets/pieces/wood3d/bK.webp'),
    PieceKind.blackQueen: AssetImage('assets/pieces/wood3d/bQ.webp'),
    PieceKind.blackRook: AssetImage('assets/pieces/wood3d/bR.webp'),
    PieceKind.blackBishop: AssetImage('assets/pieces/wood3d/bB.webp'),
    PieceKind.blackKnight: AssetImage('assets/pieces/wood3d/bN.webp'),
    PieceKind.blackPawn: AssetImage('assets/pieces/wood3d/bP.webp'),
  };

  static const bubblegum = <PieceKind, AssetImage>{
    PieceKind.whiteKing: AssetImage('assets/pieces/bubblegum/wK.webp'),
    PieceKind.whiteQueen: AssetImage('assets/pieces/bubblegum/wQ.webp'),
    PieceKind.whiteRook: AssetImage('assets/pieces/bubblegum/wR.webp'),
    PieceKind.whiteBishop: AssetImage('assets/pieces/bubblegum/wB.webp'),
    PieceKind.whiteKnight: AssetImage('assets/pieces/bubblegum/wN.webp'),
    PieceKind.whitePawn: AssetImage('assets/pieces/bubblegum/wP.webp'),
    PieceKind.blackKing: AssetImage('assets/pieces/bubblegum/bK.webp'),
    PieceKind.blackQueen: AssetImage('assets/pieces/bubblegum/bQ.webp'),
    PieceKind.blackRook: AssetImage('assets/pieces/bubblegum/bR.webp'),
    PieceKind.blackBishop: AssetImage('assets/pieces/bubblegum/bB.webp'),
    PieceKind.blackKnight: AssetImage('assets/pieces/bubblegum/bN.webp'),
    PieceKind.blackPawn: AssetImage('assets/pieces/bubblegum/bP.webp'),
  };
}

enum PieceSetOption {
  chessnut(
    'شيسنوت',
    'Chessnut',
    PieceSetSource(PieceSet.chessnutAssets, builtin: PieceSet.chessnut),
  ),
  cburnett(
    'كلاسيكي (CBurnett)',
    'CBurnett',
    PieceSetSource(PieceSet.cburnettAssets, builtin: PieceSet.cburnett),
  ),
  staunty(
    'ستاونتي (Staunty)',
    'Staunty',
    PieceSetSource(PieceSet.stauntyAssets, builtin: PieceSet.staunty),
  ),
  merida(
    'ميريدا (Merida)',
    'Merida',
    PieceSetSource(PieceSet.meridaAssets, builtin: PieceSet.merida),
  ),
  california(
    'كاليفورنيا',
    'California',
    PieceSetSource(PieceSet.californiaAssets, builtin: PieceSet.california),
  ),
  maestro(
    'مايسترو (Maestro)',
    'Maestro',
    PieceSetSource(PieceSet.maestroAssets, builtin: PieceSet.maestro),
  ),
  // Lotus Chess 4.0.6 sets (appended: persisted by index, never reorder).
  wood3d(
    'خشب ثلاثي الأبعاد',
    'Wood 3D',
    PieceSetSource(CmPieceAssets.wood3d),
  ),
  rhosgfx(
    'رسومي (RhosGFX)',
    'RhosGFX',
    PieceSetSource(PieceSet.rhosgfxAssets, builtin: PieceSet.rhosgfx),
  ),
  bubblegum(
    'وردي (Bubblegum)',
    'Bubblegum',
    PieceSetSource(CmPieceAssets.bubblegum),
  );

  const PieceSetOption(this.labelAr, this.labelEn, this.pieceSet);

  final String labelAr;
  final String labelEn;

  /// Image source; `pieceSet.assets` feeds chessground's `pieceAssets`.
  final PieceSetSource pieceSet;

  /// Shortcut for `pieceSet.assets`.
  PieceAssets get assets => pieceSet.assets;

  String label(bool isArabic) => isArabic ? labelAr : labelEn;

  /// Curated 3 signature themes exposed in Settings (preserving all enum
  /// indices and legacy wire names for existing sync compatibility).
  static const List<AppAccentTheme> curated = [
    AppAccentTheme.lotusAtelier,
    AppAccentTheme.graphite,
    AppAccentTheme.lotusOrange,
  ];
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
    'برتقالي كلاسيكي',
    'Warm Classic',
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

  /// Curated 3 signature themes exposed in Settings (preserving all enum
  /// indices and legacy wire names for existing sync compatibility).
  static const List<AppAccentTheme> curated = [
    AppAccentTheme.lotusAtelier,
    AppAccentTheme.graphite,
    AppAccentTheme.lotusOrange,
  ];
}

class AppTheme {
  AppTheme._();

  static const _tabularFeatures = [FontFeature.tabularFigures()];

  static List<FontVariation>? _interWeight(String fontFamily, double weight) =>
      fontFamily == 'Inter' ? [FontVariation.weight(weight)] : null;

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
            fontVariations: _interWeight(fontFamily, 700),
            letterSpacing: -0.3,
            color: textColor,
          ),
          titleLarge: base.titleLarge?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w700,
            fontVariations: _interWeight(fontFamily, 700),
            letterSpacing: -0.2,
            color: textColor,
          ),
          titleMedium: base.titleMedium?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w600,
            fontVariations: _interWeight(fontFamily, 600),
            color: textColor,
          ),
          titleSmall: base.titleSmall?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w600,
            fontVariations: _interWeight(fontFamily, 600),
            color: textColor,
          ),
          bodyLarge: base.bodyLarge?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w500,
            fontVariations: _interWeight(fontFamily, 500),
            fontFeatures: _tabularFeatures,
            color: textColor,
          ),
          bodyMedium: base.bodyMedium?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w400,
            fontVariations: _interWeight(fontFamily, 400),
            fontFeatures: _tabularFeatures,
            color: textColor,
          ),
          bodySmall: base.bodySmall?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w400,
            fontVariations: _interWeight(fontFamily, 400),
            fontFeatures: _tabularFeatures,
            color: mutedColor,
          ),
          labelLarge: base.labelLarge?.copyWith(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontWeight: FontWeight.w600,
            fontVariations: _interWeight(fontFamily, 600),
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
    AppAccentTheme accent = AppAccentTheme.lotusAtelier,
    bool isArabic = false,
  }) {
    final primaryFont = isArabic ? 'Cairo' : 'Inter';
    final fallbackFonts =
        isArabic ? const ['Inter', 'sans-serif'] : const ['Cairo', 'sans-serif'];
    final railSelectedColor = AppColors.ensureForegroundContrast(
      accent.primary,
      AppColors.darkBg,
    );
    final scheme = ColorScheme.dark(
      primary: AppColors.ensureForegroundContrast(
        accent.primary,
        AppColors.darkSurface,
        minRatio: 4.5,
      ),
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
          color: railSelectedColor,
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
          fontVariations: _interWeight(primaryFont, 700),
          color: railSelectedColor,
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
          // #0A84FF + white was 3.65:1; nudge until AA (4.5:1).
          backgroundColor: AppColors.ensureContrast(
            accent.primary,
            accent.onPrimary,
          ),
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
      // Off-state switches were near-invisible (outline == border colour on
      // the card surface). Give the thumb and track outline real contrast.
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected) ||
              states.contains(WidgetState.disabled)) {
            return null;
          }
          return AppColors.darkTextMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected) ||
              states.contains(WidgetState.disabled)) {
            return null;
          }
          return AppColors.darkSurfaceElevated;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected) ||
              states.contains(WidgetState.disabled)) {
            return null;
          }
          return AppColors.darkTextMuted.withValues(alpha: 0.7);
        }),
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
    final lightPrimary = AppColors.ensureForegroundContrast(
      accent.primaryDark,
      AppColors.lightSurface,
      minRatio: 4.5,
    );
    final scheme = ColorScheme.light(
      primary: lightPrimary,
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
            color: selected
                ? AppColors.ensureContrast(accent.primaryDark, Colors.white)
                : AppColors.lightTextMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected
                ? AppColors.ensureContrast(accent.primaryDark, Colors.white)
                : AppColors.lightTextMuted,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.lightBg,
        indicatorColor: lightPrimary.withValues(alpha: 0.14),
        selectedIconTheme: IconThemeData(
          color: lightPrimary,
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
          fontVariations: _interWeight(primaryFont, 700),
          color: lightPrimary,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: primaryFont,
          fontFamilyFallback: fallbackFonts,
          fontSize: 11,
          fontWeight: FontWeight.w500,
          fontVariations: _interWeight(primaryFont, 500),
          color: AppColors.lightTextMuted,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          // #007AFF + white was 4.02:1; nudge until AA (4.5:1).
          backgroundColor: AppColors.ensureContrast(
            accent.primaryDark,
            Colors.white,
          ),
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
      // Off-state switches were near-invisible (outline == border colour on
      // the card surface). Give the thumb and track outline real contrast.
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected) ||
              states.contains(WidgetState.disabled)) {
            return null;
          }
          return AppColors.lightTextMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected) ||
              states.contains(WidgetState.disabled)) {
            return null;
          }
          return AppColors.lightSurfaceElevated;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected) ||
              states.contains(WidgetState.disabled)) {
            return null;
          }
          return AppColors.lightTextMuted.withValues(alpha: 0.7);
        }),
      ),
      dividerColor: AppColors.lightBorder,
    );
  }
}
