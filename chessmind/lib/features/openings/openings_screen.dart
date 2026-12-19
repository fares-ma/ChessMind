import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/lotus_components.dart';
import '../../data/binary_opening_book.dart';
import '../../data/eco_database_loader.dart';
import '../../data/opening_stats_loader.dart';
import '../../data/openings_data.dart';
import '../account/connect_accounts_sheet.dart';
import '../train/playout_and_position_lab_screen.dart';
import 'lichess_explorer_service.dart';
import 'openings_controller.dart';
import 'pro_opening_picker_sheet.dart';
import 'training/crushing_lines.dart';
import 'training/flash_session.dart';
import 'training/move_ideas.dart';
import 'training/opening_rank_service.dart';
import 'training/position_deck.dart';
import 'training/repertoire_from_games.dart';

part 'openings_screen_widgets.dart';
part 'openings_training_widgets.dart';

class OpeningsScreen extends ConsumerStatefulWidget {
  const OpeningsScreen({
    super.key,
    this.embedded = false,
    this.autoStartWhenIdle = false,
  });

  final bool embedded;
  final bool autoStartWhenIdle;

  @override
  ConsumerState<OpeningsScreen> createState() => _OpeningsScreenState();
}

class _OpeningsScreenState extends ConsumerState<OpeningsScreen> {
  String _catalogQuery = '';
  Side? _catalogSideFilter;
  Side? _repertoireSideFilter;
  bool _crushingOnly = false;
  OpeningSessionMode? _chosenMode;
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
  String? _comparePreviewMode; // null | 'played' | 'expected'
  String _comparePreviewFen = '';
  bool _didAutoStart = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoStartWhenIdle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _didAutoStart) return;
        _didAutoStart = true;
        final oState = ref.read(openingsControllerProvider);
        final ctrl = ref.read(openingsControllerProvider.notifier);
        if (oState.flashStatus == FlashStatus.idle) {
          if (oState.repertoireLines.isNotEmpty || oState.dueCount > 0) {
            ctrl.startSession(OpeningSessionMode.rehearse);
            final updated = ref.read(openingsControllerProvider);
            if (updated.flashStatus == FlashStatus.idle &&
                updated.repertoireLines.isNotEmpty) {
              ctrl.startLearnLine(updated.repertoireLines.first);
            }
          } else {
            GoRouter.maybeOf(context)?.go('/train');
          }
        }
      });
    }
  }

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
    if (source != ExplorerSource.offline) {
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
    if (activeSource == ExplorerSource.offline) {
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
    ref.watch(
      settingsProvider.select(
        (st) => (
          locale: st.locale,
          coachEgyptian: st.coachEgyptian,
          boardTheme: st.boardTheme,
          pieceSet: st.pieceSet,
          showCoordinates: st.showCoordinates,
        ),
      ),
    );
    final settings = ref.read(settingsProvider);
    final isAr = settings.isArabic;
    final s = AppStrings.of(isAr);
    final oState = ref.watch(openingsControllerProvider);
    final ctrl = ref.read(openingsControllerProvider.notifier);

    ref.listen<OpeningsState>(openingsControllerProvider, (prev, next) {
      if (_explorerSource == ExplorerSource.offline) return;
      if (prev?.explorerPos.fen == next.explorerPos.fen) return;
      final curSettings = ref.read(settingsProvider);
      _fetchLiveExplorerStats(next, curSettings);
    });

    final isActiveDrill = oState.activeSubTab == 2 &&
        oState.flashStatus != FlashStatus.idle &&
        oState.currentFlashItem != null;

    final body = Column(
      children: [
        if (!isActiveDrill)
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

    String appBarTitle = s.openingsTitle;
    if (isActiveDrill) {
      final activeItem = oState.currentFlashItem!;
      appBarTitle = activeItem.mode == FlashItemMode.rankTest
          ? (isAr ? 'اختبار الرتبة' : 'Rank test')
          : _shortOpeningName(activeItem.line.name(isAr));
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const ValueKey('openings_back_btn'),
          tooltip: isAr ? 'رجوع' : 'Back',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            final navigator = Navigator.of(context);
            if (navigator.canPop()) {
              navigator.pop();
            } else {
              GoRouter.maybeOf(context)?.go('/train');
            }
          },
        ),
        title: Text(
          appBarTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          if (isActiveDrill) ...[
            IconButton(
              key: const ValueKey('openings_drill_explore_fab'),
              tooltip: isAr ? 'استكشاف الموقف' : 'Explore position',
              onPressed: () {
                Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PositionAnalyzerScreen(
                      initialFen: oState.flashPos.fen,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.search_rounded, size: 21),
            ),
            IconButton(
              key: const ValueKey('openings_drill_lines_btn'),
              tooltip: isAr ? 'الخطوط والجلسة' : 'Lines & session',
              onPressed: () => _showDrillLinesSheet(context, isAr, oState, ctrl),
              icon: const Icon(Icons.menu_book_outlined, size: 21),
            ),
          ],
        ],
      ),
      body: SafeArea(child: body),
    );
  }

  String _shortOpeningName(String raw) {
    final trimmed = raw.trim();
    for (final sep in [':', '—', '–', '(']) {
      final idx = trimmed.indexOf(sep);
      if (idx > 0) {
        final cut = trimmed.substring(0, idx).trim();
        if (cut.isNotEmpty) return cut;
      }
    }
    return trimmed;
  }

  void _showDrillLinesSheet(
    BuildContext context,
    bool isAr,
    OpeningsState oState,
    OpeningsController ctrl,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isAr ? 'خطوط الجلسة' : 'Session lines',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: oState.flashItems.length,
                  itemBuilder: (_, idx) {
                    final it = oState.flashItems[idx];
                    final isCur = idx == oState.flashIndex;
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      leading: Icon(
                        isCur
                            ? Icons.play_arrow_rounded
                            : Icons.menu_book_outlined,
                        size: 19,
                        color: isCur
                            ? Theme.of(ctx).colorScheme.primary
                            : Theme.of(ctx).hintColor,
                      ),
                      title: Text(
                        it.line.name(isAr),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight:
                              isCur ? FontWeight.w800 : FontWeight.w500,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        if (!isCur) {
                          ctrl.startLearnLine(it.line);
                        }
                      },
                    );
                  },
                ),
              ),
              const Divider(height: 16),
              TextButton.icon(
                key: const ValueKey('openings_end_session'),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  ctrl.endSession();
                },
                icon: const Icon(Icons.stop_circle_outlined, size: 18),
                label: Text(isAr ? 'إنهاء الجلسة' : 'End session'),
              ),
            ],
          ),
        ),
      ),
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
    final isLiveActive =
        _explorerSource != ExplorerSource.offline &&
        _liveStats != null &&
        _liveStatsKey == currentLiveKey;
    final activeStats = isLiveActive ? _liveStats : offlineStats;
    const showTokenPrompt = false;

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
          icon: const Icon(Icons.playlist_add_rounded),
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
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              isAr ? 'نقلات الكتاب المقترحة' : 'Book Candidate Moves',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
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
    final crushingCount = allRep.where(isCrushingLine).length;
    final due = oState.dueCount;
    final newCount = oState.newLines.length;
    final hint = Theme.of(context).hintColor;

    final filtered = allRep.where((l) {
      if (_crushingOnly) return isCrushingLine(l);
      return _repertoireSideFilter == null || l.side == _repertoireSideFilter;
    }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPad = math.max(12.0, (constraints.maxWidth - 980) / 2);
        final contentWidth = math.min(constraints.maxWidth - 24, 980.0);
        final isWide = constraints.maxWidth >= 680;
        final cardWidth = isWide ? (contentWidth - 10) / 2 : contentWidth;

        Widget featureTile({
          required Key key,
          required IconData icon,
          required Color color,
          required String title,
          required String subtitle,
          required VoidCallback onTap,
        }) =>
            LotusElevatedCard(
              key: key,
              onTap: onTap,
              padding: const EdgeInsets.all(12),
              radius: 14,
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: hint),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );

        final crushingTile = featureTile(
          key: const ValueKey('openings_crushing_tile'),
          icon: Icons.flash_on_rounded,
          color: AppColors.coral,
          title: isAr
              ? 'خطوط ساحقة (${kCrushingLines.length})'
              : 'Crushing lines (${kCrushingLines.length})',
          subtitle: isAr
              ? 'فخاخ تحسم المباراة قبل النقلة 15'
              : 'Traps that win before move 15',
          onTap: () => _CrushingLinesSheet.show(context),
        );
        final gamesTile = featureTile(
          key: const ValueKey('openings_from_games_tile'),
          icon: Icons.auto_graph_rounded,
          color: AppColors.emerald,
          title: isAr ? 'افتتاحياتي من مبارياتي' : 'My repertoire from my games',
          subtitle: isAr
              ? 'أين تخسر وأين تخرج عن افتتاحياتك'
              : 'Where you lose and leave your repertoire',
          onTap: () => _RepertoireFromGamesSheet.show(context),
        );

        return ListView(
          padding: EdgeInsets.fromLTRB(horizontalPad, 10, horizontalPad, 24),
          children: [
            // Repertoire Summary Card
            Container(
              padding: const EdgeInsets.all(14),
              // Flat card, hairline border (no gradient / multi-hue frame).
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.dark
                    ? AppColors.darkSurface
                    : AppColors.lightSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Theme.of(context).dividerColor),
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
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StatPill(
                          label: s.blackRepertoire,
                          value: '$blackCount',
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StatPill(
                          label: isAr ? 'مواقف مستحقة' : 'Due positions',
                          value: '$due',
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: allRep.isEmpty
                        ? null
                        : () {
                            if (due > 0) {
                              ctrl.startSession(OpeningSessionMode.rehearse);
                            } else if (newCount > 0) {
                              ctrl.startSession(OpeningSessionMode.discover);
                            } else {
                              ctrl.startFlashSession(practiceAll: true);
                            }
                          },
                    icon: Icon(
                      due > 0
                          ? Icons.bolt_rounded
                          : (newCount > 0
                              ? Icons.school_rounded
                              : Icons.replay_rounded),
                      size: 18,
                    ),
                    label: Text(
                      due > 0
                          ? (isAr ? 'راجع $due مواقف' : 'Rehearse $due positions')
                          : (newCount > 0
                              ? (isAr
                                  ? 'تعلّم خطوطاً جديدة ($newCount)'
                                  : 'Learn new lines ($newCount)')
                              : s.practiceAllCards),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('openings_rep_browse_catalog_btn'),
                    onPressed: () => showProOpeningPickerSheet(context),
                    icon: const Icon(Icons.explore_rounded, size: 18),
                    label: Text(
                      isAr
                          ? 'اختر من ${oState.ecoDb.allLines.length} افتتاحية'
                          : 'Browse ${oState.ecoDb.allLines.length} Openings',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (isWide)
              Row(
                children: [
                  Expanded(child: crushingTile),
                  const SizedBox(width: 10),
                  Expanded(child: gamesTile),
                ],
              )
            else ...[
              crushingTile,
              const SizedBox(height: 8),
              gamesTile,
            ],
            const SizedBox(height: 12),
            _OpeningRankCard(isAr: isAr),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: Text('${s.allThemes} (${allRep.length})'),
                  selected: _repertoireSideFilter == null && !_crushingOnly,
                  onSelected: (_) => setState(() {
                    _repertoireSideFilter = null;
                    _crushingOnly = false;
                  }),
                ),
                ChoiceChip(
                  label: Text('${s.white} ($whiteCount)'),
                  selected: _repertoireSideFilter == Side.white && !_crushingOnly,
                  onSelected: (_) => setState(() {
                    _repertoireSideFilter = Side.white;
                    _crushingOnly = false;
                  }),
                ),
                ChoiceChip(
                  label: Text('${s.black} ($blackCount)'),
                  selected: _repertoireSideFilter == Side.black && !_crushingOnly,
                  onSelected: (_) => setState(() {
                    _repertoireSideFilter = Side.black;
                    _crushingOnly = false;
                  }),
                ),
                ChoiceChip(
                  key: const ValueKey('openings_crushing_filter'),
                  label: Text(
                    isAr ? 'ساحقة ($crushingCount)' : 'Crushing ($crushingCount)',
                  ),
                  selected: _crushingOnly,
                  onSelected: (_) => setState(() {
                    _crushingOnly = true;
                    _repertoireSideFilter = null;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _PilesStrip(oState: oState, isAr: isAr),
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
                    Icon(Icons.menu_book_rounded, size: 36, color: hint),
                    const SizedBox(height: 8),
                    Text(
                      _crushingOnly
                          ? (isAr
                              ? 'لا توجد خطوط ساحقة في افتتاحياتك بعد. افتح "خطوط ساحقة" وتعلّم واحداً!'
                              : 'No crushing lines in your repertoire yet. Open "Crushing lines" and learn one!')
                          : (isAr
                              ? 'لا توجد افتتاحيات في هذا القسم بعد. أضف خطوطاً من المستكشف!'
                              : 'No lines in this repertoire filter yet. Add openings from the Explorer!'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: hint),
                    ),
                  ],
                ),
              )
            else
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final line in filtered)
                    SizedBox(
                      width: cardWidth,
                      child: _buildLineCard(context, isAr, s, oState, ctrl, line),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }

  Widget _buildLineCard(
    BuildContext context,
    bool isAr,
    AppStrings s,
    OpeningsState oState,
    OpeningsController ctrl,
    OpeningLine line,
  ) {
    final hint = Theme.of(context).hintColor;
    final learned = oState.isLearned(line.id);
    final mastery = oState.lineMastery(line);
    final pile = oState.linePile(line);
    final now = DateTime.now();
    final duePlies =
        learned ? oState.deck.duePliesOfLine(line, now).length : 0;
    final nextDue = learned ? oState.deck.nextDueOfLine(line) : null;
    final isDue = duePlies > 0;
    final statusText = !learned
        ? (isAr ? 'جديد' : 'New')
        : isDue
            ? (isAr ? 'مستحق ($duePlies)' : 'Due ($duePlies)')
            : (nextDue != null
                ? _durationLabel(nextDue.difference(now.toUtc()), isAr)
                : (isAr ? 'متعلَّم' : 'Learned'));
    final statusColor = !learned
        ? AppColors.sky
        : (isDue ? AppColors.amber : AppColors.emerald);

    return Container(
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
                        if (isCrushingLine(line) || line.isCustom) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: (isCrushingLine(line)
                                      ? AppColors.coral
                                      : AppColors.sky)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              isCrushingLine(line)
                                  ? (isAr ? 'ساحق' : 'Crushing')
                                  : s.customLine,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: isCrushingLine(line)
                                    ? AppColors.coral
                                    : AppColors.sky,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        _formatSanLine(line.movesSan),
                        textAlign: isAr ? TextAlign.right : TextAlign.left,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: hint),
                      ),
                    ),
                    if (learned) ...[
                      const SizedBox(height: 4),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: _pileColor(pile).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            pile.label(isAr),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: _pileColor(pile),
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (line.idea(isAr).trim().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        '${isAr ? 'الخطة' : 'The plan'}: ${line.idea(isAr)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.emerald.withValues(alpha: 0.9),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  statusText,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                '${isAr ? 'الإتقان' : 'Mastery'}: $mastery/10',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: hint,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: (mastery / 10.0).clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: Theme.of(context).dividerColor,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      mastery >= 7 ? AppColors.emerald : AppColors.amber,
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
                onPressed: () => ctrl.startLearnLine(line),
                icon: Icon(
                  learned ? Icons.bolt_rounded : Icons.school_rounded,
                  size: 18,
                ),
                label: Text(
                  learned
                      ? (isAr ? 'تدرّب' : 'Practice')
                      : (isAr ? 'تعلّم' : 'Learn'),
                ),
              ),
              TextButton.icon(
                onPressed: () => ctrl.loadLineInExplorer(line),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: Text(s.playLine),
              ),
              TextButton.icon(
                onPressed: () => line.isCustom && !isCrushingLine(line)
                    ? ctrl.deleteCustomLine(line.id)
                    : ctrl.toggleRepertoire(line.id),
                icon: Icon(
                  line.isCustom && !isCrushingLine(line)
                      ? Icons.delete_outline_rounded
                      : Icons.bookmark_remove_outlined,
                  size: 18,
                  color: AppColors.coral,
                ),
                label: Text(
                  line.isCustom && !isCrushingLine(line)
                      ? s.delete
                      : s.removeFromRepertoire,
                  style: const TextStyle(color: AppColors.coral),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // TAB 2: TRAINING (learn phase, position flash deck, rank test)
  // =========================================================================

  Widget _buildFlashTab(
    BuildContext context,
    AppSettings settings,
    bool isAr,
    AppStrings s,
    OpeningsState oState,
    OpeningsController ctrl,
  ) {
    final item = oState.currentFlashItem;
    if (oState.flashStatus == FlashStatus.idle || item == null) {
      return _buildFlashIdleView(context, isAr, s, oState, ctrl);
    }
    final card = item.line;
    final mastery = oState.lineMastery(card);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isSplit = constraints.maxWidth >= 760 &&
            constraints.maxWidth > constraints.maxHeight * 0.95;
        final isCompleted = oState.flashStatus == FlashStatus.completed;
        final isWrong = oState.flashStatus == FlashStatus.wrong;
        final canUserMove = !isCompleted &&
            !oState.judging &&
            oState.flashPos.turn == card.side;

        final activePreview = (isWrong && _comparePreviewFen == oState.flashPos.fen)
            ? _comparePreviewMode
            : null;

        final verdict = oState.lastVerdict;
        NormalMove? expectedCompareMove;
        NormalMove? playedCompareMove;
        String? expectedCompareSan;
        if (isWrong &&
            verdict != null &&
            !verdict.isCorrect &&
            oState.flashCursor < card.movesUci.length) {
          final rawExpected = Move.parse(card.movesUci[oState.flashCursor]);
          if (rawExpected is NormalMove && oState.flashPos.isLegal(rawExpected)) {
            final normExp = oState.flashPos.normalizeMove(rawExpected);
            if (normExp is NormalMove) expectedCompareMove = normExp;
          }
          final rawPlayed = Move.parse(verdict.playedUci);
          if (rawPlayed is NormalMove && oState.flashPos.isLegal(rawPlayed)) {
            final normPlayed = oState.flashPos.normalizeMove(rawPlayed);
            if (normPlayed is NormalMove) playedCompareMove = normPlayed;
          }
          if (expectedCompareMove != null &&
              oState.flashPos.isLegal(expectedCompareMove)) {
            expectedCompareSan = oState.flashPos.makeSan(expectedCompareMove).$2;
          }
        }

        final header = _buildFlashHeaderCard(
          context: context,
          oState: oState,
          item: item,
          mastery: mastery,
          isCompleted: isCompleted,
          isWrong: isWrong,
          isAr: isAr,
          s: s,
        );
        final compactHeader = _buildCompactFlashBar(
          context: context,
          oState: oState,
          item: item,
          mastery: mastery,
          isCompleted: isCompleted,
          isWrong: isWrong,
          isAr: isAr,
        );
        // Quiet "why this move" line right under the board, then feedback.
        final feedback = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MoveIdeaLine(oState: oState, item: item),
            _buildFeedback(context, oState, item, isAr),
            if (isWrong &&
                verdict != null &&
                playedCompareMove != null &&
                expectedCompareMove != null &&
                expectedCompareSan != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _CompareMovePill(
                      label: isAr
                          ? 'الأفضل: $expectedCompareSan'
                          : 'Best: $expectedCompareSan',
                      selected: activePreview == 'expected',
                      color: AppColors.emerald,
                      onTap: () => setState(() {
                        _comparePreviewFen = oState.flashPos.fen;
                        _comparePreviewMode =
                            activePreview == 'expected' ? null : 'expected';
                      }),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CompareMovePill(
                      label: isAr
                          ? 'نقلتك: ${verdict.playedSan}'
                          : 'Yours: ${verdict.playedSan}',
                      selected: activePreview == 'played',
                      color: AppColors.coral,
                      onTap: () => setState(() {
                        _comparePreviewFen = oState.flashPos.fen;
                        _comparePreviewMode =
                            activePreview == 'played' ? null : 'played';
                      }),
                    ),
                  ),
                ],
              ),
            ],
          ],
        );
        final controls = _buildFlashControlsRow(
          oState: oState,
          item: item,
          isCompleted: isCompleted,
          isAr: isAr,
          s: s,
          ctrl: ctrl,
        );
        final showIdea = isCompleted && item.mode != FlashItemMode.rankTest;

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
                    previewMode: activePreview,
                    expectedMove: expectedCompareMove,
                    playedMove: playedCompareMove,
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(4, 12, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const SizedBox(height: 10),
                      feedback,
                      const SizedBox(height: 12),
                      controls,
                      if (showIdea) ...[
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

        final viewport = MediaQuery.sizeOf(context);
        final isPortrait = viewport.height >= viewport.width;
        final maxCap = isPortrait
            ? constraints.maxWidth
            : (constraints.maxWidth >= 600 ? 740.0 : 500.0);
        final maxHBoard = (constraints.maxHeight - 230).clamp(220.0, maxCap);
        final boardSize = math
            .min(constraints.maxWidth, maxHBoard)
            .clamp(220.0, maxCap)
            .toDouble();

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  compactHeader,
                  const SizedBox(height: 6),
                  Center(
                    child: _buildFlashBoard(
                      settings: settings,
                      oState: oState,
                      card: card,
                      canUserMove: canUserMove,
                      ctrl: ctrl,
                      boardSize: boardSize,
                      edgeToEdge: boardSize >= constraints.maxWidth - 2,
                      previewMode: activePreview,
                      expectedMove: expectedCompareMove,
                      playedMove: playedCompareMove,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: feedback,
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        controls,
                        if (showIdea) ...[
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

  Widget _buildFeedback(
    BuildContext context,
    OpeningsState oState,
    FlashItem item,
    bool isAr,
  ) {
    final verdict = oState.lastVerdict;
    final status = oState.flashStatus;
    if (oState.judging) {
      return LotusExplanationBar(
        key: const ValueKey('openings_flash_feedback'),
        text: isAr ? 'جارٍ تقييم النقلة…' : 'Checking your move…',
      );
    }
    if (status == FlashStatus.completed) {
      if (item.mode == FlashItemMode.rankTest) {
        if (verdict == null || verdict.isCorrect) {
          return LotusFeedbackBanner(
            key: const ValueKey('openings_flash_feedback'),
            isSuccess: true,
            text: isAr ? 'صحيح!' : 'Correct!',
          );
        }
        return LotusFeedbackBanner(
          key: const ValueKey('openings_flash_feedback'),
          isSuccess: false,
          text:
              '${verdict.title(isAr)} — ${isAr ? 'السهم يُظهر نقلة الافتتاح.' : 'the arrow shows the opening move.'}',
        );
      }
      if (item.mode == FlashItemMode.learn) {
        return LotusFeedbackBanner(
          key: const ValueKey('openings_flash_feedback'),
          isSuccess: true,
          text: isAr ? 'أحسنت! أتقنت هذا الخط.' : 'Well done! Line learned.',
        );
      }
      return LotusFeedbackBanner(
        key: const ValueKey('openings_flash_feedback'),
        isSuccess: true,
        text: isAr ? 'أحسنت! واصل التدريب.' : 'Well done! Keep going.',
      );
    }
    if (status == FlashStatus.wrong && verdict != null) {
      final cleanMsg = verdict.message(isAr).replaceAll('ترسانتك', 'الافتتاح').replaceAll('افتتاحياتك', 'الافتتاح');
      return LotusExplanationBar(
        key: const ValueKey('openings_flash_feedback'),
        text: '${verdict.title(isAr)}: $cleanMsg',
      );
    }
    final String promptText = switch (item.mode) {
      FlashItemMode.learn => oState.learnPhase == LearnPhase.guided
          ? (isAr
              ? 'العب النقلة المشار إليها بالسهم الأخضر.'
              : 'Play the move indicated by the green arrow.')
          : (isAr
              ? 'العب نقلة الافتتاح في هذا الموقف.'
              : 'Play the opening move in this position.'),
      FlashItemMode.review => isAr
          ? 'العب نقلة الافتتاح في هذا الموقف.'
          : 'Play the opening move in this position.',
      FlashItemMode.rankTest => isAr
          ? 'اختبار الرتبة: محاولة واحدة لكل موقف.'
          : 'Rank test: one try per position.',
    };
    return LotusExplanationBar(
      key: const ValueKey('openings_flash_feedback'),
      text: promptText,
    );
  }

  Widget _buildCompactFlashBar({
    required BuildContext context,
    required OpeningsState oState,
    required FlashItem item,
    required int mastery,
    required bool isCompleted,
    required bool isWrong,
    required bool isAr,
  }) {
    final card = item.line;
    final progress = item.mode == FlashItemMode.rankTest
        ? ((oState.flashIndex + (isCompleted ? 1 : 0)) /
                math.max(1, oState.flashItems.length))
            .clamp(0.0, 1.0)
        : (card.movesUci.isEmpty
            ? 0.0
            : (oState.flashCursor / card.movesUci.length).clamp(0.0, 1.0));
    final stepSubtitle = item.mode == FlashItemMode.learn
        ? (isAr
            ? 'الخطوة ${oState.learnPhase.step}/4: ${oState.learnPhase.title(true)}'
            : 'step ${oState.learnPhase.step}/4: ${oState.learnPhase.title(false)}')
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: Theme.of(context).dividerColor,
              valueColor: AlwaysStoppedAnimation<Color>(
                isCompleted
                    ? AppColors.emerald
                    : Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
          if (stepSubtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              stepSubtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: isWrong
                    ? AppColors.coral
                    : Theme.of(context).hintColor,
              ),
            ),
          ],
        ],
      ),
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
    String? previewMode,
    NormalMove? expectedMove,
    NormalMove? playedMove,
  }) {
    Position displayPos = oState.flashPos;
    Move? displayLast = oState.flashLastMove;
    var shapes = oState.flashShapes;
    var annotations = oState.flashAnnotations;

    if (oState.flashStatus == FlashStatus.wrong &&
        playedMove != null &&
        expectedMove != null) {
      if (previewMode == 'played') {
        displayPos = oState.flashPos.playUnchecked(playedMove);
        displayLast = playedMove;
        shapes = {
          Arrow(color: AppColors.coral, orig: playedMove.from, dest: playedMove.to),
        };
      } else if (previewMode == 'expected') {
        displayPos = oState.flashPos.playUnchecked(expectedMove);
        displayLast = expectedMove;
        shapes = {
          Arrow(
            color: AppColors.emerald,
            orig: expectedMove.from,
            dest: expectedMove.to,
          ),
        };
        annotations = const {};
      } else {
        final refutationShapes = <Shape>{
          Arrow(color: AppColors.coral, orig: playedMove.from, dest: playedMove.to),
          Arrow(
            color: AppColors.emerald,
            orig: expectedMove.from,
            dest: expectedMove.to,
          ),
        };
        final refUci = oState.lastVerdict?.refutationReplyUci;
        if (refUci != null && refUci.isNotEmpty) {
          final parsedRef = Move.parse(refUci);
          if (parsedRef is NormalMove) {
            final afterPlayed = oState.flashPos.playUnchecked(playedMove);
            final refNorm = afterPlayed.isLegal(parsedRef)
                ? afterPlayed.normalizeMove(parsedRef)
                : parsedRef;
            if (refNorm is NormalMove) {
              refutationShapes.add(
                Arrow(color: AppColors.coral, orig: refNorm.from, dest: refNorm.to),
              );
            }
          }
        }
        shapes = refutationShapes;
      }
    }

    return ChessBoardWrapper(
      size: boardSize,
      edgeToEdge: edgeToEdge,
      orientation: card.side,
      boardTheme: settings.boardTheme,
      pieceSet: settings.pieceSet,
      showCoordinates: settings.showCoordinates,
      shapes: shapes,
      annotations: annotations,
      onMove: (move, {viaDragAndDrop}) => ctrl.onFlashUserMove(move),
      gameData: GameData(
        fen: displayPos.fen,
        playerSide: (!canUserMove || previewMode != null)
            ? PlayerSide.none
            : (card.side == Side.white ? PlayerSide.white : PlayerSide.black),
        sideToMove: displayPos.turn,
        validMoves: makeLegalMoves(displayPos),
        lastMove: displayLast,
        kingSquareInCheck: displayPos.isCheck
            ? displayPos.board.kingOf(displayPos.turn)
            : null,
      ),
    );
  }

  Widget _buildFlashHeaderCard({
    required BuildContext context,
    required OpeningsState oState,
    required FlashItem item,
    required int mastery,
    required bool isCompleted,
    required bool isWrong,
    required bool isAr,
    required AppStrings s,
  }) {
    final card = item.line;
    final String status;
    switch (item.mode) {
      case FlashItemMode.learn:
        status = isAr
            ? 'تعلّم خط جديد — الخطوة ${oState.learnPhase.step}/4: ${oState.learnPhase.title(true)}'
            : 'New line — step ${oState.learnPhase.step}/4: ${oState.learnPhase.title(false)}';
      case FlashItemMode.review:
        status = isAr ? 'مراجعة المواقف المستحقة' : 'Rehearsing due positions';
      case FlashItemMode.rankTest:
        status = isAr
            ? 'اختبار الرتبة — صحيح ${oState.rankTestCorrect}/${oState.rankTestAnswered}'
            : 'Rank test — ${oState.rankTestCorrect}/${oState.rankTestAnswered} correct';
    }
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.mode == FlashItemMode.rankTest
                          ? (isAr ? 'اختبار الرتبة' : 'Rank test')
                          : _shortOpeningName(card.name(isAr)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      status,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isCompleted
                            ? AppColors.emerald
                            : (isWrong
                                ? AppColors.coral
                                : Theme.of(context).hintColor),
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.embedded) ...[
                IconButton(
                  key: const ValueKey('openings_drill_explore_fab'),
                  tooltip: isAr ? 'استكشاف الموقف' : 'Explore position',
                  onPressed: () {
                    Navigator.of(context, rootNavigator: true).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PositionAnalyzerScreen(
                          initialFen: oState.flashPos.fen,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.search_rounded, size: 20),
                ),
                IconButton(
                  key: const ValueKey('openings_drill_lines_btn'),
                  tooltip: isAr ? 'الخطوط والجلسة' : 'Lines & session',
                  onPressed: () => _showDrillLinesSheet(
                    context,
                    isAr,
                    oState,
                    ref.read(openingsControllerProvider.notifier),
                  ),
                  icon: const Icon(Icons.menu_book_outlined, size: 20),
                ),
              ],
            ],
          ),
          if (item.mode != FlashItemMode.rankTest &&
              ((item.mode == FlashItemMode.learn &&
                      (oState.learnPhase == LearnPhase.guided ||
                          isCrushingLine(card))) ||
                  isWrong)) ...[
            const SizedBox(height: 8),
            Text(
              card.idea(isAr),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).hintColor,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: item.mode == FlashItemMode.rankTest
                  ? ((oState.flashIndex + (isCompleted ? 1 : 0)) /
                          math.max(1, oState.flashItems.length))
                      .clamp(0.0, 1.0)
                  : (card.movesUci.isEmpty
                      ? 0
                      : (oState.flashCursor / card.movesUci.length)
                          .clamp(0.0, 1.0)),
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
    required OpeningsState oState,
    required FlashItem item,
    required bool isCompleted,
    required bool isAr,
    required AppStrings s,
    required OpeningsController ctrl,
  }) {
    final verdict = oState.lastVerdict;
    final isWrong = oState.flashStatus == FlashStatus.wrong;
    final canSwitch = item.mode != FlashItemMode.rankTest &&
        isWrong &&
        verdict != null &&
        verdict.canSwitchLine;
    final guided = item.mode == FlashItemMode.learn &&
        oState.learnPhase == LearnPhase.guided;

    // Minimal Lotus drill controls: show only what the current moment needs.
    if (isCompleted) {
      return FilledButton.icon(
        onPressed: ctrl.nextFlashCard,
        icon: const Icon(Icons.arrow_forward_rounded, size: 18),
        label: Text(isAr ? 'التالي' : 'Next'),
      );
    }
    if (isWrong) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (item.mode != FlashItemMode.rankTest)
            OutlinedButton.icon(
              onPressed: ctrl.retryFlashCard,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(isAr ? 'جرّب مجدداً' : 'Try again'),
            ),
          if (canSwitch) ...[
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              key: const ValueKey('openings_switch_line'),
              onPressed: () {
                final target = ctrl.switchToPlayedMove();
                if (target == null) return;
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                  SnackBar(
                    content: Text(
                      isAr
                          ? 'انتقلت إلى ${verdict.playedSan}. تعلّم خطك الجديد الآن.'
                          : 'Switched to ${verdict.playedSan}. Learn your new line now.',
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.alt_route_rounded, size: 18),
              label: Text(
                isAr
                    ? 'انتقل إلى هذا الخط (${verdict.playedSan})'
                    : 'Switch to this line (${verdict.playedSan})',
              ),
            ),
          ],
        ],
      );
    }
    if (guided) {
      return const SizedBox.shrink();
    }
    return OutlinedButton.icon(
      onPressed: ctrl.showFlashHint,
      icon: const Icon(Icons.lightbulb_outline_rounded, size: 18),
      label: Text(s.hint),
    );
  }

  Widget _buildFlashIdleView(
    BuildContext context,
    bool isAr,
    AppStrings s,
    OpeningsState oState,
    OpeningsController ctrl,
  ) {
    final due = oState.dueCount;
    final dueLines = oState.dueLinesCount;
    final newCount = oState.newLines.length;
    final trained = oState.trainedLines.length;
    final hint = Theme.of(context).hintColor;
    final mode = _chosenMode ??
        (due > 0 || newCount == 0
            ? OpeningSessionMode.rehearse
            : OpeningSessionMode.discover);
    final cap = oState.newLinesCap;
    final canStart = mode == OpeningSessionMode.rehearse ? dueLines > 0 : newCount > 0;
    final summary = oState.lastSummary;

    Widget modeTile({
      required OpeningSessionMode value,
      required IconData icon,
      required Color color,
      required String title,
      required String subtitle,
      required String badge,
    }) {
      final selected = mode == value;
      return InkWell(
        key: ValueKey('openings_mode_${value.name}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _chosenMode = value),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.12)
                : Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? color : Theme.of(context).dividerColor,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(fontSize: 11.5, color: hint)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (summary != null) ...[
              _SessionSummaryCard(
                summary: summary,
                isAr: isAr,
                onDismiss: ctrl.dismissSessionSummary,
              ),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: (due > 0 ? AppColors.amber : AppColors.emerald)
                      .withValues(alpha: 0.5),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isAr ? 'اختر جلستك' : 'Choose your session',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  modeTile(
                    value: OpeningSessionMode.rehearse,
                    icon: Icons.bolt_rounded,
                    color: AppColors.amber,
                    title: isAr ? 'مراجعة' : 'Rehearse',
                    subtitle: isAr
                        ? '$due موقف مستحق في $dueLines خط (من $trained خطاً متعلَّماً)'
                        : '$due due positions in $dueLines lines ($trained trained lines)',
                    badge: isAr ? 'مُتدرَّب $trained' : 'TRAINED $trained',
                  ),
                  const SizedBox(height: 8),
                  modeTile(
                    value: OpeningSessionMode.discover,
                    icon: Icons.school_rounded,
                    color: AppColors.sky,
                    title: isAr ? 'اكتشف الجديد' : 'Discover new',
                    subtitle: isAr
                        ? 'تعلّم بالسهم ثم من الذاكرة ثم صحّح أخطاءك — حتى $cap خطوط في الجلسة'
                        : 'Arrows, then memory, then fix mistakes — up to $cap lines per session',
                    badge: isAr ? 'جديد $newCount' : 'NEW $newCount',
                  ),
                  if (mode == OpeningSessionMode.discover) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          isAr ? 'خطوط جديدة لكل جلسة:' : 'New lines per session:',
                          style: TextStyle(fontSize: 12, color: hint),
                        ),
                        for (final n in const [1, 3, 5])
                          ChoiceChip(
                            label: Text('$n'),
                            selected: cap == n,
                            onSelected: (_) => ctrl.setNewLinesCap(n),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: canStart ? () => ctrl.startSession(mode) : null,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(s.startFlashSession),
                  ),
                  if (trained > 0) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => ctrl.startFlashSession(practiceAll: true),
                      icon: const Icon(Icons.replay_rounded),
                      label: Text(s.practiceAllCards),
                    ),
                  ],
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('openings_flash_browse_catalog_btn'),
                    onPressed: () => showProOpeningPickerSheet(context),
                    icon: const Icon(Icons.explore_rounded, size: 18),
                    label: Text(
                      isAr
                          ? 'اختر افتتاحية من ${oState.ecoDb.allLines.length} خط'
                          : 'Pick from ${oState.ecoDb.allLines.length} Openings',
                    ),
                  ),
                  if (!canStart)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        mode == OpeningSessionMode.rehearse
                            ? (trained == 0
                                ? (isAr
                                    ? 'لا توجد خطوط متعلَّمة بعد. ابدأ بـ "اكتشف الجديد".'
                                    : 'No learned lines yet. Start with "Discover new".')
                                : s.noDueCards)
                            : (isAr
                                ? 'تعلّمت كل خطوط افتتاحياتك. أضف خطوطاً جديدة من المستكشف.'
                                : 'You learned every line in your repertoire. Add new ones from the Explorer.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: hint),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _PilesStrip(oState: oState, isAr: isAr),
            const SizedBox(height: 10),
            Text(
              isAr
                  ? 'تُعاد مراجعة كل موقف تلقائياً قبل أن تنساه، ويزداد إتقانك مع كل إجابة صحيحة.'
                  : 'Every position has a confidence time ladder: 5m → 30m → 2h → 8h → 24h → 3d → 7d → 1mo. A correct answer when due climbs one rung; a mistake sends it back to 5 minutes. Line mastery (0–10) is the average confidence of its positions.',
              style: TextStyle(fontSize: 12, color: hint, height: 1.4),
            ),
          ],
        ),
      ),
    );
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
                    Icons.playlist_add_rounded,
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
                                        ? 'تم توليد وإضافة $count تفريعة لافتتاحياتك!'
                                        : 'Generated & added $count practical lines!')
                                  : (isAr
                                        ? 'التفريعات موجودة بالفعل في افتتاحياتك.'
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
                      : (isAr ? 'توليد وإضافة لافتتاحياتي' : 'Generate into Repertoire'),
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

class _CompareMovePill extends StatelessWidget {
  const _CompareMovePill({
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected ? color : theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: selected ? color : theme.dividerColor,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
              color: selected ? Colors.white : null,
            ),
          ),
        ),
      ),
    );
  }
}

