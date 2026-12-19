part of 'openings_screen.dart';

// ===========================================================================
// Training widgets: piles, ranks, session chooser/summary, crushing lines,
// "my repertoire from my games".
// ===========================================================================

String _enCount(int n, String noun) => n == 1 ? '1 $noun' : '$n ${noun}s';

String _enTimes(int n) => n == 1 ? 'once' : '$n times';

String _durationLabel(Duration d, bool isAr) {
  if (d.isNegative || d.inMinutes < 1) return isAr ? 'الآن' : 'now';
  if (d.inMinutes < 60) {
    return isAr ? '${d.inMinutes} د' : '${d.inMinutes}m';
  }
  if (d.inHours < 48) return isAr ? '${d.inHours} س' : '${d.inHours}h';
  return isAr ? '${d.inDays} ي' : '${d.inDays}d';
}

/// Position counts per pile over the learned repertoire (+ NEW lines).
({int fresh, int mistake, int unsure, int done}) _pileCounts(OpeningsState s) {
  final seen = <String>{};
  var mistake = 0, unsure = 0, done = 0;
  for (final l in s.trainedLines) {
    for (final p in userPositionsOfLine(l)) {
      if (!seen.add(p.fen4)) continue;
      final c = s.deck[p.fen4];
      switch (c?.pile ?? FlashPile.fresh) {
        case FlashPile.mistake:
          mistake++;
        case FlashPile.unsure:
          unsure++;
        case FlashPile.done:
          done++;
        case FlashPile.fresh:
          break;
      }
    }
  }
  return (fresh: s.newLines.length, mistake: mistake, unsure: unsure, done: done);
}

Color _pileColor(FlashPile p) => switch (p) {
      FlashPile.fresh => AppColors.sky,
      FlashPile.mistake => AppColors.coral,
      FlashPile.unsure => AppColors.amber,
      FlashPile.done => AppColors.emerald,
    };

class _PilesStrip extends StatelessWidget {
  const _PilesStrip({required this.oState, required this.isAr});

  final OpeningsState oState;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final c = _pileCounts(oState);
    final items = [
      (isAr ? 'خطوط جديدة' : 'New lines', c.fresh, FlashPile.fresh),
      (FlashPile.mistake.label(isAr), c.mistake, FlashPile.mistake),
      (FlashPile.unsure.label(isAr), c.unsure, FlashPile.unsure),
      (FlashPile.done.label(isAr), c.done, FlashPile.done),
    ];
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: _StatPill(
              label: items[i].$1,
              value: '${items[i].$2}',
              color: _pileColor(items[i].$3),
            ),
          ),
        ],
      ],
    );
  }
}

class _OpeningRankCard extends ConsumerWidget {
  const _OpeningRankCard({required this.isAr});

  final bool isAr;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final oState = ref.watch(openingsControllerProvider);
    final ctrl = ref.read(openingsControllerProvider.notifier);
    final ranks = ctrl.openingRanks;
    final cur = kOpeningRankTiers[ranks.rank];
    final next = kOpeningRankTiers[ranks.nextRank];
    final certified =
        ranks.rank > 0 && oState.rankTestPassedRank >= ranks.rank;
    final hint = Theme.of(context).hintColor;
    final pool = ctrl.rankTestPool().length;
    final fail = oState.rankTestLastFail;
    Duration? cooldown;
    if (fail != null) {
      final left = kRankTestFailCooldown -
          DateTime.now().toUtc().difference(fail.toUtc());
      if (!left.isNegative) cooldown = left;
    }
    final canTest = ctrl.canStartRankTest;

