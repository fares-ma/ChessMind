import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../platform/platform_compat.dart';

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

/// Zero-latency unified PCM `.wav` audio mixer (`Q3 -> A`, `Q5 -> A`):
/// - All 27 SFX assets are uncompressed 16-bit PCM `.wav` (zero MP3 encoder padding).
/// - On Android: Native C++ `SoundPool` via MethodChannel (<1ms polyphonic RAM playback).
/// - On Windows/iOS/macOS: Round-robin 4-player polyphonic pool so rapid moves never clip.
class ChessSoundService {
  ChessSoundService();

  static const MethodChannel _sfxChannel =
      MethodChannel('com.chessmind.chessmind/sfx');

  static const Map<ChessSoundType, String> _sfxAssets = {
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
  AudioPlayer? _voicePlayer;
  bool _preloaded = false;
  bool _disposed = false;

  /// Hook invoked before playing any bundled voice clip (e.g. to stop active TTS).
  static Future<void> Function()? onBeforePlayVoiceClip;
  static ChessSoundService? _activeVoiceOwner;

  /// Stops any currently playing bundled voice clip across services.
  static Future<void> stopAllVoiceClips() async {
    await _activeVoiceOwner?.stopVoiceClip();
  }

  /// Stops any active bundled voice clip played by this service.
  Future<void> stopVoiceClip() async {
    try {
      await _voicePlayer?.stop();
    } catch (_) {}
  }

  Future<void> preloadCoreSfx() async {
    if (_preloaded || _disposed || kIsWeb || !isAndroidPlatform) return;
    _preloaded = true;
    try {
      await _sfxChannel.invokeMethod<bool>('preload', {
        'assets': _sfxAssets.values.toSet().toList(growable: false),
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
    if (hapticsEnabled && !isFlutterTestEnv) {
      _triggerHaptic(type);
    }
    if (!soundEnabled || _disposed || isFlutterTestEnv) return;

    final assetPath = _sfxAssets[type];
    if (assetPath == null) return;

    try {
      if (!kIsWeb && isAndroidPlatform) {
        if (!_preloaded) {
          preloadCoreSfx().ignore();
        }
        final played = await _sfxChannel.invokeMethod<bool>('play', {
          'asset': assetPath,
          'volume': 0.85,
        });
        if (played == true) return;
      }

      // Polyphonic desktop / iOS / Web playback via AssetSource
      final rel = assetPath.startsWith('assets/')
          ? assetPath.substring('assets/'.length)
          : assetPath;
      final player = _nextPooledPlayer();
      if (!kIsWeb) {
        await player.setPlayerMode(PlayerMode.lowLatency);
      }
      await player.stop();
      await player.play(AssetSource(rel), volume: 0.82);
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

  /// Plays one of the 120 bundled bilingual (Studio MSA AR / EN-US) neural Voice Coach clips offline.
  Future<void> playVoiceClip(
    String clipKey, {
    required bool isArabic,
    required bool voiceEnabled,
  }) async {
    if (!voiceEnabled || _disposed || isFlutterTestEnv) return;
    final cleanKey = clipKey.trim().toLowerCase();
    if (cleanKey.isEmpty || !bundledVoiceClips.contains(cleanKey)) return;

    try {
      await onBeforePlayVoiceClip?.call();
      _activeVoiceOwner = this;
      final lang = isArabic ? 'ar' : 'en';
      final relPath = 'audio/voice/$lang/$cleanKey.mp3';
      final player = _voicePlayer ??= AudioPlayer();
      await player.stop();
      await player.play(AssetSource(relPath), volume: 0.94);
    } catch (_) {}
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
      _activeVoiceOwner = null;
    }
    for (final p in _sfxPool) {
      p.dispose();
    }
    _sfxPool.clear();
    _voicePlayer?.dispose();
  }
}
