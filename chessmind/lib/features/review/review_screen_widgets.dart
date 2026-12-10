part of 'review_screen.dart';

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
                const Icon(
                  Icons.insights_rounded,
                  size: 18,
                  color: AppColors.sky,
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
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.emerald,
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
                  avatar: const Icon(
                    Icons.local_fire_department_rounded,
                    size: 15,
                    color: AppColors.amber,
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
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.emerald,
                ),
              ),
            ],
            if (weakest != null) ...[
              const SizedBox(height: 3),
              Text(
                isAr
                    ? 'أضعف افتتاح (أولوية تدريب): ${weakest.name} (${weakest.winRate}% • ${weakest.games} مباريات)'
                    : 'Weakest Opening (Focus): ${weakest.name} (${weakest.winRate}% • ${weakest.games}g)',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.coral,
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
    final onOpenImport = widget.onOpenImport;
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

    // Local Overall Analysis (Rivals & Best Wins computed offline via Rust/Dart)
    OnlineBatchAnalytics? batchAnalytics;
    final primaryHandle = lichessUser.trim().isNotEmpty
        ? lichessUser.trim()
        : chessComUser.trim();
    if (primaryHandle.isNotEmpty && savedGames.isNotEmpty) {
      final allLinkedLower = <String>{
        if (lichessUser.trim().isNotEmpty) lichessUser.trim().toLowerCase(),
        if (chessComUser.trim().isNotEmpty) chessComUser.trim().toLowerCase(),
      };
      final mapped = savedGames.take(60).map((g) {
        final opMatch = RegExp(r'\[Opening\s+"([^"]+)"\]').firstMatch(g.pgn);
        final wElo = int.tryParse(
          RegExp(r'\[WhiteElo\s+"(\d+)"\]').firstMatch(g.pgn)?.group(1) ?? '',
        );
        final bElo = int.tryParse(
          RegExp(r'\[BlackElo\s+"(\d+)"\]').firstMatch(g.pgn)?.group(1) ?? '',
        );
        final normWhite = allLinkedLower.contains(g.white.trim().toLowerCase())
            ? primaryHandle
            : g.white;
        final normBlack = allLinkedLower.contains(g.black.trim().toLowerCase())
            ? primaryHandle
            : g.black;
        return OnlineImportedGame(
          id: g.id,
          source: g.mode,
          white: normWhite,
          black: normBlack,
          whiteRating: wElo,
          blackRating: bElo,
          result: g.result,
          timeClass: 'rapid',
          openingName: opMatch?.group(1),
          playedAtIso: g.playedAtIso,
          pgn: g.pgn,
          moveCount: g.moveCount,
        );
      }).toList(growable: false);
      batchAnalytics = OnlineAnalyticsService.analyzeImportedGames(
        mapped,
        username: primaryHandle,
      );
    }

    return WideReadingColumn(
      maxWidth: 760,
      horizontalPadding: 20,
      child: RefreshIndicator(
        onRefresh: () async {
          await onSyncNow();
        },
        child: ListView(
          padding: const EdgeInsets.only(top: 10, bottom: 36),
          children: [
            if (errorKey != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.coral.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  s.invalidPgn,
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
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 20,
                      color: AppColors.emerald,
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
                                : (isAr
                                    ? 'المزامنة التلقائية مفعّلة عند فتح التطبيق ✓'
                                    : 'Auto-sync active on app launch ✓'),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: Theme.of(context).hintColor,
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
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded, size: 19),
                    ),
                    IconButton(
                      tooltip: isAr ? 'إدارة الحسابات' : 'Manage Accounts',
                      onPressed: onConnectAccounts,
                      icon: const Icon(Icons.tune_rounded, size: 19),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onOpenImport,
              icon: const Icon(Icons.upload_file_outlined, size: 18),
              label: Text(s.importPgn),
            ),

            // Lotus Smart Summary Card computed from synced Chess.com / Lichess games
            Builder(
              builder: (context) {
                final summary = PlayerCalibrationService.analyzeSavedGames(
                  savedGames,
                  usernames: {lichessUser, chessComUser},
                );
                if (summary == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: _SyncedGamesInsightCard(
                    summary: summary,
                    isAr: isAr,
                    onTrainOpenings: () => context.push('/openings'),
                    onDrillMistakes: () => context.push('/flashcards'),
                  ),
                );
              },
            ),

            Builder(
              builder: (context) {
                final openingSummary = LocalOpeningStatsHelper.summarize(
                  savedGames,
                  ecoDb: widget.ecoDb,
                  userHandles: {lichessUser, chessComUser},
                );
                if (openingSummary == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: LotusElevatedCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          isAr
                              ? 'أقوى وأضعف افتتاحياتك (${openingSummary.totalGamesAnalyzed} مباراة)'
                              : 'Your Openings Performance (${openingSummary.totalGamesAnalyzed} games)',
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _LocalOpeningStatTile(
                                label: isAr ? 'الأقوى' : 'Strongest',
                                opening: openingSummary.strongest.name,
                                detail:
                                    '${openingSummary.strongest.winRatePct.round()}% (${openingSummary.strongest.games})',
                                color: AppColors.emerald,
                              ),
                            ),
                            if (openingSummary.weakest != null) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: _LocalOpeningStatTile(
                                  label: isAr ? 'تحتاج تحسين' : 'Needs Work',
                                  opening: openingSummary.weakest!.name,
                                  detail:
                                      '${openingSummary.weakest!.winRatePct.round()}% (${openingSummary.weakest!.games})',
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

            if (batchAnalytics != null &&
                (batchAnalytics.bestWins.isNotEmpty ||
                    batchAnalytics.rivals.isNotEmpty ||
                    batchAnalytics.longestWinStreak >= 2)) ...[
              const SizedBox(height: 14),
              LotusElevatedCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isAr ? 'تحليل المباراة وأبرز الأرقام' : 'Overall Game Analysis',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            '${batchAnalytics.wins} ${isAr ? 'فوز' : 'W'} • ${batchAnalytics.draws} ${isAr ? 'تعادل' : 'D'} • ${batchAnalytics.losses} ${isAr ? 'خسارة' : 'L'} (${batchAnalytics.winRatePct.round()}%)',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (batchAnalytics.longestWinStreak >= 2)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              '${isAr ? 'أطول سلسلة انتصارات' : 'Longest Win Streak'}: ${batchAnalytics.longestWinStreak}',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                      ],
                    ),
                    if (batchAnalytics.bestWins.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        '${isAr ? 'أفضل الانتصارات' : 'Best Wins'}: ${batchAnalytics.bestWins.first['opponent']} (${batchAnalytics.bestWins.first['opponent_elo']})',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.emerald,
                        ),
                      ),
                    ],
                    if (batchAnalytics.rivals.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${isAr ? 'منافسوك' : 'Your Rivals'}: ${batchAnalytics.rivals.take(2).map((r) => '${r['opponent']} (${r['wins']}W-${r['losses']}L)').join(' • ')}',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).hintColor,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],

            if (savedGames.isNotEmpty) ...[
              const SizedBox(height: 20),
              LotusSectionHeader(
                title: isAr
                    ? 'مبارياتك (${filteredGames.length}/${savedGames.length})'
                    : 'Your Games (${filteredGames.length}/${savedGames.length})',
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
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(item.$2, style: const TextStyle(fontSize: 12)),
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
                        () => _sortBy = _sortBy == 'latest' ? 'longest' : 'latest',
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
                )
              else
                LotusGroupedList(
                  children: filteredGames.take(50).map((g) {
                    final isChessCom =
                        g.mode == 'chess.com' || g.mode == 'chesscom';
                    return LotusListRow(
                      icon: g.mode == 'lichess'
                          ? Icons.public_rounded
                          : (isChessCom
                              ? Icons.grid_view_rounded
                              : Icons.sports_esports_outlined),
                      title: g.title,
                      subtitle: '${g.result} • ${g.moveCount} ${s.movesLabel}',
                      trailingText: isAr ? 'تحليل' : 'Review',
                      onTap: () => onAnalyzeSample(g.pgn),
                    );
                  }).toList(),
                ),
            ],

            const SizedBox(height: 24),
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
    );
  }
}

class _SyncedGamesInsightCard extends StatelessWidget {
  const _SyncedGamesInsightCard({
    required this.summary,
    required this.isAr,
    required this.onTrainOpenings,
    required this.onDrillMistakes,
  });

  final SyncedGamesSummary summary;
  final bool isAr;
  final VoidCallback onTrainOpenings;
  final VoidCallback onDrillMistakes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    final total = math.max(1, summary.totalGames);
    final winFlex = math.max(0, (summary.wins * 100 / total).round());
    final drawFlex = math.max(0, (summary.draws * 100 / total).round());
    final lossFlex = math.max(0, 100 - winFlex - drawFlex);

    return LotusElevatedCard(
      padding: const EdgeInsets.all(16),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.insights_rounded,
                size: 18,
                color: AppColors.emerald,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr
                      ? 'ملخّص أدائك (${summary.totalGames} مباراة)'
                      : 'Performance Summary (${summary.totalGames} games)',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.emerald.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  isAr ? 'فوز ${summary.winRate}%' : '${summary.winRate}% Win',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.emerald,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // W / D / L sleek proportion bar
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 6,
              child: Row(
                children: [
                  if (winFlex > 0)
                    Expanded(
                      flex: winFlex,
                      child: Container(color: AppColors.emerald),
                    ),
                  if (drawFlex > 0)
                    Expanded(
                      flex: drawFlex,
                      child: Container(
                        color: muted.withValues(alpha: 0.45),
                      ),
                    ),
                  if (lossFlex > 0)
                    Expanded(
                      flex: lossFlex,
                      child: Container(
                        color: AppColors.coral.withValues(alpha: 0.75),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isAr
                ? '${summary.wins} فوز • ${summary.draws} تعادل • ${summary.losses} خسارة  |  الأبيض ${summary.whiteWinRate}% • الأسود ${summary.blackWinRate}%'
                : '${summary.wins}W • ${summary.draws}D • ${summary.losses}L  |  White ${summary.whiteWinRate}% • Black ${summary.blackWinRate}%',
            style: theme.textTheme.bodySmall?.copyWith(
              color: muted,
              fontSize: 11.5,
            ),
          ),
          if (summary.strongestOpening != null ||
              summary.weakestOpening != null) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
          ],
          if (summary.strongestOpening != null)
            Row(
              children: [
                const Icon(
                  Icons.trending_up_rounded,
                  size: 16,
                  color: AppColors.emerald,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    isAr
                        ? 'أقوى افتتاح: ${summary.strongestOpening!.name} (${summary.strongestOpening!.winRate}% • ${summary.strongestOpening!.games})'
                        : 'Strongest: ${summary.strongestOpening!.name} (${summary.strongestOpening!.winRate}% • ${summary.strongestOpening!.games}g)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          if (summary.weakestOpening != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(
                  Icons.trending_down_rounded,
                  size: 16,
                  color: AppColors.amber,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    isAr
                        ? 'يحتاج تدريب: ${summary.weakestOpening!.name} (${summary.weakestOpening!.winRate}% • ${summary.weakestOpening!.games})'
                        : 'Focus area: ${summary.weakestOpening!.name} (${summary.weakestOpening!.winRate}% • ${summary.weakestOpening!.games}g)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: onTrainOpenings,
                  icon: const Icon(Icons.menu_book_outlined, size: 16),
                  label: Text(
                    isAr ? 'الافتتاحيات' : 'Openings',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onDrillMistakes,
                  icon: const Icon(Icons.style_outlined, size: 16),
                  label: Text(
                    isAr ? 'أخطائي' : 'Mistakes',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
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
                  color: AppColors.emerald,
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

    return RepaintBoundary(
      child: LineChart(
        LineChartData(
        minX: 0,
        maxX: report.moves.length.toDouble(),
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
        lineTouchData: LineTouchData(
          handleBuiltInTouches: true,
          touchCallback: (event, response) {
            final spot = response?.lineBarSpots?.firstOrNull;
            if (spot != null) {
              final nextPly = spot.x.round();
              if (nextPly != selectedPly) {
                onSelectPly(nextPly);
              }
            }
          },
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
              color: const Color(0xFF0A1219).withValues(alpha: isDark ? 0.85 : 0.94),
            ),
          ),
        ],
      ),
      ),
    );
  }
}


class _LocalOpeningStatTile extends StatelessWidget {
  const _LocalOpeningStatTile({
    required this.label,
    required this.opening,
    required this.detail,
    required this.color,
  });

  final String label;
  final String opening;
  final String detail;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
              Text(
                detail,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            opening,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