    return LotusElevatedCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  Icons.workspace_premium_rounded,
                  color: AppColors.amber,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${isAr ? 'رتبة الافتتاحيات' : 'Opening rank'}: ${cur.label(isAr)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ranks.isMax
                          ? (isAr
                              ? 'وصلت إلى أعلى رتبة في الافتتاحيات!'
                              : 'You reached the highest opening rank!')
                          : (isAr
                              ? 'التالية: ${next.label(isAr)} — أبيض ${math.min(ranks.whiteAtNext(), 1)}/1 • أسود ${math.min(ranks.blackAtNext(), 2)}/2'
                              : 'Next: ${next.label(isAr)} — White ${math.min(ranks.whiteAtNext(), 1)}/1 • Black ${math.min(ranks.blackAtNext(), 2)}/2'),
                      style: TextStyle(fontSize: 11.5, color: hint),
                    ),
                  ],
                ),
              ),
              if (certified)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.emerald.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isAr ? 'مُعتمدة' : 'Certified',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.emerald,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isAr
                ? 'كل افتتاحية تكسب رتبتها بتعلّم أهم مواقفها (بثقة 24 ساعة أو أكثر). ترتفع رتبتك العامة عندما تصل افتتاحية واحدة بالأبيض وافتتاحيتان بالأسود إلى الرتبة التالية.'
                : 'Each opening earns its rank by learning its top-N positions (24h confidence or more). Your overall rank goes up once one White and two Black openings reach the next rank.',
            style: TextStyle(fontSize: 11.5, color: hint, height: 1.35),
          ),
          if (ranks.systems.isNotEmpty)
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                key: const ValueKey('opening_rank_systems'),
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                title: Text(
                  isAr
                      ? 'رتب افتتاحياتك (${ranks.systems.length})'
                      : 'Your openings (${ranks.systems.length})',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                children: [
                  for (final sys in ranks.systems.take(12))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(
                            Icons.circle,
                            size: 10,
                            color: sys.side == Side.white
                                ? Colors.white
                                : Colors.black87,
                            shadows: const [
                              Shadow(color: Colors.grey, blurRadius: 2),
                            ],
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  sys.name(isAr),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  _systemProgressText(sys),
                                  style: TextStyle(fontSize: 11, color: hint),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            kOpeningRankTiers[sys.rank].label(isAr),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.amber,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            key: const ValueKey('opening_rank_test_button'),
            onPressed: canTest ? ctrl.startRankTest : null,
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: Text(
              pool < kRankTestMinPositions
                  ? (isAr ? 'اختبار الرتبة' : 'Rank test')
                  : (isAr
                      ? 'اختبار الرتبة (${math.min(pool, kRankTestMaxPositions)} موقفاً)'
                      : 'Rank test (${math.min(pool, kRankTestMaxPositions)} positions)'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            cooldown != null
                ? (isAr
                    ? 'لم تنجح في الاختبار الأخير. متاح مجدداً بعد ${_durationLabel(cooldown, true)}.'
                    : 'Last attempt failed. Available again in ${_durationLabel(cooldown, false)}.')
                : pool < kRankTestMinPositions
                    ? (isAr
                        ? 'تعلّم $kRankTestMinPositions مواقف على الأقل لفتح الاختبار ($pool حالياً).'
                        : 'Learn at least $kRankTestMinPositions positions to unlock the test ($pool so far).')
                    : (isAr
                        ? 'النجاح من 85%. نقاط الخبرة تُمنح مرة واحدة لكل رتبة جديدة.'
                        : 'Pass mark 85%. XP is granted once per new rank.'),
            style: TextStyle(fontSize: 11, color: hint),
          ),
        ],
      ),
    );
  }

  String _systemProgressText(OpeningSystemRank sys) {
    if (sys.rank >= kMaxOpeningRank) {
      return isAr ? 'أعلى رتبة' : 'Top rank';
    }
    final next = kOpeningRankTiers[sys.rank + 1].label(isAr);
    if (sys.missingPositionsForNext > 0) {
      return isAr
          ? '${sys.learnedPositions}/${sys.totalPositions} متقَن • أضف خطوطاً: ينقص ${sys.missingPositionsForNext} موقف لـ $next'
          : '${sys.learnedPositions}/${sys.totalPositions} learned • add lines: ${sys.missingPositionsForNext} more positions for $next';
    }
    return isAr
        ? '${sys.learnedPositions}/${sys.totalPositions} متقَن • ${sys.positionsToNext} موقف حتى $next'
        : '${sys.learnedPositions}/${sys.totalPositions} learned • ${sys.positionsToNext} positions to $next';
  }
}

class _SessionSummaryCard extends StatelessWidget {
  const _SessionSummaryCard({
    required this.summary,
    required this.isAr,
    required this.onDismiss,
  });

