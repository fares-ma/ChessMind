import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';

import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../data/binary_opening_book.dart';
import '../../data/opening_stats_loader.dart';
import '../../data/openings_data.dart';
import '../account/guided_coach_plan.dart';
import 'openings_controller.dart';

/// 4-state Lotus confidence classification for opening repertoire drills:
/// `New` -> `Mistake` / `Unsure` -> `Mastered`.
enum OpeningConfidenceState {
  newCard,
  mistake,
  unsure,
  mastered;

  String label(bool isArabic) => switch (this) {
        OpeningConfidenceState.newCard => isArabic ? 'جديد' : 'New',
        OpeningConfidenceState.mistake => isArabic ? 'خطأ' : 'Mistake',
        OpeningConfidenceState.unsure => isArabic ? 'غير متأكد' : 'Unsure',
        OpeningConfidenceState.mastered => isArabic ? 'متقن' : 'Mastered',
      };

  Color get color => switch (this) {
        OpeningConfidenceState.newCard => AppColors.sky,
        OpeningConfidenceState.mistake => AppColors.coral,
        OpeningConfidenceState.unsure => AppColors.amber,
        OpeningConfidenceState.mastered => AppColors.emerald,
      };
}

OpeningConfidenceState classifyOpeningConfidence(FlashCardProgress? card) {
  if (card == null || card.totalReviews == 0) {
    return OpeningConfidenceState.newCard;
  }
  if (card.repetitions == 0 && card.totalReviews > 0) {
    return OpeningConfidenceState.mistake;
  }
  if (card.masteryPct >= 70.0 && card.repetitions >= 2) {
    return OpeningConfidenceState.mastered;
  }
  return OpeningConfidenceState.unsure;
}

typedef OpeningBookLookup = Future<OpeningPositionStats?> Function(
  String fen,
  List<String> prefixUci,
);

/// Synthesizes personalized Top 30–100 practical training lines from ChessMind's
/// offline 983k-position [BinaryOpeningBook] (with [OpeningStatsDatabase] fallback),
/// respecting the user's [preferredMovesByFen4] overrides.
class DynamicOpeningCourseGenerator {
  const DynamicOpeningCourseGenerator._();

