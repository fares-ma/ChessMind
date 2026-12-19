import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../../core/engine/chess_engine_service.dart';
import '../../core/storage/app_storage.dart';
import '../../data/openings_data.dart';

/// Special bot persona that mirrors the user's real openings and Elo.
const BotLevel kShadowSelfBot = BotLevel(
  id: 'bot_shadow_self',
  nameAr: 'ظلّك الشطرنجي',
  nameEn: 'Your Shadow',
  descAr: 'يحاكي افتتاحاتك الحقيقية وأسلوب لعبك ومستواك',
  descEn: 'Mirrors your real openings, playing style, and Elo',
  elo: 1200,
  stockfishSkill: 6,
  depth: 6,
  moveTimeMs: 260,
  limitStrength: true,
);

/// Distilled opening repertoire and playing calibration of the user.
class ShadowProfile {
  const ShadowProfile({
    required this.estimatedElo,
    required this.openingMoveCountsByFen4,
    required this.gamesSampled,
    required this.aggressionScore,
  });

  final int estimatedElo;
  final Map<String, Map<String, int>> openingMoveCountsByFen4;
  final int gamesSampled;
  final double aggressionScore;

  /// Normalizes a full FEN to its 4-field position key (pieces, turn, castling, ep).
  static String fen4Of(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    if (parts.length < 4) return fen.trim();
    return '${parts[0]} ${parts[1]} ${parts[2]} ${parts[3]}';
  }
}

/// Builds and executes the "Shadow Self-Bot" from the user's saved games and
/// opening repertoire.
class ShadowSelfBotService {
  const ShadowSelfBotService._();

  static const int _maxGamesToScan = 40;
  static const int _maxPliesPerGame = 16;

  static ShadowProfile buildProfile({
    required List<SavedGame> savedGames,
    required List<OpeningLine> repertoire,
    required int fallbackElo,
    String? lichessUser,
    String? chessComUser,
  }) {
    final counts = <String, Map<String, int>>{};
    final handles = <String>{
      'you',
      'player',
      'أنت',
      if (lichessUser != null && lichessUser.trim().isNotEmpty)
        lichessUser.trim().toLowerCase(),
      if (chessComUser != null && chessComUser.trim().isNotEmpty)
        chessComUser.trim().toLowerCase(),
    };

    var gamesSampled = 0;
    var totalUserMoves = 0;
    var aggressiveMoves = 0;

    void recordMove(String fen, String uci, {int weight = 1}) {
      final key = ShadowProfile.fen4Of(fen);
      final bucket = counts.putIfAbsent(key, () => <String, int>{});
      bucket[uci] = (bucket[uci] ?? 0) + weight;
    }

    final recent = savedGames.take(_maxGamesToScan);
    for (final game in recent) {
      final pgn = game.pgn.trim();
      if (pgn.isEmpty) continue;
      try {
        final parsed = PgnGame.parsePgn(pgn);
        final whiteLower = (parsed.headers['White'] ?? game.white).trim().toLowerCase();
        final blackLower = (parsed.headers['Black'] ?? game.black).trim().toLowerCase();
        final userIsWhite = handles.contains(whiteLower);
        final userIsBlack = handles.contains(blackLower);
        final trackBoth = !userIsWhite && !userIsBlack;

        Position pos = PgnGame.startingPosition(parsed.headers);
        var ply = 0;
        for (final node in parsed.moves.mainline()) {
          if (ply >= _maxPliesPerGame) break;
          final mv = pos.parseSan(node.san);
          if (mv == null || !pos.isLegal(mv)) break;
          final isUserTurn = trackBoth ||
              (pos.turn == Side.white && userIsWhite) ||
              (pos.turn == Side.black && userIsBlack);
          if (isUserTurn) {
            final fenBefore = pos.fen;
            final after = pos.playUnchecked(mv);
            recordMove(fenBefore, mv.uci);
            totalUserMoves++;
            if (node.san.contains('x') ||
                node.san.contains('+') ||
                after.isCheck) {
              aggressiveMoves++;
            }
          }
          pos = pos.playUnchecked(mv);
          ply++;
        }
        gamesSampled++;
      } catch (_) {
        // Ignore malformed PGN entries cleanly.
      }
    }

    // Blend in the user's explicit repertoire lines with modest weight.
    for (final line in repertoire) {
      Position pos = Chess.initial;
      final limit = math.min(line.movesUci.length, _maxPliesPerGame);
      for (var i = 0; i < limit; i++) {
        final mv = Move.parse(line.movesUci[i]);
        if (mv == null || !pos.isLegal(mv)) break;
        if (pos.turn == line.side) {
          recordMove(pos.fen, mv.uci, weight: 2);
        }
        pos = pos.playUnchecked(mv);
      }
    }

    final aggression =
        totalUserMoves <= 0 ? 0.5 : (aggressiveMoves / totalUserMoves).clamp(0.0, 1.0);
    final elo = fallbackElo.clamp(400, 2800);

    return ShadowProfile(
      estimatedElo: elo,
      openingMoveCountsByFen4: counts,
      gamesSampled: gamesSampled,
      aggressionScore: aggression,
    );
  }

  /// Picks a weighted move from the user's opening tree when in book, or falls
  /// back to an Elo-calibrated engine move out of book.
  static Future<String?> chooseShadowMove({
    required Position pos,
    required ShadowProfile profile,
    required ChessEngineService engine,
    math.Random? rng,
  }) async {
    if (pos.isGameOver) return null;
    final key = ShadowProfile.fen4Of(pos.fen);
    final bucket = profile.openingMoveCountsByFen4[key];
    if (bucket != null && bucket.isNotEmpty) {
      final legalCandidates = <MapEntry<String, int>>[];
      var totalWeight = 0;
      for (final entry in bucket.entries) {
        final mv = Move.parse(entry.key);
        if (mv == null || !pos.isLegal(mv) || entry.value <= 0) continue;
        legalCandidates.add(entry);
        totalWeight += entry.value;
      }
      if (legalCandidates.isNotEmpty && totalWeight > 0) {
        final r = (rng ?? math.Random()).nextInt(totalWeight);
        var acc = 0;
        for (final entry in legalCandidates) {
          acc += entry.value;
          if (r < acc) return entry.key;
        }
        return legalCandidates.last.key;
      }
    }

    final elo = profile.estimatedElo.clamp(400, 2800);
    final calibrated = BotLevel(
      id: kShadowSelfBot.id,
      nameAr: kShadowSelfBot.nameAr,
      nameEn: kShadowSelfBot.nameEn,
      descAr: kShadowSelfBot.descAr,
      descEn: kShadowSelfBot.descEn,
      elo: elo,
      stockfishSkill: ((elo - 500) / 115).round().clamp(0, 20),
      depth: ((elo - 400) / 200).round().clamp(2, 13),
      moveTimeMs: elo < 1000 ? 180 : (elo < 1600 ? 280 : 420),
      limitStrength: elo >= 1100 && elo < 2600,
    );
    return engine.chooseBotMove(pos.fen, calibrated);
  }
}
