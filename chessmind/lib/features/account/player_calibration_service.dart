import '../../core/storage/app_storage.dart';
import '../review/online_import_service.dart';
import 'chess_accounts_service.dart';

class OpeningPerformance {
  const OpeningPerformance({
    required this.name,
    required this.games,
    required this.wins,
    required this.draws,
    required this.losses,
  });

  final String name;
  final int games;
  final int wins;
  final int draws;
  final int losses;

  int get winRate => games == 0 ? 0 : ((wins * 100) / games).round();
}

class SyncedGamesSummary {
  const SyncedGamesSummary({
    required this.totalGames,
    required this.wins,
    required this.draws,
    required this.losses,
    required this.asWhiteGames,
    required this.asWhiteWins,
    required this.asBlackGames,
    required this.asBlackWins,
    this.estimatedElo,
    this.strongestOpening,
    this.weakestOpening,
  });

  final int totalGames;
  final int wins;
  final int draws;
  final int losses;
  final int asWhiteGames;
  final int asWhiteWins;
  final int asBlackGames;
  final int asBlackWins;
  final int? estimatedElo;
  final OpeningPerformance? strongestOpening;
  final OpeningPerformance? weakestOpening;

  int get winRate {
    final decided = wins + draws + losses;
    return decided == 0 ? 0 : ((wins * 100) / decided).round();
  }
  int get whiteWinRate =>
      asWhiteGames == 0 ? 0 : ((asWhiteWins * 100) / asWhiteGames).round();
  int get blackWinRate =>
      asBlackGames == 0 ? 0 : ((asBlackWins * 100) / asBlackGames).round();
}

/// Lotus-style personalization engine:
/// - Maps a player's verified Chess.com/Lichess Elo (or placement Elo) directly
///   to their recommended starting chapter across the 14-chapter Snake Ladder.
/// - Analyzes up to 50 synced games to extract win rate, White/Black split,
///   strongest opening, and weakest opening to train next.
class PlayerCalibrationService {
  const PlayerCalibrationService._();

  static const List<int> _chapterUpperEloBounds = <int>[
    700, // Ch 1: Piece Mastery
    850, // Ch 2: Checkmate & Endings
    950, // Ch 3: Material & Captures
    1050, // Ch 4: Special Moves & Checkmates
    1150, // Ch 5: Opening Principles
    1300, // Ch 6: Tactical Motifs I
    1450, // Ch 7: Tactical Motifs II
    1550, // Ch 8: Basic Checkmates
    1650, // Ch 9: Stopping Passed Pawns
    1750, // Ch 10: Edge Pawns & Opposition
    1850, // Ch 11: Deflection & Breakthrough
    1950, // Ch 12: Lone Pawn Promotion
    2100, // Ch 13: Minor Piece Endgames
  ];

  /// Returns the 0-based chapter index (`0..totalChapters-1`) matching [elo].
  static int recommendedChapterIndexForElo(
    int elo, {
    int totalChapters = 14,
  }) {
    if (totalChapters <= 1) return 0;
    var idx = _chapterUpperEloBounds.length;
    for (var i = 0; i < _chapterUpperEloBounds.length; i++) {
      if (elo < _chapterUpperEloBounds[i]) {
        idx = i;
        break;
      }
    }
    return idx.clamp(0, totalChapters - 1);
  }

  /// Human-readable Elo bracket tag for a 0-based chapter index.
  static String eloBracketForChapter(int chapterIndex) {
    if (chapterIndex <= 0) return 'ELO < 700';
    if (chapterIndex >= _chapterUpperEloBounds.length) return 'ELO 2100+';
    final low = _chapterUpperEloBounds[chapterIndex - 1];
    final high = _chapterUpperEloBounds[chapterIndex];
    return 'ELO $low–$high';
  }

  /// Picks the most representative rating from a verified Lichess/Chess.com profile.
  /// Prefers Rapid (closest to classical learning), then Blitz, then Bullet.
  static int? representativeEloFromProfile(VerifiedChessProfile profile) {
    if (profile.gamesCount != null && profile.gamesCount! < 5) return null;
    final candidates = [
      profile.rapidRating,
      profile.blitzRating,
      profile.bulletRating,
    ].whereType<int>().where((r) => r >= 300 && r <= 3600).toList();
    if (candidates.isEmpty) return null;
    return candidates.first;
  }

