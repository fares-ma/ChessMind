import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';

// ---- Native C ABI typedefs matching native/chessmind_rs/src/lib.rs ----
typedef _AbiVersionNative = Int32 Function();
typedef _AbiVersionDart = int Function();

typedef _FreeStringNative = Void Function(Pointer<Utf8>);
typedef _FreeStringDart = void Function(Pointer<Utf8>);

typedef _CacheOpenNative = Int32 Function(Pointer<Utf8>);
typedef _CacheOpenDart = int Function(Pointer<Utf8>);

typedef _CacheGetNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _CacheGetDart = Pointer<Utf8> Function(Pointer<Utf8>);

typedef _CachePutNative = Int32 Function(
  Pointer<Utf8>,
  Int32,
  Int32,
  Int32,
  Int32,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Int32,
);
typedef _CachePutDart = int Function(
  Pointer<Utf8>,
  int,
  int,
  int,
  int,
  Pointer<Utf8>,
  Pointer<Utf8>,
  int,
);

typedef _CacheFlushNative = Int32 Function();
typedef _CacheFlushDart = int Function();

typedef _CacheStatsNative = Pointer<Utf8> Function();
typedef _CacheStatsDart = Pointer<Utf8> Function();

typedef _AnalyzeMoveNative = Pointer<Utf8> Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Int32,
  Int32,
  Int32,
  Int32,
  Int32,
  Int32,
  Int32,
  Int32,
  Int32,
);
typedef _AnalyzeMoveDart = Pointer<Utf8> Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  int,
  int,
  int,
  int,
  int,
  int,
  int,
  int,
  int,
);

typedef _AnalyzeGamesTsvNative = Pointer<Utf8> Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
);
typedef _AnalyzeGamesTsvDart = Pointer<Utf8> Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
);

typedef _BossInitStageNative = Pointer<Utf8> Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
);
typedef _BossInitStageDart = Pointer<Utf8> Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
);

typedef _BossLegalActionsNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _BossLegalActionsDart = Pointer<Utf8> Function(Pointer<Utf8>);

typedef _BossApplyActionNative = Pointer<Utf8> Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
);
typedef _BossApplyActionDart = Pointer<Utf8> Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
);

typedef _BossBestMoveNative = Pointer<Utf8> Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
  Int32,
);
typedef _BossBestMoveDart = Pointer<Utf8> Function(
  Pointer<Utf8>,
  Pointer<Utf8>,
  int,
);

/// Minimal zero-dependency UTF-8 pointer helper using `dart:ffi` calloc via NativeCallable-free malloc.
final class Utf8 extends Opaque {}

typedef _MallocNative = Pointer<Uint8> Function(Size);
typedef _MallocDart = Pointer<Uint8> Function(int);
typedef _FreeNative = Void Function(Pointer<Uint8>);
typedef _FreeDart = void Function(Pointer<Uint8>);

class _CAlloc {
  static _MallocDart? _malloc;
  static _FreeDart? _free;

  static void _ensure() {
    if (_malloc != null) return;
    final lib = Platform.isWindows
        ? DynamicLibrary.open('ucrtbase.dll')
        : DynamicLibrary.process();
    _malloc = lib.lookupFunction<_MallocNative, _MallocDart>('malloc');
    _free = lib.lookupFunction<_FreeNative, _FreeDart>('free');
  }

  static Pointer<Utf8> toUtf8(String value) {
    _ensure();
    final units = utf8.encode(value);
    final ptr = _malloc!(units.length + 1);
    if (ptr == nullptr) {
      throw StateError('Out of native heap allocating ${units.length + 1} bytes');
    }
    final list = ptr.asTypedList(units.length + 1);
    list.setAll(0, units);
    list[units.length] = 0;
    return ptr.cast<Utf8>();
  }

  static void freePtr(Pointer<Utf8> ptr) {
    if (ptr == nullptr) return;
    _ensure();
    _free!(ptr.cast<Uint8>());
  }

