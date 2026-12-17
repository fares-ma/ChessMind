import 'dart:convert';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../../core/engine/chess_engine_service.dart';
import '../../core/native/chessmind_rust_bridge.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/platform/platform_compat.dart';
import '../../core/storage/app_storage.dart';
import '../review/game_review_service.dart';
import '../review/online_import_service.dart';
import '../train/mistake_flashcards_service.dart';

/// Actionable post-game coaching summary produced after analyzing the player's
/// recent Lichess / Chess.com games (initial 50 or accumulated 3+ new games).
class CoachStudyDigest {
  const CoachStudyDigest({
    required this.analyzedGamesCount,
    required this.mistakesCount,
    required this.primaryTheme,
    this.weakestOpeningName,
    this.weakestOpeningWinRate,
    required this.createdAtIso,
  });

  final int analyzedGamesCount;
  final int mistakesCount;
  final String primaryTheme; // 'hangingPiece' | 'mateIn1' | 'fork' | 'endgame' | 'opening'
  final String? weakestOpeningName;
  final double? weakestOpeningWinRate;
  final String createdAtIso;

  static String themeLabelAr(String theme) => switch (theme) {
        'mateIn1' => 'إغفال كش مات المباشر',
        'fork' => 'الشوكات التكتيكية المزدوجة',
        'pin' => 'تكتيك التثبيت',
        'backRankMate' => 'ضعف الصف الأخير',
        'endgame' => 'حسابات النهايات',
        'opening' => 'دقة مرحلة الافتتاح',
        _ => 'القطع المعلقة وغير المحمية',
      };

  static String themeLabelEn(String theme) => switch (theme) {
        'mateIn1' => 'Missed Immediate Checkmates',
        'fork' => 'Tactical Double Attacks (Forks)',
        'pin' => 'Pin Tactics',
        'backRankMate' => 'Back-Rank Vulnerability',
        'endgame' => 'Endgame Conversion',
        'opening' => 'Opening Accuracy',
        _ => 'Hanging & Undefended Pieces',
      };

  String headline(bool isArabic) {
    if (analyzedGamesCount <= 0) {
      return isArabic
          ? 'تشخيص مستواك المخصّص جاهز ($mistakesCount نقاط للتحسين)'
          : 'Your Diagnostic Study Focus Is Ready ($mistakesCount gaps found)';
    }
    if (isArabic) {
      return mistakesCount > 0
          ? 'تحليل آخر $analyzedGamesCount مباريات: رصدنا $mistakesCount أغلاط وفرص حاسمة'
          : 'تحليل آخر $analyzedGamesCount مباريات: أداء تكتيكي نظيف ومستقر!';
    }
    return mistakesCount > 0
        ? 'Last $analyzedGamesCount games analyzed: $mistakesCount key mistakes & missed tactics'
        : 'Last $analyzedGamesCount games analyzed: clean tactical discipline!';
  }

  String studyRecommendation(bool isArabic) {
    final focusAr = themeLabelAr(primaryTheme);
    final focusEn = themeLabelEn(primaryTheme);
    final opPartAr = (weakestOpeningName != null && weakestOpeningName!.isNotEmpty)
        ? '، ومراجعة افتتاحية «$weakestOpeningName» (${weakestOpeningWinRate?.toStringAsFixed(0) ?? '0'}% فوز)'
        : '';
    final opPartEn = (weakestOpeningName != null && weakestOpeningName!.isNotEmpty)
        ? ', plus reviewing "$weakestOpeningName" (${weakestOpeningWinRate?.toStringAsFixed(0) ?? '0'}% win rate)'
        : '';

    if (isArabic) {
      return 'خطة التحسّن المقترحة الآن: تدرّب على بطاقات أغلاطك، ثم حل 5 ألغاز في «$focusAr»$opPartAr.';
    }
    return 'Recommended study focus: drill your mistake flashcards, then solve 5 "$focusEn" puzzles$opPartEn.';
  }

  static String _arErrors(int n) {
    if (n == 1) return 'خطأ واحد';
    if (n == 2) return 'خطأين';
    if (n >= 3 && n <= 10) return '$n أخطاء';
    return '$n خطأ';
  }

