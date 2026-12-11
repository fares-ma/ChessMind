import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../platform/platform_compat.dart';
import 'audio_mix.dart';
import 'web_audio/web_audio_engine.dart';

enum ChessSoundType {
  move,
  capture,
  check,
  castle,
  premove,
  illegal,
  correct,
  wrong,
  hint,
  streak,
  rankUp,
  lessonDone,
  lowTime,
  gameStart,
  gameWin,
  gameLoss,
  gameDraw,
  gameEnd,
  bossLeap,
  bossSummon,
  bossClone,
  bossEvolve,
  bossFrost,
  bossBlast,
  bossShield,
  bossBeam,
  bossWallPush,
  bossWallHit,
}

/// Suppresses accidental double-fires of the same event.
///
/// * The same sound twice within [sameTypeWindowMs] plays once.
/// * Board-move sounds (premove < move < castle < capture < check) within
///   [moveGroupWindowMs] of each other: only a higher-priority one may follow
///   (e.g. a caller that plays `move` and then `check` still gets the check,
///   but `check` followed by `move` for the same move is dropped).
class SfxDeduper {
  SfxDeduper({this.sameTypeWindowMs = 60, this.moveGroupWindowMs = 45});

  final int sameTypeWindowMs;
  final int moveGroupWindowMs;
  final Map<ChessSoundType, int> _last = {};
  int? _lastMoveGroupMs;
  int _lastMovePriority = -1;

  static const Map<ChessSoundType, int> movePriority = {
    ChessSoundType.premove: 0,
    ChessSoundType.move: 1,
    ChessSoundType.castle: 2,
    ChessSoundType.capture: 3,
    ChessSoundType.check: 4,
  };

  bool allow(ChessSoundType type, int nowMs) {
    final prev = _last[type];
    if (prev != null && nowMs - prev < sameTypeWindowMs) return false;
    final prio = movePriority[type];
    if (prio != null) {
      final lastGroup = _lastMoveGroupMs;
      if (lastGroup != null &&
          nowMs - lastGroup < moveGroupWindowMs &&
          prio <= _lastMovePriority) {
        return false;
      }
      _lastMoveGroupMs = nowMs;
      _lastMovePriority = prio;
    }
    _last[type] = nowMs;
    return true;
  }
}

class _PendingCue {
  _PendingCue(this.key, this.isArabic, this.requestedAt);
  final String key;
  final bool isArabic;
  final DateTime requestedAt;
}

/// Unified SFX + voice-cue player.
///
/// SFX (all 16-bit PCM `.wav`, the 17 board/learning sounds imported from
/// Lotus Chess 4.0.6):
/// * Android: native `SoundPool` via MethodChannel (<1 ms polyphonic).
/// * Web: Web Audio buffers (zero latency, polyphonic, unlocked on the first
///   user gesture), falling back to HTML audio.
/// * Others: round-robin 4-player pool.
///
/// Voice cues (the 60 bilingual coach clips) share one "voice bus" with the
/// narrations of [VoiceCoachService]:
/// * a cue never cuts a narration: while a narration is active cues are
///   dropped;
/// * a cue that arrives while another cue plays is queued (latest wins, stale
///   after 3 s) instead of overlapping or cutting it;
/// * narrations can wait for the current cue ([waitForActiveCue]) or
///   interrupt it ([stopAllVoiceClips]).
class ChessSoundService {
  ChessSoundService() {
    if (kIsWeb && !isFlutterTestEnv) {
      WebAudioEngine.instance.installUnlockListeners();
      _preloadWebSfx();
    }
    AudioMix.ensureLoaded().ignore();
  }

  static const MethodChannel _sfxChannel =
      MethodChannel('com.chessmind.chessmind/sfx');

