import 'opening_stats_loader.dart';

class BinaryOpeningBook {
  BinaryOpeningBook._();

  static final BinaryOpeningBook instance = BinaryOpeningBook._();

  int get positionCount => 0;

  static int fnv1a64(String input) => 0;

  static int compareUint64(int a, int b) => a.compareTo(b);

  Future<bool> open() async => false;

  Future<bool> openFilePath(String path) async => false;

  Future<OpeningPositionStats?> lookupByFen(
    String fen, {
    String positionKey = '',
  }) async => null;

  Future<void> close() async {}
}
