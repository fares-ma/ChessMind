import 'dart:async';
import 'dart:convert';

import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/chess_sound_service.dart';
import '../../core/engine/chess_engine_service.dart';
import '../../core/network/chessmind_api_client.dart';
import '../../core/network/chessmind_ws.dart';
import '../../core/storage/app_storage.dart';
import '../play/play_controller.dart';

enum MultiplayerPhase { lobby, queueing, waitingRoom, playing, finished }

class MultiplayerState {
  const MultiplayerState({
    this.phase = MultiplayerPhase.lobby,
    this.isBusy = false,
    this.errorMessage,
    this.connected = false,
    this.reconnecting = false,
    this.opponentConnected = true,
    this.lobbyConnected = false,
    this.onlinePlayers = const [],
    this.incomingChallenges = const [],
    this.outgoingChallenge,
    this.game,
    required this.position,
    this.orientation = Side.white,
    this.lastMove,
    this.displayWhiteMs = 300000,
    this.displayBlackMs = 300000,
    this.selectedTimeMs = 300000,
    this.selectedIncrementMs = 0,
    this.preferredSide = 'random',
    this.variant = 'standard',
    this.selectedChess960Pos,
    this.history,
  });

  final MultiplayerPhase phase;
  final bool isBusy;
  final String? errorMessage;
  final bool connected;
  final bool reconnecting;
  final bool opponentConnected;
  final bool lobbyConnected;
  final List<ApiOnlinePlayer> onlinePlayers;
  final List<ApiMpChallenge> incomingChallenges;
  final ApiMpChallenge? outgoingChallenge;
  final ApiMpGameState? game;
  final Position position;
  final Side orientation;
  final Move? lastMove;
  final int displayWhiteMs;
  final int displayBlackMs;
  final int selectedTimeMs;
  final int selectedIncrementMs;
  final String preferredSide;
  final String variant;
  final int? selectedChess960Pos;
  final ApiMpHistoryResponse? history;

  Side? get mySide {
    final s = game?.mySide;
    if (s == 'white') return Side.white;
    if (s == 'black') return Side.black;
    return null;
  }

  bool get isChess960 => (game?.variant ?? variant) == 'chess960';

  bool get isMyTurn =>
      phase == MultiplayerPhase.playing &&
      mySide != null &&
      position.turn == mySide;

  MultiplayerState copyWith({
    MultiplayerPhase? phase,
    bool? isBusy,
    String? errorMessage,
    bool clearError = false,
    bool? connected,
    bool? reconnecting,
    bool? opponentConnected,
    bool? lobbyConnected,
    List<ApiOnlinePlayer>? onlinePlayers,
    List<ApiMpChallenge>? incomingChallenges,
    ApiMpChallenge? outgoingChallenge,
    bool clearOutgoingChallenge = false,
    ApiMpGameState? game,
    bool clearGame = false,
    Position? position,
    Side? orientation,
    Move? lastMove,
    bool clearLastMove = false,
    int? displayWhiteMs,
    int? displayBlackMs,
    int? selectedTimeMs,
    int? selectedIncrementMs,
    String? preferredSide,
    String? variant,
    int? selectedChess960Pos,
    bool clearChess960Pos = false,
    ApiMpHistoryResponse? history,
  }) => MultiplayerState(
    phase: phase ?? this.phase,
    isBusy: isBusy ?? this.isBusy,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    connected: connected ?? this.connected,
    reconnecting: reconnecting ?? this.reconnecting,
    opponentConnected: opponentConnected ?? this.opponentConnected,
    lobbyConnected: lobbyConnected ?? this.lobbyConnected,
    onlinePlayers: onlinePlayers ?? this.onlinePlayers,
    incomingChallenges: incomingChallenges ?? this.incomingChallenges,
    outgoingChallenge: clearOutgoingChallenge
        ? null
        : (outgoingChallenge ?? this.outgoingChallenge),
    game: clearGame ? null : (game ?? this.game),
    position: position ?? this.position,
    orientation: orientation ?? this.orientation,
    lastMove: clearLastMove ? null : (lastMove ?? this.lastMove),
    displayWhiteMs: displayWhiteMs ?? this.displayWhiteMs,
    displayBlackMs: displayBlackMs ?? this.displayBlackMs,
    selectedTimeMs: selectedTimeMs ?? this.selectedTimeMs,
    selectedIncrementMs: selectedIncrementMs ?? this.selectedIncrementMs,
    preferredSide: preferredSide ?? this.preferredSide,
    variant: variant ?? this.variant,
    selectedChess960Pos: clearChess960Pos
        ? null
        : (selectedChess960Pos ?? this.selectedChess960Pos),
    history: history ?? this.history,
  );
}