  static Future<List<OpeningLine>> generate({
    required String titleEn,
    String? titleAr,
    required String eco,
    required List<String> seedMovesUci,
    required Side playerSide,
    OpeningRatingBand band = OpeningRatingBand.all,
    int targetLines = 30,
    int maxPly = 12,
    Map<String, String> preferredMovesByFen4 = const {},
    OpeningBookLookup? lookup,
    OpeningStatsDatabase? fallbackDb,
  }) async {
    final cappedTarget = targetLines.clamp(1, 100);
    final effectiveFallback = fallbackDb ?? OpeningStatsDatabase.starterFallback;

    Future<OpeningPositionStats?> resolvePosition(
      String fen,
      List<String> prefixUci,
    ) async {
      if (lookup != null) {
        return lookup(fen, prefixUci);
      }
      final bookHit = await BinaryOpeningBook.instance.lookupByFen(
        fen,
        positionKey: prefixUci.join(' '),
      );
      if (bookHit != null && bookHit.moves.isNotEmpty) {
        return bookHit;
      }
      return effectiveFallback.statsForPrefix(prefixUci);
    }

    Position pos = Chess.initial;
    final seedUciClean = <String>[];
    final seedSan = <String>[];

    for (final rawUci in seedMovesUci) {
      final mv = Move.parse(rawUci.trim());
      if (mv == null || !pos.isLegal(mv)) break;
      final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
      seedUciClean.add(_toStandardUci(pos, mv));
      final (next, san) = pos.makeSan(norm);
      pos = next;
      seedSan.add(san);
    }

    final initialMaxPly = maxPly.clamp(seedUciClean.length + 2, 16);
    final frontier = <_BranchNode>[
      _BranchNode(
        pos: pos,
        uci: seedUciClean,
        san: seedSan,
        weight: 1.0,
      ),
    ];
    final completed = <_CompletedBranch>[];
    final seenPaths = <String>{};

    var safetyIterations = 0;
    while (frontier.isNotEmpty &&
        completed.length < cappedTarget * 2 &&
        safetyIterations < 420) {
      safetyIterations++;
      // Expand highest-weight branch first for practical relevance.
      frontier.sort((a, b) => b.weight.compareTo(a.weight));
      final cur = frontier.removeAt(0);

      if (cur.uci.length >= initialMaxPly || cur.pos.isGameOver) {
        if (cur.uci.length > seedUciClean.length) {
          final key = cur.uci.join(' ');
          if (seenPaths.add(key)) {
            completed.add(_CompletedBranch(cur.uci, cur.san, cur.weight));
          }
        }
        continue;
      }

      final rawStats = await resolvePosition(cur.pos.fen, cur.uci);
      final banded = rawStats?.forBand(band);
      final candidates = banded?.moves ?? const <OpeningMoveStat>[];
      final legalCandidates = _filterLegalCandidates(cur.pos, candidates);

      if (legalCandidates.isEmpty) {
        if (cur.uci.length > seedUciClean.length) {
          final key = cur.uci.join(' ');
          if (seenPaths.add(key)) {
            completed.add(_CompletedBranch(cur.uci, cur.san, cur.weight));
          }
        }
        continue;
      }

      if (cur.pos.turn == playerSide) {
        // Player's turn: honor preferred move override or pick strongest practical line.
        final fen4 = BinaryOpeningBook.normalizeFen4(cur.pos.fen);
        final prefUci = preferredMovesByFen4[fen4];
        _LegalMoveCandidate? chosen;
        if (prefUci != null && prefUci.isNotEmpty) {
          chosen = _resolveLegalMove(cur.pos, prefUci, weightShare: 1.0);
        }
        chosen ??= _pickBestPlayerMove(
          cur.pos,
          legalCandidates,
          playerSide,
        );
        if (chosen == null) continue;

        final (nextPos, san) = cur.pos.makeSan(chosen.normMove);
        frontier.add(
          _BranchNode(
            pos: nextPos,
            uci: [...cur.uci, chosen.standardUci],
            san: [...cur.san, san],
            weight: cur.weight,
          ),
        );
      } else {
        // Opponent's turn: branch across top practical replies.
        final branchLimit = cur.uci.length <= seedUciClean.length + 2 ? 4 : 3;
        final totalGames = legalCandidates.fold<int>(
          0,
          (sum, c) => sum + c.stat.totalGames,
        );
        final denom = totalGames > 0 ? totalGames.toDouble() : legalCandidates.length.toDouble();

        for (final cand in legalCandidates.take(branchLimit)) {
          final share = totalGames > 0
              ? (cand.stat.totalGames / denom)
              : (1.0 / denom);
          final (nextPos, san) = cur.pos.makeSan(cand.normMove);
          frontier.add(
            _BranchNode(
              pos: nextPos,
              uci: [...cur.uci, cand.standardUci],
              san: [...cur.san, san],
              weight: cur.weight * share,
            ),
          );
        }
      }
    }

    // Drain any still-viable deep frontier items if we haven't hit cappedTarget yet.
    for (final rem in frontier) {
      if (rem.uci.length > seedUciClean.length) {
        final key = rem.uci.join(' ');
        if (seenPaths.add(key)) {
          completed.add(_CompletedBranch(rem.uci, rem.san, rem.weight));
        }
      }
    }

    if (completed.isEmpty && seedUciClean.isNotEmpty) {
      completed.add(_CompletedBranch(seedUciClean, seedSan, 1.0));
    }

    completed.sort((a, b) => b.weight.compareTo(a.weight));
    final selected = completed.take(cappedTarget).toList(growable: false);

    final cleanEn = titleEn.trim().isEmpty ? 'Practical Opening' : titleEn.trim();
    final cleanAr = (titleAr ?? '').trim().isNotEmpty ? titleAr!.trim() : cleanEn;
    final cleanEco = eco.trim().isEmpty ? 'DYN' : eco.trim().toUpperCase();
    final bandLabelEn = switch (band) {
      OpeningRatingBand.under1400 => 'U1400',
      OpeningRatingBand.elo1400to1900 => '1400-1900',
      OpeningRatingBand.plus1900 => '1900+',
      OpeningRatingBand.all => 'All Ratings',
    };

    return List<OpeningLine>.generate(selected.length, (idx) {
      final branch = selected[idx];
      final keyHash = BinaryOpeningBook.fnv1a64(
        '${playerSide.name}|${branch.uci.join(' ')}',
      ).toUnsigned(32).toRadixString(16);
      final lineNo = idx + 1;
      final pctHint = (branch.weight * 100).clamp(0.1, 99.9).toStringAsFixed(1);
      return OpeningLine(
        id: 'dyn_${cleanEco.toLowerCase()}_${playerSide.name}_$keyHash',
        eco: cleanEco,
        nameAr: '$cleanAr — خط #$lineNo',
        nameEn: '$cleanEn — Line #$lineNo',
        side: playerSide,
        category: 'custom',
        movesUci: branch.uci,
        movesSan: branch.san,
        ideaAr:
            'مسار مولّد آلياً ($bandLabelEn • احتمال عملي ~$pctHint%) لتغطية ردود الخصوم الشائعة.',
        ideaEn:
            'Auto-generated practical line ($bandLabelEn • ~$pctHint% likelihood) covering common replies.',
        keyTrapAr: 'ركز على ترتيب النقلات وردود الخصم الأكثر تكراراً.',
        keyTrapEn: 'Drill move order against the most frequent practical replies.',
        difficulty: 2,
        isCustom: true,
      );
    }, growable: false);
  }

