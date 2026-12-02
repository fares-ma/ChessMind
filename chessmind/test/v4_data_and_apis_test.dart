import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:chessmind/core/engine/cloud_eval_service.dart';
import 'package:chessmind/data/opening_stats_loader.dart';
import 'package:chessmind/features/openings/lichess_explorer_service.dart';
import 'package:chessmind/features/puzzles/daily_puzzle_service.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CloudEvalService', () {
    test('parses depth-60 3-PV Lichess cloud-eval JSON and formats scoreLabel', () {
      const sampleJson = '''
      {
        "fen": "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1",
        "knodes": 1849203,
        "depth": 60,
        "pvs": [
          { "moves": "c7c5 g1f3 d7d6 d2d4", "cp": 20 },
          { "moves": "e7e5 g1f3 b8c6 f1b5", "cp": -150 },
          { "moves": "e7e6 d2d4 d7d5", "mate": 3 },
          { "moves": "c7c6 d2d4 d7d5", "mate": -2 }
        ]
      }
      ''';

      final result = CloudEvalService.parseCloudEvalJson(sampleJson);
      expect(result, isNotNull);
      expect(result!.depth, 60);
      expect(result.knodes, 1849203);
      expect(result.lines.length, 4);

      expect(result.lines[0].rank, 1);
      expect(result.lines[0].movesUci, ['c7c5', 'g1f3', 'd7d6', 'd2d4']);
      expect(result.lines[0].centipawns, 20);
      expect(result.lines[0].scoreLabel(), '+0.2');

      expect(result.lines[1].rank, 2);
      expect(result.lines[1].centipawns, -150);
      expect(result.lines[1].scoreLabel(), '-1.5');

      expect(result.lines[2].rank, 3);
      expect(result.lines[2].mateIn, 3);
      expect(result.lines[2].scoreLabel(), 'M3');

      expect(result.lines[3].rank, 4);
      expect(result.lines[3].mateIn, -2);
      expect(result.lines[3].scoreLabel(), '-M2');
    });

    test('returns null on invalid JSON or empty pvs', () {
      expect(CloudEvalService.parseCloudEvalJson('not json'), isNull);
      expect(
        CloudEvalService.parseCloudEvalJson('{"fen":"8/8/8/8/8/8/8/8 w - - 0 1","pvs":[]}'),
        isNull,
      );
    });
  });

  group('LichessExplorerService', () {
    test('parses Lichess explorer JSON, sorts by totalGames, and computes W/D/L %', () {
      const sampleJson = '''
      {
        "white": 1000,
        "draws": 500,
        "black": 500,
        "moves": [
          {
            "uci": "e7e5",
            "san": "e5",
            "white": 300,
            "draws": 200,
            "black": 100,
            "averageRating": 1820
          },
          {
            "uci": "c7c5",
            "san": "c5",
            "white": 500,
            "draws": 250,
            "black": 250,
            "averageRating": 1910
          }
        ]
      }
      ''';

      final stats = LichessExplorerService.parseExplorerJson(sampleJson, 'e2e4');
      expect(stats, isNotNull);
      expect(stats!.positionKey, 'e2e4');
      expect(stats.moves.length, 2);

      // Sorted descending by totalGames: c5 (1000) before e5 (600).
      expect(stats.moves[0].uci, 'c7c5');
      expect(stats.moves[0].san, 'c5');
      expect(stats.moves[0].totalGames, 1000);
      expect(stats.moves[0].avgElo, 1910);
      expect(stats.moves[0].whitePct, closeTo(50.0, 0.001));
      expect(stats.moves[0].drawPct, closeTo(25.0, 0.001));
      expect(stats.moves[0].blackPct, closeTo(25.0, 0.001));

      expect(stats.moves[1].uci, 'e7e5');
      expect(stats.moves[1].totalGames, 600);
      expect(stats.moves[1].whitePct, closeTo(50.0, 0.001));
      expect(stats.moves[1].drawPct, closeTo(33.333, 0.01));
      expect(stats.moves[1].blackPct, closeTo(16.666, 0.01));

      expect(stats.whiteWins, 800);
      expect(stats.draws, 450);
      expect(stats.blackWins, 350);
      expect(stats.totalGames, 1600);
    });

    test('fetchOnline returns null immediately for offline source or empty token', () async {
      final service = LichessExplorerService();
      expect(
        await service.fetchOnline(
          fen: Chess.initial.fen,
          prefixUci: const [],
          source: ExplorerSource.offline,
          apiToken: 'lip_dummy',
        ),
        isNull,
      );
      expect(
        await service.fetchOnline(
          fen: Chess.initial.fen,
          prefixUci: const [],
          source: ExplorerSource.lichess,
          apiToken: '   ',
        ),
        isNull,
      );
    });
  });

  group('LichessDailyPuzzleService', () {
    void verifyPuzzleBundleIsLegal(DailyPuzzleBundle? bundle) {
      expect(bundle, isNotNull);
      expect(bundle!.isLive, isTrue);
      expect(bundle.gameId, 'legalGame1');
      expect(bundle.whitePlayer, 'LegalPlayer');
      expect(bundle.blackPlayer, 'VictimPlayer');
      expect(bundle.puzzle.movesUci, ['g4d1', 'c4f7', 'e8e7', 'c3d5']);

      Position pos = Chess.fromSetup(Setup.parseFen(bundle.puzzle.fen));
      for (final uci in bundle.puzzle.movesUci) {
        final raw = Move.parse(uci);
        expect(raw, isNotNull, reason: 'Invalid UCI $uci');
        final norm = raw is NormalMove ? pos.normalizeMove(raw) : raw!;
        expect(pos.isLegal(norm), isTrue, reason: 'Illegal move $uci at ${pos.fen}');
        pos = pos.playUnchecked(norm);
      }
      expect(pos.isCheckmate, isTrue);
    }

    test('parses daily puzzle JSON with 0-indexed initialPly and verifies all moves via dartchess', () {
      const dailyJson0Indexed = '''
      {
        "game": {
          "id": "legalGame1",
          "pgn": "e4 e5 Nf3 d6 Bc4 Bg4 Nc3 g6 Nxe5 Bxd1",
          "players": [
            { "name": "LegalPlayer", "color": "white", "rating": 2150 },
            { "name": "VictimPlayer", "color": "black", "rating": 2080 }
          ]
        },
        "puzzle": {
          "id": "dailyLegal0",
          "rating": 1420,
          "initialPly": 9,
          "solution": ["c4f7", "e8e7", "c3d5"],
          "themes": ["mateIn2", "sacrifice", "opening"]
        }
      }
      ''';

      final bundle = LichessDailyPuzzleService.parseDailyPuzzleJson(dailyJson0Indexed);
      verifyPuzzleBundleIsLegal(bundle);
      expect(bundle!.puzzle.id, 'dailyLegal0');
      expect(bundle.puzzle.theme, 'mateIn2');
      expect(bundle.puzzle.rating, 1420);
    });

    test('also handles 1-indexed initialPly and standard numbered PGN cleanly', () {
      const dailyJson1Indexed = '''
      {
        "game": {
          "id": "legalGame1",
          "pgn": "1. e4 e5 2. Nf3 d6 3. Bc4 Bg4 4. Nc3 g6 5. Nxe5 Bxd1",
          "players": [
            { "name": "LegalPlayer", "color": "white" },
            { "name": "VictimPlayer", "color": "black" }
          ]
        },
        "puzzle": {
          "id": "dailyLegal1",
          "rating": 1450,
          "initialPly": 10,
          "solution": ["c4f7", "e8e7", "c3d5"],
          "themes": ["mateIn2"]
        }
      }
      ''';

      final bundle = LichessDailyPuzzleService.parseDailyPuzzleJson(dailyJson1Indexed);
      verifyPuzzleBundleIsLegal(bundle);
      expect(bundle!.puzzle.id, 'dailyLegal1');
    });
  });

  group('OpeningStatsDatabase', () {
    test('starterFallback provides all 11 core opening prefixes sorted by totalGames', () {
      final db = OpeningStatsDatabase.starterFallback;
      expect(db.positionCount, 11);

      const expectedPrefixes = <List<String>>[
        [],
        ['e2e4'],
        ['d2d4'],
        ['c2c4'],
        ['g1f3'],
        ['e2e4', 'e7e5'],
        ['e2e4', 'c7c5'],
        ['e2e4', 'e7e6'],
        ['e2e4', 'c7c6'],
        ['d2d4', 'd7d5'],
        ['d2d4', 'g8f6'],
      ];

      for (final prefix in expectedPrefixes) {
        final stats = db.statsForPrefix(prefix);
        expect(stats, isNotNull, reason: 'Missing starterFallback for $prefix');
        expect(stats!.moves, isNotEmpty);
        expect(stats.totalGames, greaterThan(0));
        for (var i = 1; i < stats.moves.length; i++) {
          expect(
            stats.moves[i - 1].totalGames,
            greaterThanOrEqualTo(stats.moves[i].totalGames),
          );
        }
        for (final m in stats.moves) {
          expect(m.avgElo, inInclusiveRange(1550, 1850));
          expect(m.whitePct + m.drawPct + m.blackPct, closeTo(100.0, 0.001));
        }
      }
    });

    test('fromRawBytes decodes gzipped TSV including empty startpos prefix', () {
      const tsv =
          '\td2d4\td4\t300\t200\t100\t1750\n'
          '\te2e4\te4\t500\t250\t250\t1700\n'
          'e2e4 c7c5\tg1f3\tNf3\t120\t60\t120\t1810\n'
          'invalid_line_skipped\n';

      final gzBytes = Uint8List.fromList(gzip.encode(utf8.encode(tsv)));
      final db = OpeningStatsDatabase.fromRawBytes(gzBytes);

      expect(db.positionCount, 2);

      final startStats = db.statsForPrefix(const []);
      expect(startStats, isNotNull);
      expect(startStats!.positionKey, '');
      expect(startStats.moves.length, 2);
      expect(startStats.moves[0].uci, 'e2e4');
      expect(startStats.moves[0].totalGames, 1000);
      expect(startStats.moves[0].whitePct, closeTo(50.0, 0.001));
      expect(startStats.moves[1].uci, 'd2d4');
      expect(startStats.moves[1].totalGames, 600);
      expect(startStats.totalGames, 1600);

      final sicilianStats = db.statsForPrefix(const ['e2e4', 'c7c5']);
      expect(sicilianStats, isNotNull);
      expect(sicilianStats!.moves.single.san, 'Nf3');
      expect(sicilianStats.moves.single.avgElo, 1810);
    });

    test('loadFromAsset falls back cleanly to starterFallback if asset missing', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final db = await OpeningStatsDatabase.loadFromAsset();
      expect(db.positionCount, greaterThanOrEqualTo(11));
      expect(db.statsForPrefix(const []), isNotNull);
    });
  });
}