  static String fromUtf8(Pointer<Utf8> ptr) {
    if (ptr == nullptr) return '';
    final bytes = ptr.cast<Uint8>();
    var len = 0;
    while (bytes[len] != 0) {
      len++;
    }
    return utf8.decode(bytes.asTypedList(len), allowMalformed: true);
  }
}

class RustCachedEval {
  const RustCachedEval({
    this.evalCp,
    this.mateIn,
    required this.depth,
    required this.bestMove,
    required this.pv,
  });

  final int? evalCp;
  final int? mateIn;
  final int depth;
  final String bestMove;
  final List<String> pv;
}

class RustMoveAnalysis {
  const RustMoveAnalysis({
    required this.classification,
    required this.badge,
    required this.accuracy,
    required this.cpl,
    required this.winProbDelta,
    required this.primaryMotif,
    required this.voiceClipKey,
    required this.motifs,
    required this.highlightSquares,
    required this.headlineAr,
    required this.headlineEn,
    required this.reasonAr,
    required this.reasonEn,
  });

  final String classification;
  final String badge;
  final double accuracy;
  final int cpl;
  final double winProbDelta;
  final String primaryMotif;
  final String voiceClipKey;
  final List<String> motifs;
  final List<String> highlightSquares;
  final String headlineAr;
  final String headlineEn;
  final String reasonAr;
  final String reasonEn;

  String headline(bool isAr) => isAr ? headlineAr : headlineEn;
  String reason(bool isAr) => isAr ? reasonAr : reasonEn;
}

/// Direct `dart:ffi` bridge to `libchessmind_rs.so` / `chessmind_rs.dll` (and iOS staticlib).
/// Zero-GC native position cache, 64-bit bitboard tactical coach, and batch PGN analytics.
class ChessMindRustBridge {
  ChessMindRustBridge._();

  static final ChessMindRustBridge instance = ChessMindRustBridge._();

  bool _attempted = false;
  bool _available = false;
  bool _bossAvailable = false;

  _AbiVersionDart? _abiVersion;
  _FreeStringDart? _freeString;
  _CacheOpenDart? _cacheOpen;
  _CacheGetDart? _cacheGet;
  _CachePutDart? _cachePut;
  _CacheFlushDart? _cacheFlush;
  _CacheStatsDart? _cacheStats;
  _AnalyzeMoveDart? _analyzeMove;
  _AnalyzeGamesTsvDart? _analyzeGamesTsv;
  _BossInitStageDart? _bossInitStage;
  _BossLegalActionsDart? _bossLegalActions;
  _BossApplyActionDart? _bossApplyAction;
  _BossBestMoveDart? _bossBestMove;

  bool get isAvailable {
    _ensureLoaded();
    return _available;
  }

  bool get isBossAvailable {
    _ensureLoaded();
    return _available && _bossAvailable;
  }