  final OpeningSessionSummary summary;
  final bool isAr;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    final delta = summary.masteryDelta;
    final isTest = summary.mode == OpeningSessionMode.rankTest;
    final next = summary.nextDueAt;
    final title = isTest
        ? (summary.rankTestPassed
            ? (isAr ? 'نجحت في اختبار الرتبة!' : 'Rank test passed!')
            : (isAr ? 'لم تنجح في اختبار الرتبة' : 'Rank test not passed'))
        : (isAr ? 'ملخص الجلسة' : 'Session summary');
    final color = isTest && !summary.rankTestPassed
        ? AppColors.coral
        : AppColors.emerald;
    return Container(
      key: const ValueKey('opening_session_summary'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                isTest ? Icons.fact_check_rounded : Icons.insights_rounded,
                color: color,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              IconButton(
                tooltip: isAr ? 'إغلاق' : 'Close',
                onPressed: onDismiss,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (isTest) ...[
            Text(
              isAr
                  ? 'النتيجة: ${summary.rankTestCorrect}/${summary.rankTestTotal} (المطلوب 85%)'
                  : 'Score: ${summary.rankTestCorrect}/${summary.rankTestTotal} (85% needed)',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              summary.rankTestPassed
                  ? (summary.rankTestXp > 0
                      ? (isAr
                          ? 'تم اعتماد رتبة ${kOpeningRankTiers[summary.rankTestRank].label(true)} و+${summary.rankTestXp} نقطة خبرة.'
                          : '${kOpeningRankTiers[summary.rankTestRank].label(false)} certified, +${summary.rankTestXp} XP.')
                      : (isAr
                          ? 'رتبتك معتمدة بالفعل؛ لا نقاط خبرة إضافية لهذه الرتبة.'
                          : 'Your rank is already certified; no extra XP for this rank.'))
                  : (isAr
                      ? 'راجع مواقف الأخطاء ثم أعد المحاولة بعد 24 ساعة.'
                      : 'Review your Mistake pile and try again in 24 hours.'),
              style: TextStyle(fontSize: 12, color: hint),
            ),
          ] else ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _summaryChip(
                  isAr ? 'خطوط جديدة' : 'New learned',
                  '${summary.newLinesLearned}',
                  AppColors.sky,
                ),
                _summaryChip(
                  isAr ? 'خطوط مُراجعة' : 'Lines trained',
                  '${summary.linesTrained}',
                  AppColors.emerald,
                ),
                _summaryChip(
                  isAr ? 'مواقف مُقيَّمة' : 'Positions graded',
                  '${summary.positionsReviewed}',
                  AppColors.amber,
                ),
                _summaryChip(
                  isAr ? 'أخطاء' : 'Mistakes',
                  '${summary.mistakes}',
                  AppColors.coral,
                ),
                _summaryChip(
                  isAr ? 'تغيّر الإتقان' : 'Mastery change',
                  delta >= 0 ? '+$delta' : '$delta',
                  delta >= 0 ? AppColors.emerald : AppColors.coral,
                ),
              ],
            ),
            if (next != null) ...[
              const SizedBox(height: 8),
              Text(
                isAr
                    ? 'المراجعة القادمة بعد ${_durationLabel(next.difference(DateTime.now().toUtc()), true)}'
                    : 'Next review in ${_durationLabel(next.difference(DateTime.now().toUtc()), false)}',
                style: TextStyle(fontSize: 12, color: hint),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _summaryChip(String label, String value, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          '$label: $value',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// Crushing lines sheet
// ---------------------------------------------------------------------------

class _CrushingLinesSheet extends ConsumerStatefulWidget {
  const _CrushingLinesSheet();

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => const _CrushingLinesSheet(),
      );

  @override
  ConsumerState<_CrushingLinesSheet> createState() =>
      _CrushingLinesSheetState();
}

class _CrushingLinesSheetState extends ConsumerState<_CrushingLinesSheet> {
  Side? _side;

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(settingsProvider).isArabic;
    final s = AppStrings.of(isAr);
    final oState = ref.watch(openingsControllerProvider);
    final ctrl = ref.read(openingsControllerProvider.notifier);
    final hint = Theme.of(context).hintColor;
    final lines = kCrushingLines
        .where((l) => _side == null || l.side == _side)
        .toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Row(
            children: [
              const Icon(Icons.flash_on_rounded, color: AppColors.coral),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  crushingIntroTitle(isAr),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            crushingIntroBody(isAr),
            style: TextStyle(fontSize: 12.5, color: hint, height: 1.4),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text('${s.allThemes} (${kCrushingLines.length})'),
                selected: _side == null,
                onSelected: (_) => setState(() => _side = null),
              ),
              ChoiceChip(
                label: Text(s.white),
                selected: _side == Side.white,
                onSelected: (_) => setState(() => _side = Side.white),
              ),
              ChoiceChip(
                label: Text(s.black),
                selected: _side == Side.black,
                onSelected: (_) => setState(() => _side = Side.black),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final c in lines) ...[
            Builder(
              builder: (context) {
                final asLine = c.toOpeningLine();
                final inRep = asLine != null &&
                    oState.repertoireLines.any(
                      (l) =>
                          l.side == asLine.side &&
                          l.movesUci.join(' ') == asLine.movesUci.join(' '),
                    );
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.coral.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          _EcoBadge(eco: c.eco, side: c.side),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              c.name(isAr),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          Text(
                            isAr
                                ? 'يحسم في ${c.moveCount} نقلات'
                                : 'Wins in ${c.moveCount} moves',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.coral,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        c.intro(isAr),
                        style: const TextStyle(fontSize: 12.5, height: 1.4),
                      ),
                      const SizedBox(height: 6),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          _formatSanLine(c.san),
                          style: TextStyle(fontSize: 11.5, color: hint),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: FilledButton.icon(
                          onPressed: asLine == null
                              ? null
                              : () {
                                  final id = ctrl.addLineToRepertoire(asLine);
                                  final line = ref
                                      .read(openingsControllerProvider)
                                      .repertoireLines
                                      .firstWhere(
                                        (l) => l.id == id,
                                        orElse: () => asLine,
                                      );
                                  Navigator.of(context).pop();
                                  ctrl.startLearnLine(line);
                                },
                          icon: Icon(
                            inRep
                                ? Icons.replay_rounded
                                : Icons.school_rounded,
                            size: 18,
                          ),
                          label: Text(
                            inRep
                                ? (isAr ? 'تدرّب عليه' : 'Practice')
                                : (isAr ? 'تعلّم وأضف لافتتاحياتي' : 'Learn & add'),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// "My repertoire from my games"
// ---------------------------------------------------------------------------

class _RepertoireFromGamesSheet extends ConsumerStatefulWidget {
  const _RepertoireFromGamesSheet();

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => const _RepertoireFromGamesSheet(),
      );

  @override
  ConsumerState<_RepertoireFromGamesSheet> createState() =>
      _RepertoireFromGamesSheetState();
}

class _RepertoireFromGamesSheetState
    extends ConsumerState<_RepertoireFromGamesSheet> {
  String? _key;
  RepertoireFromGamesReport _report = RepertoireFromGamesReport.empty;
  final Set<String> _added = <String>{};

  RepertoireFromGamesReport _ensureReport(
    List<SavedGame> games,
    Set<String> handles,
    List<OpeningLine> repertoire,
  ) {
    final key =
        '${games.length}|${games.isNotEmpty ? games.first.id : ''}|${handles.join(',')}|${repertoire.length}';
    if (_key != key) {
      _key = key;
      _report = buildRepertoireFromGames(
        games: games,
        handles: handles,
        repertoire: repertoire,
      );
    }
    return _report;
  }

  void _add(OpeningLine? line, bool isAr) {
    if (line == null) return;
    final ctrl = ref.read(openingsControllerProvider.notifier);
    ctrl.addLineToRepertoire(line);
    setState(() => _added.add('${line.side.name}|${line.movesUci.join(' ')}'));
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          isAr
              ? 'أُضيف إلى افتتاحياتك — ستتعلمه في جلسة "اكتشف الجديد".'
              : 'Added to your repertoire — you will learn it in a "Discover new" session.',
        ),
      ),
    );
  }

  bool _isAdded(List<String> uci, Side side) =>
      _added.contains('${side.name}|${uci.join(' ')}');

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(settingsProvider).isArabic;
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(userStatsProvider);
    final oState = ref.watch(openingsControllerProvider);
    final ctrl = ref.read(openingsControllerProvider.notifier);
    final hint = Theme.of(context).hintColor;
    final handles = <String>{
      if (settings.lichessUsername.trim().isNotEmpty)
        settings.lichessUsername.trim(),
      if (settings.chessComUsername.trim().isNotEmpty)
        settings.chessComUsername.trim(),
    };
    final report = _ensureReport(
      stats.savedGames,
      handles,
      oState.repertoireLines,
    );
    String sideText(Side s) => s == Side.white
        ? (isAr ? 'بالأبيض' : 'as White')
        : (isAr ? 'بالأسود' : 'as Black');

    Widget section(String title, IconData icon, Color color) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        );

    Widget rowCard({
      required String title,
      required String subtitle,
      required String moves,
      required Widget action,
      Color? accent,
    }) =>
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: (accent ?? Theme.of(context).dividerColor)
                  .withValues(alpha: 0.5),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(subtitle, style: TextStyle(fontSize: 12, color: hint)),
              if (moves.isNotEmpty) ...[
                const SizedBox(height: 4),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    moves,
                    style: TextStyle(fontSize: 11.5, color: hint),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Align(alignment: AlignmentDirectional.centerEnd, child: action),
            ],
          ),
        );

    Widget addButton(List<String> uci, Side side, OpeningLine? Function() build) {
      final added = _isAdded(uci, side) ||
          oState.repertoireLines.any(
            (l) => l.side == side && l.movesUci.join(' ') == uci.join(' '),
          );
      return FilledButton.tonalIcon(
        onPressed: added ? null : () => _add(build(), isAr),
        icon: Icon(added ? Icons.check_rounded : Icons.add_rounded, size: 18),
        label: Text(
          added
              ? (isAr ? 'في افتتاحياتك' : 'In repertoire')
              : (isAr ? 'أضف لافتتاحياتي' : 'Add to repertoire'),
        ),
      );
    }

    final children = <Widget>[
      Row(
        children: [
          const Icon(Icons.auto_graph_rounded, color: AppColors.emerald),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isAr ? 'افتتاحياتي من مبارياتي' : 'My repertoire from my games',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        isAr
            ? 'نحلل مبارياتك المستوردة: ماذا تلعب فعلاً، أين تخسر أكثر، وأين تخرج عن افتتاحياتك. أضف أي خط بلمسة واحدة.'
            : 'We analyse your imported games: what you actually play, where you lose most, and where you leave your repertoire. Add any line with one tap.',
        style: TextStyle(fontSize: 12.5, color: hint, height: 1.4),
      ),
    ];

    if (report.gamesAnalyzed == 0) {
      children.addAll([
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Theme.of(context).dividerColor),
          ),
          child: Column(
            children: [
              Icon(Icons.cloud_download_outlined, size: 34, color: hint),
              const SizedBox(height: 8),
              Text(
                stats.savedGames.isEmpty
                    ? (isAr
                        ? 'لا توجد مباريات بعد. استورد مبارياتك من Lichess أو Chess.com.'
                        : 'No games yet. Import your games from Lichess or Chess.com.')
                    : (isAr
                        ? 'لم نتعرف على لونك في ${report.gamesSkipped} مباراة. اربط حسابك ليُعرف اسمك.'
                        : 'Could not tell your colour in ${report.gamesSkipped} games. Link your account so we know your name.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: hint),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () => ConnectAccountsSheet.show(context),
                icon: const Icon(Icons.link_rounded, size: 18),
                label: Text(isAr ? 'استيراد مبارياتي' : 'Import my games'),
              ),
            ],
          ),
        ),
      ]);
    } else {
      final total = report.gamesAnalyzed;
      final score = total == 0
          ? 0
          : (((report.wins + 0.5 * report.draws) * 100) / total).round();
      children.addAll([
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _StatPill(
                label: isAr ? 'مباريات' : 'Games',
                value: '$total',
                color: AppColors.sky,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _StatPill(
                label: isAr ? 'فوز/تعادل/خسارة' : 'W/D/L',
                value: '${report.wins}/${report.draws}/${report.losses}',
                color: AppColors.emerald,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _StatPill(
                label: isAr ? 'النتيجة' : 'Score',
                value: '$score%',
                color: AppColors.amber,
              ),
            ),
          ],
        ),
      ]);

      final weakest = report.weakest.take(4).toList();
      if (weakest.isNotEmpty) {
        children.add(
          section(
            isAr ? 'أين تخسر أكثر' : 'Where you lose most',
            Icons.trending_down_rounded,
            AppColors.coral,
          ),
        );
        for (final sys in weakest) {
          final name = sys.label.isEmpty
              ? _formatSanLine(sys.baseSan)
              : (isAr ? translateOpeningNameToArabic(sys.label) : sys.label);
          children.add(
            rowCard(
              accent: AppColors.coral,
              title: '$name ${sideText(sys.side)}',
              subtitle: isAr
                  ? '${sys.games} مباراة • فوز ${sys.wins} • تعادل ${sys.draws} • خسارة ${sys.losses} • النتيجة ${sys.scorePct}%'
                  : '${_enCount(sys.games, 'game')} • ${sys.wins}W ${sys.draws}D ${sys.losses}L • score ${sys.scorePct}%',
              moves: _formatSanLine(sys.lineSan),
              action: sys.lineUci.isEmpty || sys.covered
                  ? Text(
                      sys.covered
                          ? (isAr ? 'مغطى في افتتاحياتك' : 'Covered by your repertoire')
                          : '',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.emerald,
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  : addButton(
                      sys.lineUci,
                      sys.side,
                      () => ctrl.buildPersonalLine(
                        movesUci: sys.lineUci,
                        side: sys.side,
                        nameEn: '${sys.label.isEmpty ? _formatSanLine(sys.baseSan) : sys.label} (${sys.side == Side.white ? 'White' : 'Black'})',
                        nameAr: '${sys.label.isEmpty ? _formatSanLine(sys.baseSan) : translateOpeningNameToArabic(sys.label)} (${sys.side == Side.white ? 'أبيض' : 'أسود'})',
                        eco: sys.eco,
                        ideaEn:
                            'From your games: ${sys.games} played, score ${sys.scorePct}%.',
                        ideaAr:
                            'من مبارياتك: ${sys.games} مباراة، النتيجة ${sys.scorePct}%.',
                      ),
                    ),
            ),
          );
        }
      }

      if (report.deviations.isNotEmpty) {
        children.add(
          section(
            isAr ? 'خرجت عن افتتاحياتك' : 'You left your repertoire',
            Icons.call_split_rounded,
            AppColors.amber,
          ),
        );
        for (final d in report.deviations.take(5)) {
          final prefix = _formatSanLine(d.prefixSan);
          final myLine = [...d.prefixUci, d.playedUci];
          children.add(
            rowCard(
              accent: AppColors.amber,
              title: isAr
                  ? 'النقلة ${d.moveNumber}: لعبت ${d.playedSan} بدل ${d.repertoireSan}'
                  : 'Move ${d.moveNumber}: you played ${d.playedSan} instead of ${d.repertoireSan}',
              subtitle: isAr
                  ? '${d.count} مرة • خسرت ${d.losses} منها ${sideText(d.side)}'
                  : '${_enTimes(d.count)} • lost ${d.losses} ${sideText(d.side)}',
              moves: prefix,
              action: Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () {
                      final target = oState.repertoireLines.where((l) {
                        if (l.side != d.side ||
                            l.movesUci.length <= d.prefixUci.length) {
                          return false;
                        }
                        for (var i = 0; i < d.prefixUci.length; i++) {
                          if (l.movesUci[i] != d.prefixUci[i]) return false;
                        }
                        return true;
                      }).firstOrNull;
                      if (target == null) return;
                      Navigator.of(context).pop();
                      ctrl.startLearnLine(target);
                    },
                    child: Text(isAr ? 'تدرّب على خطّي' : 'Drill my line'),
                  ),
                  addButton(
                    myLine,
                    d.side,
                    () => ctrl.buildPersonalLine(
                      movesUci: myLine,
                      side: d.side,
                      nameEn: 'My ${d.playedSan} (${d.side == Side.white ? 'White' : 'Black'})',
                      nameAr: 'نقلتي ${d.playedSan} (${d.side == Side.white ? 'أبيض' : 'أسود'})',
                    ),
                  ),
                ],
              ),
            ),
          );
        }
      }

      if (report.gaps.isNotEmpty) {
        children.add(
          section(
            isAr ? 'ثغرات في افتتاحياتك' : 'Gaps in your repertoire',
            Icons.help_outline_rounded,
            AppColors.sky,
          ),
        );
        for (final g in report.gaps.take(5)) {
          final reply = g.bestReply;
          final lineUci = reply == null ? g.prefixUci : [...g.prefixUci, reply.uci];
          children.add(
            rowCard(
              accent: AppColors.sky,
              title: isAr
                  ? 'الخصم لعب ${g.prefixSan.last} في النقلة ${g.moveNumber} ولم تكن مستعداً'
                  : 'Opponent played ${g.prefixSan.last} on move ${g.moveNumber} and you had no prepared answer',
              subtitle: isAr
                  ? '${g.count} مرة • خسرت ${g.losses}${reply != null ? ' • ردّك الأكثر: ${reply.san}' : ''}'
                  : '${_enTimes(g.count)} • lost ${g.losses}${reply != null ? ' • your usual reply: ${reply.san}' : ''}',
              moves: _formatSanLine(g.prefixSan),
              action: reply == null
                  ? const SizedBox.shrink()
                  : addButton(
                      lineUci,
                      g.side,
                      () => ctrl.buildPersonalLine(
                        movesUci: lineUci,
                        side: g.side,
                        nameEn: 'Answer to ${g.prefixSan.last} (${g.side == Side.white ? 'White' : 'Black'})',
                        nameAr: 'الرد على ${g.prefixSan.last} (${g.side == Side.white ? 'أبيض' : 'أسود'})',
                      ),
                    ),
            ),
          );
        }
      }

      final others = report.systems
          .where((s) => !weakest.contains(s) && s.lineUci.isNotEmpty)
          .take(6)
          .toList();
      if (others.isNotEmpty) {
        children.add(
          section(
            isAr ? 'افتتاحياتك الأكثر لعباً' : 'Your most played openings',
            Icons.star_outline_rounded,
            AppColors.emerald,
          ),
        );
        for (final sys in others) {
          final name = sys.label.isEmpty
              ? _formatSanLine(sys.baseSan)
              : (isAr ? translateOpeningNameToArabic(sys.label) : sys.label);
          children.add(
            rowCard(
              title: '$name ${sideText(sys.side)}',
              subtitle: isAr
                  ? '${sys.games} مباراة • النتيجة ${sys.scorePct}%'
                  : '${_enCount(sys.games, 'game')} • score ${sys.scorePct}%',
              moves: _formatSanLine(sys.lineSan),
              action: sys.covered
                  ? Text(
                      isAr ? 'مغطى في افتتاحياتك' : 'Covered by your repertoire',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.emerald,
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  : addButton(
                      sys.lineUci,
                      sys.side,
                      () => ctrl.buildPersonalLine(
                        movesUci: sys.lineUci,
                        side: sys.side,
                        nameEn: '${sys.label.isEmpty ? _formatSanLine(sys.baseSan) : sys.label} (${sys.side == Side.white ? 'White' : 'Black'})',
                        nameAr: '${sys.label.isEmpty ? _formatSanLine(sys.baseSan) : translateOpeningNameToArabic(sys.label)} (${sys.side == Side.white ? 'أبيض' : 'أسود'})',
                        eco: sys.eco,
                      ),
                    ),
            ),
          );
        }
      }
      if (report.gamesSkipped > 0) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              isAr
                  ? 'تم تجاهل ${report.gamesSkipped} مباراة لم نعرف فيها لونك.'
                  : '${report.gamesSkipped} games skipped because your colour was unknown.',
              style: TextStyle(fontSize: 11, color: hint),
            ),
          ),
        );
      }
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: children,
      ),
    );
  }
}

/// One quiet line under the training board: the idea of a move of the line
/// (see `training/move_ideas.dart`). During guided learning it explains the
/// move the arrow shows; otherwise the last move played, so it never gives
/// the answer away. Hidden in rank tests and when nothing certain is known.
class _MoveIdeaLine extends ConsumerWidget {
  const _MoveIdeaLine({required this.oState, required this.item});

  final OpeningsState oState;
  final FlashItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (item.mode == FlashItemMode.rankTest || oState.judging) {
      return const SizedBox.shrink();
    }
    final card = item.line;
    final explainNext = item.mode == FlashItemMode.learn &&
        oState.learnPhase == LearnPhase.guided &&
        oState.flashStatus == FlashStatus.playing &&
        oState.flashPos.turn == card.side;
    final idea = trainingMoveIdea(
      lineMovesUci: card.movesUci,
      cursor: oState.flashCursor,
      explainNextMove: explainNext,
    );
    if (idea == null) return const SizedBox.shrink();
    final settings = ref.watch(settingsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        idea.text(settings),
        key: const ValueKey('openings_move_idea'),
        style: TextStyle(fontSize: 12.5, height: 1.35, color: muted),
      ),
    );
  }
}
