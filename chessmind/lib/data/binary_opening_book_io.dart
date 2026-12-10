import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'opening_stats_loader.dart';

/// Zero-RAM, O(log N) binary-search offline Opening Book (`CMBOOK1`) holding
/// ~1,000,000 distinct Lichess CC0 opening positions (~2,021,371 Elo-banded rows)
/// across Android (ARM64 + ARMv7a), iOS (iPhone 11 Pro Max), Windows, and macOS.
///
/// Unpacks `assets/data/chessmind_opening_book.bin.gz` once into
/// ApplicationSupportDirectory on first run, then queries any FEN4 in <0.2ms
/// with ~0 MB heap overhead via `RandomAccessFile`.
class BinaryOpeningBook {
  BinaryOpeningBook._();

  static final BinaryOpeningBook instance = BinaryOpeningBook._();
  static const int _bookStamp = 1;
  static const int _headerBytes = 16;
  static const int _indexEntryBytes = 12;
  static const int _signFlip = -9223372036854775808; // 0x8000000000000000

  RandomAccessFile? _raf;
  int _numPositions = 0;
  int _moveStride = 34;
  int _movesOffset = _headerBytes;
  Future<bool>? _openFuture;

  int get positionCount => _numPositions;

  /// Deterministic FNV-1a 64-bit hash matching our Python `CMBOOK1` builder bit-for-bit.
  static int fnv1a64(String input) {
    // 0xcbf29ce484222325 as signed 64-bit two's complement
    var h = -3750763034362895579;
    const prime = 0x100000001b3;
    final bytes = utf8.encode(input);
    for (var i = 0; i < bytes.length; i++) {
      h ^= bytes[i];
      h = h * prime;
    }
    return h;
  }

  /// Unsigned 64-bit comparison on Dart's native signed 64-bit `int`.
  static int compareUint64(int a, int b) {
    if (a == b) return 0;
    return (a ^ _signFlip).compareTo(b ^ _signFlip);
  }

  static String unpackUci(int packed) {
    final sq1 = packed & 63;
    final sq2 = (packed >> 6) & 63;
    final promo = (packed >> 12) & 7;
    final f1 = String.fromCharCode(97 + (sq1 % 8));
    final r1 = String.fromCharCode(49 + (sq1 ~/ 8));
    final f2 = String.fromCharCode(97 + (sq2 % 8));
    final r2 = String.fromCharCode(49 + (sq2 ~/ 8));
    final pChar = switch (promo) {
      1 => 'n',
      2 => 'b',
      3 => 'r',
      4 => 'q',
      _ => '',
    };
    return '$f1$r1$f2$r2$pChar';
  }

  static String normalizeFen4(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    return parts.length >= 4
        ? '${parts[0]} ${parts[1]} ${parts[2]} ${parts[3]}'
        : fen.trim();
  }

  Future<bool> open() {
    final existing = _openFuture;
    if (existing != null) return existing;
    final future = _doOpen();
    _openFuture = future;
    future.then((ok) {
      if (!ok && identical(_openFuture, future)) {
        _openFuture = null;
      }
    }, onError: (_) {
      if (identical(_openFuture, future)) {
        _openFuture = null;
      }
    });
    return future;
  }

  /// Opens an arbitrary local `CMBOOK1` file (useful for unit tests & desktop).
  Future<bool> openFilePath(String path) async {
    await close();
    return _openExistingFile(File(path));
  }