  void _ensureLoaded() {
    if (_attempted) return;
    _attempted = true;
    if (kIsWeb) return;
    try {
      final DynamicLibrary lib;
      if (Platform.isAndroid) {
        lib = DynamicLibrary.open('libchessmind_rs.so');
      } else if (Platform.isLinux) {
        lib = _openLinuxLibrary();
      } else if (Platform.isIOS || Platform.isMacOS) {
        lib = DynamicLibrary.process();
      } else if (Platform.isWindows) {
        lib = _openWindowsLibrary();
      } else {
        return;
      }

      _abiVersion = lib.lookupFunction<_AbiVersionNative, _AbiVersionDart>('cm_abi_version');
      _freeString = lib.lookupFunction<_FreeStringNative, _FreeStringDart>('cm_free_string');
      _cacheOpen = lib.lookupFunction<_CacheOpenNative, _CacheOpenDart>('cm_cache_open');
      _cacheGet = lib.lookupFunction<_CacheGetNative, _CacheGetDart>('cm_cache_get');
      _cachePut = lib.lookupFunction<_CachePutNative, _CachePutDart>('cm_cache_put');
      _cacheFlush = lib.lookupFunction<_CacheFlushNative, _CacheFlushDart>('cm_cache_flush');
      _cacheStats = lib.lookupFunction<_CacheStatsNative, _CacheStatsDart>('cm_cache_stats');
      _analyzeMove = lib.lookupFunction<_AnalyzeMoveNative, _AnalyzeMoveDart>('cm_analyze_move');
      _analyzeGamesTsv = lib.lookupFunction<_AnalyzeGamesTsvNative, _AnalyzeGamesTsvDart>(
        'cm_analyze_games_tsv',
      );
      _available = _abiVersion!() == 1;
      if (_available) {
        try {
          _bossInitStage = lib.lookupFunction<_BossInitStageNative, _BossInitStageDart>(
            'cm_boss_init_stage',
          );
          _bossLegalActions = lib.lookupFunction<_BossLegalActionsNative, _BossLegalActionsDart>(
            'cm_boss_legal_actions',
          );
          _bossApplyAction = lib.lookupFunction<_BossApplyActionNative, _BossApplyActionDart>(
            'cm_boss_apply_action',
          );
          _bossBestMove = lib.lookupFunction<_BossBestMoveNative, _BossBestMoveDart>(
            'cm_boss_best_move',
          );
          _bossAvailable = true;
        } catch (_) {
          _bossAvailable = false;
        }
      }
    } catch (_) {
      _available = false;
      _bossAvailable = false;
    }
  }

  static DynamicLibrary _openLinuxLibrary() {
    for (final candidate in const [
      'libchessmind_rs.so',
      'native/chessmind_rs/target/release/libchessmind_rs.so',
    ]) {
      try {
        return DynamicLibrary.open(candidate);
      } catch (_) {}
    }
    return DynamicLibrary.open('libchessmind_rs.so');
  }

  static DynamicLibrary _openWindowsLibrary() {
    for (final candidate in const [
      'chessmind_rs.dll',
      'native/chessmind_rs/target/release/chessmind_rs.dll',
    ]) {
      try {
        return DynamicLibrary.open(candidate);
      } catch (_) {}
    }
    return DynamicLibrary.open('chessmind_rs.dll');
  }

  int openPositionCache(String filePath) {
    if (!isAvailable) return -1;
    final p = _CAlloc.toUtf8(filePath);
    try {
      return _cacheOpen!(p);
    } finally {
      _CAlloc.freePtr(p);
    }
  }

  RustCachedEval? getCachedEval(String fen) {
    if (!isAvailable) return null;
    final p = _CAlloc.toUtf8(fen);
    try {
      final resPtr = _cacheGet!(p);
      if (resPtr == nullptr) return null;
      try {
        final raw = _CAlloc.fromUtf8(resPtr);
        final map = jsonDecode(raw) as Map<String, dynamic>;
        final pvStr = (map['pv'] as String? ?? '').trim();
        return RustCachedEval(
          evalCp: (map['eval_cp'] as num?)?.toInt(),
          mateIn: (map['mate_in'] as num?)?.toInt(),
          depth: (map['depth'] as num?)?.toInt() ?? 0,
          bestMove: map['best_move'] as String? ?? '',
          pv: pvStr.isEmpty ? const [] : pvStr.split(' '),
        );
      } finally {
        _freeString!(resPtr);
      }
    } catch (_) {
      return null;
    } finally {
      _CAlloc.freePtr(p);
    }
  }

