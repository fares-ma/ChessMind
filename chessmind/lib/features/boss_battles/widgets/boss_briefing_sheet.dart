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
    final accent = stage.accentColor;
    final enemy = stage.enemyArmy(isArabic);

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
                    width: 60,
                    height: 60,
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        colors: [
                          accent.withValues(alpha: 0.24),
                          surfaceElevated,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.55),
                        width: 1.05,
                      ),
                    ),
                    child: BossPieceArt(
                      assetPath: stage.heroAssetPath!,
                      size: 46,
                      fallback: Icon(
                        Icons.shield_outlined,
                        color: accent,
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
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        enemy.isNotEmpty
                            ? '${isArabic ? 'ضد' : 'vs'} $enemy · ${stage.archetype(isArabic)}'
                            : stage.archetype(isArabic),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w700,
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
                      Icon(pt.icon, color: accent, size: 20),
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
