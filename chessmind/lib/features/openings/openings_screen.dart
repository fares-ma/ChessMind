import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../../data/binary_opening_book.dart';
import '../../data/opening_stats_loader.dart';
import '../../data/openings_data.dart';
import 'dynamic_opening_course_service.dart';
import 'lichess_explorer_service.dart';
import 'openings_controller.dart';

class OpeningsScreen extends ConsumerStatefulWidget {
  const OpeningsScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<OpeningsScreen> createState() => _OpeningsScreenState();
}

class _OpeningsScreenState extends ConsumerState<OpeningsScreen> {
  String _catalogQuery = '';
  Side? _catalogSideFilter;
  Side? _repertoireSideFilter;
  bool _crushingOnlyFilter = false;
  ExplorerSource _explorerSource = ExplorerSource.offline;
  OpeningRatingBand _ratingBand = OpeningRatingBand.all;
  String? _deepStatsKey;
  OpeningPositionStats? _deepStats;
  int _deepFetchToken = 0;
  String? _liveStatsKey;
  OpeningPositionStats? _liveStats;
  bool _loadingLiveStats = false;
  int _liveFetchToken = 0;
  bool _showAdvancedStats = true;

  void _ensureDeepOfflineStats(
    OpeningsState oState,
    OpeningStatsDatabase statsDb,
  ) {
    final moves = oState.explorerMovesUci;
    final key = moves.join(' ');
    if (_deepStatsKey == key) return;
    final token = ++_deepFetchToken;
    statsDb.statsForPrefixAsync(moves).then((loaded) {
      if (!mounted || token != _deepFetchToken) return;
      if (oState.explorerMovesUci.join(' ') != key &&
          ref.read(openingsControllerProvider).explorerMovesUci.join(' ') != key) {
        return;
      }
      setState(() {
        _deepStatsKey = key;
        _deepStats = loaded;
      });
    });
  }

  Future<void> _selectExplorerSource(
    ExplorerSource source,
    OpeningsState oState,
    AppSettings settings,
  ) async {
    if (_explorerSource == source &&
        (source == ExplorerSource.offline ||
            _liveStatsKey == '${source.name}|${oState.explorerPos.fen}')) {
      return;
    }
    setState(() {
      _explorerSource = source;
      if (source == ExplorerSource.offline) {
        _loadingLiveStats = false;
      }
    });
    if (source != ExplorerSource.offline &&
        settings.lichessApiToken.trim().isNotEmpty) {
      await _fetchLiveExplorerStats(oState, settings, source: source);
    }
  }

  Future<void> _fetchLiveExplorerStats(
    OpeningsState oState,
    AppSettings settings, {
    ExplorerSource? source,
  }) async {
    final activeSource = source ?? _explorerSource;
    final tokenStr = settings.lichessApiToken.trim();
    if (activeSource == ExplorerSource.offline || tokenStr.isEmpty) {
      return;
    }
    final fen = oState.explorerPos.fen;
    final key = '${activeSource.name}|$fen';
    if (_liveStatsKey == key && _liveStats != null) return;

    final fetchToken = ++_liveFetchToken;
    if (mounted) {
      setState(() => _loadingLiveStats = true);
    }
    final result = await ref.read(lichessExplorerServiceProvider).fetchOnline(
          fen: fen,
          prefixUci: oState.explorerMovesUci,
          source: activeSource,
          apiToken: tokenStr,
        );
    if (!mounted || fetchToken != _liveFetchToken) return;
    setState(() {
      _loadingLiveStats = false;
      _liveStatsKey = key;
      _liveStats = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final s = AppStrings.of(isAr);
    final oState = ref.watch(openingsControllerProvider);
    final ctrl = ref.read(openingsControllerProvider.notifier);

    ref.listen<OpeningsState>(openingsControllerProvider, (prev, next) {
      if (_explorerSource == ExplorerSource.offline) return;
      if (prev?.explorerPos.fen == next.explorerPos.fen) return;
      final curSettings = ref.read(settingsProvider);
      if (curSettings.lichessApiToken.trim().isNotEmpty) {
        _fetchLiveExplorerStats(next, curSettings);
      }
    });

    final body = Column(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: _SubTabBar(
              activeIndex: oState.activeSubTab,
              dueCount: oState.dueCount,
              s: s,
              onSelect: ctrl.setActiveSubTab,
            ),
          ),
        ),
        Expanded(
          child: switch (oState.activeSubTab) {
            0 => _buildExplorerTab(context, settings, isAr, s, oState, ctrl),
            1 => _buildRepertoireTab(context, isAr, s, oState, ctrl),
            _ => _buildFlashTab(context, settings, isAr, s, oState, ctrl),
          },
        ),
      ],
    );

