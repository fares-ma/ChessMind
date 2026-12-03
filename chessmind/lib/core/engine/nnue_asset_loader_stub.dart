/// Web/stub no-op NNUE asset loader (Web uses LocalDartEngineService).
class NnueAssetLoader {
  const NnueAssetLoader._();

  static Future<String?> ensureBigNnuePath({required String fileName}) async =>
      null;
}
