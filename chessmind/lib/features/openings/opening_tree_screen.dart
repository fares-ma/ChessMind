import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/storage/app_storage.dart';
import '../../core/storage/local_chess_db.dart';
import '../../core/widgets/chess_board_wrapper.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/eco_database_loader.dart';
import '../../data/opening_stats_loader.dart';

/// Interactive Visual Opening Tree Explorer (Harvested from MAUI `OpeningTreePage`).
/// Lets players walk any ECO branch interactively on a live board with
/// White / Draw / Black win-rate bars and Arabic/English ECO recognition.
class OpeningTreeScreen extends ConsumerStatefulWidget {
  const OpeningTreeScreen({super.key});

  @override
  ConsumerState<OpeningTreeScreen> createState() => _OpeningTreeScreenState();
}

class _OpeningTreeScreenState extends ConsumerState<OpeningTreeScreen> {
  Position _pos = Chess.initial;
  final List<({Move move, String san, String uci, Position before})> _moves = [];
  Side _orientation = Side.white;
  Map<String, dynamic>? _sqliteOpeningMeta;

  Future<void> _refreshSqliteMeta() async {
    final fen = _pos.fen;
    final row = await LocalChessDb.instance.lookupOpeningByFen(fen);
    if (mounted && _pos.fen == fen) {
      setState(() => _sqliteOpeningMeta = row);
    }
  }

