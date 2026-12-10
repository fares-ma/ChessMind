import 'package:http/http.dart' as http;

import '../config/app_edition.dart';
import 'nnue_health_info.dart';

/// Web/stub no-op NNUE asset loader (Web uses LocalDartEngineService).
class NnueAssetLoader {
  const NnueAssetLoader._();

  static Future<String?> ensureBigNnuePath({required String fileName}) async =>
      null;

  static Future<bool> downloadBigNnueFromServer({
    required String downloadUrl,
    required String fileName,
    String? expectedSha256,
    void Function(double progress)? onProgress,
    http.Client? client,
  }) async =>
      false;

  static Future<NnueHealthInfo> inspectHealth({required String fileName}) async =>
      NnueHealthInfo(
        bundled: AppEditionConfig.bundleBigNnue,
        extracted: false,
        sizeBytes: 0,
      );
}