class MultiplayerController extends Notifier<MultiplayerState> {
  ChessMindWebSocket? _ws;
  StreamSubscription<String>? _wsSub;
  StreamSubscription<void>? _wsDoneSub;
  ChessMindWebSocket? _lobbyWs;
  StreamSubscription<String>? _lobbySub;
  StreamSubscription<void>? _lobbyDoneSub;
  Timer? _clockTimer;
  String? _lowTimeWarnedGameId;
  Timer? _queuePollTimer;
  Timer? _reconnectTimer;
  Timer? _restPollTimer;
  bool _restPollInFlight = false;
  final Stopwatch _clockSyncStopwatch = Stopwatch();
  String? _savedGameId;
  String? _followingRematchId;
  bool _resumeInFlight = false;
  bool _manualWsClose = false;
  int _reconnectAttempt = 0;
  bool _timeoutClaimed = false;
  bool _inQueue = false;
  bool _disposed = false;
  late final ChessMindApiClient _api;

  @override
  MultiplayerState build() {
    _disposed = false;
    _inQueue = false;
    _api = ref.read(chessMindApiClientProvider);
    ref.onDispose(() {
      _disposed = true;
      _reconnectTimer?.cancel();
      _restPollTimer?.cancel();
      _clockTimer?.cancel();
      _queuePollTimer?.cancel();
      if (_inQueue) {
        _inQueue = false;
        _api.leaveMpQueue().ignore();
      }
      _closeSocket(manual: true);
      _closeLobbySocket();
    });
    return MultiplayerState(position: Chess.initial);
  }

  void setTimeControl(int timeMs, int incrementMs) {
    state = state.copyWith(
      selectedTimeMs: timeMs,
      selectedIncrementMs: incrementMs,
      clearError: true,
    );
  }

  void setPreferredSide(String side) {
    state = state.copyWith(preferredSide: side, clearError: true);
  }

  void setVariant(String variant, {int? chess960Pos}) {
    final norm = variant == 'chess960' ? 'chess960' : 'standard';
    state = state.copyWith(
      variant: norm,
      selectedChess960Pos: norm == 'chess960' ? chess960Pos : null,
      clearChess960Pos: norm != 'chess960' || chess960Pos == null,
      clearError: true,
    );
  }