    if (widget.embedded) {
      return SafeArea(top: false, child: body);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          s.openingsTitle,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(child: body),
    );
  }

  // =========================================================================
  // TAB 0: EXPLORER
  // =========================================================================

  Widget _buildExplorerTab(
    BuildContext context,
    AppSettings settings,
    bool isAr,
    AppStrings s,
    OpeningsState oState,
    OpeningsController ctrl,
  ) {
    final detected = oState.detectedOpening;
    final candidates = oState.ecoCandidateMoves;
    final statsDb =
        ref.watch(openingStatsDatabaseProvider).value ??
        OpeningStatsDatabase.starterFallback;
    final movesKey = oState.explorerMovesUci.join(' ');
    final syncOffline = statsDb.statsForPrefix(oState.explorerMovesUci);
    final rawOfflineStats =
        (_deepStatsKey == movesKey && _deepStats != null)
            ? _deepStats
            : syncOffline;
    if (_deepStatsKey != movesKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureDeepOfflineStats(oState, statsDb);
      });
    }
    final offlineStats = rawOfflineStats?.forBand(_ratingBand);
    final currentLiveKey = '${_explorerSource.name}|${oState.explorerPos.fen}';
    final hasToken = settings.lichessApiToken.trim().isNotEmpty;
    final isLiveActive =
        _explorerSource != ExplorerSource.offline &&
        hasToken &&
        _liveStats != null &&
        _liveStatsKey == currentLiveKey;
    final activeStats = isLiveActive ? _liveStats : offlineStats;
    final showTokenPrompt =
        _explorerSource != ExplorerSource.offline && !hasToken;

    Widget buildHumanStats() => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LotusElevatedCard(
          onTap: () =>
              setState(() => _showAdvancedStats = !_showAdvancedStats),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          radius: 14,
          child: Row(
            children: [
              Icon(
                Icons.bar_chart_rounded,
                size: 18,
                color: _showAdvancedStats
                    ? AppColors.emerald
                    : Theme.of(context).hintColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr
                      ? 'إحصائيات الافتتاحيات المتقدمة (نسب الفوز)'
                      : 'Advanced Opening Win-Rate Stats',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(
                _showAdvancedStats
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 20,
              ),
            ],
          ),
        ),
        if (_showAdvancedStats) ...[
          const SizedBox(height: 8),
          _HumanOpeningStatsSection(
            s: s,
            isAr: isAr,
            stats: activeStats,
            source: _explorerSource,
            ratingBand: _ratingBand,
            isLiveActive: isLiveActive,
            isLoading: _loadingLiveStats,
            showTokenPrompt: showTokenPrompt,
            onSelectSource: (src) =>
                _selectExplorerSource(src, oState, settings),
            onSelectBand: (band) => setState(() => _ratingBand = band),
            onPlayMove: ctrl.playExplorerMove,
          ),
        ],
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isSplit = constraints.maxWidth >= 760 &&
            constraints.maxWidth > constraints.maxHeight * 0.95;

        if (isSplit) {
          final boardSize = math
              .min(constraints.maxHeight - 88, constraints.maxWidth * 0.45)
              .clamp(220.0, 540.0);

          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: boardSize + 24,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Column(
                    children: [
                      _buildExplorerBoard(settings, oState, ctrl, boardSize),
                      const SizedBox(height: 10),
                      _buildExplorerControlsRow(
                        context,
                        isAr,
                        s,
                        oState,
                        ctrl,
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(4, 8, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _DetectedOpeningCard(
                        opening: detected,
                        isInRepertoire:
                            detected != null &&
                            oState.isInRepertoire(detected.id),
                        isAr: isAr,
                        s: s,
                        onToggleRepertoire: detected == null
                            ? null
                            : () => ctrl.toggleRepertoire(detected.id),
                      ),
                      if (oState.explorerMovesSan.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        _SanMoveStrip(movesSan: oState.explorerMovesSan),
                      ],
                      const SizedBox(height: 12),
                      buildHumanStats(),
                      const SizedBox(height: 12),
                      _buildCandidatesSection(
                        context,
                        isAr,
                        candidates,
                        oState,
                        ctrl,
                      ),
                      const SizedBox(height: 16),
                      _buildCatalogSection(context, isAr, s, oState, ctrl),
                    ],
                  ),
                ),
              ),
            ],
          );
        }

        final cappedW = math.min(constraints.maxWidth, 980.0);
        final boardSize = cappedW.clamp(
          220.0,
          constraints.maxWidth >= 600 ? 480.0 : 440.0,
        );

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (detected != null) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: _DetectedOpeningCard(
                        opening: detected,
                        isInRepertoire: oState.isInRepertoire(detected.id),
                        isAr: isAr,
                        s: s,
                        onToggleRepertoire: () =>
                            ctrl.toggleRepertoire(detected.id),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (oState.explorerMovesSan.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: _SanMoveStrip(movesSan: oState.explorerMovesSan),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Center(
                    child: _buildExplorerBoard(
                      settings,
                      oState,
                      ctrl,
                      boardSize,
                      edgeToEdge: constraints.maxWidth < 600,
                    ),
                  ),
                  LotusExplanationBar(
                    text: detected != null
                        ? detected.idea(isAr)
                        : (isAr
                            ? 'حرّك القطع على الرقعة لاستكشاف ردود الافتتاحية'
                            : 'Play moves on the board to explore opening replies'),
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildExplorerControlsRow(context, isAr, s, oState, ctrl),
                        const SizedBox(height: 12),
                        buildHumanStats(),
                        const SizedBox(height: 12),
                        _buildCandidatesSection(
                          context,
                          isAr,
                          candidates,
                          oState,
                          ctrl,
                        ),
                        const SizedBox(height: 16),
                        _buildCatalogSection(context, isAr, s, oState, ctrl),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildExplorerBoard(
    AppSettings settings,
    OpeningsState oState,
    OpeningsController ctrl,
    double boardSize, {
    bool edgeToEdge = false,
  }) {
    return ChessBoardWrapper(
      size: boardSize,
      edgeToEdge: edgeToEdge,
      orientation: oState.orientation,
      boardTheme: settings.boardTheme,
      pieceSet: settings.pieceSet,
      showCoordinates: settings.showCoordinates,
      onMove: (move, {viaDragAndDrop}) => ctrl.onExplorerBoardMove(move),
      gameData: GameData(
        fen: oState.explorerPos.fen,
        playerSide: PlayerSide.both,
        sideToMove: oState.explorerPos.turn,
        validMoves: makeLegalMoves(oState.explorerPos),
        lastMove: oState.explorerLastMove,
        kingSquareInCheck: oState.explorerPos.isCheck
            ? oState.explorerPos.board.kingOf(oState.explorerPos.turn)
            : null,
      ),
    );
  }

  Widget _buildExplorerControlsRow(
    BuildContext context,
    bool isAr,
    AppStrings s,
    OpeningsState oState,
    OpeningsController ctrl,
  ) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: oState.explorerMovesUci.isEmpty
                ? null
                : ctrl.resetExplorer,
            icon: const Icon(Icons.restart_alt_rounded, size: 18),
            label: Text(
              isAr ? 'البداية' : 'Reset',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: oState.explorerMovesUci.isEmpty
                ? null
                : ctrl.undoExplorerMove,
            icon: const Icon(Icons.undo_rounded, size: 18),
            label: Text(
              s.undo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.outlined(
          onPressed: ctrl.flipExplorer,
          tooltip: s.flip,
          icon: const Icon(Icons.swap_vert_rounded),
        ),
        const SizedBox(width: 6),
        IconButton.filledTonal(
          onPressed: oState.explorerMovesUci.isEmpty
              ? null
              : () => _showSaveCustomLineDialog(
                  context,
                  isAr,
                  s,
                  oState,
                  ctrl,
                ),
          tooltip: s.customLine,
          icon: const Icon(Icons.bookmark_add_outlined),
        ),
        const SizedBox(width: 6),
        IconButton.filledTonal(
          onPressed: () => _showDynamicCourseSheet(
            context,
            isAr,
            s,
            oState,
            ctrl,
          ),
          tooltip: isAr ? 'توليد كورس عملي' : 'Generate Course',
          icon: const Icon(Icons.auto_awesome_rounded),
        ),
      ],
    );
  }

  Widget _buildCandidatesSection(
    BuildContext context,
    bool isAr,
    List<({String uci, String san, int count, OpeningLine? sample})> candidates,
    OpeningsState oState,
    OpeningsController ctrl,
  ) {
    final currentFen = oState.explorerPos.fen;
    final preferredUci =
        oState.preferredMoves[BinaryOpeningBook.normalizeFen4(currentFen)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isAr ? 'نقلات الكتاب المقترحة' : 'Book Candidate Moves',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
            ),
            if (candidates.isNotEmpty)
              Text(
                isAr ? 'اضغط مطولاً لتفضيل نقلة ★' : 'Hold to set preferred ★',
                style: TextStyle(
                  fontSize: 10.5,
                  color: Theme.of(context).hintColor,
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (candidates.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Theme.of(context).dividerColor),
            ),
            child: Text(
              isAr
                  ? 'خرجت عن خطوط الكتاب المحفوظة — يمكنك تراجع أو حفظ هذا الخط كخط مخصص.'
                  : 'Out of book — undo a move or bookmark this sequence as a custom line.',
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).hintColor,
              ),
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: candidates.take(12).map((cand) {
              final topLine = cand.sample;
              final isPreferred =
                  preferredUci != null &&
                  preferredUci == cand.uci.toLowerCase();
              return InkWell(
                onTap: () => ctrl.playExplorerMove(cand.uci),
                onLongPress: () {
                  if (isPreferred) {
                    ctrl.clearPreferredMove(currentFen);
                  } else {
                    ctrl.setPreferredMove(currentFen, cand.uci);
                  }
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      duration: const Duration(seconds: 2),
                      content: Text(
                        isPreferred
                            ? (isAr
                                  ? 'تمت إزالة النقلة المفضلة ${cand.san}'
                                  : 'Cleared preferred move ${cand.san}')
                            : (isAr
                                  ? 'تم تعيين ${cand.san} كنقلتك المفضلة ★'
                                  : 'Set ${cand.san} as your preferred move ★'),
                      ),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isPreferred
                          ? AppColors.amber
                          : AppColors.emerald.withValues(alpha: 0.45),
                      width: isPreferred ? 1.5 : 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isPreferred) ...[
                        const Icon(
                          Icons.star_rounded,
                          size: 15,
                          color: AppColors.amber,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        cand.san,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: AppColors.emerald,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${cand.count}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.amber,
                          ),
                        ),
                      ),
                      if (topLine != null) ...[
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 135),
                          child: Text(
                            topLine.name(isAr),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(context).hintColor,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
      ],
    );
  }

  Widget _buildCatalogSection(
    BuildContext context,
    bool isAr,
    AppStrings s,
    OpeningsState oState,
    OpeningsController ctrl,
  ) {
    final totalCount = oState.ecoDb.allLines.length;
    final filtered = oState.searchCatalog(
      _catalogQuery,
      side: _catalogSideFilter,
      limit: 60,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isAr
                    ? 'موسوعة الافتتاحيات ($totalCount)'
                    : 'ECO Openings Catalog ($totalCount)',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.emerald.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${filtered.length}',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.emerald,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          decoration: InputDecoration(
            hintText: '${s.searchOpeningsHint} ($totalCount)',
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
          ),
          onChanged: (v) => setState(() => _catalogQuery = v),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          children: [
            ChoiceChip(
              label: Text(s.allThemes),
              selected: _catalogSideFilter == null,
              onSelected: (_) => setState(() => _catalogSideFilter = null),
            ),
            ChoiceChip(
              label: Text(s.white),
              selected: _catalogSideFilter == Side.white,
              onSelected: (_) =>
                  setState(() => _catalogSideFilter = Side.white),
            ),
            ChoiceChip(
              label: Text(s.black),
              selected: _catalogSideFilter == Side.black,
              onSelected: (_) =>
                  setState(() => _catalogSideFilter = Side.black),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, catalogConstraints) {
            final isWide = catalogConstraints.maxWidth >= 680;
            final cardWidth = isWide
                ? (catalogConstraints.maxWidth - 10) / 2
                : catalogConstraints.maxWidth;

            return Wrap(
              spacing: 10,
              runSpacing: 8,
              children: filtered.take(30).map((line) {
                final inRep = oState.isInRepertoire(line.id);
                return SizedBox(
                  width: cardWidth,
                  child: InkWell(
                    onTap: () => ctrl.loadLineInExplorer(line),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: inRep
                              ? AppColors.emerald.withValues(alpha: 0.5)
                              : Theme.of(context).dividerColor,
                        ),
                      ),
                      child: Row(
                        children: [
                          _EcoBadge(eco: line.eco, side: line.side),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  line.name(isAr),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _formatSanLine(line.movesSan),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Theme.of(context).hintColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              inRep
                                  ? Icons.bookmark_added_rounded
                                  : Icons.bookmark_add_outlined,
                              color: inRep
                                  ? AppColors.emerald
                                  : Theme.of(context).hintColor,
                            ),
                            tooltip: inRep
                                ? s.removeFromRepertoire
                                : s.addToRepertoire,
                            onPressed: () => ctrl.toggleRepertoire(line.id),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }

  // =========================================================================
  // TAB 1: REPERTOIRE
  // =========================================================================

  Widget _buildRepertoireTab(
    BuildContext context,
    bool isAr,
    AppStrings s,
    OpeningsState oState,
    OpeningsController ctrl,
  ) {
    final allRep = oState.repertoireLines;
    final whiteCount = allRep.where((l) => l.side == Side.white).length;
    final blackCount = allRep.where((l) => l.side == Side.black).length;

    final filtered = _repertoireSideFilter == null
        ? allRep
        : allRep.where((l) => l.side == _repertoireSideFilter).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPad = math.max(12.0, (constraints.maxWidth - 980) / 2);
        final contentWidth = math.min(constraints.maxWidth - 24, 980.0);
        final isWide = constraints.maxWidth >= 680;
        final cardWidth = isWide ? (contentWidth - 10) / 2 : contentWidth;

        return ListView(
          padding: EdgeInsets.fromLTRB(horizontalPad, 10, horizontalPad, 24),
          children: [
            // Repertoire Summary Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.emerald.withValues(alpha: 0.16),
                    AppColors.amber.withValues(alpha: 0.10),
                  ],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.emerald.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _StatPill(
                          label: s.whiteRepertoire,
                          value: '$whiteCount',
                          color: AppColors.emerald,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StatPill(
                          label: s.blackRepertoire,
                          value: '$blackCount',
                          color: AppColors.sky,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StatPill(
                          label: s.dueCardsLabel,
                          value: '${oState.dueCount}',
                          color: AppColors.amber,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: allRep.isEmpty
                              ? null
                              : () => ctrl.startFlashSession(
                                  practiceAll: oState.dueCount == 0,
                                ),
                          icon: const Icon(Icons.bolt_rounded, size: 18),
                          label: Text(
                            oState.dueCount > 0
                                ? '${s.startFlashSession} (${oState.dueCount})'
                                : s.practiceAllCards,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Lotus Opening Ranks Progression Card (رتب الافتتاحيات)
            Builder(
              builder: (context) {
                var masteredWhite = 0;
                var masteredBlack = 0;
                for (final line in allRep) {
                  final pct = oState.sm2Cards[line.id]?.masteryPct ?? 0.0;
                  if (pct >= 60.0) {
                    if (line.side == Side.white) {
                      masteredWhite++;
                    } else {
                      masteredBlack++;
                    }
                  }
                }
                final rankTier = math.min(
                  masteredWhite,
                  masteredBlack ~/ 2,
                );
                const ranksEn = [
                  'Starter',
                  'Beginner',
                  'Novice',
                  'Apprentice',
                  'Adept',
                  'Graduate',
                  'Expert',
                  'Master',
                  'Grandmaster',
                  'Legend',
                ];
                const ranksAr = [
                  'مبتدئ',
                  'هاوٍ',
                  'متدرّب',
                  'واعد',
                  'ماهر',
                  'متفوّق',
                  'خبير',
                  'أستاذ',
                  'أستاذ كبير',
                  'أسطورة',
                ];
                final idx = rankTier.clamp(0, ranksEn.length - 1);
                final curRank = isAr ? ranksAr[idx] : ranksEn[idx];
                final nextRank = idx + 1 < ranksEn.length
                    ? (isAr ? ranksAr[idx + 1] : ranksEn[idx + 1])
                    : null;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: LotusElevatedCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    radius: 16,
                    child: Row(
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
                                '${isAr ? 'رتب الافتتاحيات' : 'Opening Ranks'}: $curRank',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                nextRank != null
                                    ? (isAr
                                        ? 'الرتبة القادمة: $nextRank (متقَن: $masteredWhite أبيض • $masteredBlack أسود)'
                                        : 'Next rank: $nextRank (mastered: $masteredWhite White • $masteredBlack Black)')
                                    : (isAr
                                        ? 'وصلت إلى أعلى رتبة في الافتتاحيات!'
                                        : 'Maximum Opening Rank achieved!'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Theme.of(context).hintColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

            // Side + Crushing Lines filter chips (official Lotus: الكل | الأبيض | الأسود | حاسمة)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: Text('${s.allThemes} (${allRep.length})'),
                  selected: _repertoireSideFilter == null && !_crushingOnlyFilter,
                  onSelected: (_) => setState(() {
                    _repertoireSideFilter = null;
                    _crushingOnlyFilter = false;
                  }),
                ),
                ChoiceChip(
                  label: Text('${s.white} ($whiteCount)'),
                  selected: _repertoireSideFilter == Side.white && !_crushingOnlyFilter,
                  onSelected: (_) => setState(() {
                    _repertoireSideFilter = Side.white;
                    _crushingOnlyFilter = false;
                  }),
                ),
                ChoiceChip(
                  label: Text('${s.black} ($blackCount)'),
                  selected: _repertoireSideFilter == Side.black && !_crushingOnlyFilter,
                  onSelected: (_) => setState(() {
                    _repertoireSideFilter = Side.black;
                    _crushingOnlyFilter = false;
                  }),
                ),
                ChoiceChip(
                  avatar: const Icon(
                    Icons.local_fire_department_rounded,
                    size: 16,
                    color: AppColors.orange,
                  ),
                  label: Text(isAr ? 'حاسمة' : 'Crushing'),
                  selected: _crushingOnlyFilter,
                  onSelected: (_) => setState(() {
                    _crushingOnlyFilter = !_crushingOnlyFilter;
                    if (_crushingOnlyFilter) _repertoireSideFilter = null;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // 4-State Confidence Breakdown Strip (New | Mistake | Unsure | Mastered)
            Builder(
              builder: (context) {
                final counts = <OpeningConfidenceState, int>{
                  for (final st in OpeningConfidenceState.values) st: 0,
                };
                for (final line in allRep) {
                  final st = classifyOpeningConfidence(oState.sm2Cards[line.id]);
                  counts[st] = (counts[st] ?? 0) + 1;
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      for (var i = 0; i < OpeningConfidenceState.values.length; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Expanded(
                          child: _StatPill(
                            label: OpeningConfidenceState.values[i].label(isAr),
                            value: '${counts[OpeningConfidenceState.values[i]] ?? 0}',
                            color: OpeningConfidenceState.values[i].color,
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),

            if (filtered.isEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Theme.of(context).dividerColor),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.menu_book_rounded,
                      size: 36,
                      color: Theme.of(context).hintColor,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isAr
                          ? 'لا توجد افتتاحيات في هذا القسم بعد. أضف خطوطاً من المستكشف!'
                          : 'No lines in this repertoire filter yet. Add openings from the Explorer!',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Theme.of(context).hintColor),
                    ),
                  ],
                ),
              )
            else
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: (_crushingOnlyFilter
                        ? filtered.where(
                            (l) =>
                                l.keyTrap(isAr).trim().isNotEmpty ||
                                l.movesUci.length <= 10,
                          )
                        : filtered)
                    .map((line) {
                  final card = oState.sm2Cards[line.id];
                  final mastery = card?.masteryPct ?? 0.0;
                  final isDue = card == null || card.isDue(DateTime.now());
                  final confidence = classifyOpeningConfidence(card);

                  return SizedBox(
                    width: cardWidth,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isDue
                              ? AppColors.amber.withValues(alpha: 0.45)
                              : Theme.of(context).dividerColor,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              _EcoBadge(eco: line.eco, side: line.side),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            line.name(isAr),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                        if (line.isCustom) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.sky.withValues(
                                                alpha: 0.16,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              s.customLine,
                                              style: const TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.sky,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _formatSanLine(line.movesSan),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: Theme.of(context).hintColor,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Align(
                                      alignment: AlignmentDirectional.centerStart,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: confidence.color
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          confidence.label(isAr),
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: confidence.color,
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (line.idea(isAr).trim().isNotEmpty) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        '${isAr ? 'الخطة' : 'The plan'}: ${line.idea(isAr)}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppColors.emerald
                                              .withValues(alpha: 0.9),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      (isDue
                                              ? AppColors.amber
                                              : AppColors.emerald)
                                          .withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  isDue
                                      ? (isAr ? 'مستحقة' : 'Due')
                                      : (isAr
                                            ? '${card.intervalDays} ي'
                                            : '${card.intervalDays}d'),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: isDue
                                        ? AppColors.amber
                                        : AppColors.emerald,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Text(
                                '${s.cardMastery}: ${mastery.round()}%',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Theme.of(context).hintColor,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: (mastery / 100.0).clamp(0.0, 1.0),
                                    minHeight: 6,
                                    backgroundColor:
                                        Theme.of(context).dividerColor,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      mastery >= 70
                                          ? AppColors.emerald
                                          : AppColors.amber,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 4,
                            runSpacing: 2,
                            children: [
                              TextButton.icon(
                                onPressed: () => ctrl.loadLineInExplorer(line),
                                icon: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 18,
                                ),
                                label: Text(s.playLine),
                              ),
                              TextButton.icon(
                                onPressed: () => line.isCustom
                                    ? ctrl.deleteCustomLine(line.id)
                                    : ctrl.toggleRepertoire(line.id),
                                icon: Icon(
                                  line.isCustom
                                      ? Icons.delete_outline_rounded
                                      : Icons.bookmark_remove_outlined,
                                  size: 18,
                                  color: AppColors.coral,
                                ),
                                label: Text(
                                  line.isCustom
                                      ? s.delete
                                      : s.removeFromRepertoire,
                                  style: const TextStyle(
                                    color: AppColors.coral,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
          ],
        );
      },
    );
  }

  // =========================================================================
  // TAB 2: FLASH MODE (SM-2)
  // =========================================================================

  Widget _buildFlashTab(
    BuildContext context,
    AppSettings settings,
    bool isAr,
    AppStrings s,
    OpeningsState oState,
    OpeningsController ctrl,
  ) {
    final card = oState.currentFlashCard;
    if (oState.flashStatus == FlashStatus.idle || card == null) {
      return _buildFlashIdleView(context, isAr, s, oState, ctrl);
    }

    final progress = oState.sm2Cards[card.id];
    final mastery = progress?.masteryPct.round() ?? 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isSplit = constraints.maxWidth >= 760 &&
            constraints.maxWidth > constraints.maxHeight * 0.95;
        final isCompleted = oState.flashStatus == FlashStatus.completed;
        final isWrong = oState.flashStatus == FlashStatus.wrong;
        final canUserMove = !isCompleted && oState.flashPos.turn == card.side;

        if (isSplit) {
          final boardSize = math
              .min(constraints.maxHeight - 24, constraints.maxWidth * 0.52)
              .clamp(220.0, 580.0);

          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: boardSize + 24,
                child: Center(
                  child: _buildFlashBoard(
                    settings: settings,
                    oState: oState,
                    card: card,
                    canUserMove: canUserMove,
                    ctrl: ctrl,
                    boardSize: boardSize,
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(4, 12, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildFlashHeaderCard(
                        context: context,
                        oState: oState,
                        card: card,
                        mastery: mastery,
                        isCompleted: isCompleted,
                        isWrong: isWrong,
                        isAr: isAr,
                        s: s,
                      ),
                      const SizedBox(height: 12),
                      _buildFlashControlsRow(
                        isCompleted: isCompleted,
                        isAr: isAr,
                        s: s,
                        ctrl: ctrl,
                      ),
                      if (isCompleted) ...[
                        const SizedBox(height: 12),
                        _IdeaTrapCard(opening: card, isAr: isAr, s: s),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        }

        final cappedW = math.min(constraints.maxWidth, 680.0);
        final boardSize = cappedW.clamp(220.0, 480.0);

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _buildFlashHeaderCard(
                      context: context,
                      oState: oState,
                      card: card,
                      mastery: mastery,
                      isCompleted: isCompleted,
                      isWrong: isWrong,
                      isAr: isAr,
                      s: s,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: _buildFlashBoard(
                      settings: settings,
                      oState: oState,
                      card: card,
                      canUserMove: canUserMove,
                      ctrl: ctrl,
                      boardSize: boardSize,
                      edgeToEdge: constraints.maxWidth < 600,
                    ),
                  ),
                  if (isCompleted)
                    LotusFeedbackBanner(
                      isSuccess: true,
                      text: isAr ? 'أحسنت!' : 'Well done',
                    )
                  else if (isWrong)
                    LotusFeedbackBanner(
                      isSuccess: false,
                      text: isAr
                          ? 'نقلة غير صحيحة — حاول مجدداً'
                          : 'Not quite — try again',
                    )
                  else
                    LotusExplanationBar(
                      text: isAr
                          ? 'العب النقلة الصحيحة التي تعلمتها'
                          : 'Play the move you learned',
                    ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildFlashControlsRow(
                          isCompleted: isCompleted,
                          isAr: isAr,
                          s: s,
                          ctrl: ctrl,
                        ),
                        if (isCompleted) ...[
                          const SizedBox(height: 12),
                          _IdeaTrapCard(opening: card, isAr: isAr, s: s),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFlashBoard({
    required AppSettings settings,
    required OpeningsState oState,
    required OpeningLine card,
    required bool canUserMove,
    required OpeningsController ctrl,
    required double boardSize,
    bool edgeToEdge = false,
  }) {
    return ChessBoardWrapper(
      size: boardSize,
      edgeToEdge: edgeToEdge,
      orientation: card.side,
      boardTheme: settings.boardTheme,
      pieceSet: settings.pieceSet,
      showCoordinates: settings.showCoordinates,
      shapes: oState.flashShapes,
      annotations: oState.flashAnnotations,
      onMove: (move, {viaDragAndDrop}) => ctrl.onFlashUserMove(move),
      gameData: GameData(
        fen: oState.flashPos.fen,
        playerSide: !canUserMove
            ? PlayerSide.none
            : (card.side == Side.white ? PlayerSide.white : PlayerSide.black),
        sideToMove: oState.flashPos.turn,
        validMoves: makeLegalMoves(oState.flashPos),
        lastMove: oState.flashLastMove,
        kingSquareInCheck: oState.flashPos.isCheck
            ? oState.flashPos.board.kingOf(oState.flashPos.turn)
            : null,
      ),
    );
  }

  Widget _buildFlashHeaderCard({
    required BuildContext context,
    required OpeningsState oState,
    required OpeningLine card,
    required int mastery,
    required bool isCompleted,
    required bool isWrong,
    required bool isAr,
    required AppStrings s,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isCompleted
              ? AppColors.emerald
              : (isWrong ? AppColors.coral : Theme.of(context).dividerColor),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _EcoBadge(eco: card.eco, side: card.side),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.name(isAr),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _flashStatusText(oState, card, isAr, s),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isCompleted
                            ? AppColors.emerald
                            : (isWrong ? AppColors.coral : AppColors.amber),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.emerald.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${oState.flashIndex + 1}/${oState.flashQueue.length} • $mastery%',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.emerald,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: card.movesUci.isEmpty
                  ? 0
                  : (oState.flashCursor / card.movesUci.length).clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: Theme.of(context).dividerColor,
              valueColor: const AlwaysStoppedAnimation<Color>(
                AppColors.emerald,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFlashControlsRow({
    required bool isCompleted,
    required bool isAr,
    required AppStrings s,
    required OpeningsController ctrl,
  }) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: isCompleted ? null : ctrl.showFlashHint,
            icon: const Icon(
              Icons.lightbulb_outline_rounded,
              size: 18,
            ),
            label: Text(
              s.hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: ctrl.retryFlashCard,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(
              s.retry,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: isCompleted
              ? FilledButton.icon(
                  onPressed: ctrl.nextFlashCard,
                  icon: const Icon(
                    Icons.arrow_forward_rounded,
                    size: 18,
                  ),
                  label: Text(
                    isAr ? 'التالي' : 'Next',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              : OutlinedButton.icon(
                  onPressed: ctrl.nextFlashCard,
                  icon: const Icon(Icons.skip_next_rounded, size: 18),
                  label: Text(
                    isAr ? 'تخطي' : 'Skip',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildFlashIdleView(
    BuildContext context,
    bool isAr,
    AppStrings s,
    OpeningsState oState,
    OpeningsController ctrl,
  ) {
    final stats = ref.watch(userStatsProvider);
    final due = oState.dueCount;
    final total = oState.repertoireLines.length;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: due > 0
                      ? AppColors.amber.withValues(alpha: 0.5)
                      : AppColors.emerald.withValues(alpha: 0.5),
                ),
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: (due > 0 ? AppColors.amber : AppColors.emerald)
                          .withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      due > 0 ? Icons.bolt_rounded : Icons.verified_rounded,
                      size: 38,
                      color: due > 0 ? AppColors.amber : AppColors.emerald,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    due > 0
                        ? (isAr
                              ? '$due بطاقة مستحقة للمراجعة اليوم'
                              : '$due Cards Due for Review Today')
                        : s.noDueCards,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isAr
                        ? 'خوارزمية SM-2 للتكرار المتباعد تعزّز حفظك للنقلات المفتاحية تلقائياً.'
                        : 'SM-2 spaced repetition schedules every repertoire line right before you forget it.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).hintColor,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _StatPill(
                          label: s.dueCardsLabel,
                          value: '$due',
                          color: AppColors.amber,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StatPill(
                          label: s.repertoireTab,
                          value: '$total',
                          color: AppColors.emerald,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StatPill(
                          label: isAr ? 'مراجعات' : 'Reviews',
                          value: '${stats.flashReviewsCompleted}',
                          color: AppColors.sky,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  if (due > 0)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () =>
                            ctrl.startFlashSession(practiceAll: false),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(s.startFlashSession),
                      ),
                    ),
                  if (due > 0 && total > 0) const SizedBox(height: 8),
                  if (total > 0)
                    SizedBox(
                      width: double.infinity,
                      child: due == 0
                          ? FilledButton.icon(
                              onPressed: () =>
                                  ctrl.startFlashSession(practiceAll: true),
                              icon: const Icon(Icons.replay_rounded),
                              label: Text(s.practiceAllCards),
                            )
                          : OutlinedButton.icon(
                              onPressed: () =>
                                  ctrl.startFlashSession(practiceAll: true),
                              icon: const Icon(Icons.replay_rounded),
                              label: Text(s.practiceAllCards),
                            ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _flashStatusText(
    OpeningsState oState,
    OpeningLine card,
    bool isAr,
    AppStrings s,
  ) {
    if (oState.flashStatus == FlashStatus.completed) {
      final days = oState.lastSm2IntervalDays ?? 1;
      return isAr
          ? 'أحسنت! المراجعة القادمة بعد $days يوم'
          : 'Line mastered! Next review in ${days}d';
    }
    if (oState.flashStatus == FlashStatus.wrong) {
      return s.wrongMove;
    }
    final sideText = card.side == Side.white ? s.white : s.black;
    return isAr
        ? 'دورك ($sideText) — تذكّر نقلة الترسانة'
        : 'Your turn ($sideText) — recall repertoire move';
  }

  Future<void> _showSaveCustomLineDialog(
    BuildContext context,
    bool isAr,
    AppStrings s,
    OpeningsState oState,
    OpeningsController ctrl,
  ) async {
    final nameCtrl = TextEditingController();
    var chosenSide = oState.orientation;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(s.customLine),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _formatSanLine(oState.explorerMovesSan),
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(ctx).hintColor,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  hintText: isAr
                      ? 'اسم الخط (مثلاً: هجومي ضد الإيطالي)'
                      : 'Line name (e.g., My Italian Prep)',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: Text(s.white),
                      selected: chosenSide == Side.white,
                      onSelected: (_) =>
                          setLocal(() => chosenSide = Side.white),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      label: Text(s.black),
                      selected: chosenSide == Side.black,
                      onSelected: (_) =>
                          setLocal(() => chosenSide = Side.black),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                Navigator.of(ctx).pop(true);
              },
              child: Text(s.confirm),
            ),
          ],
        ),
      ),
    );

    if (saved == true && nameCtrl.text.trim().isNotEmpty) {
      ctrl.addCustomLine(
        nameEn: nameCtrl.text.trim(),
        nameAr: nameCtrl.text.trim(),
        side: chosenSide,
        movesUci: oState.explorerMovesUci,
      );
    }
    nameCtrl.dispose();
  }

  Future<void> _showDynamicCourseSheet(
    BuildContext context,
    bool isAr,
    AppStrings s,
    OpeningsState oState,
    OpeningsController ctrl,
  ) async {
    var chosenSide = oState.orientation;
    var chosenBand = _ratingBand;
    var chosenCount = 30;
    var generating = false;
    final detected = oState.detectedOpening;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    color: Theme.of(ctx).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isAr
                          ? 'توليد كورس افتتاحيات عملي'
                          : 'Generate Dynamic Opening Course',
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                detected != null
                    ? detected.name(isAr)
                    : (oState.explorerMovesSan.isNotEmpty
                          ? _formatSanLine(oState.explorerMovesSan)
                          : (isAr
                                ? 'من الوضعية الافتتاحية (1M+ موقف أوفلاين)'
                                : 'From starting position (1M+ offline book)')),
                style: TextStyle(fontSize: 12.5, color: Theme.of(ctx).hintColor),
              ),
              const SizedBox(height: 14),
              Text(
                isAr ? 'الجانب' : 'Play as',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: Text(s.white),
                      selected: chosenSide == Side.white,
                      onSelected: (_) =>
                          setLocal(() => chosenSide = Side.white),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      label: Text(s.black),
                      selected: chosenSide == Side.black,
                      onSelected: (_) =>
                          setLocal(() => chosenSide = Side.black),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                isAr ? 'مستوى الخصوم' : 'Opponent Rating Band',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(isAr ? 'الكل' : 'All'),
                    selected: chosenBand == OpeningRatingBand.all,
                    onSelected: (_) =>
                        setLocal(() => chosenBand = OpeningRatingBand.all),
                  ),
                  ChoiceChip(
                    label: const Text('U1400'),
                    selected: chosenBand == OpeningRatingBand.under1400,
                    onSelected: (_) => setLocal(
                      () => chosenBand = OpeningRatingBand.under1400,
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('1400–1900'),
                    selected: chosenBand == OpeningRatingBand.elo1400to1900,
                    onSelected: (_) => setLocal(
                      () => chosenBand = OpeningRatingBand.elo1400to1900,
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('1900+'),
                    selected: chosenBand == OpeningRatingBand.plus1900,
                    onSelected: (_) =>
                        setLocal(() => chosenBand = OpeningRatingBand.plus1900),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                isAr ? 'عدد التفريعات العملية' : 'Practical Branch Count',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final n in const [20, 30, 50])
                    ChoiceChip(
                      label: Text('$n'),
                      selected: chosenCount == n,
                      onSelected: (_) => setLocal(() => chosenCount = n),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: generating
                    ? null
                    : () async {
                        setLocal(() => generating = true);
                        final count = await ctrl.generateDynamicCourse(
                          titleEn: detected?.nameEn ??
                              (chosenSide == Side.white
                                  ? 'White Practical Prep'
                                  : 'Black Practical Prep'),
                          titleAr: detected?.nameAr ??
                              (chosenSide == Side.white
                                  ? 'كورس الأبيض العملي'
                                  : 'كورس الأسود العملي'),
                          eco: detected?.eco ?? 'DYN',
                          side: chosenSide,
                          seedMovesUci: oState.explorerMovesUci,
                          band: chosenBand,
                          targetLines: chosenCount,
                        );
                        if (ctx.mounted) {
                          Navigator.of(ctx).pop();
                        }
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              count > 0
                                  ? (isAr
                                        ? 'تم توليد وإضافة $count تفريعة لترسانتك!'
                                        : 'Generated & added $count practical lines!')
                                  : (isAr
                                        ? 'التفريعات موجودة بالفعل في ترسانتك.'
                                        : 'Those practical lines are already in your repertoire.'),
                            ),
                          ),
                        );
                        if (count > 0) {
                          ctrl.setActiveSubTab(1);
                        }
                      },
                icon: generating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.bolt_rounded),
                label: Text(
                  generating
                      ? (isAr ? 'جارٍ التوليد...' : 'Generating...')
                      : (isAr ? 'توليد وإضافة للترسانة' : 'Generate into Repertoire'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// SHARED UI COMPONENTS
// ===========================================================================

String _formatSanLine(List<String> movesSan) {
  final buf = StringBuffer();
  for (var i = 0; i < movesSan.length; i++) {
    if (i.isEven) {
      buf.write('${(i ~/ 2) + 1}. ');
    }
    buf.write('${movesSan[i]} ');
  }
  return buf.toString().trim();
}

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
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.emerald.withValues(alpha: 0.16)
                : Colors.transparent,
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
                    color: selected
                        ? AppColors.emerald
                        : Theme.of(context).hintColor,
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
            const SizedBox(height: 4),
            Text(
              '⚠ ${opening.keyTrap(isAr)}',
              style: TextStyle(
                fontSize: 11.5,
                color: Theme.of(context).hintColor,
                height: 1.35,
              ),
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
    return SizedBox(
      height: 32,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: movesSan.length,
        separatorBuilder: (_, _) => const SizedBox(width: 4),
        itemBuilder: (context, i) {
          final prefix = i.isEven ? '${(i ~/ 2) + 1}. ' : '';
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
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
                  label: Text(
                    item.$2,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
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
                          : 'Add an optional ${s.lichessTokenLabel} in Settings for live Explorer — showing offline stats.',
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