  void putCachedEval(
    String fen, {
    int? evalCp,
    int? mateIn,
    required String bestMove,
    required List<String> pv,
    required int depth,
  }) {
    if (!isAvailable) return;
    Pointer<Utf8> pFen = nullptr;
    Pointer<Utf8> pBm = nullptr;
    Pointer<Utf8> pPv = nullptr;
    try {
      pFen = _CAlloc.toUtf8(fen);
      pBm = _CAlloc.toUtf8(bestMove);
      pPv = _CAlloc.toUtf8(pv.join(' '));
      _cachePut!(
        pFen,
        evalCp ?? 0,
        evalCp != null ? 1 : 0,
        mateIn ?? 0,
        mateIn != null ? 1 : 0,
        pBm,
        pPv,
        depth,
      );
    } finally {
      _CAlloc.freePtr(pFen);
      _CAlloc.freePtr(pBm);
      _CAlloc.freePtr(pPv);
    }
  }

  int flushPositionCache() {
    if (!isAvailable) return 0;
    return _cacheFlush!();
  }

  Map<String, int> cacheStats() {
    if (!isAvailable) return const {'entries': 0, 'hits': 0, 'misses': 0};
    final ptr = _cacheStats!();
    if (ptr == nullptr) return const {'entries': 0, 'hits': 0, 'misses': 0};
    try {
      final raw = jsonDecode(_CAlloc.fromUtf8(ptr)) as Map<String, dynamic>;
      return {
        'entries': (raw['entries'] as num?)?.toInt() ?? 0,
        'hits': (raw['hits'] as num?)?.toInt() ?? 0,
        'misses': (raw['misses'] as num?)?.toInt() ?? 0,
      };
    } catch (_) {
      return const {'entries': 0, 'hits': 0, 'misses': 0};
    } finally {
      _freeString!(ptr);
    }
  }