  static String _arGames(int n) {
    if (n == 1) return 'مباراة واحدة';
    if (n == 2) return 'مباراتين';
    if (n >= 3 && n <= 10) return '$n مباريات';
    return '$n مباراة';
  }

  String notificationTitle(bool isArabic) => isArabic
      ? 'تحليل مبارياتك الأخيرة جاهز'
      : 'Your Recent Games Analysis Is Ready';

  String notificationBody(bool isArabic) {
    final focusAr = themeLabelAr(primaryTheme);
    final focusEn = themeLabelEn(primaryTheme);
    if (isArabic) {
      if (mistakesCount > 0) {
        return 'تصفّح تحليل أبرز ${_arErrors(mistakesCount)} في آخر ${_arGames(analyzedGamesCount)}، وركّز في تدريبك اليوم على «$focusAr».';
      }
      return 'أنهيت ${_arGames(analyzedGamesCount)} — راجع ملخص أدائك والافتتاحيات المقترحة لتحسين مستواك.';
    }
    if (mistakesCount > 0) {
      final errWord = mistakesCount == 1 ? 'key mistake' : '$mistakesCount key mistakes';
      final gameWord = analyzedGamesCount == 1 ? 'game' : '$analyzedGamesCount games';
      return 'See the $errWord from your last $gameWord and what to study ("$focusEn") to level up.';
    }
    final gameWord = analyzedGamesCount == 1 ? '1 new game' : '$analyzedGamesCount new games';
    return 'You finished $gameWord — check your updated analysis and opening study plan.';
  }

  Map<String, dynamic> toJson() => {
        'analyzedGamesCount': analyzedGamesCount,
        'mistakesCount': mistakesCount,
        'primaryTheme': primaryTheme,
        if (weakestOpeningName != null) 'weakestOpeningName': weakestOpeningName,
        if (weakestOpeningWinRate != null)
          'weakestOpeningWinRate': weakestOpeningWinRate,
        'createdAtIso': createdAtIso,
      };

  static CoachStudyDigest? fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      return CoachStudyDigest(
        analyzedGamesCount: (map['analyzedGamesCount'] as num?)?.toInt() ?? 0,
        mistakesCount: (map['mistakesCount'] as num?)?.toInt() ?? 0,
        primaryTheme: map['primaryTheme'] as String? ?? 'hangingPiece',
        weakestOpeningName: map['weakestOpeningName'] as String?,
        weakestOpeningWinRate: (map['weakestOpeningWinRate'] as num?)?.toDouble(),
        createdAtIso: map['createdAtIso'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }
}

/// Fast, zero-jank background blunder, hanging-piece, fork & missed-mate extractor.
/// Scans the player's real Chess.com / Lichess games for both missed opportunities
/// AND costly blunders committed by the player, turning them into ready-to-drill
/// [PersonalMistakeCard] flashcards and a personalized [CoachStudyDigest].
class AutoBlunderExtractor {
  const AutoBlunderExtractor._();

  static int _roleValue(Role role) => switch (role) {
        Role.pawn => 1,
        Role.knight => 3,
        Role.bishop => 3,
        Role.rook => 5,
        Role.queen => 9,
        Role.king => 100,
      };

  static String _pieceAr(Role role) => switch (role) {
        Role.pawn => 'البيدق',
        Role.knight => 'الحصان',
        Role.bishop => 'الفيل',
        Role.rook => 'الرخ',
        Role.queen => 'الوزير',
        Role.king => 'الملك',
      };

  static String _pieceEn(Role role) => switch (role) {
        Role.pawn => 'pawn',
        Role.knight => 'knight',
        Role.bishop => 'bishop',
        Role.rook => 'rook',
        Role.queen => 'queen',
        Role.king => 'king',
      };

  /// Runs extraction off the UI thread on native mobile (and synchronously on Web).
  static Future<List<PersonalMistakeCard>> extractAsync(
    List<SavedGame> games, {
    required Set<String> usernames,
    int maxCards = 6,
    int maxGamesToScan = 10,
  }) {
    final snapshot = games.take(maxGamesToScan).toList(growable: false);
    final handles = usernames.toSet();
    return runCompute(
      () => extractFromGames(
        snapshot,
        usernames: handles,
        maxCards: maxCards,
      ),
    );
  }

