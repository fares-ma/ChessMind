import 'package:dartchess/dartchess.dart';

import '../../../core/engine/chess_engine_service.dart';
import '../../../core/storage/app_storage.dart';
import '../../../data/binary_opening_book.dart';
import '../../../data/openings_data.dart';
import '../../account/guided_coach_plan.dart';

/// An opening the user actually plays (first 6 plies of their games, per side).
class GameSystemStat {
  GameSystemStat({
    required this.side,
    required this.baseUci,
    required this.baseSan,
    required this.label,
    required this.eco,
  });

  final Side side;
  final List<String> baseUci;
  final List<String> baseSan;
  String label;
  String eco;
  int games = 0;
  int wins = 0;
  int draws = 0;
  int losses = 0;

  /// Most common continuation from the user's own games (ends on a user move).
  List<String> lineUci = const [];
  List<String> lineSan = const [];

  /// True when every user position of [lineUci] is already in the repertoire
  /// with the same move.
  bool covered = false;

  int get scorePct =>
      games == 0 ? 0 : (((wins + 0.5 * draws) * 100) / games).round();

  String get key => '${side.name}|${baseUci.join(' ')}';
}

/// The user played [playedUci] where their repertoire says [repertoireUci].
class RepertoireDeviation {
  RepertoireDeviation({
    required this.side,
    required this.prefixUci,
    required this.prefixSan,
    required this.playedUci,
    required this.playedSan,
    required this.repertoireUci,
    required this.repertoireSan,
  });

  final Side side;
  final List<String> prefixUci;
  final List<String> prefixSan;
  final String playedUci;
  final String playedSan;
  final String repertoireUci;
  final String repertoireSan;
  int count = 0;
  int losses = 0;

  int get moveNumber => prefixUci.length ~/ 2 + 1;
}

/// The opponent left the repertoire: the user had no prepared answer.
class RepertoireGap {
  RepertoireGap({
    required this.side,
    required this.prefixUci,
    required this.prefixSan,
  });

  final Side side;

  /// Moves up to and including the opponent's move that left the repertoire.
  final List<String> prefixUci;
  final List<String> prefixSan;
  int count = 0;
  int losses = 0;

  /// The user's replies in those games: uci -> (san, count).
  final Map<String, ({String san, int count})> replies = {};

  ({String uci, String san})? get bestReply {
    if (replies.isEmpty) return null;
    final e = replies.entries.reduce(
      (a, b) => a.value.count >= b.value.count ? a : b,
    );
    return (uci: e.key, san: e.value.san);
  }

  int get moveNumber => (prefixUci.length - 1) ~/ 2 + 1;
}

class RepertoireFromGamesReport {
  const RepertoireFromGamesReport({
    required this.gamesAnalyzed,
    required this.gamesSkipped,
    required this.wins,
    required this.draws,
    required this.losses,
    required this.systems,
    required this.deviations,
    required this.gaps,
  });

  static const empty = RepertoireFromGamesReport(
    gamesAnalyzed: 0,
    gamesSkipped: 0,
    wins: 0,
    draws: 0,
    losses: 0,
    systems: [],
    deviations: [],
    gaps: [],
  );

  final int gamesAnalyzed;
  final int gamesSkipped;
  final int wins;
  final int draws;
  final int losses;
  final List<GameSystemStat> systems;
  final List<RepertoireDeviation> deviations;
  final List<RepertoireGap> gaps;

  /// Systems with at least 2 games, weakest score first.
  List<GameSystemStat> get weakest {
    final list = systems.where((s) => s.games >= 2).toList()
      ..sort((a, b) {
        final byScore = a.scorePct.compareTo(b.scorePct);
        if (byScore != 0) return byScore;
        return b.games.compareTo(a.games);
      });
    return list;
  }

  GameSystemStat? get strongest {
    final list = systems.where((s) => s.games >= 2).toList()
      ..sort((a, b) => b.scorePct.compareTo(a.scorePct));
    return list.isEmpty ? null : list.first;
  }
}