  static const Map<ChessSoundType, String> sfxAssets = {
    ChessSoundType.move: 'assets/audio/sfx/move.wav',
    ChessSoundType.capture: 'assets/audio/sfx/capture.wav',
    ChessSoundType.check: 'assets/audio/sfx/check.wav',
    ChessSoundType.castle: 'assets/audio/sfx/castle.wav',
    ChessSoundType.premove: 'assets/audio/sfx/premove.wav',
    ChessSoundType.illegal: 'assets/audio/sfx/illegal.wav',
    ChessSoundType.correct: 'assets/audio/sfx/correct.wav',
    ChessSoundType.wrong: 'assets/audio/sfx/wrong.wav',
    ChessSoundType.hint: 'assets/audio/sfx/hint.wav',
    ChessSoundType.streak: 'assets/audio/sfx/streak.wav',
    ChessSoundType.rankUp: 'assets/audio/sfx/rank_up.wav',
    ChessSoundType.lessonDone: 'assets/audio/sfx/lesson_done.wav',
    ChessSoundType.lowTime: 'assets/audio/sfx/low_time.wav',
    ChessSoundType.gameStart: 'assets/audio/sfx/game_start.wav',
    ChessSoundType.gameWin: 'assets/audio/sfx/game_win.wav',
    ChessSoundType.gameLoss: 'assets/audio/sfx/game_loss.wav',
    ChessSoundType.gameDraw: 'assets/audio/sfx/game_draw.wav',
    ChessSoundType.gameEnd: 'assets/audio/sfx/game_win.wav',
    ChessSoundType.bossLeap: 'assets/audio/sfx/boss_leap.wav',
    ChessSoundType.bossSummon: 'assets/audio/sfx/boss_summon.wav',
    ChessSoundType.bossClone: 'assets/audio/sfx/boss_clone.wav',
    ChessSoundType.bossEvolve: 'assets/audio/sfx/boss_evolve.wav',
    ChessSoundType.bossFrost: 'assets/audio/sfx/boss_frost.wav',
    ChessSoundType.bossBlast: 'assets/audio/sfx/boss_blast.wav',
    ChessSoundType.bossShield: 'assets/audio/sfx/boss_shield.wav',
    ChessSoundType.bossBeam: 'assets/audio/sfx/boss_beam.wav',
    ChessSoundType.bossWallPush: 'assets/audio/sfx/boss_wall_push.wav',
    ChessSoundType.bossWallHit: 'assets/audio/sfx/boss_wall_hit.wav',
  };

  static const int _poolSize = 4;
  final List<AudioPlayer> _sfxPool = [];
  int _poolIndex = 0;
  bool _preloaded = false;
  bool _disposed = false;
  final SfxDeduper _deduper = SfxDeduper();
  final Stopwatch _clock = Stopwatch()..start();

  // ----------------------------------------------------------- voice bus

  static ChessSoundService? _activeVoiceOwner;
  static bool _narrationActive = false;
  static Completer<void>? _cueDone;
  static _PendingCue? _pendingCue;
  static Timer? _cueSafetyTimer;
  static StreamSubscription<void>? _cueCompleteSub;
  static int _cueToken = 0;

  AudioPlayer? _voicePlayer;

  /// True while a narration (TTS or voiced review) owns the voice bus.
  static bool get narrationActive => _narrationActive;

  /// Called by [VoiceCoachService] when a narration starts / ends.
  static void setNarrationActive(bool active) {
    _narrationActive = active;
    if (active) _pendingCue = null;
  }

  /// True while a voice cue clip is playing.
  static bool get cueActive => _cueDone != null && !_cueDone!.isCompleted;

  /// Waits until the current cue finished (at most [max]).
  static Future<void> waitForActiveCue({Duration max = const Duration(seconds: 6)}) async {
    final done = _cueDone;
    if (done == null || done.isCompleted) return;
    try {
      await done.future.timeout(max);
    } catch (_) {}
  }

  /// Stops the current voice cue and drops any queued cue.
  static Future<void> stopAllVoiceClips() async {
    _pendingCue = null;
    _cueToken++;
    final owner = _activeVoiceOwner;
    _finishCue(startPending: false);
    await owner?.stopVoiceClip();
  }

  /// Stops any active bundled voice clip played by this service.
  Future<void> stopVoiceClip() async {
    try {
      await _voicePlayer?.stop();
    } catch (_) {}
  }

  static void _finishCue({bool startPending = true}) {
    _cueSafetyTimer?.cancel();
    _cueSafetyTimer = null;
    _cueCompleteSub?.cancel();
    _cueCompleteSub = null;
    final done = _cueDone;
    _cueDone = null;
    if (done != null && !done.isCompleted) done.complete();
    if (!startPending) return;
    final next = _pendingCue;
    _pendingCue = null;
    final owner = _activeVoiceOwner;
    if (next != null &&
        owner != null &&
        !_narrationActive &&
        DateTime.now().difference(next.requestedAt) < const Duration(seconds: 3)) {
      owner._startCue(next.key, next.isArabic).ignore();
    }
  }

