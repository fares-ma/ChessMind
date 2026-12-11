import 'dart:convert';
import '../../../core/platform/platform_compat.dart';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

import '../../../core/native/chessmind_rust_bridge.dart';
import 'boss_engine_dart.dart';
import 'boss_models.dart';

/// Unified Boss Engine facade:
/// - Native (Android / iOS / Windows): uses `chessmind_rs` FFI when `cm_boss_*`
///   symbols are present AND match the current ABI (`seed` field present in
///   `BossState` JSON), running AI search inside `Isolate.run` for 60fps UI.
/// - Web Wasm or pre-rebuild `.so` binaries: transparently falls back to 1:1
///   rule-equivalent `BossEngineDart`.
class BossEngineClient {
  const BossEngineClient._();

  static bool? _nativeAbiOk;

  /// Pure check used at startup (and in tests) to reject stale pre-rebuild
  /// native libraries that lack the `seed` field and Gambit/Wall parity fixes.
  @visibleForTesting
  static bool supportsCurrentBossAbi(Map<String, dynamic>? initRaw) {
    if (initRaw == null || initRaw.containsKey('error')) return false;
    final stateMap = initRaw['state'];
    return stateMap is Map<String, dynamic> && stateMap.containsKey('seed');
  }

  @visibleForTesting
  static void resetNativeProbeForTest() => _nativeAbiOk = null;

  static bool get isUsingNativeRust {
    if (kIsWeb || !ChessMindRustBridge.instance.isBossAvailable) return false;
    return _nativeAbiOk ??= supportsCurrentBossAbi(
      ChessMindRustBridge.instance.bossInitStage('hex_king', 'easy'),
    );
  }

  static BossStepResult initStage(
    BossStageId stage,
    BossDifficulty difficulty,
  ) {
    if (isUsingNativeRust) {
      final res = ChessMindRustBridge.instance
          .bossInitStage(stage.wire, difficulty.wire);
      final parsed = _parseStepResult(res);
      if (parsed != null) return parsed;
    }
    return BossEngineDart.initStage(stage, difficulty);
  }

  static List<BossLegalAction> legalActions(BossState state) {
    if (isUsingNativeRust) {
      final res = ChessMindRustBridge.instance
          .bossLegalActions(jsonEncode(state.toJson()));
      if (res != null && !res.containsKey('error')) {
        final raw = res['legal_actions'] as List<dynamic>? ?? const [];
        return raw
            .whereType<Map<String, dynamic>>()
            .map(BossLegalAction.fromJson)
            .toList(growable: false);
      }
    }
    return BossEngineDart.legalActionsDetailed(state);
  }

  static BossStepResult? applyAction(BossState state, BossAction action) {
    if (isUsingNativeRust) {
      final res = ChessMindRustBridge.instance.bossApplyAction(
        jsonEncode(state.toJson()),
        jsonEncode(action.toJson()),
      );
      final parsed = _parseStepResult(res, chosenAction: action);
      if (parsed != null) return parsed;
    }
    return BossEngineDart.applyAction(state, action);
  }

  static Future<BossStepResult?> pickBestMoveAsync(
    BossState state,
    BossDifficulty difficulty, {
    int budgetMs = 180,
  }) async {
    final stateJson = state.toJson();
    if (kIsWeb) {
      return BossEngineDart.pickBestMove(
        state,
        difficulty,
        budgetMs: budgetMs,
      );
    }

    if (isUsingNativeRust) {
      final encoded = jsonEncode(stateJson);
      final diffWire = difficulty.wire;
      final raw = await runCompute(
        () => ChessMindRustBridge.instance
            .bossBestMove(encoded, diffWire, budgetMs: budgetMs),
      );
      final parsed = _parseStepResult(raw);
      if (parsed != null) return parsed;
    }

    return runCompute(
      () => BossEngineDart.pickBestMove(
        BossState.fromJson(stateJson),
        difficulty,
        budgetMs: budgetMs,
      ),
    );
  }

  static BossStepResult? _parseStepResult(
    Map<String, dynamic>? raw, {
    BossAction? chosenAction,
  }) {
    if (raw == null || raw.containsKey('error')) return null;
    final stateMap = raw['state'];
    if (stateMap is! Map<String, dynamic>) return null;
    final state = BossState.fromJson(stateMap);
    final legalRaw = raw['legal_actions'] as List<dynamic>? ?? const [];
    final legal = legalRaw
        .whereType<Map<String, dynamic>>()
        .map(BossLegalAction.fromJson)
        .toList(growable: false);
    final eventsRaw = raw['events'] as List<dynamic>? ?? const [];
    final events = eventsRaw
        .whereType<Map<String, dynamic>>()
        .map(BossVisualEvent.fromJson)
        .toList(growable: false);
    final actMap = raw['action'];
    final action = chosenAction ??
        (actMap is Map<String, dynamic> ? BossAction.fromJson(actMap) : null);
    return BossStepResult(
      state: state,
      legalActions: legal,
      events: events,
      chosenAction: action,
      evalCp: (raw['eval_cp'] as num?)?.toInt() ?? 0,
      depth: (raw['depth'] as num?)?.toInt() ?? 0,
      elapsedMs: (raw['elapsed_ms'] as num?)?.toInt() ?? 0,
    );
  }
}