/// Which side the user had in [game], or null when unknown. Never guesses
/// White for games where neither name matches the user.
Side? detectUserSide(SavedGame game, Set<String> handles) {
  final w = matchesPlayerHandles(game.white, handles);
  final b = matchesPlayerHandles(game.black, handles);
  if (w && !b) return Side.white;
  if (b && !w) return Side.black;
  return null;
}

String? outcomeForSide(String result, Side side) {
  final r = result.trim();
  if (r == '1/2-1/2') return 'draw';
  if (r == '1-0') return side == Side.white ? 'win' : 'loss';
  if (r == '0-1') return side == Side.black ? 'win' : 'loss';
  return null;
}

typedef _Ply = ({String uci, String san, String fen4});

List<_Ply>? _parseGame(String pgn, int maxPly) {
  if (pgn.trim().isEmpty) return null;
  try {
    final g = PgnGame.parsePgn(pgn);
    final variant = (g.headers['Variant'] ?? '').toLowerCase();
    if (variant.contains('960') ||
        variant.contains('fischer') ||
        (g.headers['FEN'] ?? '').trim().isNotEmpty) {
      return null;
    }
    Position pos = Chess.initial;
    final out = <_Ply>[];
    for (final node in g.moves.mainline()) {
      if (out.length >= maxPly) break;
      final mv = pos.parseSan(node.san);
      if (mv == null || !pos.isLegal(mv)) break;
      final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
      final fen4 = BinaryOpeningBook.normalizeFen4(pos.fen);
      final uci = canonicalEngineUci(pos, norm);
      final (next, san) = pos.makeSan(norm);
      out.add((uci: uci, san: san, fen4: fen4));
      pos = next;
    }
    return out;
  } catch (_) {
    return null;
  }
}

/// Map fen4 -> repertoire move (uci) for the given side.
Map<String, ({String uci, String san})> repertoireMovesBySide(
  Iterable<OpeningLine> repertoire,
  Side side,
) {
  final map = <String, ({String uci, String san})>{};
  for (final line in repertoire) {
    if (line.side != side) continue;
    Position pos = Chess.initial;
    for (var i = 0; i < line.movesUci.length; i++) {
      final mv = Move.parse(line.movesUci[i]);
      if (mv == null || !pos.isLegal(mv)) break;
      final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
      final fen4 = BinaryOpeningBook.normalizeFen4(pos.fen);
      final (next, san) = pos.makeSan(norm);
      if (pos.turn == side) {
        map.putIfAbsent(fen4, () => (uci: canonicalEngineUci(pos, norm), san: san));
      }
      pos = next;
    }
  }
  return map;
}

/// Positions (fen4) where the repertoire of [side] prepares at least one
/// opponent move (so an unknown opponent move there is a real gap and not
/// just the end of the prepared line).
Set<String> _opponentPrepared(Iterable<OpeningLine> repertoire, Side side) {
  final prepared = <String>{};
  for (final line in repertoire) {
    if (line.side != side) continue;
    Position pos = Chess.initial;
    for (final uci in line.movesUci) {
      final mv = Move.parse(uci);
      if (mv == null || !pos.isLegal(mv)) break;
      final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
      if (pos.turn != side) {
        prepared.add(BinaryOpeningBook.normalizeFen4(pos.fen));
      }
      pos = pos.playUnchecked(norm);
    }
  }
  return prepared;
}

