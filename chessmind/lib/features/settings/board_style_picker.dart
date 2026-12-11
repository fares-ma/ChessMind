import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Live preview + visual pickers for board colours and piece sets (Lotus
/// `board_style_view.dart` parity): a small static board showing the current
/// combination, colour swatches and per-set piece thumbnails.
class BoardStylePicker extends StatelessWidget {
  const BoardStylePicker({
    super.key,
    required this.isArabic,
    required this.boardTheme,
    required this.pieceSet,
    required this.onBoardTheme,
    required this.onPieceSet,
  });

  final bool isArabic;
  final BoardThemeOption boardTheme;
  final PieceSetOption pieceSet;
  final ValueChanged<BoardThemeOption> onBoardTheme;
  final ValueChanged<PieceSetOption> onPieceSet;

  /// Italian game after 3.Bc4 — every piece type visible, a real last move.
  static const previewFen =
      'r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3';
  static final previewLastMove = NormalMove(from: Square.f1, to: Square.c4);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.color;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Center(
          child: LayoutBuilder(
            builder: (context, c) {
              final size = (c.maxWidth.isFinite ? c.maxWidth : 260.0)
                  .clamp(160.0, 260.0);
              return Semantics(
                label: isArabic
                    ? 'معاينة الرقعة: ${boardTheme.label(true)}، ${pieceSet.label(true)}'
                    : 'Board preview: ${boardTheme.label(false)}, ${pieceSet.label(false)}',
                image: true,
                child: ExcludeSemantics(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: StaticChessboard(
                        key: ValueKey('${boardTheme.name}/${pieceSet.name}'),
                        size: size,
                        orientation: Side.white,
                        fen: previewFen,
                        lastMove: previewLastMove,
                        settings: StaticChessboardSettings(
                          colorScheme: boardTheme.scheme,
                          pieceAssets: pieceSet.assets,
                          enableCoordinates: true,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x22000000),
                              blurRadius: 14,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${boardTheme.label(isArabic)} • ${pieceSet.label(isArabic)}',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: muted,
          ),
        ),
        const SizedBox(height: 16),
        _Header(isArabic ? 'ألوان الرقعة' : 'Board colors'),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final opt in BoardThemeOption.values)
              _BoardSwatchTile(
                option: opt,
                isArabic: isArabic,
                selected: opt == boardTheme,
                onTap: () => onBoardTheme(opt),
              ),
          ],
        ),
        const SizedBox(height: 18),
        _Header(isArabic ? 'القطع' : 'Pieces'),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final opt in PieceSetOption.values)
              _PieceSetTile(
                option: opt,
                board: boardTheme,
                isArabic: isArabic,
                selected: opt == pieceSet,
                onTap: () => onPieceSet(opt),
              ),
          ],
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, bottom: 10),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
      ),
    );
  }
}

/// Shared selectable tile: ≥ 76×76 tap target, accent ring when selected.
class _SelectableTile extends StatelessWidget {
  const _SelectableTile({
    required this.selected,
    required this.onTap,
    required this.label,
    required this.semanticsLabel,
    required this.child,
  });

  final bool selected;
  final VoidCallback onTap;
  final String label;
  final String semanticsLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      excludeSemantics: true,
      child: SizedBox(
        width: 84,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: selected ? accent : border,
                        width: selected ? 2.2 : 1,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: SizedBox(width: 64, height: 64, child: child),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? accent : null,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BoardSwatchTile extends StatelessWidget {
  const _BoardSwatchTile({
    required this.option,
    required this.isArabic,
    required this.selected,
    required this.onTap,
  });

  final BoardThemeOption option;
  final bool isArabic;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = option.label(isArabic);
    return _SelectableTile(
      selected: selected,
      onTap: onTap,
      label: label,
      semanticsLabel: label,
      // 4×4 squares of the real board background (textures included).
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          maxWidth: 128,
          maxHeight: 128,
          child: SizedBox(
            width: 128,
            height: 128,
            child: option.scheme.background,
          ),
        ),
      ),
    );
  }
}

class _PieceSetTile extends StatelessWidget {
  const _PieceSetTile({
    required this.option,
    required this.board,
    required this.isArabic,
    required this.selected,
    required this.onTap,
  });

  final PieceSetOption option;
  final BoardThemeOption board;
  final bool isArabic;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = option.label(isArabic);
    final assets = option.assets;
    Widget piece(PieceKind kind) => Image(
          image: assets[kind]!,
          width: 32,
          height: 32,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => const SizedBox(width: 32, height: 32),
        );
    return _SelectableTile(
      selected: selected,
      onTap: onTap,
      label: label,
      semanticsLabel: label,
      child: Stack(
        children: [
          Positioned.fill(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: ColoredBox(color: board.scheme.lightSquare)),
                      Expanded(child: ColoredBox(color: board.scheme.darkSquare)),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: ColoredBox(color: board.scheme.darkSquare)),
                      Expanded(child: ColoredBox(color: board.scheme.lightSquare)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(left: 0, top: 0, child: piece(PieceKind.blackKnight)),
          Positioned(right: 0, top: 0, child: piece(PieceKind.blackQueen)),
          Positioned(left: 0, bottom: 0, child: piece(PieceKind.whiteKing)),
          Positioned(right: 0, bottom: 0, child: piece(PieceKind.whitePawn)),
        ],
      ),
    );
  }
}
