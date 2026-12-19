import 'package:flutter/material.dart';

import '../../../core/coach/coach_text.dart';
import '../../../core/services/share_card_service.dart';
import '../../../core/storage/app_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../boss_catalog.dart';
import '../characters/boss_character.dart';
import '../characters/boss_character_art.dart';
import '../engine/boss_models.dart';
import '../review/boss_review.dart';
import '../talk/boss_lines.dart';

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
    this.isFreePlay = false,
    this.isPractice = false,
    this.review,
    this.stageStars,
    this.register,
    this.onRetryFromMistake,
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

  /// Battle was played with the Free Play switch on: no rewards were given.
  final bool isFreePlay;

  /// Battle restarted from a mistake: no rewards were given.
  final bool isPractice;

  /// Best / worst move and tactic use. Null hides the review section.
  final BossBattleReview? review;

  /// Stars earned on this stage so far (0..3). Null hides the star row.
  final int? stageStars;

  /// Language register for the boss's words (defaults to Fusha / English).
  final CoachRegister? register;

  /// Restart from the position before the worst move.
  final VoidCallback? onRetryFromMistake;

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
        ? 'معركة الزعماء في ChessMind — ${BossCharacters.forStage(widget.stage.id).name(true)} ($statusWord، ${widget.turns} نقلة)'
        : 'ChessMind Boss Battle — ${BossCharacters.forStage(widget.stage.id).name(false)} ($statusWord, ${widget.turns} turns)';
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
    final character = BossCharacters.forStage(widget.stage.id);
    final register = widget.register ??
        (isAr ? CoachRegister.fusha : CoachRegister.english);
    final outro = BossLine(
      kind: won
          ? BossLineKind.bossLost
          : draw
              ? BossLineKind.draw
              : BossLineKind.bossWon,
      expression: won
          ? BossExpression.defeated
          : draw
              ? BossExpression.neutral
              : BossExpression.happy,
    );
    final bossFace = outro.expression;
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
          ? (isAr ? 'كش مات للملك الأسود' : 'Checkmate on Black King')
          : (isAr ? 'تعرض الملك الأبيض لكش مات' : 'White King checkmated'),
      'stalemate' => isAr ? 'تعادل بالخنق' : 'Drawn by stalemate',
      'repetition' => isAr ? 'تعادل بتكرار الوضع 3 مرات' : 'Threefold repetition',
      'insufficient_material' =>
        isAr ? 'تعادل لعدم كفاية القطع' : 'Drawn by insufficient material',
      'engine_error' => isAr
          ? 'توقفت المعركة: تعذّر على الخصم إيجاد نقلة'
          : 'Battle stopped: the bot could not produce a move',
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
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          BossCharacterAvatar(
                            character: character,
                            expression: bossFace,
                            size: 64,
                            semanticLabel: character.name(isAr),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: surfaceElevated,
                                borderRadius: const BorderRadiusDirectional.only(
                                  topEnd: Radius.circular(12),
                                  bottomStart: Radius.circular(12),
                                  bottomEnd: Radius.circular(12),
                                  topStart: Radius.circular(3),
                                ),
                              ),
                              child: Text(
                                resolveBossLine(outro, character, register),
                                style: theme.textTheme.bodyMedium
                                    ?.copyWith(height: 1.3),
                              ),
                            ),
                          ),
                        ],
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
                        '${character.name(isAr)} · ${BossCatalog.difficultyName(widget.difficulty, isAr)}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (widget.stageStars != null) ...[
                        const SizedBox(height: 10),
                        Semantics(
                          label: isAr
                              ? 'نجوم المرحلة ${widget.stageStars} من 3'
                              : 'Stage stars ${widget.stageStars} of 3',
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (var i = 0; i < 3; i++)
                                Icon(
                                  i < widget.stageStars!
                                      ? Icons.star_rounded
                                      : Icons.star_outline_rounded,
                                  size: 22,
                                  color: i < widget.stageStars!
                                      ? AppColors.amber
                                      : theme.disabledColor,
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (widget.isFreePlay || widget.isPractice) ...[
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.sports_esports_outlined,
                              size: 16,
                              color: muted,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                widget.isFreePlay
                                    ? (isAr
                                        ? 'لعب حر — بلا مكافآت'
                                        : 'Free Play — no rewards')
                                    : (isAr
                                        ? 'تدريب من الغلطة — بلا مكافآت'
                                        : 'Practice from your mistake — no rewards'),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: muted,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ] else if (widget.rewardResult != null &&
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
              if (widget.review != null) ...[
                const SizedBox(height: 14),
                _ReviewSection(
                  review: widget.review!,
                  character: character,
                  register: register,
                  isArabic: isAr,
                  onRetryFromMistake: widget.onRetryFromMistake,
                ),
              ],
              const SizedBox(height: 16),
              if (widget.onNextStage != null)
                FilledButton.icon(
                  onPressed: widget.onNextStage,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: Text(isAr ? 'المرحلة التالية' : 'Next Stage'),
                )
              else
                FilledButton.icon(
                  onPressed: widget.onRematch,
                  icon: const Icon(Icons.replay_rounded, size: 18),
                  label: Text(isAr ? 'إعادة' : 'Rematch'),
                ),
              const SizedBox(height: 6),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (widget.onNextStage != null)
                    TextButton(
                      onPressed: widget.onRematch,
                      child: Text(isAr ? 'إعادة' : 'Rematch'),
                    ),
                  TextButton(
                    onPressed: widget.onBackToMap,
                    child: Text(isAr ? 'العودة للخريطة' : 'Back to Map'),
                  ),
                  TextButton.icon(
                    onPressed: _sharing ? null : _shareSummary,
                    icon: const Icon(Icons.ios_share_rounded, size: 16),
                    label: Text(isAr ? 'مشاركة' : 'Share'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lesson, best move and worst move, each one line of facts.
class _ReviewSection extends StatelessWidget {
  const _ReviewSection({
    required this.review,
    required this.character,
    required this.register,
    required this.isArabic,
    this.onRetryFromMistake,
  });

  final BossBattleReview review;
  final BossCharacter character;
  final CoachRegister register;
  final bool isArabic;
  final VoidCallback? onRetryFromMistake;

  String _t(String fusha, String egy, String en) =>
      coachTextFor(register, fusha: fusha, egy: egy, en: en);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final border = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final tactic = character.tacticInfo;
    final used = review.tacticUses;
    final best = review.best;
    final worst = review.worst;

    Widget row({
      required IconData icon,
      required Color color,
      required String title,
      required String body,
      String? note,
    }) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                    if (note != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        note,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: muted, height: 1.3),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );

    final usedText = used > 0
        ? _t('استخدمتَها $used ${used == 1 ? 'مرة' : 'مرات'}',
            'استخدمتها $used ${used == 1 ? 'مرة' : 'مرات'}',
            'You used it $used ${used == 1 ? 'time' : 'times'}')
        : _t('لم تستخدمها في هذه المعركة', 'ما استخدمتهاش المرة دي',
            'You did not use it this battle');

    String? worstNote;
    if (worst != null) {
      final swingPawns = (worst.loss / 100.0).toStringAsFixed(1);
      final movedPiece = worst.action.from >= 0
          ? worst.before.board[worst.action.from]
          : null;
      final destPiece = worst.action.to >= 0
          ? worst.before.board[worst.action.to]
          : null;
      final better = worst.bestAction != null
          ? describeBossAction(worst.before, worst.bestAction!, register)
          : null;

      if (worst.bestScore >= BossBattleReview.mateScore && better != null) {
        worstNote = _t(
          'أضعت كِش مات محققة · المحرك كان يفضّل: $better',
          'ضيّعت كش مات جاهزة · المحرك كان شايف أحسن: $better',
          'Missed checkmate. The engine preferred: $better',
        );
      } else if (worst.playedScore <= -BossBattleReview.mateScore) {
        worstNote = better != null
            ? _t(
                'تركت ملكك مكشوفاً لكِش مات · المحرك كان يفضّل: $better',
                'سيبت ملكك مكشوف لكش مات · المحرك كان شايف أحسن: $better',
                'Allowed a forced checkmate. The engine preferred: $better',
              )
            : _t(
                'تركت ملكك مكشوفاً لكِش مات.',
                'سيبت ملكك مكشوف لكش مات.',
                'Allowed a forced checkmate.',
              );
      } else if (movedPiece != null &&
          destPiece == null &&
          worst.loss >= 300 &&
          better != null) {
        worstNote = _t(
          'عرّضت قطعة للسقوط بخسارة نحو $swingPawns بيدق · المحرك كان يفضّل: $better',
          'القطعة اتعرضت للأكل وخسرت حوالي $swingPawns بيدق · المحرك كان شايف أحسن: $better',
          'Left material hanging (−$swingPawns pawns). The engine preferred: $better',
        );
      } else if (better != null) {
        worstNote = _t(
          'أضعفت موقفك بنحو $swingPawns بيدق · المحرك كان يفضّل: $better',
          'خسرت أفضلية بحوالي $swingPawns بيدق · المحرك كان شايف أحسن: $better',
          'Swung eval by −$swingPawns pawns. The engine preferred: $better',
        );
      } else {
        worstNote = _t(
          'خسارة بنحو $swingPawns بيدق حسب المحرك.',
          'خسارة حوالي $swingPawns بيدق حسب المحرك.',
          'Cost about $swingPawns pawns according to the engine.',
        );
      }
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border.withValues(alpha: 0.8), width: 0.75),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(
            icon: used > 0
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            color: used > 0 ? AppColors.emerald : muted,
            title: '${_t('المهارة', 'المهارة', 'Skill')}: ${tactic.name(isArabic)}',
            body: usedText,
            note: tactic.rule(isArabic),
          ),
          if (best != null)
            row(
              icon: Icons.thumb_up_alt_outlined,
              color: theme.colorScheme.primary,
              title: _t('أفضل نقلة', 'أحسن نقلة', 'Best move'),
              body: describeBossAction(best.before, best.action, register),
              note: best.playedScore >= BossBattleReview.mateScore
                  ? _t('كِش مات.', 'كش مات.', 'Checkmate.')
                  : _t('هي اختيار المحرك في هذا الموقف.',
                      'نفس اختيار المحرك في الموقف ده.',
                      'The engine\'s choice in that position.'),
            ),
          row(
            icon: worst != null
                ? Icons.error_outline_rounded
                : Icons.verified_outlined,
            color: worst != null ? AppColors.coral : AppColors.emerald,
            title: _t('الخطأ الأبرز', 'أكبر غلطة', 'Biggest mistake'),
            body: worst != null
                ? describeBossAction(worst.before, worst.action, register)
                : _t('لا توجد غلطة كبيرة حسب المحرك.',
                    'مفيش غلطة كبيرة حسب المحرك.',
                    'No big mistake according to the engine.'),
            note: worstNote,
          ),
          if (worst != null && onRetryFromMistake != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: onRetryFromMistake,
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: Text(
                  _t('أعد من الغلطة', 'العب تاني من الغلطة',
                      'Retry from your mistake'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
