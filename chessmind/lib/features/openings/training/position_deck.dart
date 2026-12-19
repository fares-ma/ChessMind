import 'package:dartchess/dartchess.dart';

import '../../../core/engine/chess_engine_service.dart';
import '../../../data/binary_opening_book.dart';
import '../../../data/openings_data.dart';

/// Confidence time ladder for opening positions.
///
/// Level 0 = never learned. A freshly learned position starts at level 1
/// (review in 5 minutes). Every correct answer given while the position is
/// DUE climbs one rung; answers given before the due time never raise the
/// level, so confidence cannot be farmed in one sitting.
class ConfidenceLadder {
  const ConfidenceLadder._();

  static const List<Duration> intervals = [
    Duration.zero, // 0: new
    Duration(minutes: 5), // 1
    Duration(minutes: 30), // 2
    Duration(hours: 2), // 3
    Duration(hours: 8), // 4
    Duration(hours: 24), // 5
    Duration(days: 3), // 6
    Duration(days: 7), // 7
    Duration(days: 30), // 8: one month
  ];

  static const int maxLevel = 8;

  /// From this level on a position sits in the "Done" pile (>= 24h).
  static const int doneLevel = 5;

  static Duration intervalFor(int level) =>
      intervals[level.clamp(0, maxLevel)];

  static String label(int level, bool isAr) {
    switch (level.clamp(0, maxLevel)) {
      case 0:
        return isAr ? 'جديد' : 'New';
      case 1:
        return isAr ? '5 دقائق' : '5m';
      case 2:
        return isAr ? '30 دقيقة' : '30m';
      case 3:
        return isAr ? 'ساعتان' : '2h';
      case 4:
        return isAr ? '8 ساعات' : '8h';
      case 5:
        return isAr ? '24 ساعة' : '24h';
      case 6:
        return isAr ? '3 أيام' : '3d';
      case 7:
        return isAr ? '7 أيام' : '7d';
      default:
        return isAr ? 'شهر' : '1mo';
    }
  }
}

/// How the user answered a single position.
enum PositionAnswer { correct, alternative, hinted, mistake }

/// The three review piles (plus "new" for never-learned positions).
enum FlashPile { fresh, mistake, unsure, done }

extension FlashPileText on FlashPile {
  String label(bool isAr) => switch (this) {
        FlashPile.fresh => isAr ? 'جديد' : 'New',
        FlashPile.mistake => isAr ? 'أخطاء' : 'Mistake',
        FlashPile.unsure => isAr ? 'غير متأكد' : 'Unsure',
        FlashPile.done => isAr ? 'متقَن' : 'Done',
      };
}

/// One flash card = one position where it is the user's turn to move.
class PositionCard {
  const PositionCard({
    required this.fen4,
    required this.expectedUci,
    this.lineIds = const <String>[],
    this.level = 0,
    this.dueAtIso = '',
    this.reviews = 0,
    this.correct = 0,
    this.lapses = 0,
    this.lastResult,
    this.updatedAtIso = '',
    this.ply = 0,
  });

  /// Position key: first four FEN fields (board, turn, castling, ep).
  final String fen4;
  final String expectedUci;
  final List<String> lineIds;
  final int level;
  final String dueAtIso;
  final int reviews;
  final int correct;
  final int lapses;
  final PositionAnswer? lastResult;
  final String updatedAtIso;

  /// Ply index (0-based) inside the line where the position first appeared.
  final int ply;

  Side get sideToMove => fen4.split(' ').length > 1 && fen4.split(' ')[1] == 'b'
      ? Side.black
      : Side.white;

  DateTime? get dueAt => DateTime.tryParse(dueAtIso);

  bool isDue(DateTime now) {
    if (level <= 0) return false;
    final due = dueAt;
    if (due == null) return true;
    return !due.isAfter(now.toUtc());
  }