  static List<({OpeningMoveStat stat, Move normMove, String standardUci})>
      _filterLegalCandidates(
    Position pos,
    List<OpeningMoveStat> candidates,
  ) {
    final out = <({OpeningMoveStat stat, Move normMove, String standardUci})>[];
    final seen = <String>{};
    for (final c in candidates) {
      final resolved = _resolveLegalMove(pos, c.uci, weightShare: 1.0);
      if (resolved == null) continue;
      if (!seen.add(resolved.standardUci)) continue;
      out.add((
        stat: c,
        normMove: resolved.normMove,
        standardUci: resolved.standardUci,
      ));
    }
    return out;
  }

  static _LegalMoveCandidate? _pickBestPlayerMove(
    Position pos,
    List<({OpeningMoveStat stat, Move normMove, String standardUci})> candidates,
    Side playerSide,
  ) {
    if (candidates.isEmpty) return null;
    var best = candidates.first;
    var bestScore = -1.0;
    final maxGames = candidates
        .map((e) => e.stat.totalGames)
        .reduce((a, b) => a > b ? a : b)
        .clamp(1, 1000000000);

    for (final item in candidates.take(6)) {
      final s = item.stat;
      final winRate = playerSide == Side.white
          ? (s.whitePct + s.drawPct * 0.5) / 100.0
          : (s.blackPct + s.drawPct * 0.5) / 100.0;
      final pop = s.totalGames / maxGames;
      final score = pop * 0.72 + winRate * 0.28;
      if (score > bestScore) {
        bestScore = score;
        best = item;
      }
    }

    return _LegalMoveCandidate(
      normMove: best.normMove,
      standardUci: best.standardUci,
    );
  }

  static _LegalMoveCandidate? _resolveLegalMove(
    Position pos,
    String rawUci, {
    required double weightShare,
  }) {
    final mv = Move.parse(rawUci.trim());
    if (mv == null) return null;
    if (!pos.isLegal(mv)) {
      if (mv is NormalMove) {
        final norm = pos.normalizeMove(mv);
        if (!pos.isLegal(norm)) return null;
        return _LegalMoveCandidate(
          normMove: norm,
          standardUci: _toStandardUci(pos, norm),
        );
      }
      return null;
    }
    final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
    return _LegalMoveCandidate(
      normMove: norm,
      standardUci: _toStandardUci(pos, mv),
    );
  }

  static String _toStandardUci(Position pos, Move move) {
    if (move is! NormalMove) return move.uci;
    final fromRole = pos.board.roleAt(move.from);
    final toPiece = pos.board.pieceAt(move.to);
    if (fromRole == Role.king &&
        move.from.rank == move.to.rank &&
        toPiece?.role == Role.rook &&
        toPiece?.color == pos.turn) {
      final destFile = move.to.file.value > move.from.file.value
          ? File.g
          : File.c;
      final destSq = Square.fromCoords(destFile, move.from.rank);
      return NormalMove(from: move.from, to: destSq).uci;
    }
    return move.uci;
  }

