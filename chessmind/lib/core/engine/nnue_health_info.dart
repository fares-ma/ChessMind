/// Runtime inspection result for the bundled Stockfish Big NNUE file.
class NnueHealthInfo {
  const NnueHealthInfo({
    required this.bundled,
    required this.extracted,
    required this.sizeBytes,
    this.path,
  });

  final bool bundled;
  final bool extracted;
  final int sizeBytes;
  final String? path;

  double get sizeMb => sizeBytes / (1024 * 1024);
}
