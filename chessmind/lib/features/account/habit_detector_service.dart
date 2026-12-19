import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/app_storage.dart';
import '../../data/endgames_data.dart';
import '../openings/openings_controller.dart';
import '../review/review_cache_store.dart';
import '../train/mistake_flashcards_service.dart';

enum HabitKind {
  delayedCastling,
  backRankWeakness,
  loosePieces,
  passiveEndgameKing,
}

class DetectedHabit {
  const DetectedHabit({
    required this.kind,
    required this.occurrenceCount,
    this.linkedPuzzleTheme,
    this.linkedEndgameCategory,
  });

  final HabitKind kind;
  final int occurrenceCount;
  final String? linkedPuzzleTheme;
  final String? linkedEndgameCategory;

  String title(bool isAr) => switch (kind) {
        HabitKind.delayedCastling => isAr ? 'تأخر التبييت' : 'Delayed Castling',
        HabitKind.backRankWeakness =>
          isAr ? 'ضعف الصف الأخير' : 'Back-Rank Vulnerability',
        HabitKind.loosePieces => isAr ? 'قطع غير محمية' : 'Loose Pieces',
        HabitKind.passiveEndgameKing =>
          isAr ? 'خمول الملك في النهاية' : 'Passive Endgame King',
      };

  String tip(bool isAr) => switch (kind) {
        HabitKind.delayedCastling => isAr
            ? 'حاول تأمين ملكك بالتبييت قبل النقلة العاشرة.'
            : 'Aim to castle and secure your king before move 10.',
        HabitKind.backRankWeakness => isAr
            ? 'افتح متنفساً (Luft) لملكك عند تراجع القطع الثقيلة.'
            : 'Create luft for your king when heavy pieces stay on the board.',
        HabitKind.loosePieces => isAr
            ? 'تأكد أن كل قطعة متحركة محمية ولا تتركها معلّقة.'
            : 'Double-check every piece is defended before committing.',
        HabitKind.passiveEndgameKing => isAr
            ? 'فعّل ملكك نحو الوسط فور الدخول في النهاية.'
            : 'Activate your king toward the center as soon as the endgame starts.',
      };
}

enum WarmupItemKind { srsPuzzle, weaknessPuzzle, dueOpening, priorityEndgame }

class DailyWarmupItem {
  const DailyWarmupItem({
    required this.kind,
    required this.targetId,
    required this.titleAr,
    required this.titleEn,
  });

  final WarmupItemKind kind;
  final String targetId;
  final String titleAr;
  final String titleEn;

  String title(bool isAr) => isAr ? titleAr : titleEn;
}

class DailySmartWarmupPlan {
  const DailySmartWarmupPlan({
    required this.items,
    this.topHabit,
  });

  final List<DailyWarmupItem> items;
  final DetectedHabit? topHabit;

  bool get isEmpty => items.isEmpty;
}

/// Detects recurring chess habits across the user's recent games (<= 15) and
/// mistake cards, and builds a compact 3–4 item Daily Smart Warmup plan.
class HabitDetectorService {
  const HabitDetectorService._();

  static List<DetectedHabit> detectHabits({
    required List<SavedGame> games,
    required Iterable<PersonalMistakeCard> mistakeCards,
    ReviewCacheStore? reviewCache,
    Set<String> usernames = const {},
  }) {
    var delayedCastle = 0;
    var backRank = 0;
    var loose = 0;
    var passiveKing = 0;
    final lowerNames = usernames
        .map((u) => u.trim().toLowerCase())
        .where((u) => u.isNotEmpty)
        .toSet();

    Side inferUserSide(SavedGame g) {
      final w = g.white.trim().toLowerCase();
      final b = g.black.trim().toLowerCase();
      if (b == 'you' || b == 'أنت') return Side.black;
      if (w == 'you' || w == 'أنت') return Side.white;
      if (lowerNames.contains(b) && !lowerNames.contains(w)) {
        return Side.black;
      }
      return Side.white;
    }

    // 1. Inspect up to 15 recent saved games for structural habits.
    for (final g in games.take(15)) {
      if (g.pgn.trim().isEmpty) continue;
      final userSide = inferUserSide(g);
      final cached = reviewCache?.get(g.pgn);
      if (cached != null) {
        var castledByMove10 = false;
        var reachedMove10 = false;
        for (final m in cached.moves) {
          if (m.moverSide != userSide) {
            if (m.san.contains('#')) {
              final targetRank = userSide == Side.white ? '1' : '8';
              if (RegExp('[QR][a-h]?[1-8]?x?[a-h]$targetRank#').hasMatch(m.san)) {
                backRank++;
              }
            }
            continue;
          }
          if (m.ply <= 20 && m.san.startsWith('O-O')) {
            castledByMove10 = true;
          }
          if (m.ply >= 20) reachedMove10 = true;
        }
        if (reachedMove10 && !castledByMove10) {
          delayedCastle++;
        }
      } else {
        // Lightweight PGN-only heuristic for delayed castling.
        final hasCastle = g.pgn.contains('O-O');
        final hasMove12 = RegExp(r'(^|\s)12\.').hasMatch(g.pgn) || g.moveCount >= 22;
        if (hasMove12 && !hasCastle) {
          delayedCastle++;
        }
      }
    }

    // 2. Inspect personal mistake cards for tactical/endgame habits.
    for (final card in mistakeCards) {
      if (card.deleted) continue;
      final text =
          '${card.sourceTitle} ${card.explanationEn} ${card.explanationAr}'
              .toLowerCase();
      if (text.contains('back rank') ||
          text.contains('back-rank') ||
          text.contains('backrank') ||
          text.contains('الصف الأخير')) {
        backRank++;
      } else if (text.contains('hang') ||
          text.contains('loose') ||
          text.contains('undefended') ||
          text.contains('معلّق') ||
          text.contains('معلق') ||
          text.contains('غير محمي')) {
        loose++;
      } else if (text.contains('endgame') ||
          text.contains('king activity') ||
          text.contains('نهاية') ||
          text.contains('الملك')) {
        passiveKing++;
      } else if (card.fen.isNotEmpty) {
        try {
          final pos = Chess.fromSetup(Setup.parseFen(card.fen));
          if (pos.board.pieces.length <= 10) passiveKing++;
        } catch (_) {}
      }
    }

    final habits = <DetectedHabit>[
      if (delayedCastle > 0)
        DetectedHabit(
          kind: HabitKind.delayedCastling,
          occurrenceCount: delayedCastle,
          linkedPuzzleTheme: 'kingsideAttack',
        ),
      if (backRank > 0)
        DetectedHabit(
          kind: HabitKind.backRankWeakness,
          occurrenceCount: backRank,
          linkedPuzzleTheme: 'backRankMate',
        ),
      if (loose > 0)
        DetectedHabit(
          kind: HabitKind.loosePieces,
          occurrenceCount: loose,
          linkedPuzzleTheme: 'hangingPiece',
        ),
      if (passiveKing > 0)
        DetectedHabit(
          kind: HabitKind.passiveEndgameKing,
          occurrenceCount: passiveKing,
          linkedEndgameCategory: 'pawnEndgames',
        ),
    ]..sort((a, b) => b.occurrenceCount.compareTo(a.occurrenceCount));

    return habits;
  }