  /// Builds a personal opening repertoire directly from the user's own
  /// recent [SavedGame]s (up to [maxGames]), tracking 4–10 ply branches,
  /// win/draw/loss rates, and extending shorter lines via [BinaryOpeningBook].
  static Future<List<OpeningLine>> buildFromUserGames({
    required List<SavedGame> games,
    required Set<String> playerHandles,
    Side? filterSide,
    int maxGames = 40,
    int minPly = 4,
    int maxPly = 10,
    int maxLines = 12,
    OpeningBookLookup? lookup,
    OpeningStatsDatabase? fallbackDb,
  }) async {
    if (games.isEmpty) return const [];

    final effectiveFallback = fallbackDb ?? OpeningStatsDatabase.starterFallback;
    Future<OpeningPositionStats?> resolvePosition(
      String fen,
      List<String> prefixUci,
    ) async {
      if (lookup != null) return lookup(fen, prefixUci);
      final hit = await BinaryOpeningBook.instance.lookupByFen(
        fen,
        positionKey: prefixUci.join(' '),
      );
      if (hit != null && hit.moves.isNotEmpty) return hit;
      return effectiveFallback.statsForPrefix(prefixUci);
    }

    final sorted = [...games];
    sorted.sort((a, b) => b.playedAtIso.compareTo(a.playedAtIso));
    final recent = sorted.take(maxGames.clamp(1, 100));

    final clusters = <String, _PersonalBranchCluster>{};
    for (final game in recent) {
      if (game.pgn.trim().isEmpty) continue;
      final isWhite = matchesPlayerHandles(game.white, playerHandles);
      final isBlack = matchesPlayerHandles(game.black, playerHandles);
      Side? playerSide;
      if (isWhite && !isBlack) {
        playerSide = Side.white;
      } else if (isBlack && !isWhite) {
        playerSide = Side.black;
      } else if (!isWhite &&
          !isBlack &&
          (game.mode == 'ai' || game.mode == 'local')) {
        playerSide = Side.white;
      }
      if (playerSide == null) continue;
      if (filterSide != null && playerSide != filterSide) continue;

      final pgnGame = PgnGame.parsePgn(game.pgn);
      final variant = (pgnGame.headers['Variant'] ?? '').toLowerCase();
      if (variant.contains('960') ||
          variant.contains('fischer') ||
          (pgnGame.headers['FEN'] ?? '').trim().isNotEmpty) {
        continue;
      }

      Position pos = Chess.initial;
      final movesUci = <String>[];
      final movesSan = <String>[];
      for (final node in pgnGame.moves.mainline()) {
        if (movesUci.length >= maxPly) break;
        final parsed = pos.parseSan(node.san);
        if (parsed == null || !pos.isLegal(parsed)) break;
        final norm = parsed is NormalMove ? pos.normalizeMove(parsed) : parsed;
        movesUci.add(_toStandardUci(pos, norm));
        final (nextPos, cleanSan) = pos.makeSan(norm);
        pos = nextPos;
        movesSan.add(cleanSan);
      }

      if (movesUci.length < minPly) continue;

      final branchLen = movesUci.length >= 6 ? 6 : movesUci.length;
      final branchUci = movesUci.sublist(0, branchLen);
      final branchSan = movesSan.sublist(0, branchLen);
      final key = '${playerSide.name}|${branchUci.join(' ')}';

      final outcome = resolvePlayerOutcome(game, playerHandles);
      final ecoRaw = (pgnGame.headers['ECO'] ?? '').trim().toUpperCase();
      final eco = ecoRaw.length >= 3 ? ecoRaw.substring(0, 3) : 'PRS';
      final headerName = _extractOpeningLabel(pgnGame.headers);

      final cluster = clusters.putIfAbsent(
        key,
        () => _PersonalBranchCluster(
          side: playerSide!,
          baseUci: branchUci,
          baseSan: branchSan,
          eco: eco,
          openingLabel: headerName,
        ),
      );
      cluster.games += 1;
      if (outcome == 'win') {
        cluster.wins += 1;
      } else if (outcome == 'loss') {
        cluster.losses += 1;
      } else if (outcome == 'draw') {
        cluster.draws += 1;
      }
      if (cluster.eco == 'PRS' && eco != 'PRS') cluster.eco = eco;
      if (cluster.openingLabel.isEmpty && headerName.isNotEmpty) {
        cluster.openingLabel = headerName;
      }
    }

    if (clusters.isEmpty) return const [];

    final ranked = clusters.values.toList(growable: false)
      ..sort((a, b) {
        final byGames = b.games.compareTo(a.games);
        if (byGames != 0) return byGames;
        return b.losses.compareTo(a.losses);
      });

    final selected = ranked.take(maxLines.clamp(1, 30)).toList(growable: false);
    final result = <OpeningLine>[];

    for (final cluster in selected) {
      Position pos = Chess.initial;
      final extendedUci = <String>[];
      final extendedSan = <String>[];
      for (final uci in cluster.baseUci) {
        final mv = Move.parse(uci);
        if (mv == null) break;
        final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
        if (!pos.isLegal(norm)) break;
        extendedUci.add(_toStandardUci(pos, norm));
        final (nextPos, cleanSan) = pos.makeSan(norm);
        pos = nextPos;
        extendedSan.add(cleanSan);
      }

      // Extend shorter branches toward maxPly using book replies.
      while (extendedUci.length < maxPly) {
        final stats = await resolvePosition(pos.fen, extendedUci);
        if (stats == null || stats.moves.isEmpty) break;
        final candidates = _filterLegalCandidates(pos, stats.moves);
        if (candidates.isEmpty) break;
        final pick = candidates.first;
        extendedUci.add(pick.standardUci);
        final (nextPos, cleanSan) = pos.makeSan(pick.normMove);
        pos = nextPos;
        extendedSan.add(cleanSan);
      }

      final hash = BinaryOpeningBook.fnv1a64(
        '${cluster.side.name}|${cluster.baseUci.join(' ')}',
      ).toUnsigned(32).toRadixString(16);

      final winPct = cluster.games > 0
          ? ((cluster.wins * 100) / cluster.games).round()
          : 0;
      final lossPct = cluster.games > 0
          ? ((cluster.losses * 100) / cluster.games).round()
          : 0;
      final shortMoves = extendedSan.take(6).join(' ');
      final displayEn = cluster.openingLabel.isNotEmpty
          ? cluster.openingLabel
          : shortMoves;
      final sideAr = cluster.side == Side.white ? 'أبيض' : 'أسود';
      final sideEn = cluster.side == Side.white ? 'White' : 'Black';

      result.add(
        OpeningLine(
          id: 'personal_${cluster.side.name}_$hash',
          eco: cluster.eco,
          nameAr: '$displayEn ($sideAr)',
          nameEn: '$displayEn ($sideEn)',
          side: cluster.side,
          category: 'personal',
          movesUci: extendedUci,
          movesSan: extendedSan,
          ideaAr:
              'من مبارياتك (${cluster.games} مباراة • فوز $winPct% • خسارة $lossPct%)\n\u2066$shortMoves\u2069',
          ideaEn:
              'From your games (${cluster.games} played • $winPct% W • $lossPct% L)\n$shortMoves',
          keyTrapAr:
              cluster.losses > cluster.wins
                  ? 'نسبة خسارتك مرتفعة في هذا التفرع — تدرّب على ترتيب النقلات والرد الصحيح.'
                  : 'حافظ على هذا الخط وعمّق ردودك أمام تنويعات الخصوم.',
          keyTrapEn:
              cluster.losses > cluster.wins
                  ? 'High loss rate in this branch — drill the move order and key replies.'
                  : 'Solid score in your games — sharpen opponent side-lines.',
          difficulty: cluster.losses > cluster.wins ? 3 : 2,
          isCustom: true,
        ),
      );
    }

    return result;
  }