  /// Synchronous deterministic extractor (directly unit-testable).
  static List<PersonalMistakeCard> extractFromGames(
    List<SavedGame> games, {
    required Set<String> usernames,
    int maxCards = 6,
  }) {
    final cleanHandles = usernames
        .map((u) => u.trim().toLowerCase())
        .where((u) => u.isNotEmpty)
        .toSet();
    if (games.isEmpty || cleanHandles.isEmpty || maxCards <= 0) {
      return const [];
    }

    final found = <PersonalMistakeCard>[];
    final seenFens = <String>{};
    final nowIso = DateTime.now().toUtc().toIso8601String();

    for (final game in games) {
      if (found.length >= maxCards) break;
      final isWhite = cleanHandles.contains(game.white.trim().toLowerCase());
      final isBlack = cleanHandles.contains(game.black.trim().toLowerCase());
      if (!isWhite && !isBlack) continue;

      final playerSide = isWhite ? Side.white : Side.black;
      try {
        final pgnGame = PgnGame.parsePgn(game.pgn);
        Position pos = PgnGame.startingPosition(pgnGame.headers);
        var ply = 0;

        for (final node in pgnGame.moves.mainline()) {
          if (found.length >= maxCards) break;
          final playedMove = pos.parseSan(node.san);
          if (playedMove == null) break;
          ply++;

          if (ply >= 8 && pos.turn == playerSide && !seenFens.contains(pos.fen)) {
            final card = _checkTacticalMistakeOrBlunder(
              pos: pos,
              playedMove: playedMove,
              playedSan: node.san,
              sourceTitle: game.title,
              nowIso: nowIso,
            );
            if (card != null) {
              seenFens.add(pos.fen);
              found.add(card);
            }
          }
          pos = pos.playUnchecked(playedMove);
        }
      } catch (_) {
        // Ignore malformed PGNs cleanly.
      }
    }

    return found;
  }

  /// Builds a personalized [CoachStudyDigest] combining extracted tactical mistakes
  /// and real opening win-rate analytics from the player's recent games.
  static CoachStudyDigest buildStudyDigest({
    required List<SavedGame> analyzedGames,
    required List<PersonalMistakeCard> extractedCards,
    required Set<String> usernames,
  }) {
    final motifCounts = <String, int>{};
    for (final c in extractedCards) {
      final expEn = c.explanationEn.toLowerCase();
      if (expEn.contains('checkmate')) {
        motifCounts['mateIn1'] = (motifCounts['mateIn1'] ?? 0) + 2;
      } else if (expEn.contains('fork')) {
        motifCounts['fork'] = (motifCounts['fork'] ?? 0) + 2;
      } else {
        motifCounts['hangingPiece'] = (motifCounts['hangingPiece'] ?? 0) + 1;
      }
    }

    String primaryTheme = 'hangingPiece';
    if (motifCounts.isNotEmpty) {
      final sorted = motifCounts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      primaryTheme = sorted.first.key;
    }

    // Check weakest opening across the analyzed games
    String? weakestOp;
    double? weakestWinPct;
    final primaryHandle = usernames
        .map((u) => u.trim())
        .firstWhere((u) => u.isNotEmpty, orElse: () => '');
    if (primaryHandle.isNotEmpty && analyzedGames.isNotEmpty) {
      final mapped = analyzedGames
          .map(
            (g) => OnlineImportedGame(
              id: g.id,
              source: g.mode,
              white: g.white,
              black: g.black,
              whiteRating: null,
              blackRating: null,
              result: g.result,
              timeClass: 'rapid',
              openingName: _extractOpeningHeader(g.pgn),
              playedAtIso: g.playedAtIso,
              pgn: g.pgn,
              moveCount: g.moveCount,
            ),
          )
          .toList(growable: false);
      final stats = OnlineAnalyticsExtension.analyzeGames(
        mapped,
        username: primaryHandle,
      );
      if (stats.weakestOpening != null &&
          stats.weakestOpening!.winRate < 50.0) {
        weakestOp = stats.weakestOpening!.name;
        weakestWinPct = stats.weakestOpening!.winRate;
        if (extractedCards.isEmpty) {
          primaryTheme = 'opening';
        }
      }
    }

    return CoachStudyDigest(
      analyzedGamesCount: analyzedGames.length,
      mistakesCount: extractedCards.length,
      primaryTheme: primaryTheme,
      weakestOpeningName: weakestOp,
      weakestOpeningWinRate: weakestWinPct,
      createdAtIso: DateTime.now().toUtc().toIso8601String(),
    );
  }