  /// Analyzes stored online games (Chess.com / Lichess) for the given [usernames].
  static SyncedGamesSummary? analyzeSavedGames(
    List<SavedGame> games, {
    required Set<String> usernames,
  }) {
    final cleanHandles = usernames
        .map((u) => u.trim().toLowerCase())
        .where((u) => u.isNotEmpty)
        .toSet();
    if (games.isEmpty || cleanHandles.isEmpty) return null;

    final onlineGames = games
        .where(
          (g) =>
              g.mode == 'lichess' ||
              g.mode == 'chess.com' ||
              g.mode == 'chesscom',
        )
        .toList();
    if (onlineGames.isEmpty) return null;

    var total = 0;
    var wins = 0;
    var draws = 0;
    var losses = 0;
    var wGames = 0;
    var wWins = 0;
    var bGames = 0;
    var bWins = 0;
    // Most recent rating per speed. Rapid/classical is preferred (same order
    // as [representativeEloFromProfile]) so a bullet-heavy history doesn't
    // inflate the calibrated level after every background sync.
    int? latestSlowElo;
    int? latestBlitzElo;
    int? latestAnyElo;

    final openingBuckets = <String, List<int>>{}; // [games, wins, draws, losses]

    for (final g in onlineGames) {
      final whiteLower = g.white.trim().toLowerCase();
      final blackLower = g.black.trim().toLowerCase();
      final isWhite = cleanHandles.contains(whiteLower);
      final isBlack = cleanHandles.contains(blackLower);
      if (!isWhite && !isBlack) continue;

      total++;
      final res = g.result.trim();
      final bool won = (isWhite && res == '1-0') || (isBlack && res == '0-1');
      final bool draw = res == '1/2-1/2';
      final bool lost = (isWhite && res == '0-1') || (isBlack && res == '1-0');

      if (won) wins++;
      if (draw) draws++;
      if (lost) losses++;

      if (isWhite) {
        wGames++;
        if (won) wWins++;
      } else {
        bGames++;
        if (won) bWins++;
      }

      if (latestSlowElo == null) {
        final eloKey = isWhite ? 'WhiteElo' : 'BlackElo';
        final rawElo = _extractPgnTag(g.pgn, eloKey);
        final parsed = rawElo == null ? null : int.tryParse(rawElo);
        if (parsed != null && parsed >= 300 && parsed <= 3600) {
          latestAnyElo ??= parsed;
          final baseSeconds = _baseSecondsFromTimeControl(
            _extractPgnTag(g.pgn, 'TimeControl'),
          );
          if (baseSeconds != null && baseSeconds >= 600) {
            latestSlowElo = parsed;
          } else if (baseSeconds != null && baseSeconds >= 180) {
            latestBlitzElo ??= parsed;
          }
        }
      }

      final opening = _extractOpeningName(g.pgn);
      if (opening != null && opening.isNotEmpty) {
        final bucket = openingBuckets.putIfAbsent(opening, () => [0, 0, 0, 0]);
        bucket[0]++;
        if (won) bucket[1]++;
        if (draw) bucket[2]++;
        if (lost) bucket[3]++;
      }
    }

    if (total == 0) return null;

    final performances = openingBuckets.entries
        .map(
          (e) => OpeningPerformance(
            name: e.key,
            games: e.value[0],
            wins: e.value[1],
            draws: e.value[2],
            losses: e.value[3],
          ),
        )
        .toList();

    // Prefer openings played at least twice so 1-game noise doesn't dominate.
    final multi = performances.where((p) => p.games >= 2).toList();
    final pool = multi.isNotEmpty ? multi : performances;

    OpeningPerformance? strongest;
    OpeningPerformance? weakest;
    if (pool.isNotEmpty) {
      final byBest = [...pool]
        ..sort((a, b) {
          final cmp = b.winRate.compareTo(a.winRate);
          return cmp != 0 ? cmp : b.games.compareTo(a.games);
        });
      strongest = byBest.first;

      final byWorst = [...pool]
        ..sort((a, b) {
          final cmp = a.winRate.compareTo(b.winRate);
          return cmp != 0 ? cmp : b.games.compareTo(a.games);
        });
      if (byWorst.first.name != strongest.name || pool.length == 1) {
        weakest = byWorst.first;
      } else if (byWorst.length > 1) {
        weakest = byWorst[1];
      }
    }

    return SyncedGamesSummary(
      totalGames: total,
      wins: wins,
      draws: draws,
      losses: losses,
      asWhiteGames: wGames,
      asWhiteWins: wWins,
      asBlackGames: bGames,
      asBlackWins: bWins,
      estimatedElo: latestSlowElo ?? latestBlitzElo ?? latestAnyElo,
      strongestOpening: strongest,
      weakestOpening: weakest,
    );
  }

  /// Base time in seconds from a PGN `TimeControl` tag (`600`, `180+2`,
  /// Chess.com daily `1/86400`). Returns null when missing or unknown (`-`).
  static int? _baseSecondsFromTimeControl(String? tc) {
    if (tc == null) return null;
    final clean = tc.trim();
    if (clean.isEmpty || clean == '-' || clean == '?') return null;
    if (clean.contains('/')) {
      // Correspondence / daily: moves per period — treat as slow chess.
      return int.tryParse(clean.split('/').last);
    }
    return int.tryParse(clean.split('+').first);
  }

  static String? _extractPgnTag(String pgn, String key) {
    final match = RegExp('\\[$key\\s+"([^"]*)"\\]').firstMatch(pgn);
    final val = match?.group(1)?.trim();
    if (val == null || val.isEmpty || val == '?') return null;
    return val;
  }

  static String? _extractOpeningName(String pgn) {
    final direct = _extractPgnTag(pgn, 'Opening');
    if (direct != null) {
      final cleaned = OnlineImportService.cleanOpeningName(direct);
      if (cleaned.isNotEmpty) return _shortOpeningName(cleaned);
    }

    final ecoUrl = _extractPgnTag(pgn, 'ECOUrl');
    if (ecoUrl != null) {
      final segs = Uri.tryParse(ecoUrl)?.pathSegments ?? const <String>[];
      final nonEmpty = segs.where((s) => s.isNotEmpty).toList();
      if (nonEmpty.isNotEmpty) {
        final raw = OnlineImportService.cleanOpeningName(nonEmpty.last);
        if (raw.isNotEmpty) return _shortOpeningName(raw);
      }
    }
    return _extractPgnTag(pgn, 'ECO');
  }

  static String _shortOpeningName(String raw) {
    final colonIdx = raw.indexOf(':');
    final base = colonIdx > 3 ? raw.substring(0, colonIdx).trim() : raw.trim();
    return base.length > 34 ? '${base.substring(0, 31).trim()}...' : base;
  }
}