  void flipBoard() {
    state = state.copyWith(
      orientation: state.orientation == Side.white ? Side.black : Side.white,
    );
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  Future<void> loadHistory() async {
    final api = ref.read(chessMindApiClientProvider);
    if (!api.isConfigured) return;
    final res = await api.getMpHistory(limit: 15);
    if (!_disposed && res.success && res.data != null) {
      state = state.copyWith(history: res.data);
    }
  }

  /// Re-attaches to a live game (or open waiting room) the server still has
  /// for this account — e.g. after a page refresh or app restart — so the
  /// player lands back on the board instead of in the lobby.
  Future<bool> resumeActiveGame() async {
    if (_disposed || _resumeInFlight) return false;
    if (state.phase != MultiplayerPhase.lobby) return false;
    final api = ref.read(chessMindApiClientProvider);
    if (!api.isConfigured) return false;
    _resumeInFlight = true;
    try {
      if (!api.hasApiKey) {
        final ok = await api.ensureSession();
        if (!ok || _disposed) return false;
      }
      final res = await api.getMpActiveGame();
      if (_disposed || state.phase != MultiplayerPhase.lobby) return false;
      final g = res.data;
      if (!res.success || g == null) return false;
      if (g.status != 'playing' && g.status != 'waiting') return false;
      state = state.copyWith(opponentConnected: true, reconnecting: false);
      _applyServerGame(g, setOrientationFromSide: true);
      await _connectSocket(g.gameId);
      return true;
    } finally {
      _resumeInFlight = false;
    }
  }

  Future<void> connectLobby() async {
    if (_disposed) return;
    final api = ref.read(chessMindApiClientProvider);
    if (!api.isConfigured) return;
    if (!api.hasApiKey) {
      final ok = await api.ensureSession();
      if (!ok || _disposed) return;
    }
    if (_lobbyWs != null && _lobbyWs!.isOpen) {
      _lobbyWs!.send(jsonEncode({'type': 'list_online'}));
      return;
    }
    await _closeLobbySocket();
    final settings = ref.read(settingsProvider);
    final uri = api.buildMpLobbyWebSocketUri(
      displayName: settings.displayName.isNotEmpty ? settings.displayName : null,
    );
    try {
      final ws = await connectChessMindWebSocket(
        uri,
        headers: api.hasApiKey
            ? {'Authorization': 'Bearer ${api.apiKey}'}
            : null,
      );
      if (_disposed) {
        await ws.close();
        return;
      }
      _lobbyWs = ws;
      _lobbySub = ws.messages.listen(_onLobbyMessage);
      _lobbyDoneSub = ws.onDone.listen((_) {
        if (!_disposed) {
          state = state.copyWith(lobbyConnected: false);
        }
      });
      state = state.copyWith(lobbyConnected: true);
    } catch (_) {
      await refreshOnlinePlayers();
    }
  }

  Future<void> refreshOnlinePlayers() async {
    final api = ref.read(chessMindApiClientProvider);
    if (!api.isConfigured || !api.hasApiKey) return;
    final res = await api.getMpOnlinePlayers();
    if (!_disposed && res.success && res.data != null) {
      state = state.copyWith(onlinePlayers: res.data);
    }
  }

  Future<void> _closeLobbySocket() async {
    await _lobbySub?.cancel();
    await _lobbyDoneSub?.cancel();
    _lobbySub = null;
    _lobbyDoneSub = null;
    final old = _lobbyWs;
    _lobbyWs = null;
    if (old != null) {
      try {
        await old.close();
      } catch (_) {}
    }
    if (!_disposed) {
      state = state.copyWith(lobbyConnected: false);
    }
  }

  void _onLobbyMessage(String raw) {
    if (_disposed) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final type = decoded['type'] as String? ?? '';
      if (type == 'online_list') {
        final list = (decoded['players'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ApiOnlinePlayer.fromJson)
            .toList(growable: false);
        state = state.copyWith(onlinePlayers: list);
      } else if (type == 'challenge_received' &&
          decoded['challenge'] is Map<String, dynamic>) {
        final ch = ApiMpChallenge.fromJson(
          decoded['challenge'] as Map<String, dynamic>,
        );
        final next = [
          ch,
          ...state.incomingChallenges.where((c) => c.challengeId != ch.challengeId),
        ];
        state = state.copyWith(incomingChallenges: next);
        final settings = ref.read(settingsProvider);
        ref
            .read(soundServiceProvider)
            .playVoiceClip(
              'friend_challenge',
              isArabic: settings.isArabic,
              voiceEnabled: settings.voiceCoachEnabled,
            )
            .ignore();
      } else if (type == 'challenge_sent' &&
          decoded['challenge'] is Map<String, dynamic>) {
        final ch = ApiMpChallenge.fromJson(
          decoded['challenge'] as Map<String, dynamic>,
        );
        state = state.copyWith(outgoingChallenge: ch, clearError: true);
      } else if (type == 'challenge_declined') {
        final cid = decoded['challenge_id'] as String? ?? '';
        final byName = decoded['by_name'] as String? ?? 'Player';
        state = state.copyWith(
          clearOutgoingChallenge:
              state.outgoingChallenge?.challengeId == cid || cid.isEmpty,
          errorMessage: '$byName declined your challenge.',
        );
      } else if (type == 'challenge_cancelled') {
        final cid = decoded['challenge_id'] as String? ?? '';
        state = state.copyWith(
          incomingChallenges: state.incomingChallenges
              .where((c) => c.challengeId != cid)
              .toList(growable: false),
          clearOutgoingChallenge: state.outgoingChallenge?.challengeId == cid,
        );
      } else if (type == 'match_found' &&
          decoded['game'] is Map<String, dynamic>) {
        final g = ApiMpGameState.fromJson(
          decoded['game'] as Map<String, dynamic>,
        );
        _inQueue = false;
        _queuePollTimer?.cancel();
        state = state.copyWith(
          incomingChallenges: const [],
          clearOutgoingChallenge: true,
          opponentConnected: true,
          reconnecting: false,
        );
        _applyServerGame(g, setOrientationFromSide: true);
        _connectSocket(g.gameId);
      } else if (type == 'error') {
        state = state.copyWith(
          errorMessage: decoded['message'] as String? ?? 'Lobby error',
          clearOutgoingChallenge: true,
        );
      }
    } catch (_) {}
  }

  Future<void> sendChallenge(String toUserId) async {
    if (_lobbyWs == null || !_lobbyWs!.isOpen) {
      await connectLobby();
    }
    if (_lobbyWs == null || !_lobbyWs!.isOpen) return;
    _lobbyWs!.send(
      jsonEncode({
        'type': 'challenge',
        'to_user_id': toUserId,
        'time_control_ms': state.selectedTimeMs,
        'increment_ms': state.selectedIncrementMs,
        'preferred_side': state.preferredSide,
        'variant': state.variant,
        if (state.variant == 'chess960' && state.selectedChess960Pos != null)
          'chess960_pos': state.selectedChess960Pos,
      }),
    );
  }

  void acceptChallenge(String challengeId) {
    _lobbyWs?.send(
      jsonEncode({'type': 'accept_challenge', 'challenge_id': challengeId}),
    );
    state = state.copyWith(
      incomingChallenges: state.incomingChallenges
          .where((c) => c.challengeId != challengeId)
          .toList(growable: false),
    );
  }

  void declineChallenge(String challengeId) {
    _lobbyWs?.send(
      jsonEncode({'type': 'decline_challenge', 'challenge_id': challengeId}),
    );
    state = state.copyWith(
      incomingChallenges: state.incomingChallenges
          .where((c) => c.challengeId != challengeId)
          .toList(growable: false),
    );
  }

  void cancelOutgoingChallenge() {
    final cid = state.outgoingChallenge?.challengeId;
    if (cid != null) {
      _lobbyWs?.send(
        jsonEncode({'type': 'cancel_challenge', 'challenge_id': cid}),
      );
    }
    state = state.copyWith(clearOutgoingChallenge: true);
  }

  void setIncomingChallengesForTest(List<ApiMpChallenge> challenges) {
    state = state.copyWith(incomingChallenges: challenges);
  }

  void setOnlinePlayersForTest(List<ApiOnlinePlayer> players) {
    state = state.copyWith(onlinePlayers: players, lobbyConnected: true);
  }

  Future<void> createRoom() async {
    final settings = ref.read(settingsProvider);
    final api = ref.read(chessMindApiClientProvider);
    state = state.copyWith(isBusy: true, clearError: true);
    final res = await api.createMpRoom(
      timeControlMs: state.selectedTimeMs,
      incrementMs: state.selectedIncrementMs,
      preferredSide: state.preferredSide,
      displayName: settings.displayName.isNotEmpty ? settings.displayName : null,
      variant: state.variant,
      chess960Pos: state.selectedChess960Pos,
    );
    if (_disposed) return;
    if (!res.success || res.data == null) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: res.error?.message ?? 'Could not create room.',
      );
      return;
    }
    _applyServerGame(res.data!, setOrientationFromSide: true);
    await _connectSocket(res.data!.gameId);
  }

  Future<void> joinRoom(String roomCode) async {
    final cleaned = roomCode.trim().toUpperCase();
    if (cleaned.length < 4) return;
    final settings = ref.read(settingsProvider);
    final api = ref.read(chessMindApiClientProvider);
    state = state.copyWith(isBusy: true, clearError: true);
    final res = await api.joinMpRoom(
      cleaned,
      displayName: settings.displayName.isNotEmpty ? settings.displayName : null,
    );
    if (_disposed) return;
    if (!res.success || res.data == null) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: res.error?.message ?? 'Room not found or full.',
      );
      return;
    }
    _applyServerGame(res.data!, setOrientationFromSide: true);
    await _connectSocket(res.data!.gameId);
  }

  Future<void> startQuickMatch() async {
    final settings = ref.read(settingsProvider);
    final api = ref.read(chessMindApiClientProvider);
    state = state.copyWith(isBusy: true, clearError: true);
    final res = await api.joinMpQueue(
      timeControlMs: state.selectedTimeMs,
      incrementMs: state.selectedIncrementMs,
      displayName: settings.displayName.isNotEmpty ? settings.displayName : null,
      variant: state.variant,
    );
    if (_disposed) return;
    if (!res.success || res.data == null) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: res.error?.message ?? 'Matchmaking unavailable offline.',
      );
      return;
    }
    final q = res.data!;
    if (q.status == 'matched' && q.game != null) {
      _applyServerGame(q.game!, setOrientationFromSide: true);
      await _connectSocket(q.game!.gameId);
      return;
    }

    _inQueue = true;
    state = state.copyWith(phase: MultiplayerPhase.queueing, isBusy: false);
    _queuePollTimer?.cancel();
    _queuePollTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      _pollQueue();
    });
  }

  Future<void> _pollQueue() async {
    if (_disposed || state.phase != MultiplayerPhase.queueing) {
      _queuePollTimer?.cancel();
      return;
    }
    final api = ref.read(chessMindApiClientProvider);
    final res = await api.getMpQueueStatus();
    if (_disposed || state.phase != MultiplayerPhase.queueing) return;
    if (res.success && res.data != null) {
      final q = res.data!;
      if (q.status == 'matched' && q.game != null) {
        _inQueue = false;
        _queuePollTimer?.cancel();
        _applyServerGame(q.game!, setOrientationFromSide: true);
        await _connectSocket(q.game!.gameId);
      }
    }
  }

  Future<void> cancelQueue() async {
    _inQueue = false;
    _queuePollTimer?.cancel();
    await ref.read(chessMindApiClientProvider).leaveMpQueue();
    if (!_disposed) {
      state = state.copyWith(phase: MultiplayerPhase.lobby, isBusy: false);
    }
  }

  Future<void> backToLobby() async {
    if (state.phase == MultiplayerPhase.waitingRoom) {
      _sendAction('abort');
    }
    _reconnectTimer?.cancel();
    _restPollTimer?.cancel();
    _queuePollTimer?.cancel();
    _clockTimer?.cancel();
    await _closeSocket(manual: true);
    if (_disposed) return;
    state = state.copyWith(
      phase: MultiplayerPhase.lobby,
      isBusy: false,
      connected: false,
      reconnecting: false,
      opponentConnected: true,
      clearGame: true,
      position: Chess.initial,
      clearLastMove: true,
      clearError: true,
    );
    await loadHistory();
    if (_disposed) return;
    await connectLobby();
  }

  Future<void> _connectSocket(String gameId) async {
    await _closeSocket(manual: true);
    _manualWsClose = false;
    _reconnectTimer?.cancel();
    final api = ref.read(chessMindApiClientProvider);
    final uri = api.buildMpWebSocketUri(gameId);
    try {
      final ws = await connectChessMindWebSocket(
        uri,
        headers: api.hasApiKey
            ? {'Authorization': 'Bearer ${api.apiKey}'}
            : null,
      );
      if (_disposed) {
        await ws.close();
        return;
      }
      _ws = ws;
      _reconnectAttempt = 0;
      _wsSub = ws.messages.listen(_onWsMessage);
      _wsDoneSub = ws.onDone.listen((_) {
        if (!_disposed) {
          state = state.copyWith(connected: false);
          if (!_manualWsClose) _startRestPolling(gameId);
          if (!_manualWsClose &&
              (state.phase == MultiplayerPhase.playing ||
                  state.phase == MultiplayerPhase.waitingRoom)) {
            _scheduleReconnect(gameId);
          }
        }
      });
      _restPollTimer?.cancel();
      state = state.copyWith(
        connected: true,
        reconnecting: false,
        isBusy: false,
      );
    } catch (_) {
      _startRestPolling(gameId);
      if (!_disposed) {
        final canRetry = !_manualWsClose &&
            (state.phase == MultiplayerPhase.playing ||
                state.phase == MultiplayerPhase.waitingRoom) &&
            _reconnectAttempt < 5;
        if (canRetry) {
          _scheduleReconnect(gameId);
        } else {
          state = state.copyWith(
            connected: false,
            reconnecting: false,
            isBusy: false,
            // REST polling keeps the game going; explain instead of
            // surfacing a raw socket exception.
            errorMessage: ref.read(settingsProvider).isArabic
                ? 'الاتصال المباشر غير متاح — تتم مزامنة المباراة تلقائياً كل ثانيتين.'
                : 'Live connection unavailable — the game syncs automatically every 2 s.',
          );
        }
      }
    }
  }

  void _scheduleReconnect(String gameId) {
    if (_disposed) return;
    if (_reconnectAttempt >= 5) {
      // Give up on the socket; REST polling keeps the game in sync.
      if (state.reconnecting) state = state.copyWith(reconnecting: false);
      return;
    }
    _reconnectAttempt++;
    final delayMs = (600 * (1 << (_reconnectAttempt - 1))).clamp(600, 6000);
    state = state.copyWith(reconnecting: true);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(milliseconds: delayMs), () async {
      if (_disposed || _manualWsClose) return;
      final res = await ref.read(chessMindApiClientProvider).getMpGame(gameId);
      if (_disposed || _manualWsClose) return;
      if (res.success && res.data != null) {
        _applyServerGame(res.data!, setOrientationFromSide: false);
        if (res.data!.status == 'finished' || res.data!.status == 'aborted') {
          state = state.copyWith(reconnecting: false);
          return;
        }
      }
      await _connectSocket(gameId);
    });
  }

  /// While the game WebSocket is down, poll the REST snapshot so the waiting
  /// host still sees the opponent join and both players see moves.
  void _startRestPolling(String gameId) {
    if (_disposed || _restPollTimer != null && _restPollTimer!.isActive) return;
    _restPollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final phase = state.phase;
      final wsOpen = _ws != null && _ws!.isOpen;
      if (_disposed ||
          _manualWsClose ||
          wsOpen ||
          (phase != MultiplayerPhase.waitingRoom &&
              phase != MultiplayerPhase.playing &&
              // Keep polling on the result screen so a rematch offer from
              // the opponent still shows up without a socket.
              phase != MultiplayerPhase.finished) ||
          state.game?.gameId != gameId) {
        _restPollTimer?.cancel();
        _restPollTimer = null;
        return;
      }
      if (_restPollInFlight) return;
      _restPollInFlight = true;
      try {
        final res = await ref.read(chessMindApiClientProvider).getMpGame(gameId);
        if (_disposed || _manualWsClose || state.game?.gameId != gameId) return;
        final g = res.data;
        if (res.success && g != null && _isNewerSnapshot(g)) {
          _applyServerGame(g, setOrientationFromSide: false);
        }
      } finally {
        _restPollInFlight = false;
      }
    });
  }

  bool _isNewerSnapshot(ApiMpGameState g) {
    final cur = state.game;
    if (cur == null) return true;
    return g.status != cur.status ||
        g.movesUci.length != cur.movesUci.length ||
        g.drawOfferBy != cur.drawOfferBy ||
        g.rematchOfferBy != cur.rematchOfferBy ||
        g.rematchGameId != cur.rematchGameId;
  }

  /// Sends an in-game action over the WebSocket, or over REST when the socket
  /// is unavailable, so a blocked/flaky socket never silently drops a move.
  void _sendAction(String type, {String? uci}) {
    final ws = _ws;
    if (ws != null && ws.isOpen) {
      ws.send(jsonEncode({'type': type, 'uci': ?uci}));
      return;
    }
    final gameId = state.game?.gameId;
    if (gameId == null) return;
    final isAr = ref.read(settingsProvider).isArabic;
    ref
        .read(chessMindApiClientProvider)
        .sendMpGameAction(gameId, type, uci: uci)
        .then((res) {
      if (_disposed || state.game?.gameId != gameId) return;
      final g = res.data;
      if (res.success && g != null) {
        _applyServerGame(g, setOrientationFromSide: false);
      } else {
        state = state.copyWith(
          errorMessage: isAr
              ? 'تعذّر إرسال الإجراء — تحقّق من الاتصال وحاول مجدداً.'
              : 'Could not send — check your connection and try again.',
        );
        // Re-sync so the board drops an unconfirmed move.
        _sendResync(gameId);
      }
    }).ignore();
  }

  Future<void> _sendResync(String gameId) async {
    final res = await ref.read(chessMindApiClientProvider).getMpGame(gameId);
    if (_disposed || state.game?.gameId != gameId) return;
    final g = res.data;
    if (res.success && g != null && _isNewerSnapshot(g)) {
      _applyServerGame(g, setOrientationFromSide: false);
    }
  }

  Future<void> _closeSocket({bool manual = true}) async {
    if (manual) _manualWsClose = true;
    await _wsSub?.cancel();
    await _wsDoneSub?.cancel();
    _wsSub = null;
    _wsDoneSub = null;
    final old = _ws;
    _ws = null;
    if (old != null) {
      try {
        await old.close();
      } catch (_) {}
    }
  }

  void _onWsMessage(String raw) {
    if (_disposed) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final type = decoded['type'] as String? ?? '';
      if (type == 'state' && decoded['game'] is Map<String, dynamic>) {
        final g = ApiMpGameState.fromJson(
          decoded['game'] as Map<String, dynamic>,
        );
        _applyServerGame(g, setOrientationFromSide: false);
      } else if (type == 'rematch_started' &&
          decoded['game'] is Map<String, dynamic>) {
        final g = ApiMpGameState.fromJson(
          decoded['game'] as Map<String, dynamic>,
        );
        _inQueue = false;
        _followingRematchId = g.gameId;
        state = state.copyWith(
          opponentConnected: true,
          reconnecting: false,
        );
        _applyServerGame(g, setOrientationFromSide: true);
        _connectSocket(g.gameId);
      } else if (type == 'opponent_status') {
        final connected = decoded['connected'] as bool? ?? true;
        state = state.copyWith(opponentConnected: connected);
      } else if (type == 'error') {
        state = state.copyWith(
          errorMessage: decoded['message'] as String? ?? 'Server action error',
        );
      }
    } catch (_) {}
  }

  void _applyServerGame(
    ApiMpGameState serverGame, {
    required bool setOrientationFromSide,
  }) {
    final prevMovesLen = state.game?.movesUci.length ?? 0;
    final prevStatus = state.game?.status;
    final prevGameId = state.game?.gameId;
    final pos = Chess.fromSetup(Setup.parseFen(serverGame.fen));
    final lastMove = serverGame.movesUci.isNotEmpty
        ? Move.parse(serverGame.movesUci.last)
        : null;

    var orientation = state.orientation;
    if (setOrientationFromSide && serverGame.mySide != null) {
      orientation = serverGame.mySide == 'black' ? Side.black : Side.white;
    }

    final nextPhase = switch (serverGame.status) {
      'waiting' => MultiplayerPhase.waitingRoom,
      'playing' => MultiplayerPhase.playing,
      _ => MultiplayerPhase.finished,
    };

    _timeoutClaimed = false;
    _clockSyncStopwatch
      ..reset()
      ..start();
    state = state.copyWith(
      phase: nextPhase,
      isBusy: false,
      game: serverGame,
      position: pos,
      orientation: orientation,
      lastMove: lastMove,
      clearLastMove: lastMove == null,
      displayWhiteMs: serverGame.whiteMs,
      displayBlackMs: serverGame.blackMs,
      clearError: true,
    );
    ref.read(mpClockProvider.notifier).setTimes(
          whiteMs: serverGame.whiteMs,
          blackMs: serverGame.blackMs,
        );

    _ensureClockTimer(nextPhase);

    // A rematch accepted while the socket is down (REST fallback): the old
    // game's snapshot names the new game, so follow it. With an open socket
    // the server's `rematch_started` frame does this instead.
    final rematchId = serverGame.rematchGameId;
    if (nextPhase == MultiplayerPhase.finished &&
        rematchId != null &&
        rematchId.isNotEmpty &&
        rematchId != _followingRematchId &&
        !(_ws != null && _ws!.isOpen)) {
      _followingRematchId = rematchId;
      _followRematch(rematchId);
    }

    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);

    if ((prevStatus == 'waiting' ||
            prevStatus == null ||
            prevGameId != serverGame.gameId) &&
        serverGame.status == 'playing' &&
        serverGame.movesUci.isEmpty) {
      sound.play(
        ChessSoundType.gameStart,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
      sound
          .playVoiceClip(
            serverGame.isChess960 ? 'chess960_start' : 'game_start',
            isArabic: settings.isArabic,
            voiceEnabled: settings.voiceCoachEnabled,
          )
          .ignore();
    } else if (serverGame.movesUci.length > prevMovesLen) {
      final isCheck = pos.isCheck;
      final san = serverGame.movesSan.isNotEmpty ? serverGame.movesSan.last : '';
      final sfx = isCheck
          ? ChessSoundType.check
          : (san.contains('x')
                ? ChessSoundType.capture
                : (san.startsWith('O-O')
                      ? ChessSoundType.castle
                      : ChessSoundType.move));
      sound.play(
        sfx,
        soundEnabled: settings.soundEnabled,
        hapticsEnabled: settings.hapticsEnabled,
      );
    }

    if (nextPhase == MultiplayerPhase.finished &&
        _savedGameId != serverGame.gameId) {
      _savedGameId = serverGame.gameId;
      _saveFinishedMpGame(serverGame);
      if (serverGame.result == '1/2-1/2') {
        sound.play(
          ChessSoundType.gameDraw,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
        sound
            .playVoiceClip(
              pos.isStalemate ? 'stalemate' : 'draw',
              isArabic: settings.isArabic,
              voiceEnabled: settings.voiceCoachEnabled,
            )
            .ignore();
      } else if ((serverGame.result == '1-0' && serverGame.mySide == 'white') ||
          (serverGame.result == '0-1' && serverGame.mySide == 'black')) {
        sound.play(
          ChessSoundType.gameWin,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
        sound
            .playVoiceClip(
              pos.isCheckmate ? 'checkmate' : 'win',
              isArabic: settings.isArabic,
              voiceEnabled: settings.voiceCoachEnabled,
            )
            .ignore();
      } else {
        sound.play(
          ChessSoundType.gameLoss,
          soundEnabled: settings.soundEnabled,
          hapticsEnabled: settings.hapticsEnabled,
        );
        sound
            .playVoiceClip(
              'loss',
              isArabic: settings.isArabic,
              voiceEnabled: settings.voiceCoachEnabled,
            )
            .ignore();
      }
    }
  }

  void _ensureClockTimer(MultiplayerPhase phase) {
    if (phase != MultiplayerPhase.playing) {
      _clockTimer?.cancel();
      _clockTimer = null;
      return;
    }
    _clockTimer ??= Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_disposed || state.phase != MultiplayerPhase.playing) return;
      final g = state.game;
      if (g == null || g.movesUci.length < 2) return;
      final elapsed = _clockSyncStopwatch.elapsedMilliseconds;
      final nextW = state.position.turn == Side.white
          ? (g.whiteMs - elapsed).clamp(0, g.timeControlMs * 2)
          : g.whiteMs;
      final nextB = state.position.turn == Side.black
          ? (g.blackMs - elapsed).clamp(0, g.timeControlMs * 2)
          : g.blackMs;
      ref.read(mpClockProvider.notifier).setTimes(
            whiteMs: nextW,
            blackMs: nextB,
          );
      _maybeWarnLowTime(g, nextW, nextB);
      if (!_timeoutClaimed && (nextW <= 0 || nextB <= 0)) {
        _timeoutClaimed = true;
        _sendAction('claim_timeout');
      }
    });
  }

  /// Plays the low-time cue once per game when *my* clock drops to 15 s
  /// (skipped for very short time controls where it would fire at once).
  void _maybeWarnLowTime(ApiMpGameState g, int whiteMs, int blackMs) {
    final side = state.mySide;
    if (side == null || _lowTimeWarnedGameId == g.gameId) return;
    if (g.timeControlMs <= 30000) return;
    final mine = side == Side.white ? whiteMs : blackMs;
    if (mine <= 0 || mine > 15000) return;
    _lowTimeWarnedGameId = g.gameId;
    final settings = ref.read(settingsProvider);
    final sound = ref.read(soundServiceProvider);
    sound.play(
      ChessSoundType.lowTime,
      soundEnabled: settings.soundEnabled,
      hapticsEnabled: settings.hapticsEnabled,
    );
    sound
        .playVoiceClip(
          'low_time',
          isArabic: settings.isArabic,
          voiceEnabled: settings.voiceCoachEnabled,
        )
        .ignore();
  }

  Future<void> _followRematch(String gameId) async {
    final res = await ref.read(chessMindApiClientProvider).getMpGame(gameId);
    if (_disposed) return;
    final g = res.data;
    if (!res.success || g == null) return;
    state = state.copyWith(opponentConnected: true, reconnecting: false);
    _applyServerGame(g, setOrientationFromSide: true);
    await _connectSocket(gameId);
  }

  void _saveFinishedMpGame(ApiMpGameState g) {
    if (g.pgn.trim().isEmpty || g.movesUci.length < 2) return;
    ref.read(userStatsProvider.notifier).saveGame(
          SavedGame(
            id: g.gameId,
            title: '${g.whiteName} vs ${g.blackName}',
            white: g.whiteName,
            black: g.blackName,
            result: g.result,
            pgn: g.pgn,
            playedAtIso: DateTime.now().toUtc().toIso8601String(),
            mode: 'online_mp',
            moveCount: g.movesUci.length,
          ),
        );
  }

  void sendMove(Move move) {
    if (!state.isMyTurn) return;
    final norm = move is NormalMove ? state.position.normalizeMove(move) : move;
    if (!state.position.isLegal(norm)) return;
    final uci = canonicalEngineUci(
      state.position,
      norm,
      isChess960: state.isChess960,
    );
    _sendAction('move', uci: uci);
  }

  void resign() {
    _sendAction('resign');
  }

  void abort() {
    _sendAction('abort');
  }

  void offerDraw() {
    _sendAction('offer_draw');
  }

  void acceptDraw() {
    _sendAction('accept_draw');
  }

  void declineDraw() {
    _sendAction('decline_draw');
  }

  void offerRematch() {
    _sendAction('offer_rematch');
  }

  void acceptRematch() {
    _sendAction('accept_rematch');
  }
}

final mpClockProvider = NotifierProvider<PlayClockNotifier, PlayClockState>(
  PlayClockNotifier.new,
);

final multiplayerControllerProvider =
    NotifierProvider<MultiplayerController, MultiplayerState>(
      MultiplayerController.new,
    );
