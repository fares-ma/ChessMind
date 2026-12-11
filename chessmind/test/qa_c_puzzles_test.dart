import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/features/puzzles/puzzles_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Solution reveal is not reported as a solve and shows the rating loss', () async {
    SharedPreferences.setMockInitialValues({
      'settings_sound': false,
      'settings_haptics': false,
      'stats_puzzle_elo': 1500,
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    final ctrl = container.read(puzzlesControllerProvider.notifier);
    expect(container.read(puzzlesControllerProvider).ratingDelta, isNull);
    final before = container.read(userStatsProvider).puzzleElo;

    await ctrl.showSolution();
    final st = container.read(puzzlesControllerProvider);
    expect(st.status, PuzzleStatus.solved);
    expect(st.solutionRevealed, isTrue);
    final after = container.read(userStatsProvider).puzzleElo;
    expect(after, lessThan(before));
    expect(st.ratingDelta, after - before);

    // A fresh puzzle starts without the previous delta / reveal flag.
    ctrl.nextPuzzle();
    final next = container.read(puzzlesControllerProvider);
    expect(next.ratingDelta, isNull);
    expect(next.solutionRevealed, isFalse);
  });
}