  FlashPile get pile {
    if (level <= 0) return FlashPile.fresh;
    if (lastResult == PositionAnswer.mistake) return FlashPile.mistake;
    if (level >= ConfidenceLadder.doneLevel) return FlashPile.done;
    return FlashPile.unsure;
  }

  /// Applies an answer. A correct answer only climbs the ladder when the card
  /// is due (or brand new), which is what makes mastery time-based.
  PositionCard answer(PositionAnswer a, DateTime now) {
    final nowUtc = now.toUtc();
    final due = isDue(nowUtc) || level <= 0;
    var nextLevel = level;
    var nextDue = dueAtIso;
    var nextLapses = lapses;
    var nextCorrect = correct;
    switch (a) {
      case PositionAnswer.correct:
        nextCorrect++;
        if (due) {
          nextLevel = (level + 1).clamp(1, ConfidenceLadder.maxLevel);
          nextDue = nowUtc
              .add(ConfidenceLadder.intervalFor(nextLevel))
              .toIso8601String();
        }
      case PositionAnswer.alternative:
        // A valid but non-repertoire move: no climb, no lapse; the same rung
        // is simply scheduled again.
        if (due) {
          nextLevel = level.clamp(1, ConfidenceLadder.maxLevel);
          nextDue = nowUtc
              .add(ConfidenceLadder.intervalFor(nextLevel))
              .toIso8601String();
        }
      case PositionAnswer.hinted:
        if (due) {
          nextLevel = (level - 1).clamp(1, ConfidenceLadder.maxLevel);
          nextDue = nowUtc
              .add(ConfidenceLadder.intervalFor(nextLevel))
              .toIso8601String();
        }
      case PositionAnswer.mistake:
        nextLapses++;
        nextLevel = 1;
        nextDue = nowUtc.add(ConfidenceLadder.intervalFor(1)).toIso8601String();
    }
    // Keep non-due Mistake-pile cards in the mistake pile until a scheduled due
    // review (prevents Hint / Alternative on cooldown from bypassing mistakes).
    final preserveMistake =
        !due && lastResult == PositionAnswer.mistake && a != PositionAnswer.mistake;
    return copyWith(
      level: nextLevel,
      dueAtIso: nextDue,
      reviews: reviews + 1,
      correct: nextCorrect,
      lapses: nextLapses,
      lastResult: preserveMistake ? lastResult : a,
      updatedAtIso: nowUtc.toIso8601String(),
    );
  }

  PositionCard copyWith({
    String? expectedUci,
    List<String>? lineIds,
    int? level,
    String? dueAtIso,
    int? reviews,
    int? correct,
    int? lapses,
    PositionAnswer? lastResult,
    String? updatedAtIso,
    int? ply,
  }) =>
      PositionCard(
        fen4: fen4,
        expectedUci: expectedUci ?? this.expectedUci,
        lineIds: lineIds ?? this.lineIds,
        level: level ?? this.level,
        dueAtIso: dueAtIso ?? this.dueAtIso,
        reviews: reviews ?? this.reviews,
        correct: correct ?? this.correct,
        lapses: lapses ?? this.lapses,
        lastResult: lastResult ?? this.lastResult,
        updatedAtIso: updatedAtIso ?? this.updatedAtIso,
        ply: ply ?? this.ply,
      );

  Map<String, dynamic> toJson() => {
        'fen4': fen4,
        'move': expectedUci,
        'lines': lineIds,
        'level': level,
        'due': dueAtIso,
        'reviews': reviews,
        'correct': correct,
        'lapses': lapses,
        if (lastResult != null) 'last': lastResult!.name,
        'updated': updatedAtIso,
        'ply': ply,
      };