  static DailySmartWarmupPlan buildWarmupPlan({
    required UserStats stats,
    required OpeningsState openingsState,
    required List<DetectedHabit> habits,
    DateTime? now,
  }) {
    final ts = (now ?? DateTime.now()).toUtc();
    final items = <DailyWarmupItem>[];

    // Up to 2 due SRS / weakness puzzles
    final dueSrs = stats.puzzleSrs.values
        .where((e) => e.isDue(ts))
        .toList(growable: false)
      ..sort((a, b) => a.dueAtIso.compareTo(b.dueAtIso));

    for (final entry in dueSrs.take(2)) {
      items.add(
        DailyWarmupItem(
          kind: WarmupItemKind.srsPuzzle,
          targetId: entry.puzzleId,
          titleAr: 'لغز للمراجعة',
          titleEn: 'Due puzzle review',
        ),
      );
    }

    if (items.length < 2 && habits.isNotEmpty) {
      final theme = habits.first.linkedPuzzleTheme;
      if (theme != null && theme.isNotEmpty) {
        items.add(
          DailyWarmupItem(
            kind: WarmupItemKind.weaknessPuzzle,
            targetId: theme,
            titleAr: 'تدريب على نقطة ضعفك',
            titleEn: 'Target habit drill',
          ),
        );
      }
    }

    // 1 due opening line
    final dueOpenings = openingsState.allDueCards;
    if (dueOpenings.isNotEmpty) {
      final line = dueOpenings.first;
      items.add(
        DailyWarmupItem(
          kind: WarmupItemKind.dueOpening,
          targetId: line.id,
          titleAr: line.name(true),
          titleEn: line.name(false),
        ),
      );
    }

    // 1 priority endgame drill
    if (stats.priorityEndgameDrillIds.isNotEmpty) {
      final drillId = stats.priorityEndgameDrillIds.first;
      EndgameDrill? drill;
      for (final d in kEndgameDrills) {
        if (d.id == drillId) {
          drill = d;
          break;
        }
      }
      if (drill != null) {
        items.add(
          DailyWarmupItem(
            kind: WarmupItemKind.priorityEndgame,
            targetId: drill.id,
            titleAr: drill.title(true),
            titleEn: drill.title(false),
          ),
        );
      }
    }

    return DailySmartWarmupPlan(
      items: items,
      topHabit: habits.isNotEmpty ? habits.first : null,
    );
  }
}

final habitDetectorProvider = Provider<List<DetectedHabit>>((ref) {
  final stats = ref.watch(userStatsProvider);
  final cache = ref.watch(reviewCacheStoreProvider);
  return HabitDetectorService.detectHabits(
    games: stats.savedGames,
    mistakeCards: stats.mistakeCards.values,
    reviewCache: cache,
  );
});

final dailySmartWarmupProvider = Provider<DailySmartWarmupPlan>((ref) {
  final stats = ref.watch(userStatsProvider);
  final openings = ref.watch(openingsControllerProvider);
  final habits = ref.watch(habitDetectorProvider);
  return HabitDetectorService.buildWarmupPlan(
    stats: stats,
    openingsState: openings,
    habits: habits,
  );
});
