import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/app_storage.dart';
import '../../data/binary_opening_book.dart';
import '../../data/endgames_data.dart';
import '../openings/openings_controller.dart';
import '../review/game_review_service.dart';

class ClosedLoopOutcome {
  const ClosedLoopOutcome({
    this.dueOpeningFen4,
    this.priorityEndgameDrillId,
  });

  final String? dueOpeningFen4;
  final String? priorityEndgameDrillId;

  bool get didScheduleAnything =>
      dueOpeningFen4 != null || priorityEndgameDrillId != null;
}

/// Closes the coaching loop automatically after every game review:
/// 1. Earliest opening deviation (ply <= 16) -> marks matching repertoire card
///    due immediately so it surfaces in the next opening rehearsal.
/// 2. Thrown winning/drawn endgame (pieceCount <= 10, cpLoss >= 150, isError)
///    -> maps material signature to the closest drill in [kEndgameDrills] and
///    stores it in [UserStats.priorityEndgameDrillIds].
class ClosedLoopTrainerService {
  ClosedLoopTrainerService(this._ref);

  final Ref _ref;

  /// Maps a board position with <= 10 pieces to the closest drill ID in
  /// [kEndgameDrills].
  static String closestEndgameDrillId(Board board) {
    final queens = board.queens.size;
    final rooks = board.rooks.size;
    final bishops = board.bishops.size;
    final knights = board.knights.size;
    final pawns = board.pawns.size;

    final String desiredId;
    if (queens == 1 && rooks == 0 && bishops == 0 && knights == 0 && pawns == 0) {
      desiredId = 'mate_kq_k';
    } else if (queens > 0) {
      desiredId = 'queen_vs_7th_pawn';
    } else if (rooks > 0 && pawns == 0) {
      desiredId = 'mate_kr_k';
    } else if (rooks > 0) {
      desiredId = 'rook_lucena';
    } else if (bishops > 0 || knights > 0) {
      desiredId = bishops > 0 ? 'minor_opposite_bishops' : 'minor_knight_fork';
    } else {
      desiredId = 'pawn_opposition_1';
    }

    for (final drill in kEndgameDrills) {
      if (drill.id == desiredId) return drill.id;
    }
    return kEndgameDrills.first.id;
  }

  ClosedLoopOutcome processReviewedGame({
    required GameReviewReport report,
    required Side userSide,
    DateTime? now,
  }) {
    String? markedFen4;
    String? flaggedDrillId;

    // 1. Earliest opening deviation (ply <= 16) matching a known repertoire card.
    final devPly = report.firstTheoryDeviationPly;
    if (devPly != null && devPly <= 16 && devPly - 1 < report.moves.length) {
      final devMove = report.moves[devPly - 1];
      if (devMove.moverSide == userSide) {
        final fen4 = BinaryOpeningBook.normalizeFen4(devMove.fenBefore);
        try {
          final marked = _ref
              .read(openingsControllerProvider.notifier)
              .markPositionDueForFen4(fen4, now: now);
          if (marked) markedFen4 = fen4;
        } catch (_) {}
      }
    }

    if (markedFen4 == null) {
      for (final m in report.moves) {
        if (m.ply > 16) break;
        if (m.moverSide != userSide) continue;
        final isDeviation = m.expectedTheorySan != null || m.centipawnLoss >= 90;
        if (!isDeviation) continue;
        final fen4 = BinaryOpeningBook.normalizeFen4(m.fenBefore);
        try {
          final marked = _ref
              .read(openingsControllerProvider.notifier)
              .markPositionDueForFen4(fen4, now: now);
          if (marked) {
            markedFen4 = fen4;
            break;
          }
        } catch (_) {}
      }
    }

    // 2. Thrown winning/drawn endgame (pieceCount <= 10, cpLoss >= 150, isError).
    for (final m in report.moves) {
      if (m.moverSide != userSide) continue;
      if (!m.isError || m.centipawnLoss < 150) continue;
      try {
        final pos = Chess.fromSetup(Setup.parseFen(m.fenBefore));
        if (pos.board.pieces.length <= 10) {
          final drillId = closestEndgameDrillId(pos.board);
          _ref.read(userStatsProvider.notifier).addPriorityEndgameDrill(drillId);
          flaggedDrillId = drillId;
          break;
        }
      } catch (_) {}
    }

    return ClosedLoopOutcome(
      dueOpeningFen4: markedFen4,
      priorityEndgameDrillId: flaggedDrillId,
    );
  }
}

final closedLoopTrainerServiceProvider = Provider<ClosedLoopTrainerService>(
  (ref) => ClosedLoopTrainerService(ref),
);