  factory PositionCard.fromJson(Map<String, dynamic> json) {
    final lastName = json['last'] as String?;
    return PositionCard(
      fen4: json['fen4'] as String? ?? '',
      expectedUci: json['move'] as String? ?? '',
      lineIds: (json['lines'] as List?)?.whereType<String>().toList() ??
          const <String>[],
      level: (json['level'] as num?)?.toInt() ?? 0,
      dueAtIso: json['due'] as String? ?? '',
      reviews: (json['reviews'] as num?)?.toInt() ?? 0,
      correct: (json['correct'] as num?)?.toInt() ?? 0,
      lapses: (json['lapses'] as num?)?.toInt() ?? 0,
      lastResult: PositionAnswer.values
          .where((v) => v.name == lastName)
          .firstOrNull,
      updatedAtIso: json['updated'] as String? ?? '',
      ply: (json['ply'] as num?)?.toInt() ?? 0,
    );
  }
}

/// A position along a line where it is the line owner's turn.
class LinePosition {
  const LinePosition({
    required this.ply,
    required this.fen4,
    required this.fen,
    required this.expectedUci,
  });

  final int ply;
  final String fen4;
  final String fen;
  final String expectedUci;
}

final Map<String, List<LinePosition>> _linePositionsCache = {};

/// The user-to-move positions of [line] (cached by id + moves).
List<LinePosition> userPositionsOfLine(OpeningLine line) {
  final key = '${line.id}|${line.side.name}|${line.movesUci.join(' ')}';
  final cached = _linePositionsCache[key];
  if (cached != null) return cached;
  final out = <LinePosition>[];
  Position pos = Chess.initial;
  for (var i = 0; i < line.movesUci.length; i++) {
    final parsed = Move.parse(line.movesUci[i]);
    if (parsed == null || !pos.isLegal(parsed)) break;
    final norm = parsed is NormalMove ? pos.normalizeMove(parsed) : parsed;
    if (pos.turn == line.side) {
      out.add(
        LinePosition(
          ply: i,
          fen4: BinaryOpeningBook.normalizeFen4(pos.fen),
          fen: pos.fen,
          expectedUci: canonicalEngineUci(pos, norm),
        ),
      );
    }
    pos = pos.playUnchecked(norm);
  }
  if (_linePositionsCache.length > 4000) _linePositionsCache.clear();
  _linePositionsCache[key] = out;
  return out;
}

/// Pure container for all position cards keyed by fen4.
class PositionDeck {
  const PositionDeck(this.cards);

  factory PositionDeck.fromJson(Map<String, dynamic> json) {
    final cards = <String, PositionCard>{};
    for (final e in json.entries) {
      if (e.value is Map<String, dynamic>) {
        final c = PositionCard.fromJson(e.value as Map<String, dynamic>);
        if (c.fen4.isNotEmpty) cards[e.key] = c;
      }
    }
    return PositionDeck(cards);
  }

  static const empty = PositionDeck(<String, PositionCard>{});

  final Map<String, PositionCard> cards;

  Map<String, dynamic> toJson() =>
      {for (final e in cards.entries) e.key: e.value.toJson()};

  PositionCard? operator [](String fen4) => cards[fen4];

  PositionDeck put(PositionCard card) =>
      PositionDeck({...cards, card.fen4: card});

  List<PositionCard> cardsOfLine(OpeningLine line) => [
        for (final p in userPositionsOfLine(line))
          if (cards[p.fen4] != null) cards[p.fen4]!,
      ];

  /// 0–10 mastery points for a line: average ladder level of its positions.
  int lineMastery(OpeningLine line) {
    final positions = userPositionsOfLine(line);
    if (positions.isEmpty) return 0;
    var sum = 0;
    for (final p in positions) {
      sum += (cards[p.fen4]?.level ?? 0).clamp(0, ConfidenceLadder.maxLevel);
    }
    return ((sum * 10) / (positions.length * ConfidenceLadder.maxLevel))
        .round()
        .clamp(0, 10);
  }

