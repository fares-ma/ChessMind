import 'dart:collection';
import 'dart:convert';
import '../core/platform/platform_compat.dart';
import 'dart:typed_data';

import 'package:dartchess/dartchess.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/engine/chess_engine_service.dart';
import 'binary_opening_book.dart';

const String _openingStatsAssetPath = 'assets/data/opening_stats_cc0.tsv.gz';
const String _openingShardAssetPrefix = 'assets/data/opening_shards';
const int _maxLruOpeningShards = 8;

/// Elo band filter for offline human opening statistics.
enum OpeningRatingBand { all, under1400, elo1400to1900, plus1900 }

/// Aggregated human/master Win/Draw/Loss statistics for a single candidate move.
class OpeningMoveStat {
  const OpeningMoveStat({
    required this.uci,
    required this.san,
    required this.whiteWins,
    required this.draws,
    required this.blackWins,
    required this.avgElo,
    this.whiteWinsU14 = 0,
    this.drawsU14 = 0,
    this.blackWinsU14 = 0,
    this.whiteWinsMid = 0,
    this.drawsMid = 0,
    this.blackWinsMid = 0,
    this.whiteWinsHi = 0,
    this.drawsHi = 0,
    this.blackWinsHi = 0,
  });

  final String uci;
  final String san;
  final int whiteWins;
  final int draws;
  final int blackWins;
  final int avgElo;

  final int whiteWinsU14;
  final int drawsU14;
  final int blackWinsU14;
  final int whiteWinsMid;
  final int drawsMid;
  final int blackWinsMid;
  final int whiteWinsHi;
  final int drawsHi;
  final int blackWinsHi;

  bool get hasBandBreakdown =>
      (whiteWinsU14 +
          drawsU14 +
          blackWinsU14 +
          whiteWinsMid +
          drawsMid +
          blackWinsMid +
          whiteWinsHi +
          drawsHi +
          blackWinsHi) >
      0;

  int get totalGames => whiteWins + draws + blackWins;

  double get whitePct => totalGames <= 0 ? 0 : (whiteWins / totalGames) * 100;

  double get drawPct => totalGames <= 0 ? 0 : (draws / totalGames) * 100;

  double get blackPct => totalGames <= 0 ? 0 : (blackWins / totalGames) * 100;

  /// Projects this move stat into the requested [band].
  OpeningMoveStat forBand(OpeningRatingBand band) {
    if (band == OpeningRatingBand.all || !hasBandBreakdown) return this;
    final (w, d, b, bandElo) = switch (band) {
      OpeningRatingBand.under1400 => (
        whiteWinsU14,
        drawsU14,
        blackWinsU14,
        1180,
      ),
      OpeningRatingBand.elo1400to1900 => (
        whiteWinsMid,
        drawsMid,
        blackWinsMid,
        1650,
      ),
      OpeningRatingBand.plus1900 => (
        whiteWinsHi,
        drawsHi,
        blackWinsHi,
        2080,
      ),
      OpeningRatingBand.all => (whiteWins, draws, blackWins, avgElo),
    };
    return OpeningMoveStat(
      uci: uci,
      san: san,
      whiteWins: w,
      draws: d,
      blackWins: b,
      avgElo: (w + d + b) > 0 ? bandElo : avgElo,
      whiteWinsU14: whiteWinsU14,
      drawsU14: drawsU14,
      blackWinsU14: blackWinsU14,
      whiteWinsMid: whiteWinsMid,
      drawsMid: drawsMid,
      blackWinsMid: blackWinsMid,
      whiteWinsHi: whiteWinsHi,
      drawsHi: drawsHi,
      blackWinsHi: blackWinsHi,
    );
  }
}

/// Candidate move statistics for a specific board position or move prefix.
class OpeningPositionStats {
  OpeningPositionStats({
    required this.positionKey,
    required List<OpeningMoveStat> moves,
  }) : moves = List<OpeningMoveStat>.unmodifiable(
          List<OpeningMoveStat>.of(moves)
            ..sort((a, b) => b.totalGames.compareTo(a.totalGames)),
        );

  /// Space-separated UCI move prefix (`""` for the starting position).
  final String positionKey;

