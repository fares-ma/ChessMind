import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/coach/coach_text.dart';
import '../../../core/storage/app_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/lotus_components.dart';
import '../boss_controller.dart';
import '../characters/boss_character.dart';
import '../characters/boss_character_art.dart';
import '../engine/boss_models.dart';
import '../review/boss_review.dart';
import '../talk/boss_lines.dart';

/// Top of the battle screen: the boss portrait (its face follows the game),
/// its speech bubble, the stage status line and the Focus meter.
class BossHud extends StatefulWidget {
  const BossHud({
    super.key,
    required this.ui,
    required this.settings,
    required this.onAdvanceIntro,
    required this.onSkipIntro,
    this.showIntroActions = true,
  });

  final BossBattleUiState ui;
  final AppSettings settings;
  final VoidCallback onAdvanceIntro;
  final VoidCallback onSkipIntro;
  final bool showIntroActions;

  /// Each line stays at least this long before a queued one replaces it.
  static const minLineDuration = Duration(milliseconds: 1400);

  @override
  State<BossHud> createState() => _BossHudState();
}

class _BossHudState extends State<BossHud> {
  BossLine? _shown;
  final List<BossLine> _pending = [];
  int _seenSeq = -1;
  bool _locked = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _seenSeq = widget.ui.lineSeq;
    if (widget.ui.lines.isNotEmpty) _shown = widget.ui.lines.last;
  }

  @override
  void didUpdateWidget(covariant BossHud oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ui = widget.ui;
    if (ui.lineSeq == _seenSeq) return;
    _seenSeq = ui.lineSeq;
    if (ui.lines.isEmpty) {
      // A new battle: start clean.
      _timer?.cancel();
      _locked = false;
      _pending.clear();
      _shown = null;
      return;
    }
    // Lines of an older batch that never showed are stale facts: drop them.
    _pending
      ..clear()
      ..addAll(ui.lines);
    // The outro and replies to the player's own button press show at once.
    final first = ui.lines.first.kind;
    if (ui.isGameOver ||
        first == BossLineKind.insight ||
        first == BossLineKind.rewind) {
      _timer?.cancel();
      _locked = false;
    }
    _pump();
  }

  void _pump() {
    if (_locked || _pending.isEmpty) return;
    _shown = _pending.removeAt(0);
    _locked = true;
    _timer?.cancel();
    _timer = Timer(BossHud.minLineDuration, () {
      if (!mounted) return;
      _locked = false;
      if (_pending.isNotEmpty) setState(_pump);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = widget.ui;
    final settings = widget.settings;
    final isAr = settings.isArabic;
    final register = coachRegisterOf(settings);
    final character = ui.character;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final bubbleBg =
        isDark ? AppColors.darkSurfaceElevated : AppColors.lightSurfaceElevated;
    final primary = theme.colorScheme.primary;

    final intro = ui.introActive ? ui.introLines[ui.introIndex] : null;
    final line = intro ?? _shown;
    var text = line != null ? resolveBossLine(line, character, register) : '';
    final hint = ui.hint;
    if (line?.kind == BossLineKind.insight &&
        hint != null &&
        (hint.kind != BossActionKind.move || hint.isQueenLeap)) {
      final prefix = coachTextFor(
        register,
        fusha: 'اقتراح المحرك:',
        egy: 'المحرك بيقول:',
        en: 'Engine suggests:',
      );
      text = '$prefix ${describeBossAction(ui.state, hint, register)}';
    }
    if (text.trim().isEmpty) {
      text = isAr
          ? 'دورك — راقب تكتيك ${character.tacticInfo.name(true)}'
          : 'Your turn — watch for ${character.tacticInfo.name(false)}';
    }
    final expression = line?.expression ?? BossExpression.neutral;

    final s = ui.state;
    final turnText = ui.isBotThinking
        ? (isAr ? 'الخصم يفكر…' : 'Bot thinking…')
        : '${isAr ? 'دور' : 'Turn'} ${s.turnNumber}';

    return LotusElevatedCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      radius: 14,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BossCharacterAvatar(
                character: character,
                expression: expression,
                size: 52,
                reduceMotion: settings.reduceVisualEffects,
                semanticLabel: character.name(isAr),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            character.name(isAr),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _PhasePips(phase: ui.phase, isArabic: isAr),
                        const Spacer(),
                        Text(
                          turnText,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: intro != null ? widget.onAdvanceIntro : null,
                      child: Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(minHeight: 38),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: bubbleBg,
                          borderRadius: BorderRadiusDirectional.only(
                            topEnd: const Radius.circular(12),
                            bottomStart: const Radius.circular(12),
                            bottomEnd: const Radius.circular(12),
                            topStart: const Radius.circular(3),
                          ),
                        ),
                        child: AnimatedSwitcher(
                          duration: settings.reduceVisualEffects
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          layoutBuilder: (current, previous) => Stack(
                            alignment: AlignmentDirectional.centerStart,
                            children: [...previous, ?current],
                          ),
                          child: Text(
                            text,
                            key: ValueKey<String>(text),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              height: 1.3,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (intro != null && widget.showIntroActions)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _TinyTextButton(
                            label: isAr ? 'تخطي' : 'Skip',
                            color: muted,
                            onTap: widget.onSkipIntro,
                          ),
                          _TinyTextButton(
                            label: ui.introIndex + 1 < ui.introLines.length
                                ? (isAr ? 'التالي' : 'Next')
                                : (isAr ? 'لنبدأ' : 'Let\'s play'),
                            color: primary,
                            onTap: widget.onAdvanceIntro,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  _statusSummary(s, isAr),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: muted,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              BossFocusMeter(focus: ui.focus, isArabic: isAr),
            ],
          ),
          if (s.stage == BossStageId.arcaneBoss) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: (s.arcaneEnergy / 20.0).clamp(0.0, 1.0),
                minHeight: 4,
                backgroundColor: bubbleBg,
                valueColor: AlwaysStoppedAnimation<Color>(primary),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _statusSummary(BossState s, bool isArabic) => switch (s.stage) {
        BossStageId.hexKing => isArabic
            ? 'أكلات ${s.whiteKills} · حارس خلال ${s.killsUntilNextSummon}${s.whiteKills >= 5 ? " · تجميد محيط" : ""}'
            : 'Kills ${s.whiteKills} · Guard in ${s.killsUntilNextSummon}${s.whiteKills >= 5 ? " · AoE Chill" : ""}',
        BossStageId.alienPawn => isArabic
            ? 'السرب ${s.alienCount}/14 · طفرات ${s.mutateCharges}'
            : 'Swarm ${s.alienCount}/14 · Mutates ${s.mutateCharges}',
        BossStageId.arcaneBoss => isArabic
            ? 'الطاقة ${s.arcaneEnergy}/20 · الدرع ${s.arcaneShieldHp}'
            : 'Energy ${s.arcaneEnergy}/20 · Shield ${s.arcaneShieldHp}',
        BossStageId.alienUfo => isArabic
            ? 'المقيّدة ${s.cowCount} · النجدة ${s.mothershipUsed ? "مُستهلَكة" : "جاهزة"}'
            : 'Bound ${s.cowCount} · Rescue ${s.mothershipUsed ? "Used" : "Ready"}',
        BossStageId.theWall => s.wallHp > 0
            ? (isArabic
                ? 'الحصن ${s.wallHp} HP · صف ${s.wallRank + 1}'
                : 'Bastion ${s.wallHp} HP · Rank ${s.wallRank + 1}')
            : (isArabic ? 'الجدار منهار · احمِ الملك' : 'Wall Collapsed · Guard King'),
      };
}

/// Three small dots: how far the boss has escalated.
class _PhasePips extends StatelessWidget {
  const _PhasePips({required this.phase, required this.isArabic});

  final int phase;
  final bool isArabic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final off = theme.brightness == Brightness.dark
        ? AppColors.darkBorder
        : AppColors.lightBorder;
    return Semantics(
      label: isArabic ? 'مرحلة الزعيم $phase من 3' : 'Boss phase $phase of 3',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 3; i++)
            Container(
              width: 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i <= phase ? AppColors.coral : off,
              ),
            ),
        ],
      ),
    );
  }
}

/// Focus meter: [kBossFocusMax] pips filled in the accent colour.
class BossFocusMeter extends StatelessWidget {
  const BossFocusMeter({
    super.key,
    required this.focus,
    required this.isArabic,
  });

  final int focus;
  final bool isArabic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final off = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    return Semantics(
      label: isArabic
          ? 'التركيز $focus من $kBossFocusMax'
          : 'Focus $focus of $kBossFocusMax',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isArabic ? 'تركيز' : 'Focus',
              style: theme.textTheme.labelSmall?.copyWith(color: muted),
            ),
            const SizedBox(width: 5),
            for (var i = 0; i < kBossFocusMax; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 9,
                height: 9,
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < focus ? theme.colorScheme.primary : off,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TinyTextButton extends StatelessWidget {
  const _TinyTextButton({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
