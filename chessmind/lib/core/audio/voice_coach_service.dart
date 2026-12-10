import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'chess_sound_service.dart';
import 'voice_coach_stub.dart'
    if (dart.library.js_interop) 'voice_coach_web.dart';

class VoiceCoachService {
  VoiceCoachService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.chessmind.chessmind/tts') {
    ChessSoundService.onBeforePlayVoiceClip = stop;
    if (!kIsWeb) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onFinished') {
          _completeActive();
        }
        return null;
      });
    }
  }

  final MethodChannel _channel;
  Timer? _autoDoneTimer;
  VoidCallback? _activeOnFinished;
  int _speakToken = 0;

  void _completeActive([int? expectedToken]) {
    if (expectedToken != null && expectedToken != _speakToken) return;
    _autoDoneTimer?.cancel();
    _autoDoneTimer = null;
    final cb = _activeOnFinished;
    _activeOnFinished = null;
    cb?.call();
  }

  Future<bool> speak(
    String text, {
    required bool isArabic,
    double rate = 0.96,
    VoidCallback? onFinished,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    final token = ++_speakToken;
    await ChessSoundService.stopAllVoiceClips();
    if (token != _speakToken) return false;
    _autoDoneTimer?.cancel();
    _activeOnFinished = onFinished;

    bool ok = false;
    if (kIsWeb) {
      ok = await speakWebTts(
        trimmed,
        isArabic: isArabic,
        rate: rate,
        onFinished: () => _completeActive(token),
      );
    } else {
      try {
        final result = await _channel.invokeMethod<bool>('speak', <String, Object>{
          'text': trimmed,
          'lang': isArabic ? 'ar-SA' : 'en-US',
          'rate': rate.clamp(0.25, 2.0),
        });
        ok = result ?? false;
      } on MissingPluginException {
        ok = false;
      } on PlatformException {
        ok = false;
      }
    }

    if (token != _speakToken) return false;

    if (ok && onFinished != null) {
      // Safety net in case platform TTS fails to emit onFinished.
      final estMs = ((trimmed.length / 12.0) * 1000 / rate.clamp(0.5, 2.0))
          .round()
          .clamp(1800, 22000);
      _autoDoneTimer = Timer(
        Duration(milliseconds: estMs),
        () => _completeActive(token),
      );
    } else if (!ok) {
      _activeOnFinished = null;
    }
    return ok;
  }

  Future<void> stop() async {
    _speakToken++;
    _autoDoneTimer?.cancel();
    _autoDoneTimer = null;
    _activeOnFinished = null;
    if (kIsWeb) {
      await stopWebTts();
      return;
    }
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Ignore on unsupported / headless platforms.
    } on PlatformException {
      // Ignore native stop errors.
    }
  }

  Future<bool> isAvailable() async {
    if (kIsWeb) {
      return isWebTtsAvailable();
    }
    try {
      final result = await _channel.invokeMethod<bool>('isAvailable');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

final voiceCoachProvider = Provider<VoiceCoachService>((ref) {
  final s = VoiceCoachService();
  ref.onDispose(s.stop);
  return s;
});