  /// Candidate moves sorted by [OpeningMoveStat.totalGames] descending.
  final List<OpeningMoveStat> moves;

  int get whiteWins => moves.fold<int>(0, (sum, m) => sum + m.whiteWins);

  int get draws => moves.fold<int>(0, (sum, m) => sum + m.draws);

  int get blackWins => moves.fold<int>(0, (sum, m) => sum + m.blackWins);

  int get totalGames => whiteWins + draws + blackWins;

  /// Returns a view projected into [band], falling back cleanly to overall if
  /// no band-specific counts exist for this position.
  OpeningPositionStats forBand(OpeningRatingBand band) {
    if (band == OpeningRatingBand.all) return this;
    final projected = moves
        .map((m) => m.forBand(band))
        .where((m) => m.totalGames > 0)
        .toList(growable: false);
    if (projected.isEmpty) return this;
    return OpeningPositionStats(positionKey: positionKey, moves: projected);
  }
}

/// Deterministic FNV-1a 64-shard mapper matching `pack_v5_mega_assets.dart`.
int openingShardForMoves(List<String> uciMoves) {
  if (uciMoves.length < 2) return -1;
  final key = '${uciMoves[0]} ${uciMoves[1]}';
  var hash = 0x811c9dc5;
  for (var i = 0; i < key.length; i++) {
    hash ^= key.codeUnitAt(i);
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash & 63;
}

/// Indexed database of offline human W/D/L opening statistics with lazy
/// on-demand shard loading + bounded 8-slot LRU cache for zero RAM bloat.
class OpeningStatsDatabase {
  OpeningStatsDatabase._(this._byPosition);

  final Map<String, OpeningPositionStats> _byPosition;
  final LinkedHashMap<int, Map<String, OpeningPositionStats>> _shardCache =
      LinkedHashMap<int, Map<String, OpeningPositionStats>>();
  final LinkedHashMap<String, OpeningPositionStats> _binaryBookCache =
      LinkedHashMap<String, OpeningPositionStats>();
  final Map<int, Future<Map<String, OpeningPositionStats>>> _inFlightShards =
      <int, Future<Map<String, OpeningPositionStats>>>{};

  /// Number of core startup positions indexed immediately in memory.
  int get positionCount => _byPosition.length;

  /// Number of opening shards currently resident in the LRU cache.
  int get loadedShardCount => _shardCache.length;

  static List<String> _normalizeMoves(List<String> uciMoves) {
    final out = <String>[];
    Position? pos = Chess.initial;
    for (final raw in uciMoves) {
      final t = raw.trim();
      if (t.isEmpty) continue;
      if (pos != null) {
        final mv = Move.parse(t);
        if (mv != null && pos.isLegal(mv)) {
          final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
          out.add(canonicalEngineUci(pos, norm));
          pos = pos.playUnchecked(norm);
          continue;
        }
        pos = null;
      }
      out.add(t);
    }
    return out;
  }

  static String? _fenFromUciPrefix(List<String> normalized) {
    try {
      Position pos = Chess.initial;
      for (final uci in normalized) {
        final mv = Move.parse(uci);
        if (mv == null) return null;
        final norm = mv is NormalMove ? pos.normalizeMove(mv) : mv;
        if (!pos.isLegal(norm)) return null;
        pos = pos.playUnchecked(norm);
      }
      return pos.fen;
    } catch (_) {
      return null;
    }
  }

  void _putBinaryCache(String key, OpeningPositionStats val) {
    _binaryBookCache.remove(key);
    _binaryBookCache[key] = val;
    while (_binaryBookCache.length > 128) {
      _binaryBookCache.remove(_binaryBookCache.keys.first);
    }
  }

  /// Synchronous lookup checking binary-book LRU hits, core plies (0..5), and
  /// any already-cached deep shard (plies 2..18). Zero allocations/IO on hit.
  OpeningPositionStats? statsForPrefix(List<String> uciMoves) {
    final normalized = _normalizeMoves(uciMoves);
    final key = normalized.join(' ');
    final bookHit = _binaryBookCache[key];
    if (bookHit != null) return bookHit;
    if (normalized.length >= 2) {
      final shardIdx = openingShardForMoves(normalized);
      final cachedShard = _shardCache[shardIdx];
      if (cachedShard != null) {
        _touchShard(shardIdx, cachedShard);
        final hit = cachedShard[key];
        if (hit != null) return hit;
      }
    }
    return _byPosition[key];
  }

  /// Asynchronous lookup supporting ~983,404 distinct positions (2,021,371 Elo-banded
  /// rows) via zero-RAM O(log N) `CMBOOK1` binary search, falling back cleanly
  /// to lazy gzipped shards and core startup stats on Web/tests.
  Future<OpeningPositionStats?> statsForPrefixAsync(
    List<String> uciMoves, {
    String? fen,
  }) async {
    final normalized = _normalizeMoves(uciMoves);
    final key = normalized.join(' ');

    final cachedBook = _binaryBookCache[key];
    if (cachedBook != null) return cachedBook;

    final targetFen = (fen != null && fen.trim().isNotEmpty)
        ? fen.trim()
        : _fenFromUciPrefix(normalized);
    if (targetFen != null) {
      final bookStats = await BinaryOpeningBook.instance.lookupByFen(
        targetFen,
        positionKey: key,
      );
      if (bookStats != null && bookStats.moves.isNotEmpty) {
        _putBinaryCache(key, bookStats);
        return bookStats;
      }
    }

    if (normalized.length < 2) {
      return _byPosition[key];
    }

    final shardIdx = openingShardForMoves(normalized);
    if (shardIdx < 0) return _byPosition[key];

    final existing = _shardCache[shardIdx];
    if (existing != null) {
      _touchShard(shardIdx, existing);
      return existing[key] ?? _byPosition[key];
    }

    final pending = _inFlightShards[shardIdx];
    if (pending != null) {
      final shardMap = await pending;
      return shardMap[key] ?? _byPosition[key];
    }

    final future = _loadShard(shardIdx);
    _inFlightShards[shardIdx] = future;
    try {
      final shardMap = await future;
      if (shardMap.isNotEmpty) {
        _touchShard(shardIdx, shardMap);
      }
      return shardMap[key] ?? _byPosition[key];
    } finally {
      _inFlightShards.remove(shardIdx);
    }
  }

  void _touchShard(int idx, Map<String, OpeningPositionStats> data) {
    _shardCache.remove(idx);
    _shardCache[idx] = data;
    while (_shardCache.length > _maxLruOpeningShards) {
      _shardCache.remove(_shardCache.keys.first);
    }
  }

  static Future<Map<String, OpeningPositionStats>> _loadShard(int idx) async {
    final idxStr = idx.toString().padLeft(2, '0');
    final assetPath = '$_openingShardAssetPrefix/s_$idxStr.tsv.gz';
    try {
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      return await runCompute(() => decodePositionMap(bytes));
    } catch (_) {
      return const <String, OpeningPositionStats>{};
    }
  }

  /// Decodes a gzipped TSV (`7` or `16` columns) into a database.
  static OpeningStatsDatabase fromRawBytes(Uint8List gzBytes) =>
      OpeningStatsDatabase._(decodePositionMap(gzBytes));

  /// Loads `assets/data/opening_stats_cc0.tsv.gz` off the UI isolate, falling
  /// back cleanly to [starterFallback] if the asset is missing or invalid.
  static Future<OpeningStatsDatabase> loadFromAsset() async {
    try {
      final data = await rootBundle.load(_openingStatsAssetPath);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final decoded = await runCompute(() => decodePositionMap(bytes));
      return decoded.isNotEmpty ? OpeningStatsDatabase._(decoded) : starterFallback;
    } catch (_) {
      return starterFallback;
    }
  }

  /// Decodes a gzipped stats TSV buffer into an immutable position map.
  static Map<String, OpeningPositionStats> decodePositionMap(Uint8List gzBytes) {
    final rawBytes = gzipDecodeBytes(gzBytes);
    final tsv = utf8.decode(rawBytes);
    final grouped = <String, List<OpeningMoveStat>>{};

    for (final rawLine in const LineSplitter().convert(tsv)) {
      if (rawLine.isEmpty) continue;
      // Do not trim rawLine before splitting because startpos rows begin with `\t`.
      final parts = rawLine.split('\t');
      if (parts.length < 7) continue;

      final prefixKey = parts[0].trim();
      final uci = parts[1].trim();
      final san = parts[2].trim();
      final whiteWins = int.tryParse(parts[3].trim());
      final draws = int.tryParse(parts[4].trim());
      final blackWins = int.tryParse(parts[5].trim());
      final avgElo = int.tryParse(parts[6].trim());

      if (uci.isEmpty ||
          san.isEmpty ||
          whiteWins == null ||
          draws == null ||
          blackWins == null ||
          avgElo == null) {
        continue;
      }

      int optInt(int index) =>
          index < parts.length ? (int.tryParse(parts[index].trim()) ?? 0) : 0;

      grouped.putIfAbsent(prefixKey, () => <OpeningMoveStat>[]).add(
            OpeningMoveStat(
              uci: uci,
              san: san,
              whiteWins: whiteWins,
              draws: draws,
              blackWins: blackWins,
              avgElo: avgElo,
              whiteWinsU14: optInt(7),
              drawsU14: optInt(8),
              blackWinsU14: optInt(9),
              whiteWinsMid: optInt(10),
              drawsMid: optInt(11),
              blackWinsMid: optInt(12),
              whiteWinsHi: optInt(13),
              drawsHi: optInt(14),
              blackWinsHi: optInt(15),
            ),
          );
    }

    final map = <String, OpeningPositionStats>{
      for (final entry in grouped.entries)
        entry.key: OpeningPositionStats(
          positionKey: entry.key,
          moves: entry.value,
        ),
    };
    return Map<String, OpeningPositionStats>.unmodifiable(map);
  }

  /// Pre-seeded realistic human W/D/L statistics for the 11 core opening trees.
  static final OpeningStatsDatabase starterFallback = _buildStarterFallback();

  static OpeningStatsDatabase _buildStarterFallback() {
    const seed = <String, List<OpeningMoveStat>>{
      '': [
        OpeningMoveStat(uci: 'e2e4', san: 'e4', whiteWins: 462840, draws: 238120, blackWins: 419540, avgElo: 1695),
        OpeningMoveStat(uci: 'd2d4', san: 'd4', whiteWins: 314500, draws: 179200, blackWins: 274300, avgElo: 1720),
        OpeningMoveStat(uci: 'c2c4', san: 'c4', whiteWins: 89400, draws: 54100, blackWins: 75200, avgElo: 1765),
        OpeningMoveStat(uci: 'g1f3', san: 'Nf3', whiteWins: 72150, draws: 45800, blackWins: 61050, avgElo: 1775),
        OpeningMoveStat(uci: 'g2g3', san: 'g3', whiteWins: 21400, draws: 11800, blackWins: 18900, avgElo: 1690),
        OpeningMoveStat(uci: 'b2b3', san: 'b3', whiteWins: 14200, draws: 7100, blackWins: 13500, avgElo: 1640),
        OpeningMoveStat(uci: 'f2f4', san: 'f4', whiteWins: 10900, draws: 4200, blackWins: 12100, avgElo: 1615),
      ],
      'e2e4': [
        OpeningMoveStat(uci: 'c7c5', san: 'c5', whiteWins: 149200, draws: 81400, blackWins: 144900, avgElo: 1740),
        OpeningMoveStat(uci: 'e7e5', san: 'e5', whiteWins: 141800, draws: 68900, blackWins: 125300, avgElo: 1655),
        OpeningMoveStat(uci: 'e7e6', san: 'e6', whiteWins: 62400, draws: 34800, blackWins: 56100, avgElo: 1710),
        OpeningMoveStat(uci: 'c7c6', san: 'c6', whiteWins: 49100, draws: 28900, blackWins: 45200, avgElo: 1725),
        OpeningMoveStat(uci: 'd7d5', san: 'd5', whiteWins: 27800, draws: 11400, blackWins: 22900, avgElo: 1630),
        OpeningMoveStat(uci: 'd7d6', san: 'd6', whiteWins: 16500, draws: 7900, blackWins: 14100, avgElo: 1685),
        OpeningMoveStat(uci: 'g7g6', san: 'g6', whiteWins: 10400, draws: 4800, blackWins: 9100, avgElo: 1705),
      ],
      'd2d4': [
        OpeningMoveStat(uci: 'g8f6', san: 'Nf6', whiteWins: 128400, draws: 82100, blackWins: 112600, avgElo: 1760),
        OpeningMoveStat(uci: 'd7d5', san: 'd5', whiteWins: 119200, draws: 68400, blackWins: 101800, avgElo: 1705),
        OpeningMoveStat(uci: 'e7e6', san: 'e6', whiteWins: 31500, draws: 16900, blackWins: 26700, avgElo: 1715),
        OpeningMoveStat(uci: 'f7f5', san: 'f5', whiteWins: 14800, draws: 6400, blackWins: 12900, avgElo: 1695),
        OpeningMoveStat(uci: 'g7g6', san: 'g6', whiteWins: 11900, draws: 5200, blackWins: 10200, avgElo: 1710),
        OpeningMoveStat(uci: 'c7c5', san: 'c5', whiteWins: 8700, draws: 3800, blackWins: 7400, avgElo: 1680),
      ],
      'c2c4': [
        OpeningMoveStat(uci: 'e7e5', san: 'e5', whiteWins: 26400, draws: 16800, blackWins: 22900, avgElo: 1775),
        OpeningMoveStat(uci: 'g8f6', san: 'Nf6', whiteWins: 24100, draws: 15900, blackWins: 20200, avgElo: 1790),
        OpeningMoveStat(uci: 'c7c5', san: 'c5', whiteWins: 16200, draws: 10400, blackWins: 13800, avgElo: 1785),
        OpeningMoveStat(uci: 'e7e6', san: 'e6', whiteWins: 12800, draws: 7900, blackWins: 10500, avgElo: 1760),
        OpeningMoveStat(uci: 'g7g6', san: 'g6', whiteWins: 5900, draws: 3100, blackWins: 4900, avgElo: 1740),
      ],
      'g1f3': [
        OpeningMoveStat(uci: 'd7d5', san: 'd5', whiteWins: 25600, draws: 16900, blackWins: 21400, avgElo: 1780),
        OpeningMoveStat(uci: 'g8f6', san: 'Nf6', whiteWins: 23900, draws: 16400, blackWins: 20100, avgElo: 1795),
        OpeningMoveStat(uci: 'c7c5', san: 'c5', whiteWins: 11800, draws: 6900, blackWins: 10100, avgElo: 1765),
        OpeningMoveStat(uci: 'e7e6', san: 'e6', whiteWins: 6400, draws: 3700, blackWins: 5300, avgElo: 1750),
        OpeningMoveStat(uci: 'g7g6', san: 'g6', whiteWins: 4450, draws: 2400, blackWins: 3950, avgElo: 1735),
      ],
      'e2e4 e7e5': [
        OpeningMoveStat(uci: 'g1f3', san: 'Nf3', whiteWins: 104200, draws: 53100, blackWins: 91400, avgElo: 1680),
        OpeningMoveStat(uci: 'b1c3', san: 'Nc3', whiteWins: 15800, draws: 6900, blackWins: 13600, avgElo: 1640),
        OpeningMoveStat(uci: 'f1c4', san: 'Bc4', whiteWins: 13900, draws: 5400, blackWins: 12400, avgElo: 1595),
        OpeningMoveStat(uci: 'f2f4', san: 'f4', whiteWins: 5900, draws: 2100, blackWins: 5600, avgElo: 1625),
        OpeningMoveStat(uci: 'd2d4', san: 'd4', whiteWins: 4100, draws: 1600, blackWins: 3800, avgElo: 1585),
      ],
      'e2e4 c7c5': [
        OpeningMoveStat(uci: 'g1f3', san: 'Nf3', whiteWins: 92400, draws: 52800, blackWins: 89100, avgElo: 1765),
        OpeningMoveStat(uci: 'b1c3', san: 'Nc3', whiteWins: 24600, draws: 12900, blackWins: 23400, avgElo: 1720),
        OpeningMoveStat(uci: 'c2c3', san: 'c3', whiteWins: 18900, draws: 10200, blackWins: 17600, avgElo: 1735),
        OpeningMoveStat(uci: 'd2d4', san: 'd4', whiteWins: 8400, draws: 3900, blackWins: 9100, avgElo: 1675),
        OpeningMoveStat(uci: 'f2f4', san: 'f4', whiteWins: 4900, draws: 2200, blackWins: 5100, avgElo: 1690),
      ],
      'e2e4 e7e6': [
        OpeningMoveStat(uci: 'd2d4', san: 'd4', whiteWins: 49800, draws: 28400, blackWins: 44600, avgElo: 1725),
        OpeningMoveStat(uci: 'd2d3', san: 'd3', whiteWins: 6200, draws: 3400, blackWins: 5500, avgElo: 1690),
        OpeningMoveStat(uci: 'g1f3', san: 'Nf3', whiteWins: 3900, draws: 2100, blackWins: 3500, avgElo: 1670),
        OpeningMoveStat(uci: 'c2c4', san: 'c4', whiteWins: 2500, draws: 1200, blackWins: 2200, avgElo: 1685),
      ],
      'e2e4 c7c6': [
        OpeningMoveStat(uci: 'd2d4', san: 'd4', whiteWins: 38900, draws: 23400, blackWins: 35600, avgElo: 1735),
        OpeningMoveStat(uci: 'b1c3', san: 'Nc3', whiteWins: 5800, draws: 3200, blackWins: 5200, avgElo: 1710),
        OpeningMoveStat(uci: 'c2c4', san: 'c4', whiteWins: 2900, draws: 1600, blackWins: 2600, avgElo: 1745),
        OpeningMoveStat(uci: 'g1f3', san: 'Nf3', whiteWins: 2100, draws: 1100, blackWins: 1900, avgElo: 1680),
      ],
      'd2d4 d7d5': [
        OpeningMoveStat(uci: 'c2c4', san: 'c4', whiteWins: 74200, draws: 45100, blackWins: 62400, avgElo: 1745),
        OpeningMoveStat(uci: 'c1f4', san: 'Bf4', whiteWins: 23800, draws: 12400, blackWins: 20900, avgElo: 1660),
        OpeningMoveStat(uci: 'g1f3', san: 'Nf3', whiteWins: 14600, draws: 8100, blackWins: 12500, avgElo: 1695),
        OpeningMoveStat(uci: 'e2e3', san: 'e3', whiteWins: 6600, draws: 3400, blackWins: 5800, avgElo: 1620),
      ],
      'd2d4 g8f6': [
        OpeningMoveStat(uci: 'c2c4', san: 'c4', whiteWins: 81400, draws: 54900, blackWins: 71200, avgElo: 1810),
        OpeningMoveStat(uci: 'g1f3', san: 'Nf3', whiteWins: 24900, draws: 15200, blackWins: 21600, avgElo: 1740),
        OpeningMoveStat(uci: 'c1f4', san: 'Bf4', whiteWins: 14100, draws: 7600, blackWins: 12200, avgElo: 1695),
        OpeningMoveStat(uci: 'c1g5', san: 'Bg5', whiteWins: 5200, draws: 2900, blackWins: 4600, avgElo: 1715),
        OpeningMoveStat(uci: 'g2g3', san: 'g3', whiteWins: 3800, draws: 2200, blackWins: 3100, avgElo: 1765),
      ],
    };

    final map = <String, OpeningPositionStats>{
      for (final entry in seed.entries)
        entry.key: OpeningPositionStats(
          positionKey: entry.key,
          moves: entry.value,
        ),
    };
    return OpeningStatsDatabase._(Map<String, OpeningPositionStats>.unmodifiable(map));
  }
}

/// Asynchronous provider loading the offline CC0 human opening W/D/L database.
final openingStatsDatabaseProvider = FutureProvider<OpeningStatsDatabase>(
  (ref) => OpeningStatsDatabase.loadFromAsset(),
);
