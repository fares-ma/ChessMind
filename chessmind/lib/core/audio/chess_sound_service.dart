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
}

/// Zero-latency unified PCM `.wav` audio mixer (`Q3 -> A`, `Q5 -> A`):
/// - All 17 SFX assets are uncompressed 16-bit PCM `.wav` (zero MP3 encoder padding).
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
  };

  static const int _poolSize = 4;
  final List<AudioPlayer> _sfxPool = [];
  int _poolIndex = 0;
  AudioPlayer? _voicePlayer;
  bool _preloaded = false;
  bool _disposed = false;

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
    if (hapticsEnabled) {
      _triggerHaptic(type);
    }
    if (!soundEnabled || _disposed) return;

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

      // Polyphonic desktop / iOS playback via AssetSource
      final rel = assetPath.startsWith('assets/')
          ? assetPath.substring('assets/'.length)
          : assetPath;
      final player = _nextPooledPlayer();
      await player.setPlayerMode(PlayerMode.lowLatency);
      await player.stop();
      await player.play(AssetSource(rel), volume: 0.82);
    } catch (_) {
      // Safe no-op in headless widget tests.
    }
  }

  /// Plays one of the 48 bundled bilingual (AR / EN) neural Voice Coach clips offline.
  Future<void> playVoiceClip(
    String clipKey, {
    required bool isArabic,
    required bool voiceEnabled,
  }) async {
    if (!voiceEnabled || _disposed) return;
    final cleanKey = clipKey.trim().toLowerCase();
    if (cleanKey.isEmpty) return;

    try {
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
    for (final p in _sfxPool) {
      p.dispose();
    }
    _sfxPool.clear();
    _voicePlayer?.dispose();
  }
}
