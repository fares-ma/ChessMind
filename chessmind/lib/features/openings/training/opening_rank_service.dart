import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../../../data/openings_data.dart';
import 'position_deck.dart';

/// One rung of the opening rank ladder.
class OpeningRankTier {
  const OpeningRankTier(this.en, this.ar, this.topPositions);

  final String en;
  final String ar;

  /// Number of top positions of an opening that must be learned.
  final int topPositions;

  String label(bool isAr) => isAr ? ar : en;
}

/// Index 0 is the "no rank yet" state; 1..9 are earned ranks.
const List<OpeningRankTier> kOpeningRankTiers = [
  OpeningRankTier('Starter', 'بداية الطريق', 0),
  OpeningRankTier('Beginner', 'مبتدئ', 3),
  OpeningRankTier('Novice', 'ناشئ', 6),
  OpeningRankTier('Apprentice', 'متدرّب', 10),
  OpeningRankTier('Adept', 'متمكّن', 15),
  OpeningRankTier('Graduate', 'متخرّج', 25),
  OpeningRankTier('Expert', 'خبير', 40),
  OpeningRankTier('Master', 'أستاذ', 60),
  OpeningRankTier('Grandmaster', 'أستاذ كبير', 90),
  OpeningRankTier('Legend', 'أسطورة', 130),
];

int get kMaxOpeningRank => kOpeningRankTiers.length - 1;

/// A position counts as "learned" for ranks once it reached the Done pile
/// (24h confidence or more). Reaching it needs several spaced, due reviews,
/// so ranks cannot be earned in one sitting.
bool isPositionLearnedForRank(PositionCard? c) =>
    c != null && c.level >= ConfidenceLadder.doneLevel;

/// Rank of one opening (family + side) of the user's repertoire.
class OpeningSystemRank {
  const OpeningSystemRank({
    required this.key,
    required this.side,
    required this.nameEn,
    required this.nameAr,
    required this.totalPositions,
    required this.learnedPositions,
    required this.rank,
    required this.positionsToNext,
    required this.missingPositionsForNext,
  });

  final String key;
  final Side side;
  final String nameEn;
  final String nameAr;
  final int totalPositions;
  final int learnedPositions;
  final int rank;

  /// Unlearned positions among the top-N of the next rank.
  final int positionsToNext;

  /// Positions the opening still lacks to even contain the next top-N.
  final int missingPositionsForNext;

  String name(bool isAr) => isAr ? nameAr : nameEn;
}

class OverallOpeningRank {
  const OverallOpeningRank({
    required this.rank,
    required this.systems,
    required this.bestWhite,
    required this.secondBlack,
  });

  /// Overall rank = rank reached by at least 1 White and 2 Black openings.
  final int rank;
  final List<OpeningSystemRank> systems;
  final OpeningSystemRank? bestWhite;
  final OpeningSystemRank? secondBlack;

  int get nextRank => math.min(rank + 1, kMaxOpeningRank);

  bool get isMax => rank >= kMaxOpeningRank;

  /// Openings that already hold the next rank, per side.
  int whiteAtNext() => systems
      .where((s) => s.side == Side.white && s.rank >= nextRank)
      .length;

  int blackAtNext() => systems
      .where((s) => s.side == Side.black && s.rank >= nextRank)
      .length;
}

String openingFamilyName(String name) {
  final cut = name.split(':').first.trim();
  return cut.isEmpty ? name.trim() : cut;
}