  Future<bool> _doOpen() async {
    if (kIsWeb ||
        (!Platform.isAndroid &&
            !Platform.isIOS &&
            !Platform.isMacOS &&
            !Platform.isWindows &&
            !Platform.isLinux)) {
      return false;
    }
    try {
      final dir = await getApplicationSupportDirectory();
      final outPath = p.join(dir.path, 'chessmind_opening_book_v$_bookStamp.bin');
      final f = File(outPath);
      if (!await f.exists() || (await f.length()) < 1024) {
        final data = await rootBundle.load(
          'assets/data/chessmind_opening_book.bin.gz',
        );
        final gzBytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        final rawBytes = await Isolate.run(() => gzip.decode(gzBytes));
        await f.parent.create(recursive: true);
        final tmp = File('$outPath.tmp');
        try {
          await tmp.writeAsBytes(rawBytes, flush: true);
          if (await f.exists()) {
            await f.delete();
          }
          await tmp.rename(outPath);
        } catch (e) {
          try {
            if (await tmp.exists()) await tmp.delete();
          } catch (_) {}
          rethrow;
        }
      }
      return await _openExistingFile(f);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _openExistingFile(File file) async {
    RandomAccessFile? raf;
    try {
      if (!await file.exists()) return false;
      raf = await file.open(mode: FileMode.read);
      final hdr = Uint8List(_headerBytes);
      final read = await raf.readInto(hdr);
      if (read != _headerBytes) {
        await raf.close();
        return false;
      }
      final magic = ascii.decode(hdr.sublist(0, 7), allowInvalid: true);
      if (magic != 'CMBOOK1') {
        await raf.close();
        return false;
      }
      final bd = ByteData.sublistView(hdr);
      final numPositions = bd.getUint32(8, Endian.little);
      final moveStride = bd.getUint32(12, Endian.little);
      if (numPositions == 0 || moveStride < 34) {
        await raf.close();
        return false;
      }
      _numPositions = numPositions;
      _moveStride = moveStride;
      _movesOffset = _headerBytes + (_numPositions * _indexEntryBytes);
      _raf = raf;
      return true;
    } catch (_) {
      try {
        await raf?.close();
      } catch (_) {}
      return false;
    }
  }

  /// Instant O(log N) lookup of candidate opening moves + all 4 Elo bands for [fen].
  Future<OpeningPositionStats?> lookupByFen(
    String fen, {
    String positionKey = '',
  }) async {
    if (_raf == null) {
      final ok = await open();
      if (!ok || _raf == null) return null;
    }
    final raf = _raf;
    if (raf == null || _numPositions <= 0) return null;

    final fen4 = normalizeFen4(fen);
    final targetHash = fnv1a64(fen4);

    try {
      final entryBuf = Uint8List(_indexEntryBytes);
      final entryBd = ByteData.sublistView(entryBuf);

      var lo = 0;
      var hi = _numPositions - 1;
      int? foundMeta;

      while (lo <= hi) {
        final mid = lo + ((hi - lo) >> 1);
        raf.setPositionSync(_headerBytes + mid * _indexEntryBytes);
        final n = raf.readIntoSync(entryBuf);
        if (n != _indexEntryBytes) return null;
        final midHash = entryBd.getInt64(0, Endian.little);
        final cmp = compareUint64(midHash, targetHash);
        if (cmp == 0) {
          foundMeta = entryBd.getUint32(8, Endian.little);
          break;
        } else if (cmp < 0) {
          lo = mid + 1;
        } else {
          hi = mid - 1;
        }
      }

      if (foundMeta == null) return null;
      final moveIdx = foundMeta >> 4;
      final moveCount = foundMeta & 0xF;
      if (moveCount <= 0) return null;

      final bytesNeeded = moveCount * _moveStride;
      final moveBuf = Uint8List(bytesNeeded);
      raf.setPositionSync(_movesOffset + moveIdx * _moveStride);
      final got = raf.readIntoSync(moveBuf);
      if (got < bytesNeeded) return null;

      Position? parsedPos;
      try {
        parsedPos = Chess.fromSetup(Setup.parseFen(fen));
      } catch (_) {
        try {
          parsedPos = Chess.fromSetup(Setup.parseFen('$fen4 0 1'));
        } catch (_) {}
      }

      final bd = ByteData.sublistView(moveBuf);
      final moves = <OpeningMoveStat>[];

      for (var i = 0; i < moveCount; i++) {
        final off = i * _moveStride;
        final packedUci = bd.getUint16(off, Endian.little);
        final avgElo = bd.getUint16(off + 2, Endian.little);
        final allW = bd.getUint32(off + 4, Endian.little);
        final allD = bd.getUint32(off + 8, Endian.little);
        final allB = bd.getUint32(off + 12, Endian.little);
        final u14W = bd.getUint16(off + 16, Endian.little);
        final u14D = bd.getUint16(off + 18, Endian.little);
        final u14B = bd.getUint16(off + 20, Endian.little);
        final midW = bd.getUint16(off + 22, Endian.little);
        final midD = bd.getUint16(off + 24, Endian.little);
        final midB = bd.getUint16(off + 26, Endian.little);
        final hiW = bd.getUint16(off + 28, Endian.little);
        final hiD = bd.getUint16(off + 30, Endian.little);
        final hiB = bd.getUint16(off + 32, Endian.little);

        final uci = unpackUci(packedUci);
        var san = uci;
        if (parsedPos != null) {
          final mv = Move.parse(uci);
          if (mv != null) {
            final norm =
                mv is NormalMove ? parsedPos.normalizeMove(mv) : mv;
            if (parsedPos.isLegal(norm)) {
              final (_, computedSan) = parsedPos.makeSan(norm);
              san = computedSan;
            }
          }
        }

        moves.add(
          OpeningMoveStat(
            uci: uci,
            san: san,
            whiteWins: allW,
            draws: allD,
            blackWins: allB,
            avgElo: avgElo,
            whiteWinsU14: u14W,
            drawsU14: u14D,
            blackWinsU14: u14B,
            whiteWinsMid: midW,
            drawsMid: midD,
            blackWinsMid: midB,
            whiteWinsHi: hiW,
            drawsHi: hiD,
            blackWinsHi: hiB,
          ),
        );
      }

      if (moves.isEmpty) return null;
      return OpeningPositionStats(
        positionKey: positionKey.isNotEmpty ? positionKey : fen4,
        moves: moves,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> close() async {
    try {
      await _raf?.close();
    } catch (_) {}
    _raf = null;
    _numPositions = 0;
    _openFuture = null;
  }
}
