import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/lotus_components.dart';
import '../boss_catalog.dart';
import 'boss_piece_art.dart';

Future<void> showBossBriefingSheet(
  BuildContext context, {
  required BossStageMeta stage,
  required bool isArabic,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => BossBriefingSheet(stage: stage, isArabic: isArabic),
  );
}

class BossBriefingSheet extends StatelessWidget {
  const BossBriefingSheet({
    super.key,
    required this.stage,
    required this.isArabic,
  });

  final BossStageMeta stage;
  final bool isArabic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final surfaceElevated =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceElevated;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final primary = theme.colorScheme.primary;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (stage.heroAssetPath != null)
                  Container(
                    width: 54,
                    height: 54,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: surfaceElevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: border.withValues(alpha: 0.75),
                        width: 0.75,
                      ),
                    ),
                    child: BossPieceArt(
                      assetPath: stage.heroAssetPath!,
                      size: 42,
                      fallback: Icon(
                        Icons.shield_outlined,
                        color: primary,
                      ),
                    ),
                  ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        stage.name(isArabic),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        stage.archetype(isArabic),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            for (final pt in stage.briefingPoints) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: LotusElevatedCard(
                  padding: const EdgeInsets.all(13),
                  radius: 14,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(pt.icon, color: primary, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              pt.title(isArabic),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              pt.body(isArabic),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: muted,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 6),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(isArabic ? 'فهمت' : 'Got it'),
            ),
          ],
        ),
      ),
    );
  }
}
