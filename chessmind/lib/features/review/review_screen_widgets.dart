part of 'review_screen.dart';

String _formatMoveCount(int count, bool isAr) {
  if (!isAr) return count == 1 ? '1 move' : '$count moves';
  if (count == 1) return 'نقلة واحدة';
  if (count == 2) return 'نقلتان';
  if (count >= 3 && count <= 10) return '$count نقلات';
  return '$count نقلة';
}

/// Interactive deep analytics dashboard for imported Lichess / Chess.com games.
class OnlineAnalyticsPanel extends StatelessWidget {
  const OnlineAnalyticsPanel({
    super.key,
    required this.analytics,
    required this.isAr,
    required this.onAnalyzePgn,
  });

  final OnlineAnalyticsResult analytics;
  final bool isAr;
  final ValueChanged<String> onAnalyzePgn;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final strongest = analytics.strongestOpening;
    final weakest = analytics.weakestOpening;
    return Card(
      color: AppColors.sky.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.insights_rounded,
                  size: 18,
                  color: AppColors.skyText(isDark),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    isAr
                        ? 'تحليلات الأداء العميقة'
                        : 'Deep Performance Analytics',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.emerald.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '+${analytics.expectedEloGain90Days} Elo / 90d',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.emeraldText(isDark),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    isAr
                        ? 'فوز ${analytics.recentWins} • تعادل ${analytics.recentDraws} • خسارة ${analytics.recentLosses}'
                        : 'W ${analytics.recentWins} • D ${analytics.recentDraws} • L ${analytics.recentLosses}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(
                    Icons.local_fire_department_rounded,
                    size: 15,
                    color: AppColors.amberText(isDark),
                  ),
                  label: Text(
                    isAr
                        ? 'أطول سلسلة فوز: ${analytics.longestWinStreak}'
                        : 'Best Win Streak: ${analytics.longestWinStreak}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
              ],
            ),
            if (strongest != null) ...[
              const SizedBox(height: 6),
              Text(
                isAr
                    ? 'أقوى افتتاح: ${strongest.name} (${strongest.winRate}% • ${strongest.games} مباريات)'
                    : 'Strongest Opening: ${strongest.name} (${strongest.winRate}% • ${strongest.games}g)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.emeraldText(isDark),
                ),
              ),
            ],
            if (weakest != null) ...[
              const SizedBox(height: 3),
              Text(
                isAr
                    ? 'أضعف افتتاح (أولوية تدريب): ${weakest.name} (${weakest.winRate}% • ${weakest.games} مباريات)'
                    : 'Weakest Opening (Focus): ${weakest.name} (${weakest.winRate}% • ${weakest.games}g)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.coralText(isDark),
                ),
              ),
            ],
            if (analytics.rivals.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                isAr
                    ? 'أبرز الخصوم: ${analytics.rivals.take(3).map((r) => '${r.opponentName} (${r.wins}-${r.draws}-${r.losses})').join('، ')}'
                    : 'Top Rivals: ${analytics.rivals.take(3).map((r) => '${r.opponentName} (${r.wins}-${r.draws}-${r.losses})').join(', ')}',
                style: TextStyle(
                  fontSize: 11.5,
                  color: Theme.of(context).hintColor,
                ),
              ),
            ],
            if (analytics.bestWins.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: analytics.bestWins.map((bw) {
                  return ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(
                      Icons.emoji_events_rounded,
                      size: 15,
                      color: AppColors.amber,
                    ),
                    label: Text(
                      isAr
                          ? 'أفضل فوز: ${bw.opponentName} (${bw.opponentRating})'
                          : 'Best Win: ${bw.opponentName} (${bw.opponentRating})',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onPressed: () => onAnalyzePgn(bw.pgn),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyReviewPrompt extends StatefulWidget {
  const _EmptyReviewPrompt({
    required this.s,
    required this.isAr,
    required this.errorKey,
    required this.savedGames,
    this.ecoDb,
    required this.lichessUser,
    required this.chessComUser,
    required this.isSyncing,
    this.syncError,
    required this.masterGames,
    required this.onAnalyzeSample,
    required this.onOpenImport,
    required this.onConnectAccounts,
    required this.onSyncNow,
  });

  final AppStrings s;
  final bool isAr;
  final String? errorKey;
  final List<SavedGame> savedGames;
  final EcoDatabase? ecoDb;
  final String lichessUser;
  final String chessComUser;
  final bool isSyncing;
  final String? syncError;
  final List<SampleMasterGame> masterGames;
  final ValueChanged<String> onAnalyzeSample;
  final VoidCallback onOpenImport;
  final VoidCallback onConnectAccounts;
  final Future<int> Function() onSyncNow;

  @override
  State<_EmptyReviewPrompt> createState() => _EmptyReviewPromptState();
}

class _EmptyReviewPromptState extends State<_EmptyReviewPrompt> {
  String _resultFilter = 'all'; // 'all' | 'won' | 'lost' | 'draw'
  String _platformFilter = 'all'; // 'all' | 'lichess' | 'chesscom'
  String _sortBy = 'latest'; // 'latest' | 'longest'

  String _classifyOutcome(SavedGame g, Set<String> handles) {
    if (handles.isEmpty) {
      final res = g.result.trim();
      if (res == '1/2-1/2') return 'draw';
      if (res == '1-0') return 'won';
      if (res == '0-1') return 'lost';
      return 'draw';
    }
    return switch (resolvePlayerOutcome(g, handles)) {
      'win' => 'won',
      'loss' => 'lost',
      _ => 'draw',
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final isAr = widget.isAr;
    final savedGames = widget.savedGames;
    final lichessUser = widget.lichessUser;
    final chessComUser = widget.chessComUser;
    final isSyncing = widget.isSyncing;
    final masterGames = widget.masterGames;
    final errorKey = widget.errorKey;
    final onAnalyzeSample = widget.onAnalyzeSample;
    final onConnectAccounts = widget.onConnectAccounts;
    final onSyncNow = widget.onSyncNow;

    final hasConnected =
        lichessUser.trim().isNotEmpty || chessComUser.trim().isNotEmpty;
    final linkedSummary = [
      if (lichessUser.trim().isNotEmpty) 'Lichess: ${lichessUser.trim()}',
      if (chessComUser.trim().isNotEmpty) 'Chess.com: ${chessComUser.trim()}',
    ].join(' • ');

    final handles = <String>{
      if (lichessUser.trim().isNotEmpty) lichessUser.trim().toLowerCase(),
      if (chessComUser.trim().isNotEmpty) chessComUser.trim().toLowerCase(),
    };
    final filteredGames = savedGames.where((g) {
      if (_platformFilter == 'lichess' && g.mode != 'lichess') return false;
      if (_platformFilter == 'chesscom' &&
          g.mode != 'chess.com' &&
          g.mode != 'chesscom') {
        return false;
      }
      if (_resultFilter != 'all' && _classifyOutcome(g, handles) != _resultFilter) {
        return false;
      }
      return true;
    }).toList();
    if (_sortBy == 'longest') {
      filteredGames.sort((a, b) => b.moveCount.compareTo(a.moveCount));
    }

    var totalWins = 0;
    var totalDraws = 0;
    var totalLosses = 0;
    for (final g in savedGames) {
      switch (_classifyOutcome(g, handles)) {
        case 'won':
          totalWins++;
        case 'lost':
          totalLosses++;
        default:
          totalDraws++;
      }
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final groupBg = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final groupBorderColor =
        (isDark ? AppColors.darkBorder : AppColors.lightBorder)
            .withValues(alpha: isDark ? 0.75 : 0.9);
    final rowDividerColor =
        (isDark ? AppColors.darkBorder : AppColors.lightBorder)
            .withValues(alpha: 0.7);

    return WideReadingColumn(
      maxWidth: 760,
      horizontalPadding: 20,
      child: RefreshIndicator(
        onRefresh: () async {
          await onSyncNow();
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.only(top: 10),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (errorKey != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.coral.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          errorKey == 'analysisFailed'
                              ? (isAr
                                  ? 'تعذّر إكمال تحليل المباراة حالياً — حاول مرة أخرى.'
                                  : 'Could not complete game analysis right now — please try again.')
                              : s.invalidPgn,
                          style: const TextStyle(
                            color: AppColors.coral,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (!hasConnected)
                      LotusFocusCard(
                        eyebrow: isAr ? 'مزامنة تلقائية' : 'AUTO SYNC',
                        title: isAr
                            ? 'اربط حساب Lichess أو Chess.com'
                            : 'Connect Lichess or Chess.com',
                        subtitle: isAr
                            ? 'سجّل الدخول مباشرة لجلب آخر 50 مباراة وتحليل أخطائك بضغطة واحدة.'
                            : 'Sign in directly to pull your last 50 games and review mistakes in one tap.',
                        ctaLabel: isAr
                            ? 'تسجيل الدخول وربط الحساب'
                            : 'Sign In & Connect Account',
                        icon: Icons.login_rounded,
                        onPressed: onConnectAccounts,
                      )
                    else
                      LotusElevatedCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              (!isSyncing && savedGames.isEmpty)
                                  ? Icons.sync_problem_rounded
                                  : Icons.check_circle_rounded,
                              size: 20,
                              color: (!isSyncing && savedGames.isEmpty)
                                  ? AppColors.amber
                                  : AppColors.emerald,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    linkedSummary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isSyncing
                                        ? (isAr
                                            ? 'جارٍ تحديث مبارياتك تلقائياً...'
                                            : 'Auto-syncing your latest games...')
                                        : (savedGames.isEmpty
                                            ? (isAr
                                                ? 'تعذّر سحب المباريات بعد — اضغط زر التحديث لإعادة المحاولة'
                                                : 'No games fetched yet — tap Refresh to retry')
                                            : (isAr
                                                ? 'المزامنة التلقائية مفعّلة عند فتح التطبيق ✓'
                                                : 'Auto-sync active on app launch ✓')),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: (!isSyncing && savedGames.isEmpty)
                                              ? AppColors.amber
                                              : Theme.of(context).hintColor,
                                          fontSize: 11.5,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: isAr ? 'تحديث الآن' : 'Refresh now',
                              onPressed: isSyncing ? null : () => onSyncNow(),
                              icon: isSyncing
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.refresh_rounded, size: 19),
                            ),
                            IconButton(
                              tooltip:
                                  isAr ? 'إدارة الحسابات' : 'Manage Accounts',
                              onPressed: onConnectAccounts,
                              icon: const Icon(Icons.tune_rounded, size: 19),
                            ),
                          ],
                        ),
                      ),
                    if (savedGames.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      LotusSectionHeader(
                        title: isAr
                            ? 'مبارياتك (${filteredGames.length}/${savedGames.length})'
                            : 'Your Games (${filteredGames.length}/${savedGames.length})',
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          isAr
                              ? 'فوز $totalWins • تعادل $totalDraws • خسارة $totalLosses'
                              : '$totalWins W • $totalDraws D • $totalLosses L',
                          key: const ValueKey('games_summary_strip'),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: Theme.of(context).hintColor,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            for (final item in [
                              ('all', isAr ? 'الكل' : 'All'),
                              ('won', isAr ? 'فوز' : 'Won'),
                              ('lost', isAr ? 'خسارة' : 'Lost'),
                              ('draw', isAr ? 'تعادل' : 'Draw'),
                            ])
                              Padding(
                                padding:
                                    const EdgeInsetsDirectional.only(end: 6),
                                child: ChoiceChip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(
                                    item.$2,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  selected: _resultFilter == item.$1,
                                  onSelected: (_) =>
                                      setState(() => _resultFilter = item.$1),
                                ),
                              ),
                            const SizedBox(width: 4),
                            ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                _platformFilter == 'all'
                                    ? (isAr ? 'المنصة: الكل' : 'Platform: All')
                                    : (_platformFilter == 'lichess'
                                        ? 'Lichess'
                                        : 'Chess.com'),
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected: _platformFilter != 'all',
                              onSelected: (_) => setState(() {
                                _platformFilter = switch (_platformFilter) {
                                  'all' => 'lichess',
                                  'lichess' => 'chesscom',
                                  _ => 'all',
                                };
                              }),
                            ),
                            const SizedBox(width: 4),
                            ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                _sortBy == 'latest'
                                    ? (isAr ? 'فرز: الأحدث' : 'Sort: Latest')
                                    : (isAr ? 'فرز: الأطول' : 'Sort: Longest'),
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected: _sortBy != 'latest',
                              onSelected: (_) => setState(
                                () => _sortBy =
                                    _sortBy == 'latest' ? 'longest' : 'latest',
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (filteredGames.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            isAr
                                ? 'لا توجد مباريات مطابقة لهذا الفلتر بعد'
                                : 'No games for this filter yet',
                            style: TextStyle(color: Theme.of(context).hintColor),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            if (savedGames.isNotEmpty && filteredGames.isNotEmpty)
              SliverList.builder(
                itemCount: filteredGames.length,
                itemBuilder: (context, index) {
                  final g = filteredGames[index];
                  final isFirst = index == 0;
                  final isLast = index == filteredGames.length - 1;
                  final isChessCom =
                      g.mode == 'chess.com' || g.mode == 'chesscom';
                  final borderRadius = BorderRadius.vertical(
                    top: isFirst ? const Radius.circular(18) : Radius.zero,
                    bottom: isLast ? const Radius.circular(18) : Radius.zero,
                  );
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      color: groupBg,
                      borderRadius: borderRadius,
                      border: Border(
                        left: BorderSide(color: groupBorderColor, width: 0.75),
                        right: BorderSide(color: groupBorderColor, width: 0.75),
                        top: isFirst
                            ? BorderSide(color: groupBorderColor, width: 0.75)
                            : BorderSide.none,
                        bottom: isLast
                            ? BorderSide(color: groupBorderColor, width: 0.75)
                            : BorderSide.none,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LotusListRow(
                          icon: g.mode == 'lichess'
                              ? Icons.public_rounded
                              : (isChessCom
                                  ? Icons.grid_view_rounded
                                  : Icons.sports_esports_outlined),
                          title: g.title,
                          subtitle:
                              '${g.result} • ${_formatMoveCount(g.moveCount, isAr)}',
                          trailingText: isAr ? 'تحليل' : 'Review',
                          onTap: () => onAnalyzeSample(g.pgn),
                        ),
                        if (!isLast)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(start: 60),
                            child: Divider(
                              height: 0.7,
                              thickness: 0.7,
                              color: rowDividerColor,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            SliverPadding(
              padding: const EdgeInsets.only(top: 24, bottom: 36),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LotusSectionHeader(title: s.loadSampleGame),
                    LotusGroupedList(
                      children: masterGames.take(10).map((g) {
                        return LotusListRow(
                          icon: Icons.history_edu_outlined,
                          title: g.title(isAr),
                          subtitle: g.subtitle(isAr),
                          onTap: () => onAnalyzeSample(g.pgn),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccuracyPill extends StatelessWidget {
  const _AccuracyPill({
    required this.label,
    required this.accuracy,
    required this.isWhite,
  });

  final String label;
  final double accuracy;
  final bool isWhite;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: isWhite ? const Color(0xFFF3F4F6) : const Color(0xFF1F2937),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: Colors.grey.withValues(alpha: 0.45)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              Text(
                '${accuracy.toStringAsFixed(1)}%',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LotusAccuracyPopupCard extends StatelessWidget {
  const _LotusAccuracyPopupCard({
    required this.report,
    required this.side,
    required this.maxWidth,
    required this.isAr,
    this.onShare,
    this.onShareWebLink,
  });

  final GameReviewReport report;
  final Side side;
  final double maxWidth;
  final bool isAr;
  final VoidCallback? onShare;
  final VoidCallback? onShareWebLink;

  static const _orderedClasses = <MoveClassification>[
    MoveClassification.book,
    MoveClassification.brilliant,
    MoveClassification.great,
    MoveClassification.best,
    MoveClassification.good,
    MoveClassification.inaccuracy,
    MoveClassification.mistake,
    MoveClassification.blunder,
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final acc = side == Side.white ? report.whiteAccuracy : report.blackAccuracy;
    final cardBg = isDark ? AppColors.darkSurface : Colors.white;
    final headerBg = isDark
        ? AppColors.lotusExplanationBarDark
        : AppColors.lotusExplanationBarLight;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    return Material(
      color: Colors.transparent,
      child: Container(
        width: maxWidth,
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.22),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
            Container(
              width: double.infinity,
              color: headerBg,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              child: Column(
                children: [
                  Text(
                    '${acc.toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: isDark ? AppColors.darkText : AppColors.lightText,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    isAr
                        ? 'دقتك • الأداء التقديري ${report.performanceEloFor(side)} Elo'
                        : 'Your Accuracy • Est. ${report.performanceEloFor(side)} Elo',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < _orderedClasses.length; i++) ...[
                    if (i == 4) const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3.5),
                      child: Row(
                        children: [
                          LotusMoveClassCircle(
                            classification: _orderedClasses[i],
                            size: 21,
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 24,
                            child: Text(
                              '${report.countFor(side, _orderedClasses[i])}',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: _orderedClasses[i].color,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _orderedClasses[i].lotusLabel(isAr),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (onShare != null) ...[
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: onShare,
                      icon: const Icon(Icons.ios_share_rounded, size: 16),
                      label: Text(
                        isAr ? 'مشاركة بطاقة الدقة' : 'Share Accuracy Card',
                      ),
                    ),
                  ],
                  if (onShareWebLink != null)
                    TextButton.icon(
                      onPressed: onShareWebLink,
                      icon: const Icon(Icons.link_rounded, size: 16),
                      label: Text(
                        isAr ? 'رابط ويب تفاعلي' : 'Share Web Link',
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

class _EvalChart extends StatelessWidget {
  const _EvalChart({
    required this.report,
    required this.selectedPly,
    required this.onSelectPly,
  });

  final GameReviewReport report;
  final int selectedPly;
  final ValueChanged<int> onSelectPly;

  static final Expando<List<FlSpot>> _spotsCache =
      Expando<List<FlSpot>>('evalChartSpots');

  static double _toChartY(EngineEvaluation ev) {
    final pawns = ev.effectiveCentipawns() / 100.0;
    return pawns.clamp(-6.0, 6.0);
  }

  static List<FlSpot> _spotsFor(GameReviewReport report) {
    final cached = _spotsCache[report];
    if (cached != null) return cached;
    final spots = List<FlSpot>.unmodifiable([
      FlSpot(0, _toChartY(report.initialEval)),
      ...report.moves.map(
        (m) => FlSpot(m.ply.toDouble(), _toChartY(m.evalAfter)),
      ),
    ]);
    _spotsCache[report] = spots;
    return spots;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final spots = _spotsFor(report);
    final totalPlies = report.moves.length;

    void scrubAt(double dx, double width) {
      if (width <= 0 || totalPlies <= 0) return;
      final nextPly = (dx / width * totalPlies).round().clamp(0, totalPlies);
      if (nextPly != selectedPly) {
        appHapticFromContext(context, AppHapticKind.selection);
        onSelectPly(nextPly);
      }
    }

    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return LayoutBuilder(
      builder: (context, constraints) {
        final chartWidth = constraints.maxWidth;
        return Semantics(
          label: isAr
              ? 'رسم التقييم، اسحب أو اضغط للانتقال بين النقلات'
              : 'Evaluation chart, tap or drag to scrub moves',
          slider: true,
          value: '$selectedPly / $totalPlies',
          child: GestureDetector(
            key: const ValueKey('review_eval_chart_scrub'),
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => scrubAt(d.localPosition.dx, chartWidth),
            onHorizontalDragUpdate: (d) =>
                scrubAt(d.localPosition.dx, chartWidth),
            child: RepaintBoundary(
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: totalPlies.toDouble(),
                minY: -6.2,
                maxY: 6.2,
                gridData: const FlGridData(show: false),
                titlesData: const FlTitlesData(show: false),
                borderData: FlBorderData(show: false),
                extraLinesData: ExtraLinesData(
                  horizontalLines: [
                    HorizontalLine(
                      y: 0,
                      color: Colors.grey.withValues(alpha: 0.35),
                      strokeWidth: 0.9,
                    ),
                  ],
                  verticalLines: [
                    VerticalLine(
                      x: selectedPly.toDouble(),
                      color: Colors.grey.withValues(alpha: 0.55),
                      strokeWidth: 1.2,
                    ),
                  ],
                ),
                lineTouchData: const LineTouchData(
                  enabled: false,
                  handleBuiltInTouches: false,
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: false,
                    color: Theme.of(context).colorScheme.primary,
                    barWidth: 1.6,
                    dotData: const FlDotData(show: false),
                    belowBarData: BarAreaData(
                      show: true,
                      cutOffY: 0,
                      applyCutOffY: true,
                      color: Colors.white.withValues(alpha: isDark ? 0.14 : 0.48),
                    ),
                    aboveBarData: BarAreaData(
                      show: true,
                      cutOffY: 0,
                      applyCutOffY: true,
                      color: isDark
                          ? const Color(0xFF0A1219).withValues(alpha: 0.85)
                          : const Color(0xFF334155).withValues(alpha: 0.34),
                    ),
                  ),
                ],
              ),
            ),
            ),
          ),
        );
      },
    );
  }
}



