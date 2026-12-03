import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Extracts the bundled official Stockfish 19 Big NNUE network from Flutter
/// assets into `ApplicationSupportDirectory/engine/<fileName>` once on first
/// launch, then returns the local filesystem path for `StockfishFlavor.latestNoNNUE`.
class NnueAssetLoader {
  const NnueAssetLoader._();

  static const int _minValidNnueBytes = 10 * 1024 * 1024; // >= 10 MiB sanity check
  static Future<String?>? _pendingFuture;

  /// Ensures `assets/engine/<fileName>` is extracted on disk and returns its
  /// absolute path, or `null` if the asset is unavailable or extraction fails.
  static Future<String?> ensureBigNnuePath({required String fileName}) {
    return _pendingFuture ??= _extractOnce(fileName);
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

      final data = await rootBundle.load('assets/engine/$fileName');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      if (bytes.length < _minValidNnueBytes) {
        return null;
      }

      final tmpFile = File('${targetFile.path}.tmp');
      await tmpFile.writeAsBytes(bytes, flush: true);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tmpFile.rename(targetFile.path);
      return targetFile.path;
    } catch (e) {
      debugPrint('NnueAssetLoader: failed to extract $fileName: $e');
      return null;
    }
  }
}