  static String? _extractOpeningHeader(String pgn) {
    final m = RegExp(r'\[Opening\s+"([^"]+)"\]').firstMatch(pgn);
    if (m != null && m.group(1)!.trim().isNotEmpty && m.group(1) != '?') {
      return m.group(1)!.trim();
    }
    final ecoUrl = RegExp(r'\[ECOUrl\s+"([^"]+)"\]').firstMatch(pgn)?.group(1);
    if (ecoUrl != null && ecoUrl.isNotEmpty) {
      final segs = Uri.tryParse(ecoUrl)?.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segs != null && segs.isNotEmpty) {
        return segs.last.replaceAll('-', ' ');
      }
    }
    return null;
  }

  static List<Move> _generateLegalMoves(Position pos) {
    final legalMoves = <Move>[];
    for (final entry in pos.legalMoves.entries) {
      for (final dest in entry.value.squares) {
        final piece = pos.board.pieceAt(entry.key);
        final isPromo = piece?.role == Role.pawn &&
            (dest.rank == Rank.eighth || dest.rank == Rank.first);
        legalMoves.add(
          NormalMove(
            from: entry.key,
            to: dest,
            promotion: isPromo ? Role.queen : null,
          ),
        );
      }
    }
    return legalMoves;
  }

  static PersonalMistakeCard? _checkTacticalMistakeOrBlunder({
    required Position pos,
    required Move playedMove,
    required String playedSan,
    required String sourceTitle,
    required String nowIso,
  }) {
    final afterPlayed = pos.playUnchecked(playedMove);
    if (afterPlayed.isCheckmate) return null;

    final legalMoves = _generateLegalMoves(pos);

    // 1. Check for missed Mate-in-1.
    for (final candidate in legalMoves) {
      if (candidate == playedMove) continue;
      final afterCand = pos.playUnchecked(candidate);
      if (afterCand.isCheckmate) {
        final (_, bestSan) = pos.makeSan(candidate);
        return PersonalMistakeCard(
          id: '',
          sourceTitle: sourceTitle,
          fen: pos.fen,
          bestMoveUci: candidate.uci,
          playedUci: playedMove.uci,
          playedSan: playedSan,
          bestSan: bestSan,
          explanationAr:
              'فاتتك فرصة كش مات في نقلة واحدة عبر $bestSan بدلاً من $playedSan!',
          explanationEn:
              'You missed a checkmate in 1 with $bestSan instead of $playedSan!',
          centipawnLoss: 900,
          addedAtIso: nowIso,
          updatedAtIso: nowIso,
        );
      }
    }

    // 2. Check for missed free / clearly winning minor-or-major piece capture.
    final playedTargetPiece =
        playedMove is NormalMove ? pos.board.pieceAt(playedMove.to) : null;
    final playedTargetVal =
        (playedTargetPiece != null && playedTargetPiece.color != pos.turn)
            ? _roleValue(playedTargetPiece.role)
            : 0;

    if (!afterPlayed.isCheck) {
      Move? bestFreeCapture;
      Role? bestCapturedRole;
      var bestNetGain = 0;

      for (final candidate in legalMoves) {
        if (candidate == playedMove || candidate is! NormalMove) continue;
        final capturedPiece = pos.board.pieceAt(candidate.to);
        if (capturedPiece == null ||
            capturedPiece.color == pos.turn ||
            capturedPiece.role == Role.pawn) {
          continue;
        }
        final capturedRole = capturedPiece.role;
        final moverRole = pos.board.roleAt(candidate.from);
        if (moverRole == null) continue;

        final targetVal = _roleValue(capturedRole);
        if (targetVal <= playedTargetVal) continue;

        final moverVal = _roleValue(moverRole);
        final afterCand = pos.playUnchecked(candidate);
        final enemyCanRecapture =
            afterCand.board.attacksTo(candidate.to, afterCand.turn).isNotEmpty;
        final netGain = enemyCanRecapture ? (targetVal - moverVal) : targetVal;

        if (netGain >= 3 && netGain > bestNetGain) {
          bestNetGain = netGain;
          bestFreeCapture = candidate;
          bestCapturedRole = capturedRole;
        }
      }

      if (bestFreeCapture != null && bestCapturedRole != null) {
        final (_, bestSan) = pos.makeSan(bestFreeCapture);
        final pAr = _pieceAr(bestCapturedRole);
        final pEn = _pieceEn(bestCapturedRole);
        return PersonalMistakeCard(
          id: '',
          sourceTitle: sourceTitle,
          fen: pos.fen,
          bestMoveUci: bestFreeCapture.uci,
          playedUci: playedMove.uci,
          playedSan: playedSan,
          bestSan: bestSan,
          explanationAr:
              'فاتتك فرصة كسب $pAr عبر $bestSan بدلاً من $playedSan!',
          explanationEn:
              'You missed winning the $pEn with $bestSan instead of $playedSan!',
          centipawnLoss: bestNetGain * 100,
          addedAtIso: nowIso,
          updatedAtIso: nowIso,
        );
      }
    }

    // 3. Check if the player's own move BLUNDERED a piece onto an attacked square
    // (hanging a Knight, Bishop, Rook, or Queen for >= 3 pawns net loss!).
    if (playedMove is NormalMove && !afterPlayed.isCheck) {
      final movedRole = pos.board.roleAt(playedMove.from);
      if (movedRole != null &&
          movedRole != Role.pawn &&
          movedRole != Role.king) {
        final movedVal = _roleValue(movedRole);
        final enemySide = afterPlayed.turn;
        final enemyAttackers =
            afterPlayed.board.attacksTo(playedMove.to, enemySide);
        if (enemyAttackers.isNotEmpty) {
          final ourDefenders =
              afterPlayed.board.attacksTo(playedMove.to, pos.turn);
          var cheapestAttackerVal = 100;
          for (final sq in enemyAttackers.squares) {
            final r = afterPlayed.board.roleAt(sq);
            if (r != null && _roleValue(r) < cheapestAttackerVal) {
              cheapestAttackerVal = _roleValue(r);
            }
          }
          // Undefended piece hung, or higher-value piece moved into lower-value attacker
          final netBlunderLoss = ourDefenders.isEmpty
              ? (movedVal - playedTargetVal)
              : (movedVal - cheapestAttackerVal - playedTargetVal);

          if (netBlunderLoss >= 3) {
            final safeAlt = _findSafeAlternativeMove(pos, legalMoves, playedMove);
            if (safeAlt != null) {
              final (_, bestSan) = pos.makeSan(safeAlt);
              final pAr = _pieceAr(movedRole);
              final pEn = _pieceEn(movedRole);
              return PersonalMistakeCard(
                id: '',
                sourceTitle: sourceTitle,
                fen: pos.fen,
                bestMoveUci: safeAlt.uci,
                playedUci: playedMove.uci,
                playedSan: playedSan,
                bestSan: bestSan,
                explanationAr:
                    'نقلة $playedSan وضعت $pAr في مربع مهدد مجاناً — النقلة الآمنة الأقوى كانت $bestSan!',
                explanationEn:
                    '$playedSan hung your $pEn — the safe principled move was $bestSan!',
                centipawnLoss: netBlunderLoss * 100,
                addedAtIso: nowIso,
                updatedAtIso: nowIso,
              );
            }
          }
        }
      }
    }

    // 4. Check for missed Knight/Pawn tactical fork attacking >= 2 high-value enemy pieces safely.
    if (!afterPlayed.isCheck && playedTargetVal < 3) {
      for (final candidate in legalMoves) {
        if (candidate == playedMove || candidate is! NormalMove) continue;
        final moverRole = pos.board.roleAt(candidate.from);
        if (moverRole == null ||
            (moverRole != Role.knight && moverRole != Role.pawn)) {
          continue;
        }
        final afterCand = pos.playUnchecked(candidate);
        final enemySide = afterCand.turn;
        if (afterCand.board.attacksTo(candidate.to, enemySide).isNotEmpty) {
          continue; // Fork square is attacked
        }
        final forkedSquares = attacks(
          Piece(color: pos.turn, role: moverRole),
          candidate.to,
          afterCand.board.occupied,
        );
        var highValueTargets = 0;
        for (final sq in forkedSquares.squares) {
          final p = afterCand.board.pieceAt(sq);
          if (p != null &&
              p.color == enemySide &&
              (p.role == Role.king ||
                  p.role == Role.queen ||
                  p.role == Role.rook)) {
            highValueTargets++;
          }
        }
        if (highValueTargets >= 2) {
          final (_, bestSan) = pos.makeSan(candidate);
          return PersonalMistakeCard(
            id: '',
            sourceTitle: sourceTitle,
            fen: pos.fen,
            bestMoveUci: candidate.uci,
            playedUci: playedMove.uci,
            playedSan: playedSan,
            bestSan: bestSan,
            explanationAr:
                'فاتتك شوكة تكتيكية مزدوجة عبر $bestSan تهاجم قطعتين ثمينتين معاً بدلاً من $playedSan!',
            explanationEn:
                'You missed a winning tactical fork with $bestSan attacking two major targets instead of $playedSan!',
            centipawnLoss: 450,
            addedAtIso: nowIso,
            updatedAtIso: nowIso,
          );
        }
      }
    }

    return null;
  }

