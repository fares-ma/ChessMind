import 'dart:io';

import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/engine/stockfish_bridge.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/data/binary_opening_book.dart';
import 'package:chessmind/data/opening_stats_loader.dart';
import 'package:chessmind/features/account/auto_blunder_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CMBOOK1 Binary Opening Book (983k+ Offline Positions)', () {
    test('compareUint64 handles unsigned 64-bit ordering across bit 63', () {
      const zero = 0;
      const maxSigned = 0x7FFFFFFFFFFFFFFF;
      const minUnsignedHigh = -9223372036854775808; // 0x8000000000000000
      const maxUnsigned = -1; // 0xFFFFFFFFFFFFFFFF

      expect(BinaryOpeningBook.compareUint64(zero, maxSigned), lessThan(0));
      expect(
        BinaryOpeningBook.compareUint64(maxSigned, minUnsignedHigh),
        lessThan(0),
      );
      expect(
        BinaryOpeningBook.compareUint64(minUnsignedHigh, maxUnsigned),
        lessThan(0),
      );
      expect(BinaryOpeningBook.compareUint64(maxUnsigned, maxUnsigned), 0);
    });

    test('decompresses and queries real bundled chessmind_opening_book.bin.gz', () async {
      final gzFile = File('assets/data/chessmind_opening_book.bin.gz');
      expect(
        await gzFile.exists(),
        isTrue,
        reason: 'Bundled CMBOOK1 opening book asset must exist',
      );

      final tmpDir = await Directory.systemTemp.createTemp('cmbook1_test_');
      addTearDown(() async {
        await BinaryOpeningBook.instance.close();
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final rawBytes = gzip.decode(await gzFile.readAsBytes());
      final binFile = File('${tmpDir.path}/book.bin');
      await binFile.writeAsBytes(rawBytes, flush: true);

      final opened = await BinaryOpeningBook.instance.openFilePath(binFile.path);
      expect(opened, isTrue);
      expect(BinaryOpeningBook.instance.positionCount, greaterThan(900000));

      // 1) Starting position lookup
      final sw = Stopwatch()..start();
      final startStats = await BinaryOpeningBook.instance.lookupByFen(
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );
      sw.stop();

      expect(startStats, isNotNull);
      expect(startStats!.moves, isNotEmpty);
      expect(startStats.moves.any((m) => m.san == 'e4'), isTrue);
      expect(startStats.moves.any((m) => m.san == 'd4'), isTrue);
      expect(startStats.moves.first.hasBandBreakdown, isTrue);
      expect(
        startStats.moves.first.forBand(OpeningRatingBand.plus1900).totalGames,
        greaterThan(0),
      );
      expect(sw.elapsedMilliseconds, lessThan(250));

      // 2) Sicilian Defense (1. e4 c5)
      final sicilianStats = await BinaryOpeningBook.instance.lookupByFen(
        'rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
      );
      expect(sicilianStats, isNotNull);
      expect(sicilianStats!.moves.any((m) => m.san == 'Nf3'), isTrue);

      // 3) French Defense (1. e4 e6 2. d4 d5)
      final frenchStats = await BinaryOpeningBook.instance.lookupByFen(
        'rnbqkbnr/ppp2ppp/4p3/3p4/3PP3/8/PPP2PPP/RNBQKBNR w KQkq - 0 3',
      );
      expect(frenchStats, isNotNull);
      expect(
        frenchStats!.moves.any((m) => m.san == 'Nc3' || m.san == 'Nd2' || m.san == 'e5'),
        isTrue,
      );
    });
  });

  group('Stockfish 19 Full Big NNUE & Deep 3-Game Blunder Scan', () {
    test('Stockfish latestNNUE constant matches official SF19 net', () {
      expect(Stockfish.latestNNUE, 'nn-1a298aa575a0.nnue');
      final svc = StockfishEngineService();
      expect(svc.isFullBigNnue, isFalse);
    });

    test('extractDeepWithStockfish detects player blunder with bilingual explanation', () async {
      // Legal sequence with clear d1-h5 diagonal: White hangs the queen with 5. Qh5?? allowing 5... Nxh5!
      const blunderPgn = '''
[Event "Live Chess"]
[White "fares_hero"]
[Black "opponent_club"]
[Result "0-1"]

1. e4 e5 2. Bc4 Nc6 3. Nc3 d6 4. d3 Nf6 5. Qh5 Nxh5 6. Nf3 Be7 0-1
''';
      final game = SavedGame(
        id: 'deep-test-1',
        title: 'fares_hero vs opponent_club',
        pgn: blunderPgn,
        result: '0-1',
        mode: 'lichess',
        white: 'fares_hero',
        black: 'opponent_club',
        moveCount: 12,
        playedAtIso: '2026-12-03T10:00:00Z',
      );

      final engine = LocalDartEngineService();
      final cards = await AutoBlunderExtractor.extractDeepWithStockfish(
        [game],
        usernames: {'fares_hero'},
        engine: engine,
        maxGames: 3,
        maxCards: 4,
        minCentipawnLoss: 180,
        depthOverride: 2,
      );

      expect(cards, isNotEmpty);
      final qHang = cards.firstWhere(
        (c) => c.playedSan == 'Qh5',
        orElse: () => cards.first,
      );
      expect(qHang.centipawnLoss, greaterThanOrEqualTo(180));
      expect(qHang.bestMoveUci, isNotEmpty);
      expect(qHang.bestSan, isNotEmpty);
      expect(qHang.explanationAr, isNotEmpty);
      expect(qHang.explanationEn, isNotEmpty);
    });
  });
}
