part of 'openings_screen.dart';

class _SubTabBar extends StatelessWidget {
  const _SubTabBar({
    required this.activeIndex,
    required this.dueCount,
    required this.s,
    required this.onSelect,
  });

  final int activeIndex;
  final int dueCount;
  final AppStrings s;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Theme.of(context).dividerColor),
        ),
        child: Row(
          children: [
            _SubTabItem(
              label: s.explorerTab,
              selected: activeIndex == 0,
              onTap: () => onSelect(0),
            ),
            _SubTabItem(
              label: s.repertoireTab,
              selected: activeIndex == 1,
              onTap: () => onSelect(1),
            ),
            _SubTabItem(
              label: s.flashModeTab,
              badge: dueCount > 0 ? '$dueCount' : null,
              selected: activeIndex == 2,
              onTap: () => onSelect(2),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubTabItem extends StatelessWidget {
  const _SubTabItem({
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeBg = isDark
        ? AppColors.darkSurfaceElevated
        : AppColors.emerald.withValues(alpha: 0.14);
    final activeFg = AppColors.emeraldText(isDark);
    final inactiveFg =
        isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            decoration: BoxDecoration(
              color: selected ? activeBg : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? activeFg : inactiveFg,
                    ),
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.amber,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      badge!,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF261700),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EcoBadge extends StatelessWidget {
  const _EcoBadge({required this.eco, required this.side});

  final String eco;
  final Side side;

  @override
  Widget build(BuildContext context) {
    final isWhite = side == Side.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: isWhite ? const Color(0xFFF3F4F6) : const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppColors.amber.withValues(alpha: 0.6),
        ),
      ),
      child: Text(
        eco,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: isWhite ? const Color(0xFF111827) : const Color(0xFFF9FAFB),
        ),
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).hintColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetectedOpeningCard extends StatelessWidget {
  const _DetectedOpeningCard({
    required this.opening,
    required this.isInRepertoire,
    required this.isAr,
    required this.s,
    this.onToggleRepertoire,
  });

  final OpeningLine? opening;
  final bool isInRepertoire;
  final bool isAr;
  final AppStrings s;
  final VoidCallback? onToggleRepertoire;

  @override
  Widget build(BuildContext context) {
    final op = opening;
    if (op == null) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Theme.of(context).dividerColor),
        ),
        child: Row(
          children: [
            const Icon(Icons.explore_outlined, color: AppColors.emerald),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isAr
                    ? 'حرّك القطع على الرقعة أو اختر نقلة كتابية لاستكشاف الافتتاحيات.'
                    : 'Play moves on the board or tap a book move below to explore ECO openings.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(context).hintColor,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.emerald.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _EcoBadge(eco: op.eco, side: op.side),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.openingDetected,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).hintColor,
                      ),
                    ),
                    Text(
                      op.name(isAr),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              if (onToggleRepertoire != null)
                FilledButton.tonalIcon(
                  onPressed: onToggleRepertoire,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                  icon: Icon(
                    isInRepertoire
                        ? Icons.bookmark_added_rounded
                        : Icons.bookmark_add_outlined,
                    size: 16,
                  ),
                  label: Text(
                    isInRepertoire
                        ? s.removeFromRepertoire
                        : s.addToRepertoire,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _IdeaTrapCard(opening: op, isAr: isAr, s: s),
        ],
      ),
    );
  }
}

class _IdeaTrapCard extends StatelessWidget {
  const _IdeaTrapCard({
    required this.opening,
    required this.isAr,
    required this.s,
  });

  final OpeningLine opening;
  final bool isAr;
  final AppStrings s;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.amber.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.amber.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.tips_and_updates_rounded,
                size: 15,
                color: AppColors.amber,
              ),
              const SizedBox(width: 6),
              Text(
                s.repertoireIdeas,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.amber,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            opening.idea(isAr),
            style: const TextStyle(fontSize: 12, height: 1.35),
          ),
          if (opening.keyTrap(isAr).isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.warning_amber_rounded,
                    size: 14,
                    color: Theme.of(context).hintColor,
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    opening.keyTrap(isAr),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Theme.of(context).hintColor,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SanMoveStrip extends StatelessWidget {
  const _SanMoveStrip({required this.movesSan});

  final List<String> movesSan;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        height: (32.0 * textScale).clamp(32.0, 56.0),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: movesSan.length,
          separatorBuilder: (_, _) => const SizedBox(width: 4),
          itemBuilder: (context, i) {
            final prefix = i.isEven ? '${(i ~/ 2) + 1}. ' : '';
            return Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Theme.of(context).dividerColor),
              ),
              child: Text(
                '$prefix${movesSan[i]}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HumanOpeningStatsSection extends StatelessWidget {
  const _HumanOpeningStatsSection({
    required this.s,
    required this.isAr,
    required this.stats,
    required this.source,
    required this.ratingBand,
    required this.isLiveActive,
    required this.isLoading,
    required this.showTokenPrompt,
    required this.onSelectSource,
    required this.onSelectBand,
    required this.onPlayMove,
  });

  final AppStrings s;
  final bool isAr;
  final OpeningPositionStats? stats;
  final ExplorerSource source;
  final OpeningRatingBand ratingBand;
  final bool isLiveActive;
  final bool isLoading;
  final bool showTokenPrompt;
  final ValueChanged<ExplorerSource> onSelectSource;
  final ValueChanged<OpeningRatingBand> onSelectBand;
  final ValueChanged<String> onPlayMove;

  static String _formatCount(int n) {
    if (n >= 1000000) {
      return '${(n / 1000000).toStringAsFixed(1)}M';
    }
    if (n >= 1000) {
      return '${(n / 1000).toStringAsFixed(n >= 10000 ? 0 : 1)}K';
    }
    return '$n';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final moves = stats?.moves ?? const <OpeningMoveStat>[];
    final totalGames = stats?.totalGames ?? 0;
    final badgeColor = isLiveActive ? AppColors.emerald : AppColors.sky;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.bar_chart_rounded,
                size: 17,
                color: badgeColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  s.humanStatsTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  isLiveActive ? s.liveLichessBadge : s.offlineStatsBadge,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: badgeColor,
                  ),
                ),
              ),
              if (totalGames > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.amber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${_formatCount(totalGames)} ${s.gamesCountLabel}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.amber,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: Text(s.offlineStatsBadge),
                selected: source == ExplorerSource.offline,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onSelectSource(ExplorerSource.offline),
              ),
              ChoiceChip(
                label: Text(s.lichessDbLabel),
                selected: source == ExplorerSource.lichess,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onSelectSource(ExplorerSource.lichess),
              ),
              ChoiceChip(
                label: Text(s.mastersDbLabel),
                selected: source == ExplorerSource.masters,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onSelectSource(ExplorerSource.masters),
              ),
            ],
          ),
          if (!isLiveActive) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                (OpeningRatingBand.all, s.ratingBandAll),
                (OpeningRatingBand.under1400, s.ratingBandU1400),
                (OpeningRatingBand.elo1400to1900, s.ratingBandMid),
                (OpeningRatingBand.plus1900, s.ratingBandMaster),
              ].map((item) {
                final selected = ratingBand == item.$1;
                return ChoiceChip(
                  label: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      item.$2,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  selected: selected,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: (_) => onSelectBand(item.$1),
                );
              }).toList(),
            ),
          ],
          if (showTokenPrompt) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.amber.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.key_outlined,
                    size: 16,
                    color: AppColors.amber,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isAr
                          ? 'أضف ${s.lichessTokenLabel} في الإعدادات لتفعيل البيانات المباشرة — نعرض الإحصائيات المحلية حالياً.'
                          : 'Add ${s.lichessTokenLabel} in Settings for live Explorer — showing offline stats.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.hintColor,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (isLoading) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(minHeight: 2),
          ],
          const SizedBox(height: 8),
          if (moves.isEmpty)
            Text(
              isAr
                  ? 'لا توجد إحصائيات بشرية مسجلة لهذا العمق — استخدم نقلات الكتاب المقترحة أدناه.'
                  : 'No recorded human stats at this depth — use Book Candidate Moves below.',
              style: TextStyle(fontSize: 12, color: theme.hintColor),
            )
          else
            Column(
              children: moves.take(8).map((moveStat) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: _HumanMoveStatRow(
                    stat: moveStat,
                    s: s,
                    onTap: () => onPlayMove(moveStat.uci),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }
}

class _HumanMoveStatRow extends StatelessWidget {
  const _HumanMoveStatRow({
    required this.stat,
    required this.s,
    required this.onTap,
  });

  final OpeningMoveStat stat;
  final AppStrings s;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wPct = stat.whitePct;
    final dPct = stat.drawPct;
    final bPct = stat.blackPct;

    final wFlex = math.max(1, (wPct * 10).round());
    final dFlex = math.max(1, (dPct * 10).round());
    final bFlex = math.max(1, (bPct * 10).round());

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.7)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 52,
                  child: Text(
                    stat.san,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                      color: AppColors.emerald,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    stat.avgElo > 0
                        ? '${_HumanOpeningStatsSection._formatCount(stat.totalGames)} ${s.gamesCountLabel} • ${stat.avgElo}'
                        : '${_HumanOpeningStatsSection._formatCount(stat.totalGames)} ${s.gamesCountLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: theme.hintColor,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${wPct.round()}% / ${dPct.round()}% / ${bPct.round()}%',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Container(
                height: 15,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: theme.dividerColor.withValues(alpha: 0.8),
                    width: 0.7,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5.5),
                  child: Row(
                    children: [
                      if (stat.whiteWins > 0)
                        Expanded(
                          flex: wFlex,
                          child: Container(
                            color: const Color(0xFFF3F4F6),
                            alignment: Alignment.center,
                            child: wPct >= 18
                                ? Text(
                                    '${wPct.round()}%',
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF111827),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      if (stat.draws > 0)
                        Expanded(
                          flex: dFlex,
                          child: Container(
                            color: const Color(0xFF64748B),
                            alignment: Alignment.center,
                            child: dPct >= 18
                                ? Text(
                                    '${dPct.round()}%',
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      if (stat.blackWins > 0)
                        Expanded(
                          flex: bFlex,
                          child: Container(
                            color: const Color(0xFF1E293B),
                            alignment: Alignment.center,
                            child: bPct >= 18
                                ? Text(
                                    '${bPct.round()}%',
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