  static Move? _findSafeAlternativeMove(
    Position pos,
    List<Move> legalMoves,
    Move blunderedMove,
  ) {
    Move? bestMove;
    var bestScore = -9999;

    for (final cand in legalMoves) {
      if (cand == blunderedMove || cand is! NormalMove) continue;
      final moverRole = pos.board.roleAt(cand.from);
      if (moverRole == null) continue;
      final capturedPiece = pos.board.pieceAt(cand.to);
      final capturedRole =
          (capturedPiece != null && capturedPiece.color != pos.turn)
              ? capturedPiece.role
              : null;
      final after = pos.playUnchecked(cand);
      final enemySide = after.turn;

      final attackedOnDest =
          after.board.attacksTo(cand.to, enemySide).isNotEmpty;
      final defendedOnDest =
          after.board.attacksTo(cand.to, pos.turn).isNotEmpty;
      final capVal = capturedRole != null ? _roleValue(capturedRole) : 0;
      final moverVal = _roleValue(moverRole);

      if (attackedOnDest && !defendedOnDest && moverVal > capVal) {
        continue;
      }

      var score = capVal * 10;
      if (after.isCheck) score += 6;
      if (const {Square.e4, Square.d4, Square.e5, Square.d5}
          .contains(cand.to)) {
        score += 4;
      }
      if (!attackedOnDest) score += 5;

      if (score > bestScore) {
        bestScore = score;
        bestMove = cand;
      }
    }
    return bestMove;
  }