  // ----------------------------------------------------------------- SFX

  void _preloadWebSfx() {
    final engine = WebAudioEngine.instance;
    if (!engine.isSupported) return;
    for (final path in sfxAssets.values.toSet()) {
      engine.ensureBuffer('sfx:$path', () => _loadAssetBytes(path)).ignore();
    }
  }

  static Future<Uint8List> _loadAssetBytes(String path) async {
    final data = await rootBundle.load(path);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Future<void> preloadCoreSfx() async {
    if (_preloaded || _disposed || kIsWeb || !isAndroidPlatform) return;
    _preloaded = true;
    try {
      await _sfxChannel.invokeMethod<bool>('preload', {
        'assets': sfxAssets.values.toSet().toList(growable: false),
      });
    } catch (_) {}
  }

  AudioPlayer _nextPooledPlayer() {
    if (_sfxPool.length < _poolSize) {
      final p = AudioPlayer();
      _sfxPool.add(p);
      return p;
    }
    final p = _sfxPool[_poolIndex % _sfxPool.length];
    _poolIndex = (_poolIndex + 1) % _sfxPool.length;
    return p;
  }

  Future<void> play(
    ChessSoundType type, {
    required bool soundEnabled,
    required bool hapticsEnabled,
  }) async {
    if (_disposed) return;
    if (!_deduper.allow(type, _clock.elapsedMilliseconds)) return;
    if (hapticsEnabled && !isFlutterTestEnv) {
      _triggerHaptic(type);
    }
    if (!soundEnabled || isFlutterTestEnv) return;

    final assetPath = sfxAssets[type];
    if (assetPath == null) return;
    final volume = AudioMix.sfxVolume;
    if (volume <= 0.001) return;

    try {
      if (kIsWeb) {
        final engine = WebAudioEngine.instance;
        if (engine.isSupported) {
          final key = 'sfx:$assetPath';
          if (engine.playBuffer(key, volume: volume)) return;
          // Not decoded yet (first use) or context still locked: decode now
          // and play if it is still timely, else fall back to HTML audio.
          final sw = Stopwatch()..start();
          final ok = await engine.ensureBuffer(key, () => _loadAssetBytes(assetPath));
          if (ok && sw.elapsedMilliseconds < 250 && engine.playBuffer(key, volume: volume)) {
            return;
          }
          if (ok && engine.isRunning) return; // too late: skip a stale SFX
        }
      } else if (isAndroidPlatform) {
        if (!_preloaded) {
          preloadCoreSfx().ignore();
        }
        final played = await _sfxChannel.invokeMethod<bool>('play', {
          'asset': assetPath,
          'volume': volume,
        });
        if (played == true) return;
      }

      // Polyphonic desktop / iOS / Web fallback via AssetSource.
      final rel = assetPath.startsWith('assets/')
          ? assetPath.substring('assets/'.length)
          : assetPath;
      final player = _nextPooledPlayer();
      if (!kIsWeb) {
        await player.setPlayerMode(PlayerMode.lowLatency);
      }
      await player.stop();
      await player.play(AssetSource(rel), volume: volume);
    } catch (_) {
      // Safe no-op in headless widget tests.
    }
  }

  /// All 60 bilingual offline voice clip keys (120 MP3s across AR + EN).
  static const Set<String> bundledVoiceClips = {
    'brilliant',
    'great',
    'best',
    'book',
    'good',
    'inaccuracy',
    'mistake',
    'blunder',
    'fork',
    'pin',
    'skewer',
    'discovered_attack',
    'back_rank',
    'sacrifice',
    'hanging_piece',
    'promotion',
    'checkmate',
    'welcome_coach',
    'puzzle_correct',
    'puzzle_retry',
    'streak_up',
    'rank_up',
    'lesson_complete',
    'flash_go',
    'missed_win',
    'only_move',
    'double_check',
    'smothered_mate',
    'deflection',
    'trapped_piece',
    'clearance',
    'zugzwang',
    'x_ray',
    'passed_pawn',
    'game_start',
    'check',
    'castle',
    'capture_big',
    'stalemate',
    'draw',
    'win',
    'loss',
    'low_time',
    'rematch',
    'chess960_start',
    'puzzle_hint',
    'streak_5',
    'streak_10',
    'lesson_start',
    'daily_complete',
    'placement_done',
    'review_great',
    'review_improve',
    'endgame_win',
    'opening_mastered',
    'friend_challenge',
    'bot_intro',
    'good_defense',
    'center_control',
    'king_safety',
  };

  /// Asset path (relative to `assets/`) of a bundled voice cue.
  static String voiceClipAsset(String key, {required bool isArabic}) =>
      'audio/voice/${isArabic ? 'ar' : 'en'}/$key.mp3';

  /// Plays one of the 120 bundled bilingual (Studio MSA AR / EN-US) coach
  /// clips offline, honouring the voice-bus rules described on the class.
  Future<void> playVoiceClip(
    String clipKey, {
    required bool isArabic,
    required bool voiceEnabled,
  }) async {
    if (!voiceEnabled || _disposed || isFlutterTestEnv) return;
    final cleanKey = clipKey.trim().toLowerCase();
    if (cleanKey.isEmpty || !bundledVoiceClips.contains(cleanKey)) return;
    if (_narrationActive) return; // never talk over a narration
    if (AudioMix.voiceVolume <= 0.001) return;
    if (cueActive) {
      _activeVoiceOwner ??= this;
      _pendingCue = _PendingCue(cleanKey, isArabic, DateTime.now());
      return;
    }
    await _startCue(cleanKey, isArabic);
  }

  Future<void> _startCue(String key, bool isArabic) async {
    if (_disposed) return;
    final token = ++_cueToken;
    _activeVoiceOwner = this;
    final done = Completer<void>();
    _cueDone = done;
    try {
      final player = _voicePlayer ??= AudioPlayer();
      _cueCompleteSub?.cancel();
      _cueCompleteSub = player.onPlayerComplete.listen((_) {
        if (token == _cueToken) _finishCue();
      });
      // Safety net: clips are < 8 s; never block the bus forever.
      _cueSafetyTimer?.cancel();
      _cueSafetyTimer = Timer(const Duration(seconds: 9), () {
        if (token == _cueToken) _finishCue();
      });
      await player.stop();
      if (token != _cueToken) return;
      await player.play(
        AssetSource(voiceClipAsset(key, isArabic: isArabic)),
        volume: AudioMix.voiceVolume,
      );
    } catch (_) {
      if (token == _cueToken) _finishCue(startPending: false);
    }
  }

  void _triggerHaptic(ChessSoundType type) {
    try {
      switch (type) {
        case ChessSoundType.move:
        case ChessSoundType.castle:
        case ChessSoundType.premove:
          HapticFeedback.selectionClick();
        case ChessSoundType.capture:
        case ChessSoundType.check:
        case ChessSoundType.hint:
        case ChessSoundType.bossLeap:
        case ChessSoundType.bossSummon:
        case ChessSoundType.bossClone:
        case ChessSoundType.bossEvolve:
        case ChessSoundType.bossFrost:
        case ChessSoundType.bossBlast:
        case ChessSoundType.bossShield:
        case ChessSoundType.bossBeam:
        case ChessSoundType.bossWallPush:
        case ChessSoundType.bossWallHit:
          HapticFeedback.mediumImpact();
        case ChessSoundType.correct:
        case ChessSoundType.streak:
        case ChessSoundType.rankUp:
        case ChessSoundType.lessonDone:
        case ChessSoundType.gameWin:
        case ChessSoundType.gameStart:
        case ChessSoundType.gameDraw:
          HapticFeedback.lightImpact();
        case ChessSoundType.wrong:
        case ChessSoundType.illegal:
        case ChessSoundType.lowTime:
        case ChessSoundType.gameLoss:
        case ChessSoundType.gameEnd:
          HapticFeedback.heavyImpact();
      }
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    if (identical(_activeVoiceOwner, this)) {
      _finishCue(startPending: false);
      _activeVoiceOwner = null;
    }
    for (final p in _sfxPool) {
      p.dispose();
    }
    _sfxPool.clear();
    _voicePlayer?.dispose();
  }
}