  RustMoveAnalysis? analyzeMove({
    required String fenBefore,
    required String moveUci,
    String bestMoveUci = '',
    int? evalBeforeCp,
    int? mateBefore,
    int? evalAfterCp,
    int? mateAfter,
    bool isBook = false,
  }) {
    if (!isAvailable) return null;
    Pointer<Utf8> pFen = nullptr;
    Pointer<Utf8> pMv = nullptr;
    Pointer<Utf8> pBm = nullptr;
    try {
      pFen = _CAlloc.toUtf8(fenBefore);
      pMv = _CAlloc.toUtf8(moveUci);
      pBm = _CAlloc.toUtf8(bestMoveUci);
      final ptr = _analyzeMove!(
        pFen,
        pMv,
        pBm,
        evalBeforeCp ?? 0,
        evalBeforeCp != null ? 1 : 0,
        mateBefore ?? 0,
        mateBefore != null ? 1 : 0,
        evalAfterCp ?? 0,
        evalAfterCp != null ? 1 : 0,
        mateAfter ?? 0,
        mateAfter != null ? 1 : 0,
        isBook ? 1 : 0,
      );
      if (ptr == nullptr) return null;
      try {
        final raw = jsonDecode(_CAlloc.fromUtf8(ptr)) as Map<String, dynamic>;
        if (raw.containsKey('error')) return null;
        return RustMoveAnalysis(
          classification: raw['classification'] as String? ?? 'good',
          badge: raw['badge'] as String? ?? '✓',
          accuracy: (raw['accuracy'] as num?)?.toDouble() ?? 80.0,
          cpl: (raw['cpl'] as num?)?.toInt() ?? 0,
          winProbDelta: (raw['win_prob_delta'] as num?)?.toDouble() ?? 0.0,
          primaryMotif: raw['primary_motif'] as String? ?? 'good',
          voiceClipKey: raw['voice_clip_key'] as String? ?? 'good',
          motifs: (raw['motifs'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(growable: false),
          highlightSquares: (raw['highlight_squares'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(growable: false),
          headlineAr: raw['headline_ar'] as String? ?? '',
          headlineEn: raw['headline_en'] as String? ?? '',
          reasonAr: raw['reason_ar'] as String? ?? '',
          reasonEn: raw['reason_en'] as String? ?? '',
        );
      } finally {
        _freeString!(ptr);
      }
    } catch (_) {
      return null;
    } finally {
      _CAlloc.freePtr(pFen);
      _CAlloc.freePtr(pMv);
      _CAlloc.freePtr(pBm);
    }
  }

  Map<String, dynamic>? analyzeGamesTsv(String tsv, String username) {
    if (!isAvailable) return null;
    Pointer<Utf8> pTsv = nullptr;
    Pointer<Utf8> pUser = nullptr;
    try {
      pTsv = _CAlloc.toUtf8(tsv);
      pUser = _CAlloc.toUtf8(username);
      final ptr = _analyzeGamesTsv!(pTsv, pUser);
      if (ptr == nullptr) return null;
      try {
        return jsonDecode(_CAlloc.fromUtf8(ptr)) as Map<String, dynamic>;
      } finally {
        _freeString!(ptr);
      }
    } catch (_) {
      return null;
    } finally {
      _CAlloc.freePtr(pTsv);
      _CAlloc.freePtr(pUser);
    }
  }

  Map<String, dynamic>? bossInitStage(String stageId, String difficulty) {
    if (!isBossAvailable) return null;
    Pointer<Utf8> pStage = nullptr;
    Pointer<Utf8> pDiff = nullptr;
    try {
      pStage = _CAlloc.toUtf8(stageId);
      pDiff = _CAlloc.toUtf8(difficulty);
      final ptr = _bossInitStage!(pStage, pDiff);
      if (ptr == nullptr) return null;
      try {
        return jsonDecode(_CAlloc.fromUtf8(ptr)) as Map<String, dynamic>;
      } finally {
        _freeString!(ptr);
      }
    } catch (_) {
      return null;
    } finally {
      _CAlloc.freePtr(pStage);
      _CAlloc.freePtr(pDiff);
    }
  }

  Map<String, dynamic>? bossLegalActions(String stateJson) {
    if (!isBossAvailable) return null;
    Pointer<Utf8> pState = nullptr;
    try {
      pState = _CAlloc.toUtf8(stateJson);
      final ptr = _bossLegalActions!(pState);
      if (ptr == nullptr) return null;
      try {
        return jsonDecode(_CAlloc.fromUtf8(ptr)) as Map<String, dynamic>;
      } finally {
        _freeString!(ptr);
      }
    } catch (_) {
      return null;
    } finally {
      _CAlloc.freePtr(pState);
    }
  }

  Map<String, dynamic>? bossApplyAction(String stateJson, String actionJson) {
    if (!isBossAvailable) return null;
    Pointer<Utf8> pState = nullptr;
    Pointer<Utf8> pAct = nullptr;
    try {
      pState = _CAlloc.toUtf8(stateJson);
      pAct = _CAlloc.toUtf8(actionJson);
      final ptr = _bossApplyAction!(pState, pAct);
      if (ptr == nullptr) return null;
      try {
        return jsonDecode(_CAlloc.fromUtf8(ptr)) as Map<String, dynamic>;
      } finally {
        _freeString!(ptr);
      }
    } catch (_) {
      return null;
    } finally {
      _CAlloc.freePtr(pState);
      _CAlloc.freePtr(pAct);
    }
  }

  Map<String, dynamic>? bossBestMove(
    String stateJson,
    String difficulty, {
    int budgetMs = 180,
  }) {
    if (!isBossAvailable) return null;
    Pointer<Utf8> pState = nullptr;
    Pointer<Utf8> pDiff = nullptr;
    try {
      pState = _CAlloc.toUtf8(stateJson);
      pDiff = _CAlloc.toUtf8(difficulty);
      final ptr = _bossBestMove!(pState, pDiff, budgetMs);
      if (ptr == nullptr) return null;
      try {
        return jsonDecode(_CAlloc.fromUtf8(ptr)) as Map<String, dynamic>;
      } finally {
        _freeString!(ptr);
      }
    } catch (_) {
      return null;
    } finally {
      _CAlloc.freePtr(pState);
      _CAlloc.freePtr(pDiff);
    }
  }
}
