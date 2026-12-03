import '../../data/puzzles_data.dart';

class LocalChessDb {
  LocalChessDb._();

  static final LocalChessDb instance = LocalChessDb._();

  Future<Object?> open() async => null;

  Future<List<ChessPuzzle>> queryPuzzles({
    String? theme,
    int minElo = 400,
    int maxElo = 3000,
    int limit = 25,
    int offset = 0,
  }) async => const [];

  Future<Map<String, dynamic>?> lookupOpeningByFen(String fen) async => null;

  Future<Map<String, dynamic>?> lookupOpeningBookByFen(String fen) async =>
      null;

  Future<ChessPuzzle?> dailyOfflinePuzzleForDate(DateTime dateUtc) async =>
      null;

  Future<int> totalPuzzlesCount() async => 0;

  Future<List<Map<String, dynamic>>> searchOpenings(
    String query, {
    int limit = 40,
  }) async => const [];
}