  /// Deep ply-by-ply Stockfish 19 Full Big NNUE blunder scan across the last
  /// [maxGames] games (default: 3). Captures deeper 2–3 move tactical &
  /// positional blunders (`centipawnLoss >= minCentipawnLoss`) that fast
  /// 1-ply heuristics cannot see, enriched with Rust 64-bit bitboard motif
  /// explanations in Arabic & English.
  static Future<List<PersonalMistakeCard>> extractDeepWithStockfish(
    List<SavedGame> games, {
    required Set<String> usernames,
    required ChessEngineService engine,
    int maxGames = 3,
    int maxCards = 6,
    int minCentipawnLoss = 180,
    int? depthOverride,
    int? moveTimeMsOverride,
    bool Function()? isCancelled,
    void Function(int gameIndex, int totalGames, int plyDone, int totalPlies)?
        onProgress,
  }) async {
    if (games.isEmpty || maxGames <= 0 || maxCards <= 0) {
      return const [];
    }

    final cleanHandles = usernames
        .map((u) => u.trim().toLowerCase())
        .where((u) => u.isNotEmpty)
        .toSet();

    // Pick up to `maxGames` matching the user's handles (or most recent games
    // if no handle is linked yet).
    final selected = <({SavedGame game, Side? playerSide})>[];
    for (final g in games) {
      if (selected.length >= maxGames) break;
      if (g.pgn.trim().isEmpty) continue;
      if (cleanHandles.isEmpty) {
        selected.add((game: g, playerSide: null));
      } else {
        final isW = cleanHandles.contains(g.white.trim().toLowerCase());
        final isB = cleanHandles.contains(g.black.trim().toLowerCase());
        if (!isW && !isB) continue;
        selected.add((
          game: g,
          playerSide: (isW && isB) ? null : (isW ? Side.white : Side.black),
        ));
      }
    }
    if (selected.isEmpty) return const [];

    await engine.initialize();
    final depth = depthOverride ?? (engine.isNativeStockfish ? 12 : 2);
    final moveTimeMs =
        moveTimeMsOverride ?? (engine.isNativeStockfish ? 180 : null);

    final found = <PersonalMistakeCard>[];
    final seenKeys = <String>{};
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final perGameCap = math.max(2, (maxCards / selected.length).ceil());

    for (var gi = 0; gi < selected.length; gi++) {
      if (isCancelled?.call() ?? false) break;
      final item = selected[gi];
      final report = await GameReviewService.analyzePgn(
        pgn: item.game.pgn,
        engine: engine,
        depth: depth,
        moveTimeMs: moveTimeMs,
        priority: EnginePriority.background,
        isCancelled: isCancelled,
        onProgress: (done, total) =>
            onProgress?.call(gi, selected.length, done, total),
      );
      if (isCancelled?.call() ?? false) continue;

      final candidates = report.moves.where((m) {
        if (m.ply < 8) return false;
        if (item.playerSide != null && m.moverSide != item.playerSide) {
          return false;
        }
        if (m.centipawnLoss < minCentipawnLoss) return false;
        final best = m.bestMoveUci;
        if (best == null || best.isEmpty || best == m.uci) return false;
        return true;
      }).toList()
        ..sort((a, b) => b.centipawnLoss.compareTo(a.centipawnLoss));

      var addedForGame = 0;
      for (final m in candidates) {
        if (addedForGame >= perGameCap) break;
        final bestUci = m.bestMoveUci!;
        final key = ChessMindApiClient.normalizeMistakeKey(
          m.fenBefore,
          bestUci,
        );
        if (!seenKeys.add(key)) continue;

        String bestSan = bestUci;
        try {
          final pos = Chess.fromSetup(Setup.parseFen(m.fenBefore));
          final parsed = Move.parse(bestUci);
          if (parsed != null) {
            final norm = parsed is NormalMove ? pos.normalizeMove(parsed) : parsed;
            if (pos.isLegal(norm)) {
              bestSan = pos.makeSan(norm).$2;
            }
          }
        } catch (_) {}

        final rustInfo = ChessMindRustBridge.instance.analyzeMove(
          fenBefore: m.fenBefore,
          moveUci: m.uci,
          bestMoveUci: bestUci,
          evalBeforeCp: m.evalBefore.centipawns,
          mateBefore: m.evalBefore.mateIn,
          evalAfterCp: m.evalAfter.centipawns,
          mateAfter: m.evalAfter.mateIn,
        );

        final pawnsLost = (m.centipawnLoss / 100.0).toStringAsFixed(1);
        final expAr = (rustInfo != null && rustInfo.reasonAr.trim().isNotEmpty)
            ? '${rustInfo.reasonAr} (خسارة $pawnsLost بيدق — الأفضل $bestSan بدلاً من ${m.san})'
            : 'تحليل Stockfish العميق: نقلة ${m.san} كلّفت $pawnsLost بيدق؛ النقلة الدقيقة كانت $bestSan.';
        final expEn = (rustInfo != null && rustInfo.reasonEn.trim().isNotEmpty)
            ? '${rustInfo.reasonEn} (-$pawnsLost pawns — $bestSan was stronger than ${m.san})'
            : 'Deep Stockfish scan: ${m.san} lost $pawnsLost pawns; $bestSan kept a decisive edge.';

        found.add(
          PersonalMistakeCard(
            id: key,
            sourceTitle: item.game.title,
            fen: m.fenBefore,
            bestMoveUci: bestUci,
            playedUci: m.uci,
            playedSan: m.san,
            bestSan: bestSan,
            explanationAr: expAr,
            explanationEn: expEn,
            centipawnLoss: m.centipawnLoss,
            addedAtIso: nowIso,
            updatedAtIso: nowIso,
          ),
        );
        addedForGame++;
      }
    }

    found.sort((a, b) => b.centipawnLoss.compareTo(a.centipawnLoss));
    return found.take(maxCards).toList(growable: false);
  }
}
