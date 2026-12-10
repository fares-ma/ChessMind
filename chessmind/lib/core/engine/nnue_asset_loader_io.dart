import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../config/app_edition.dart';
import 'nnue_health_info.dart';

/// Extracts the bundled official Stockfish 19 Big NNUE network from Flutter
/// assets into `ApplicationSupportDirectory/engine/<fileName>` once on first
/// launch, using a background isolate + chunked file writes so cold start
/// stays smooth.
class NnueAssetLoader {
  const NnueAssetLoader._();

  static const int _minValidNnueBytes = 10 * 1024 * 1024; // >= 10 MiB sanity check
  static const int _writeChunkBytes = 2 * 1024 * 1024; // 2 MiB chunks
  static Future<String?>? _pendingFuture;

  /// Ensures `assets/engine/<fileName>` (or an optional downloaded NNUE file
  /// in Lite edition) is on disk and returns its absolute path, or `null`.
  static Future<String?> ensureBigNnuePath({required String fileName}) {
    final existing = _pendingFuture;
    if (existing != null) return existing;
    final future = _extractOnce(fileName);
    _pendingFuture = future;
    future.then((res) {
      if (res == null && identical(_pendingFuture, future)) {
        _pendingFuture = null;
      }
    }, onError: (_) {
      if (identical(_pendingFuture, future)) {
        _pendingFuture = null;
      }
    });
    return future;
  }

  /// Reports whether Big NNUE is bundled or downloaded on disk.
  static Future<NnueHealthInfo> inspectHealth({required String fileName}) async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final targetFile = File(p.join(supportDir.path, 'engine', fileName));
      if (await targetFile.exists()) {
        final len = await targetFile.length();
        return NnueHealthInfo(
          bundled: AppEditionConfig.bundleBigNnue,
          extracted: len >= _minValidNnueBytes,
          sizeBytes: len,
          path: targetFile.path,
        );
      }
      return NnueHealthInfo(
        bundled: AppEditionConfig.bundleBigNnue,
        extracted: false,
        sizeBytes: 0,
        path: targetFile.path,
      );
    } catch (_) {
      return NnueHealthInfo(
        bundled: AppEditionConfig.bundleBigNnue,
        extracted: false,
        sizeBytes: 0,
      );
    }
  }

  /// Downloads Big NNUE on-demand from `chess.digitbox.tech` (primarily for Lite
  /// edition users who later want full offline NNUE strength).
  static Future<bool> downloadBigNnueFromServer({
    required String downloadUrl,
    required String fileName,
    String? expectedSha256,
    void Function(double progress)? onProgress,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    final ownsClient = client == null;
    File? tmpFile;
    try {
      final supportDir = await getApplicationSupportDirectory();
      final engineDir = Directory(p.join(supportDir.path, 'engine'));
      if (!await engineDir.exists()) {
        await engineDir.create(recursive: true);
      }
      final targetPath = p.join(engineDir.path, fileName);
      tmpFile = File('$targetPath.tmp');
      if (await tmpFile.exists()) {
        await tmpFile.delete();
      }

      final req = http.Request('GET', Uri.parse(downloadUrl));
      final resp = await httpClient.send(req).timeout(const Duration(seconds: 20));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return false;
      }

      final totalBytes = resp.contentLength ?? 0;
      var received = 0;
      final digestSink = _SingleDigestSink();
      final hashSink = sha256.startChunkedConversion(digestSink);
      final sink = tmpFile.openWrite();
      try {
        await for (final chunk in resp.stream) {
          sink.add(chunk);
          hashSink.add(chunk);
          received += chunk.length;
          if (totalBytes > 0) {
            onProgress?.call((received / totalBytes).clamp(0.0, 1.0));
          }
        }
        hashSink.close();
        await sink.flush();
      } finally {
        await sink.close();
      }

      final len = await tmpFile.length();
      if (len < _minValidNnueBytes) {
        await tmpFile.delete();
        return false;
      }

      final cleanExpected = expectedSha256?.trim().toLowerCase() ?? '';
      if (cleanExpected.isNotEmpty) {
        final actual = digestSink.value?.toString().toLowerCase() ?? '';
        if (actual != cleanExpected) {
          debugPrint(
            'NnueAssetLoader: SHA-256 mismatch for $fileName (expected $cleanExpected, got $actual)',
          );
          await tmpFile.delete();
          return false;
        }
      }

      final outFile = File(targetPath);
      if (await outFile.exists()) {
        await outFile.delete();
      }
      await tmpFile.rename(targetPath);
      _pendingFuture = Future.value(targetPath);
      onProgress?.call(1.0);
      return true;
    } catch (e) {
      if (tmpFile != null) {
        try {
          if (await tmpFile.exists()) await tmpFile.delete();
        } catch (_) {}
      }
      debugPrint('NnueAssetLoader: download failed for $fileName: $e');
      return false;
    } finally {
      if (ownsClient) {
        httpClient.close();
      }
    }
  }

  static Future<String?> _extractOnce(String fileName) async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final engineDir = Directory(p.join(supportDir.path, 'engine'));
      if (!await engineDir.exists()) {
        await engineDir.create(recursive: true);
      }

      final targetFile = File(p.join(engineDir.path, fileName));
      if (await targetFile.exists()) {
        final len = await targetFile.length();
        if (len >= _minValidNnueBytes) {
          return targetFile.path;
        }
        try {
          await targetFile.delete();
        } catch (_) {}
      }

      if (!AppEditionConfig.bundleBigNnue) return null;

      final data = await rootBundle.load('assets/engine/$fileName');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      if (bytes.length < _minValidNnueBytes) {
        return null;
      }

      final targetPath = targetFile.path;
      final outFile = File(targetPath);
      final tmpFile = File('$targetPath.tmp');
      final raf = await tmpFile.open(mode: FileMode.write);
      try {
        for (var offset = 0; offset < bytes.length; offset += _writeChunkBytes) {
          final end = (offset + _writeChunkBytes) < bytes.length
              ? offset + _writeChunkBytes
              : bytes.length;
          await raf.writeFrom(bytes, offset, end);
        }
        await raf.flush();
      } finally {
        await raf.close();
      }
      if (await outFile.exists()) {
        await outFile.delete();
      }
      await tmpFile.rename(targetPath);
      return targetPath;
    } catch (e) {
      debugPrint('NnueAssetLoader: failed to extract $fileName: $e');
      return null;
    }
  }
}

class _SingleDigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}