/// Groups repertoire lines into openings and computes their ranks.
OverallOpeningRank computeOpeningRanks({
  required Iterable<OpeningLine> repertoire,
  required PositionDeck deck,
}) {
  final groups = <String, List<OpeningLine>>{};
  for (final l in repertoire) {
    final key = '${l.side.name}|${openingFamilyName(l.nameEn).toLowerCase()}';
    groups.putIfAbsent(key, () => []).add(l);
  }

  final systems = <OpeningSystemRank>[];
  for (final e in groups.entries) {
    final lines = e.value;
    final first = lines.first;
    // Position -> (ply, number of lines through it).
    final ply = <String, int>{};
    final weight = <String, int>{};
    for (final l in lines) {
      for (final p in userPositionsOfLine(l)) {
        ply[p.fen4] = math.min(ply[p.fen4] ?? 999, p.ply);
        weight[p.fen4] = (weight[p.fen4] ?? 0) + 1;
      }
    }
    final ordered = ply.keys.toList()
      ..sort((a, b) {
        final byPly = ply[a]!.compareTo(ply[b]!);
        if (byPly != 0) return byPly;
        return weight[b]!.compareTo(weight[a]!);
      });

    var rank = 0;
    for (var r = 1; r <= kMaxOpeningRank; r++) {
      final n = kOpeningRankTiers[r].topPositions;
      if (ordered.length < n) break;
      final ok = ordered.take(n).every((k) => isPositionLearnedForRank(deck[k]));
      if (!ok) break;
      rank = r;
    }
    final next = math.min(rank + 1, kMaxOpeningRank);
    final nextN = kOpeningRankTiers[next].topPositions;
    final toNext = rank >= kMaxOpeningRank
        ? 0
        : ordered
            .take(nextN)
            .where((k) => !isPositionLearnedForRank(deck[k]))
            .length;
    final missing =
        rank >= kMaxOpeningRank ? 0 : math.max(0, nextN - ordered.length);
    systems.add(
      OpeningSystemRank(
        key: e.key,
        side: first.side,
        nameEn: openingFamilyName(first.nameEn),
        nameAr: openingFamilyName(first.nameAr),
        totalPositions: ordered.length,
        learnedPositions:
            ordered.where((k) => isPositionLearnedForRank(deck[k])).length,
        rank: rank,
        positionsToNext: toNext,
        missingPositionsForNext: missing,
      ),
    );
  }

  systems.sort((a, b) {
    final byRank = b.rank.compareTo(a.rank);
    if (byRank != 0) return byRank;
    return b.learnedPositions.compareTo(a.learnedPositions);
  });
  final whites = systems.where((s) => s.side == Side.white).toList();
  final blacks = systems.where((s) => s.side == Side.black).toList();
  final bestWhite = whites.isNotEmpty ? whites.first : null;
  final secondBlack = blacks.length >= 2 ? blacks[1] : null;
  final overall = math.min(bestWhite?.rank ?? 0, secondBlack?.rank ?? 0);
  return OverallOpeningRank(
    rank: overall,
    systems: systems,
    bestWhite: bestWhite,
    secondBlack: secondBlack,
  );
}

/// One position of a rank test.
class RankTestItem {
  const RankTestItem({
    required this.fen,
    required this.fen4,
    required this.expectedUci,
    required this.lineId,
    required this.ply,
  });

  final String fen;
  final String fen4;
  final String expectedUci;
  final String lineId;
  final int ply;
}

const int kRankTestMaxPositions = 50;
const int kRankTestMinPositions = 10;
const double kRankTestPassRatio = 0.85;
const Duration kRankTestFailCooldown = Duration(hours: 24);

/// Samples up to [max] learned positions from the user's repertoire, the
/// weakest first (lowest ladder level, most lapses), shuffled inside equal
/// weakness so two tests are not identical.
List<RankTestItem> sampleRankTestPositions({
  required Iterable<OpeningLine> learnedLines,
  required PositionDeck deck,
  math.Random? random,
  int max = kRankTestMaxPositions,
}) {
  final rnd = random ?? math.Random();
  final byFen = <String, RankTestItem>{};
  for (final l in learnedLines) {
    for (final p in userPositionsOfLine(l)) {
      final c = deck[p.fen4];
      if (c == null || c.level <= 0) continue;
      byFen.putIfAbsent(
        p.fen4,
        () => RankTestItem(
          fen: p.fen,
          fen4: p.fen4,
          expectedUci: p.expectedUci,
          lineId: l.id,
          ply: p.ply,
        ),
      );
    }
  }
  final items = byFen.values.toList()..shuffle(rnd);
  items.sort((a, b) {
    final ca = deck[a.fen4]!;
    final cb = deck[b.fen4]!;
    final byLevel = ca.level.compareTo(cb.level);
    if (byLevel != 0) return byLevel;
    return cb.lapses.compareTo(ca.lapses);
  });
  return items.take(max).toList(growable: false);
}

bool rankTestPassed(int correct, int total) =>
    total > 0 && correct / total >= kRankTestPassRatio;

/// XP for confirming [rank] the first time (0 when already granted).
int rankTestXpFor({required int rank, required int alreadyAwardedRank}) {
  if (rank <= alreadyAwardedRank) return 0;
  var xp = 0;
  for (var r = alreadyAwardedRank + 1; r <= rank; r++) {
    xp += 50 * r;
  }
  return xp;
}