  /// Progressive depth tier for [line]:
  /// - Tier 1 (limit 3 user moves): default for a newly added / untrained line.
  /// - Tier 2 (limit 6 user moves): unlocks once all first-3 positions have level >= 2.
  /// - Tier 3 (full line): unlocks once all first-6 positions have level >= 2.
  int unlockedDepthTierForLine(OpeningLine line) {
    final all = userPositionsOfLine(line);
    if (all.length <= 3) return 3;
    final firstThreeMastered = all
        .take(3)
        .every((p) => (cards[p.fen4]?.level ?? 0) >= 2);
    if (!firstThreeMastered) return 1;
    if (all.length <= 6) return 3;
    final firstSixMastered = all
        .take(6)
        .every((p) => (cards[p.fen4]?.level ?? 0) >= 2);
    return firstSixMastered ? 3 : 2;
  }

  /// User-to-move positions of [line] currently unlocked by progressive depth.
  List<LinePosition> unlockedUserPositionsOfLine(OpeningLine line) {
    final all = userPositionsOfLine(line);
    return switch (unlockedDepthTierForLine(line)) {
      1 => all.take(3).toList(growable: false),
      2 => all.take(6).toList(growable: false),
      _ => all,
    };
  }

  /// Ply indices of [line] whose position is due now.
  List<int> duePliesOfLine(OpeningLine line, DateTime now) => [
        for (final p in userPositionsOfLine(line))
          if (cards[p.fen4]?.isDue(now) ?? false) p.ply,
      ];

  /// Ply indices of [line] that are both unlocked and due now.
  List<int> unlockedDuePliesOfLine(OpeningLine line, DateTime now) => [
        for (final p in unlockedUserPositionsOfLine(line))
          if (cards[p.fen4]?.isDue(now) ?? false) p.ply,
      ];

  /// Pile of the weakest position in the line (null = not started).
  FlashPile linePile(OpeningLine line) {
    final cs = cardsOfLine(line);
    if (cs.isEmpty) return FlashPile.fresh;
    if (cs.any((c) => c.pile == FlashPile.mistake)) return FlashPile.mistake;
    if (cs.length < userPositionsOfLine(line).length) return FlashPile.unsure;
    if (cs.every((c) => c.pile == FlashPile.done)) return FlashPile.done;
    return FlashPile.unsure;
  }

  DateTime? nextDueOfLine(OpeningLine line) {
    DateTime? best;
    for (final c in cardsOfLine(line)) {
      final d = c.dueAt;
      if (d == null) continue;
      if (best == null || d.isBefore(best)) best = d;
    }
    return best;
  }

  /// Adds the positions of a freshly learned line at level 1 (5 minutes).
  /// Positions already in the deck (shared with other lines) keep their
  /// progress. Plies in [missedPlies] start in the Mistake pile.
  PositionDeck seedLearnedLine(
    OpeningLine line,
    DateTime now, {
    Set<int> missedPlies = const <int>{},
  }) {
    final next = Map<String, PositionCard>.from(cards);
    final nowUtc = now.toUtc();
    for (final p in userPositionsOfLine(line)) {
      final existing = next[p.fen4];
      if (existing != null && existing.level > 0) {
        if (!existing.lineIds.contains(line.id)) {
          next[p.fen4] = existing.copyWith(
            lineIds: [...existing.lineIds, line.id],
          );
        }
        continue;
      }
      next[p.fen4] = PositionCard(
        fen4: p.fen4,
        expectedUci: p.expectedUci,
        lineIds: [line.id],
        level: 1,
        dueAtIso:
            nowUtc.add(ConfidenceLadder.intervalFor(1)).toIso8601String(),
        reviews: 1,
        correct: missedPlies.contains(p.ply) ? 0 : 1,
        lapses: missedPlies.contains(p.ply) ? 1 : 0,
        lastResult: missedPlies.contains(p.ply)
            ? PositionAnswer.mistake
            : PositionAnswer.correct,
        updatedAtIso: nowUtc.toIso8601String(),
        ply: p.ply,
      );
    }
    return PositionDeck(next);
  }