  void _playMove(Move move) {
    if (!_pos.isLegal(move)) return;
    final norm = move is NormalMove ? _pos.normalizeMove(move) : move;
    final before = _pos;
    final (next, san) = _pos.makeSan(norm);
    final settings = ref.read(settingsProvider);
    ref.read(soundServiceProvider).play(
          ChessSoundType.move,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
    final canonUci = canonicalEngineUci(before, norm);
    setState(() {
      _moves.add((move: norm, san: san, uci: canonUci, before: before));
      _pos = next;
    });
    _refreshSqliteMeta();
  }

  void _stepBack() {
    if (_moves.isEmpty) return;
    setState(() {
      final last = _moves.removeLast();
      _pos = last.before;
    });
    _refreshSqliteMeta();
  }

  void _reset() {
    setState(() {
      _moves.clear();
      _pos = Chess.initial;
      _sqliteOpeningMeta = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isAr = settings.isArabic;
    final ecoDb = ref.watch(ecoDatabaseProvider).value ?? EcoDatabase.fallback;
    final statsDb = ref.watch(openingStatsDatabaseProvider).value ??
        OpeningStatsDatabase.starterFallback;

    final uciPrefix = _moves.map((m) => m.uci).toList(growable: false);
    final detected = ecoDb.detect(uciPrefix);
    final candidates = ecoDb.candidates(uciPrefix);
    final posStats = statsDb.statsForPrefix(uciPrefix);
    final statsByUci = {
      if (posStats != null)
        for (final m in posStats.moves) m.uci: m,
    };

    final title = _sqliteOpeningMeta != null
        ? '${_sqliteOpeningMeta!['eco']} • ${isAr ? (_sqliteOpeningMeta!['name_ar'] ?? _sqliteOpeningMeta!['name_en']) : _sqliteOpeningMeta!['name_en']}'
        : (detected != null
            ? '${detected.eco} • ${detected.name(isAr)}'
            : (isAr ? 'موقف البداية — اختر نقلة افتتاحية' : 'Starting Position — Pick an Opening Move'));

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'شجرة الافتتاحيات التفاعلية' : 'Interactive Opening Tree',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: isAr ? 'تدوير الرقعة' : 'Flip Board',
            onPressed: () => setState(() => _orientation = _orientation.opposite),
            icon: const Icon(Icons.swap_vert_rounded),
          ),
          IconButton(
            tooltip: isAr ? 'إعادة للبداية' : 'Reset',
            onPressed: _moves.isNotEmpty ? _reset : null,
            icon: const Icon(Icons.restart_alt_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isSplit = ResponsiveLayout.isSplitBoard(constraints);
            final isPhonePortrait = !isSplit && constraints.maxWidth < 600;
            // Portrait: full width, capped so the controls stay visible.
            final boardSize = isPhonePortrait
                ? math.min(constraints.maxWidth, constraints.maxHeight * 0.62)
                : ResponsiveLayout.boardSizeFor(
                    constraints,
                    reservedHorizontal: 24,
                    reservedVertical: 290,
                    maxPhoneSize: 440,
                    maxTabletSize: 580,
                  );

            final boardWidget = ChessBoardWrapper(
              size: boardSize,
              edgeToEdge: isPhonePortrait &&
                  boardSize >= constraints.maxWidth - 1,
              orientation: _orientation,
              boardTheme: settings.boardTheme,
              pieceSet: settings.pieceSet,
              showCoordinates: settings.showCoordinates,
              onMove: (m, {viaDragAndDrop}) => _playMove(m),
              gameData: GameData(
                fen: _pos.fen,
                playerSide: PlayerSide.both,
                sideToMove: _pos.turn,
                validMoves: makeLegalMoves(_pos),
                lastMove: _moves.isNotEmpty ? _moves.last.move : null,
                kingSquareInCheck: _pos.isCheck ? _pos.board.kingOf(_pos.turn) : null,
              ),
            );

            final treePanel = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Theme.of(context).dividerColor),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.account_tree_rounded, color: Theme.of(context).hintColor, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                      ),
                      if (_moves.isNotEmpty)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: _stepBack,
                          icon: const Icon(Icons.undo_rounded, size: 20),
                        ),
                    ],
                  ),
                ),
                if (_moves.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    _moves
                        .asMap()
                        .entries
                        .map((e) => e.key.isEven
                            ? '${(e.key ~/ 2) + 1}. ${e.value.san}'
                            : e.value.san)
                        .join(' '),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).hintColor,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Expanded(
                  child: candidates.isEmpty
                      ? Center(
                          child: Text(
                            isAr
                                ? 'وصلت لنهاية تفريعات الكتاب المحفوظة — يمكنك الاستمرار باللعب على الرقعة!'
                                : 'End of local book branch — keep exploring on the board!',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Theme.of(context).hintColor),
                          ),
                        )
                      : ListView.separated(
                          itemCount: candidates.length.clamp(0, 14),
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: (_, i) {
                            final cand = candidates[i];
                            final st = statsByUci[cand.uci];
                            final wPct = st != null && st.totalGames > 0
                                ? st.whiteWins / st.totalGames
                                : 0.42;
                            final dPct = st != null && st.totalGames > 0
                                ? st.draws / st.totalGames
                                : 0.24;
                            final bPct = (1.0 - wPct - dPct).clamp(0.0, 1.0);
                            return Card(
                              margin: EdgeInsets.zero,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  final m = Move.parse(cand.uci);
                                  if (m != null) _playMove(m);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              border: Border.all(
                                                color: Theme.of(context).dividerColor,
                                              ),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              cand.san,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              cand.sample?.name(isAr) ?? '',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            st != null && st.totalGames > 0
                                                ? '${st.totalGames}'
                                                : '${cand.count} ${isAr ? 'خط' : 'lines'}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: Theme.of(context).hintColor,
                                              fontFeatures: const [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: SizedBox(
                                          height: 7,
                                          child: Row(
                                            children: [
                                              Expanded(
                                                flex: (wPct * 100).round().clamp(1, 100),
                                                child: const ColoredBox(color: Color(0xFFE8EEF5)),
                                              ),
                                              Expanded(
                                                flex: (dPct * 100).round().clamp(1, 100),
                                                child: const ColoredBox(color: Color(0xFF7B8B9E)),
                                              ),
                                              Expanded(
                                                flex: (bPct * 100).round().clamp(1, 100),
                                                child: const ColoredBox(color: Color(0xFF2B3544)),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );

            if (isSplit) {
              return Row(
                children: [
                  SizedBox(
                    width: boardSize + 24,
                    child: Center(child: boardWidget),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: treePanel,
                    ),
                  ),
                ],
              );
            }

            if (isPhonePortrait) {
              return Column(
                children: [
                  boardWidget,
                  const SizedBox(height: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                      child: treePanel,
                    ),
                  ),
                ],
              );
            }

            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Column(
                children: [
                  Center(child: boardWidget),
                  const SizedBox(height: 10),
                  Expanded(child: treePanel),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