/// Builds the "My repertoire from my games" report.
///
/// For every game where the user's colour is known:
/// * the first 6 plies define the opening the user plays (W/D/L per side);
/// * the first user move that differs from the repertoire is a deviation;
/// * the first opponent move that leaves the repertoire is a gap (the user
///   had nothing prepared there) together with the replies the user chose.
RepertoireFromGamesReport buildRepertoireFromGames({
  required List<SavedGame> games,
  required Set<String> handles,
  required Iterable<OpeningLine> repertoire,
  int maxGames = 150,
  int maxPly = 20,
  int lineMaxPly = 12,
}) {
  if (games.isEmpty) return RepertoireFromGamesReport.empty;
  final sorted = [...games]
    ..sort((a, b) => b.playedAtIso.compareTo(a.playedAtIso));
  final repLines = repertoire.toList(growable: false);
  final repMoves = {
    Side.white: repertoireMovesBySide(repLines, Side.white),
    Side.black: repertoireMovesBySide(repLines, Side.black),
  };
  final reach = {
    Side.white: _opponentPrepared(repLines, Side.white),
    Side.black: _opponentPrepared(repLines, Side.black),
  };

  final systems = <String, GameSystemStat>{};
  final systemGames = <String, List<List<_Ply>>>{};
  final deviations = <String, RepertoireDeviation>{};
  final gaps = <String, RepertoireGap>{};
  var analyzed = 0, skipped = 0, wins = 0, draws = 0, losses = 0;

  for (final game in sorted.take(maxGames)) {
    final side = detectUserSide(game, handles);
    final plies = side == null ? null : _parseGame(game.pgn, maxPly);
    if (side == null || plies == null || plies.length < 4) {
      skipped++;
      continue;
    }
    analyzed++;
    final outcome = outcomeForSide(game.result, side);
    final lost = outcome == 'loss';
    if (outcome == 'win') wins++;
    if (outcome == 'draw') draws++;
    if (lost) losses++;

    // 1) Opening system.
    final baseLen = plies.length >= 6 ? 6 : plies.length;
    final base = plies.sublist(0, baseLen);
    final key = '${side.name}|${base.map((p) => p.uci).join(' ')}';
    final sys = systems.putIfAbsent(
      key,
      () => GameSystemStat(
        side: side,
        baseUci: [for (final p in base) p.uci],
        baseSan: [for (final p in base) p.san],
        label: _openingLabel(game.pgn),
        eco: _eco(game.pgn),
      ),
    );
    sys.games++;
    if (outcome == 'win') sys.wins++;
    if (outcome == 'draw') sys.draws++;
    if (lost) sys.losses++;
    if (sys.label.isEmpty) sys.label = _openingLabel(game.pgn);
    if (sys.eco.isEmpty) sys.eco = _eco(game.pgn);
    systemGames.putIfAbsent(key, () => []).add(plies);

    // 2) Deviations and gaps (only when the repertoire covers this side).
    final moves = repMoves[side]!;
    final reached = reach[side]!;
    if (moves.isEmpty) continue;
    for (var i = 0; i < plies.length; i++) {
      final p = plies[i];
      final userTurn = (i.isEven ? Side.white : Side.black) == side;
      if (userTurn) {
        final rep = moves[p.fen4];
        if (rep == null) break; // outside the repertoire: stop scanning
        if (rep.uci != p.uci) {
          final dk = '${p.fen4}|${p.uci}';
          final d = deviations.putIfAbsent(
            dk,
            () => RepertoireDeviation(
              side: side,
              prefixUci: [for (final q in plies.take(i)) q.uci],
              prefixSan: [for (final q in plies.take(i)) q.san],
              playedUci: p.uci,
              playedSan: p.san,
              repertoireUci: rep.uci,
              repertoireSan: rep.san,
            ),
          );
          d.count++;
          if (lost) d.losses++;
          break;
        }
      } else {
        // Opponent move: does the resulting position still have a prepared
        // answer?
        final nextFen4 =
            i + 1 < plies.length ? plies[i + 1].fen4 : null;
        if (!reached.contains(p.fen4)) break;
        if (nextFen4 != null && !moves.containsKey(nextFen4)) {
          final prefix = plies.take(i + 1).toList();
          final gk = '${side.name}|${prefix.map((q) => q.uci).join(' ')}';
          final g = gaps.putIfAbsent(
            gk,
            () => RepertoireGap(
              side: side,
              prefixUci: [for (final q in prefix) q.uci],
              prefixSan: [for (final q in prefix) q.san],
            ),
          );
          g.count++;
          if (lost) g.losses++;
          final reply = plies[i + 1];
          final prev = g.replies[reply.uci];
          g.replies[reply.uci] =
              (san: reply.san, count: (prev?.count ?? 0) + 1);
          break;
        }
      }
    }
  }

  // Most common continuation per system, ending on a user move.
  for (final e in systems.entries) {
    final sys = e.value;
    final gamesOf = systemGames[e.key] ?? const [];
    final lineUci = <String>[];
    final lineSan = <String>[];
    var pool = gamesOf;
    while (lineUci.length < lineMaxPly && pool.isNotEmpty) {
      final idx = lineUci.length;
      final counts = <String, int>{};
      final sans = <String, String>{};
      for (final g in pool) {
        if (g.length <= idx) continue;
        counts[g[idx].uci] = (counts[g[idx].uci] ?? 0) + 1;
        sans[g[idx].uci] = g[idx].san;
      }
      if (counts.isEmpty) break;
      final best = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
      // Beyond the base, only follow moves seen in 2+ games.
      if (idx >= sys.baseUci.length && best.value < 2) break;
      lineUci.add(best.key);
      lineSan.add(sans[best.key]!);
      pool = [
        for (final g in pool)
          if (g.length > idx && g[idx].uci == best.key) g,
      ];
    }
    // End on a user move.
    while (lineUci.isNotEmpty) {
      final lastMover = (lineUci.length - 1).isEven ? Side.white : Side.black;
      if (lastMover == sys.side) break;
      lineUci.removeLast();
      lineSan.removeLast();
    }
    sys.lineUci = lineUci;
    sys.lineSan = lineSan;
    final moves = repMoves[sys.side]!;
    var covered = lineUci.isNotEmpty;
    Position pos = Chess.initial;
    for (var i = 0; i < lineUci.length && covered; i++) {
      final mv = Move.parse(lineUci[i]);
      if (mv == null || !pos.isLegal(mv)) {
        covered = false;
        break;
      }
      if (pos.turn == sys.side) {
        final rep = moves[BinaryOpeningBook.normalizeFen4(pos.fen)];
        if (rep == null || rep.uci != lineUci[i]) covered = false;
      }
      pos = pos.playUnchecked(mv is NormalMove ? pos.normalizeMove(mv) : mv);
    }
    sys.covered = covered;
  }

  final sysList = systems.values.toList()
    ..sort((a, b) {
      final byGames = b.games.compareTo(a.games);
      if (byGames != 0) return byGames;
      return b.losses.compareTo(a.losses);
    });
  final devList = deviations.values.toList()
    ..sort((a, b) {
      final byLoss = b.losses.compareTo(a.losses);
      if (byLoss != 0) return byLoss;
      return b.count.compareTo(a.count);
    });
  final gapList = gaps.values.toList()
    ..sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      if (byCount != 0) return byCount;
      return b.losses.compareTo(a.losses);
    });
  return RepertoireFromGamesReport(
    gamesAnalyzed: analyzed,
    gamesSkipped: skipped,
    wins: wins,
    draws: draws,
    losses: losses,
    systems: sysList,
    deviations: devList,
    gaps: gapList,
  );
}

String _openingLabel(String pgn) {
  final m = RegExp(r'\[Opening "([^"]*)"\]').firstMatch(pgn);
  final direct = m?.group(1)?.trim() ?? '';
  if (direct.isNotEmpty && direct != '?') return direct.split(':').first.trim();
  final url = RegExp(r'\[ECOUrl "([^"]*)"\]').firstMatch(pgn)?.group(1) ?? '';
  if (url.isNotEmpty) {
    final seg = url.split('/').lastWhere((s) => s.isNotEmpty, orElse: () => '');
    return seg.replaceAll('-', ' ').split(' ').take(4).join(' ');
  }
  return '';
}

String _eco(String pgn) {
  final m = RegExp(r'\[ECO "([A-E]\d\d)').firstMatch(pgn);
  return m?.group(1) ?? '';
}

/// Plays [uci] from the initial position and returns the SAN list (null if
/// any move is illegal).
List<String>? sanForUci(List<String> uci) {
  Position pos = Chess.initial;
  final out = <String>[];
  for (final u in uci) {
    final mv = Move.parse(u);
    if (mv == null || !pos.isLegal(mv)) return null;
    final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
    final (next, san) = pos.makeSan(norm);
    out.add(san);
    pos = next;
  }
  return out;
}