  static String _extractOpeningLabel(Map<String, String> headers) {
    final direct = (headers['Opening'] ?? '').trim();
    if (direct.isNotEmpty && direct != '?') {
      return direct.split(':').first.trim();
    }
    final ecoUrl = (headers['ECOUrl'] ?? '').trim();
    if (ecoUrl.isNotEmpty) {
      final seg = ecoUrl.split('/').lastWhere((s) => s.isNotEmpty, orElse: () => '');
      if (seg.isNotEmpty) {
        return seg
            .replaceAll('-', ' ')
            .replaceAll('_', ' ')
            .split(' ')
            .take(4)
            .join(' ');
      }
    }
    return '';
  }
}

class _PersonalBranchCluster {
  _PersonalBranchCluster({
    required this.side,
    required this.baseUci,
    required this.baseSan,
    required this.eco,
    required this.openingLabel,
  });

  final Side side;
  final List<String> baseUci;
  final List<String> baseSan;
  String eco;
  String openingLabel;
  int games = 0;
  int wins = 0;
  int draws = 0;
  int losses = 0;
}

class _BranchNode {
  const _BranchNode({
    required this.pos,
    required this.uci,
    required this.san,
    required this.weight,
  });

  final Position pos;
  final List<String> uci;
  final List<String> san;
  final double weight;
}

class _CompletedBranch {
  const _CompletedBranch(this.uci, this.san, this.weight);

  final List<String> uci;
  final List<String> san;
  final double weight;
}

class _LegalMoveCandidate {
  const _LegalMoveCandidate({
    required this.normMove,
    required this.standardUci,
  });

  final Move normMove;
  final String standardUci;
}
