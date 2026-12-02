import 'dart:convert';
import 'dart:io' as io;

import 'package:chessmind/data/opening_stats_loader.dart';
import 'package:chessmind/data/puzzles_database_loader.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('v5 Sharded Opening Stats (24k+ games, ply 0..18, 4 Elo bands)', () {
    test('loads core opening_stats_cc0.tsv.gz and decodes Elo bands', () {
      final bytes =
          io.File('assets/data/opening_stats_cc0.tsv.gz').readAsBytesSync();
      final db = OpeningStatsDatabase.fromRawBytes(bytes);
      expect(db.positionCount, greaterThan(500));

      final root = db.statsForPrefix(const []);
      expect(root, isNotNull);
      expect(root!.totalGames, greaterThan(10000));
      expect(root.moves.any((m) => m.uci == 'e2e4'), isTrue);

      final u14 = root.forBand(OpeningRatingBand.under1400);
      final mid = root.forBand(OpeningRatingBand.elo1400to1900);
      final master = root.forBand(OpeningRatingBand.plus1900);
      expect(u14.totalGames, greaterThan(0));
      expect(mid.totalGames, greaterThan(0));
      expect(master.totalGames, greaterThan(0));
    });

    test('openingShardForMoves maps deterministically across 0..63 and shards decode cleanly', () {
      final shardDir = io.Directory('assets/data/opening_shards');
      expect(shardDir.existsSync(), isTrue);
      final files = shardDir.listSync().whereType<io.File>().toList();
      expect(files.length, 64);

      final sicilianIdx = openingShardForMoves(const ['e2e4', 'c7c5']);
      expect(sicilianIdx, inInclusiveRange(0, 63));
      final pad = sicilianIdx.toString().padLeft(2, '0');
      final shardBytes =
          io.File('assets/data/opening_shards/s_$pad.tsv.gz').readAsBytesSync();
      final shardMap = OpeningStatsDatabase.decodePositionMap(shardBytes);
      expect(shardMap, isNotEmpty);

      // Should index deep Sicilian lines (ply >= 6) inside its shard
      final deepKey = shardMap.keys.where((k) => k.split(' ').length >= 6);
      expect(deepKey, isNotEmpty);
      final samplePos = shardMap[deepKey.first]!;
      expect(samplePos.moves, isNotEmpty);
      expect(samplePos.moves.first.hasBandBreakdown, isTrue);
    });
  });

  group('v5 Sharded CC0 Puzzles (24 theme shards + manifest)', () {
    test('manifest reports full unique pool and all 24 theme shards exist & validate', () {
      final manifestFile = io.File('assets/data/puzzles/manifest.json');
      expect(manifestFile.existsSync(), isTrue);
      final manifest =
          jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
      final totalUnique = (manifest['totalUnique'] as num).toInt();
      expect(totalUnique, greaterThanOrEqualTo(25000));

      for (final theme in kAll24PuzzleThemes) {
        final shardFile = io.File('assets/data/puzzles/$theme.tsv.gz');
        expect(shardFile.existsSync(), isTrue, reason: 'Missing $theme shard');
      }

      // Sample 3 shards and validate moves legally under dartchess
      for (final theme in const ['fork', 'mateIn2', 'endgame']) {
        final bytes =
            io.File('assets/data/puzzles/$theme.tsv.gz').readAsBytesSync();
        final list = decodeShardBytes(bytes);
        expect(list.length, greaterThanOrEqualTo(500));
        for (final puzzle in list.take(25)) {
          Position pos = Chess.fromSetup(Setup.parseFen(puzzle.fen));
          for (final uci in puzzle.movesUci) {
            final move = Move.parse(uci);
            expect(move, isNotNull);
            expect(pos.isLegal(move!), isTrue);
            pos = pos.playUnchecked(
              move is NormalMove ? pos.normalizeMove(move) : move,
            );
          }
        }
      }
    });
  });
}