  /// Number of due positions among [lines] (deduplicated by fen4).
  int dueCount(Iterable<OpeningLine> lines, DateTime now) {
    final seen = <String>{};
    for (final l in lines) {
      for (final p in userPositionsOfLine(l)) {
        if ((cards[p.fen4]?.isDue(now) ?? false)) seen.add(p.fen4);
      }
    }
    return seen.length;
  }
}

/// Maps a legacy SM-2 line card to a confidence ladder level.
int ladderLevelFromSm2({
  required int repetitions,
  required int intervalDays,
  required int totalReviews,
}) {
  if (totalReviews <= 0) return 0;
  if (repetitions <= 0) return 1;
  if (intervalDays <= 0) return repetitions.clamp(1, 4);
  if (intervalDays <= 1) return 5;
  if (intervalDays <= 3) return 6;
  if (intervalDays <= 14) return 7;
  return 8;
}

/// Result of [migrateSm2ToPositionDeck].
class DeckMigrationResult {
  const DeckMigrationResult({
    required this.deck,
    required this.learned,
    required this.migratedLines,
  });

  final PositionDeck deck;
  final Map<String, String> learned;
  final int migratedLines;
}

/// Idempotent migration of per-line SM-2 progress into per-position cards.
///
/// * Every line with at least one SM-2 review is marked learned (it was
///   already being drilled, so it must not be sent back to the learn phase).
/// * Each of its user positions gets a card whose level and due date come
///   from the SM-2 schedule (the due date is preserved exactly, so nothing
///   becomes due earlier or later than before the migration).
/// * Shared positions keep the highest level found; review counts are kept.
/// * Lines already marked learned are left untouched, so running the
///   migration again (e.g. after a sync brought new SM-2 rows) only imports
///   the missing lines and never loses progress.
DeckMigrationResult migrateSm2ToPositionDeck({
  required Map<String, ({int repetitions, int intervalDays, String dueAtIso, int totalReviews, int correctReviews})>
      sm2,
  required Iterable<OpeningLine> lines,
  required PositionDeck deck,
  required Map<String, String> learned,
  required DateTime now,
}) {
  final nextCards = Map<String, PositionCard>.from(deck.cards);
  final nextLearned = Map<String, String>.from(learned);
  var migrated = 0;
  final nowIso = now.toUtc().toIso8601String();
  for (final line in lines) {
    if (nextLearned.containsKey(line.id)) continue;
    final card = sm2[line.id];
    if (card == null || card.totalReviews <= 0) continue;
    final level = ladderLevelFromSm2(
      repetitions: card.repetitions,
      intervalDays: card.intervalDays,
      totalReviews: card.totalReviews,
    );
    final due = DateTime.tryParse(card.dueAtIso)?.toUtc().toIso8601String() ??
        nowIso;
    for (final p in userPositionsOfLine(line)) {
      final existing = nextCards[p.fen4];
      if (existing != null && existing.level >= level) {
        if (!existing.lineIds.contains(line.id)) {
          nextCards[p.fen4] =
              existing.copyWith(lineIds: [...existing.lineIds, line.id]);
        }
        continue;
      }
      nextCards[p.fen4] = PositionCard(
        fen4: p.fen4,
        expectedUci: p.expectedUci,
        lineIds: {...?existing?.lineIds, line.id}.toList(),
        level: level,
        dueAtIso: due,
        reviews: card.totalReviews,
        correct: card.correctReviews,
        lapses: (card.totalReviews - card.correctReviews).clamp(0, 1 << 20),
        lastResult: card.repetitions <= 0
            ? PositionAnswer.mistake
            : PositionAnswer.correct,
        updatedAtIso: nowIso,
        ply: p.ply,
      );
    }
    nextLearned[line.id] = nowIso;
    migrated++;
  }
  return DeckMigrationResult(
    deck: PositionDeck(nextCards),
    learned: nextLearned,
    migratedLines: migrated,
  );
}
