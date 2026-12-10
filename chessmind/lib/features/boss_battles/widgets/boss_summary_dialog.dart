import 'package:flutter/material.dart';

import '../../../core/services/share_card_service.dart';
import '../../../core/storage/app_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../boss_catalog.dart';
import '../engine/boss_models.dart';
import 'boss_piece_art.dart';

class BossSummaryDialog extends StatefulWidget {
  const BossSummaryDialog({
    super.key,
    required this.stage,
    required this.difficulty,
    required this.outcome,
    required this.outcomeReason,
    required this.turns,
    required this.captures,
    required this.abilitiesUsed,
    required this.rewardResult,
    required this.isArabic,
    required this.onRematch,
    required this.onBackToMap,
    this.onNextStage,
  });

  final BossStageMeta stage;
  final BossDifficulty difficulty;
  final BossOutcome outcome;
  final String outcomeReason;
  final int turns;
  final int captures;
  final int abilitiesUsed;
  final BossRewardResult? rewardResult;
  final bool isArabic;
  final VoidCallback onRematch;
  final VoidCallback onBackToMap;
  final VoidCallback? onNextStage;

  @override
  State<BossSummaryDialog> createState() => _BossSummaryDialogState();
}

class _BossSummaryDialogState extends State<BossSummaryDialog> {
  final _cardKey = GlobalKey();
  bool _sharing = false;

  Future<void> _shareSummary() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final isAr = widget.isArabic;
    final statusWord = widget.outcome == BossOutcome.whiteWin
        ? (isAr ? 'انتصار' : 'Victory')
        : widget.outcome == BossOutcome.blackWin
            ? (isAr ? 'هزيمة' : 'Defeat')
            : (isAr ? 'تعادل' : 'Draw');
    final fallback = isAr
        ? 'معركة الزعماء في ChessMind — ${widget.stage.name(true)} ($statusWord، ${widget.turns} نقلة)'
        : 'ChessMind Boss Battle — ${widget.stage.name(false)} ($statusWord, ${widget.turns} turns)';
    final res = await ShareCardService.shareWidgetAsPng(
      boundaryKey: _cardKey,
      fileName: 'boss_${widget.stage.id.wire}.png',
      fallbackText: fallback,
    );
    if (!mounted) return;
    setState(() => _sharing = false);
    if (res == ShareCardOutcome.copiedFallback) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'تم نسخ ملخص المعركة للحافظة'
                : 'Battle summary copied to clipboard',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isArabic;
    final won = widget.outcome == BossOutcome.whiteWin;
    final draw = widget.outcome == BossOutcome.draw;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final surfaceElevated =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceElevated;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final primary = theme.colorScheme.primary;

    final semanticTone = won
        ? AppColors.emerald
        : draw
            ? AppColors.amber
            : AppColors.coral;

    final title = won
        ? (isAr ? 'انتصار حاسم' : 'Victory')
        : draw
            ? (isAr ? 'تعادل المعركة' : 'Battle Drawn')
            : (isAr ? 'انتهت المعركة' : 'Defeat');

    final reasonText = switch (widget.outcomeReason) {
      'checkmate' => won
          ? (isAr ? 'كش مات قانوني للملك الأسود' : 'Legal checkmate on Black King')
          : (isAr ? 'تعرض الملك الأبيض لكش مات' : 'White King checkmated'),
      'stalemate' => isAr ? 'تعادل بالخنق' : 'Drawn by stalemate',
      'repetition' => isAr ? 'تعادل بتكرار الوضع 3 مرات' : 'Threefold repetition',
      'insufficient_material' =>
        isAr ? 'تعادل لعدم كفاية القطع' : 'Drawn by insufficient material',
      _ => '',
    };

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RepaintBoundary(
                key: _cardKey,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: border.withValues(alpha: 0.8),
                      width: 0.75,
                    ),
                  ),
                  child: Column(
                    children: [
                      if (widget.stage.heroAssetPath != null)
                        Container(
                          width: 68,
                          height: 68,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: surfaceElevated,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: border.withValues(alpha: 0.75),
                              width: 0.75,
                            ),
                          ),
                          child: BossPieceArt(
                            assetPath: widget.stage.heroAssetPath!,
                            size: 52,
                            fallback: Icon(
                              won
                                  ? Icons.emoji_events_rounded
                                  : Icons.shield_outlined,
                              size: 40,
                              color: semanticTone,
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      Text(
                        title,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: semanticTone,
                        ),
                      ),
                      if (reasonText.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          reasonText,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        '${widget.stage.name(isAr)} · ${BossCatalog.difficultyName(widget.difficulty, isAr)}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          _StatTile(
                            label: isAr ? 'الأدوار' : 'Turns',
                            value: '${widget.turns}',
                          ),
                          _StatTile(
                            label: isAr ? 'الأكلات' : 'Captures',
                            value: '${widget.captures}',
                          ),
                          _StatTile(
                            label: isAr ? 'القدرات' : 'Abilities',
                            value: '${widget.abilitiesUsed}',
                          ),
                        ],
                      ),
                      if (widget.rewardResult != null &&
                          widget.rewardResult!.xpAwarded > 0) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: surfaceElevated,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: border.withValues(alpha: 0.75),
                              width: 0.75,
                            ),
                          ),
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              Icon(
                                Icons.bolt_rounded,
                                color: primary,
                                size: 18,
                              ),
                              Text(
                                '+${widget.rewardResult!.xpAwarded} XP',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: primary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (widget.rewardResult!.unlockedNextStageId !=
                                  null)
                                Text(
                                  isAr
                                      ? '· مرحلة جديدة مفتوحة'
                                      : '· Next stage unlocked',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.emerald,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ] else if (won &&
                          widget.rewardResult != null &&
                          widget.rewardResult!.xpAwarded == 0) ...[
                        const SizedBox(height: 10),
                        Text(
                          isAr
                              ? 'تم بلوغ الحد اليومي لنقاط الإعادة (3/3)'
                              : 'Daily replay XP cap reached (3/3)',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(color: muted),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _sharing ? null : _shareSummary,
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: Text(isAr ? 'مشاركة' : 'Share'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: widget.onRematch,
                      icon: const Icon(Icons.replay_rounded, size: 18),
                      label: Text(isAr ? 'إعادة' : 'Rematch'),
                    ),
                  ),
                ],
              ),
              if (widget.onNextStage != null) ...[
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: widget.onNextStage,
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: Text(isAr ? 'المرحلة التالية' : 'Next Stage'),
                ),
              ],
              const SizedBox(height: 4),
              TextButton(
                onPressed: widget.onBackToMap,
                child: Text(isAr ? 'العودة لخريطة المراحل' : 'Back to Boss Map'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final surfaceElevated =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceElevated;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: border.withValues(alpha: 0.7),
            width: 0.75,
          ),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ),
      ),
    );
  }
}
