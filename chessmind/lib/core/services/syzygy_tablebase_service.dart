import 'dart:collection';
import 'dart:convert';

import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../network/chessmind_api_client.dart';
import '../storage/app_storage.dart';

/// 7-piece Syzygy endgame tablebase client:
/// 1) Rejects > 7-piece positions cleanly.
/// 2) Queries public `https://tablebase.lichess.ovh/standard?fen=...` directly (or optional server if enabled).
class SyzygyTablebaseService {
  SyzygyTablebaseService(
    this._apiClient, {
    bool Function()? isCloudServerEnabled,
  }) : _isCloudServerEnabled = isCloudServerEnabled ?? (() => false);

  final ChessMindApiClient _apiClient;
  final bool Function() _isCloudServerEnabled;
  final LinkedHashMap<String, ApiSyzygyProbeResponse> _cache =
      LinkedHashMap<String, ApiSyzygyProbeResponse>();

  static int pieceCount(String fen) {
    try {
      final setup = Setup.parseFen(fen);
      return setup.board.pieces.length;
    } catch (_) {
      return 32;
    }
  }

  Future<ApiSyzygyProbeResponse?> probe(String fen) async {
    final cleanFen = fen.trim();
    if (cleanFen.isEmpty || pieceCount(cleanFen) > 7) {
      return null;
    }
    final cached = _cache.remove(cleanFen);
    if (cached != null) {
      _cache[cleanFen] = cached;
      return cached;
    }

    if (_isCloudServerEnabled() &&
        _apiClient.isConfigured &&
        !_apiClient.isInOfflineCooldown) {
      final apiRes = await _apiClient.probeSyzygy(cleanFen);
      if (apiRes.success && apiRes.data != null) {
        _putCache(cleanFen, apiRes.data!);
        return apiRes.data!;
      }
    }

    final lichessRes = await _probeLichessTablebase(cleanFen);
    if (lichessRes != null) {
      _putCache(cleanFen, lichessRes);
    }
    return lichessRes;
  }

  void _putCache(String fen, ApiSyzygyProbeResponse val) {
    _cache[fen] = val;
    if (_cache.length > 128) {
      _cache.remove(_cache.keys.first);
    }
  }

  Future<ApiSyzygyProbeResponse?> _probeLichessTablebase(String fen) async {
    try {
      final uri = Uri.parse(
        'https://tablebase.lichess.ovh/standard?fen=${Uri.encodeQueryComponent(fen)}',
      );
      final resp = await http
          .get(
            uri,
            headers: {
              if (!kIsWeb) 'User-Agent': 'ChessMind-Flutter/8.9',
            },
          )
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return null;

      final moves = <ApiSyzygyMove>[];
      final rawMoves = decoded['moves'];
      if (rawMoves is List) {
        for (final m in rawMoves) {
          if (m is Map<String, dynamic>) {
            moves.add(
              ApiSyzygyMove(
                uci: m['uci'] as String? ?? '',
                san: m['san'] as String? ?? '',
                category: m['category'] as String? ?? 'unknown',
                dtz: (m['dtz'] as num?)?.toInt(),
                dtm: (m['dtm'] as num?)?.toInt(),
              ),
            );
          }
        }
      }
      return ApiSyzygyProbeResponse(
        fen: fen,
        category: decoded['category'] as String? ?? 'unknown',
        dtz: (decoded['dtz'] as num?)?.toInt(),
        dtm: (decoded['dtm'] as num?)?.toInt(),
        bestMoveUci: moves.isNotEmpty ? moves.first.uci : null,
        moves: moves,
        cached: false,
      );
    } catch (_) {
      return null;
    }
  }
}

final syzygyTablebaseProvider = Provider<SyzygyTablebaseService>((ref) {
  return SyzygyTablebaseService(
    ref.watch(chessMindApiClientProvider),
    isCloudServerEnabled: () => ref.read(settingsProvider).useCloudServer,
  );
});
