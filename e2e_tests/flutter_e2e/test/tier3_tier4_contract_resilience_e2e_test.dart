import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'T3-SYNC-01 Flutter sync payload adheres to 27-key settings contract and zero secrets',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final storage = container.read(userStatsProvider.notifier);
      final payload = storage.buildSyncStatePayload();
      final settings = Map<String, dynamic>.from(payload['settings'] as Map);

      expect(settings.length, 27);
      expect(settings.containsKey('ai_api_key'), isFalse);
      expect(settings.containsKey('lichess_api_token'), isFalse);
      expect(settings.containsKey('has_ai_key'), isFalse);
      expect(settings.containsKey('show_eval_bar'), isTrue);
      expect(settings.containsKey('blindfold_training'), isTrue);
      expect(settings.containsKey('adaptive_puzzles'), isTrue);
      expect(settings.containsKey('active_online_platform'), isTrue);
    },
    tags: ['tier3', 'predeploy', 'live', 'selftest'],
  );

  test(
    'T4-RESIL-01 LocalDartEngineService evaluates start position cleanly offline',
    () async {
      final engine = LocalDartEngineService();
      final result = await engine.evaluate(
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
        depth: 2,
      );
      expect(result.bestMoveUci, isNotNull);
      expect(result.bestMoveUci!.length, greaterThanOrEqualTo(4));
    },
    tags: ['tier4', 'predeploy', 'live', 'selftest'],
  );
}
