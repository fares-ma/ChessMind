import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'audio_mix.dart';
import 'chess_sound_service.dart';
import 'review_voice/narration_script.dart';
import 'review_voice/review_voice_pack.dart';
import 'review_voice/review_voice_player.dart';
import 'web_audio/web_audio_engine.dart';
import 'voice_coach_stub.dart'
    if (dart.library.js_interop) 'voice_coach_web.dart';

/// How a new narration treats a voice cue that is currently playing.
enum CuePolicy {
  /// Stop the cue right away (user-initiated narration: tap / step).
  interrupt,

  /// Let the cue finish first (automatic narration, e.g. a lesson's first
  /// step after the "lesson start" greeting) — nothing is cut off.
  waitForCue,
}

/// The single narration channel of the app (one voice at a time).
///
/// * Device TTS (Android `TextToSpeech` via MethodChannel, Web Speech API) as
///   fallback and for free-form coach answers.
/// * Voiced game review: bundled offline phrase clips (`en`, `ar`, `ar_eg`)
///   concatenated seamlessly by [ReviewVoicePlayer], with TTS fallback.
///
/// Every new narration cancels the previous one (token based), so narrations
/// never overlap; while a narration is active, coach cue clips are suppressed
/// (see [ChessSoundService]).
class VoiceCoachService {
  VoiceCoachService({MethodChannel? channel, ReviewVoicePlayer? clipPlayer})
      : _channel = channel ?? const MethodChannel('com.chessmind.chessmind/tts'),
        _clips = clipPlayer ?? ReviewVoicePlayer() {
    if (kIsWeb) WebAudioEngine.instance.installUnlockListeners();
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
  final ReviewVoicePlayer _clips;
  Timer? _autoDoneTimer;
  VoidCallback? _activeOnFinished;
  int _speakToken = 0;
  int _activeToken = -1;

  /// True while a narration (TTS or clips) is playing.
  bool get isNarrating => _activeToken == _speakToken && _activeToken >= 0;

  void _completeActive([int? expectedToken]) {
    if (expectedToken != null && expectedToken != _speakToken) return;
    _autoDoneTimer?.cancel();
    _autoDoneTimer = null;
    _activeToken = -1;
    ChessSoundService.setNarrationActive(false);
    final cb = _activeOnFinished;
    _activeOnFinished = null;
    cb?.call();
  }

  /// Claims the voice bus for a new narration and returns its token.
  Future<int?> _begin(CuePolicy cuePolicy, VoidCallback? onFinished) async {
    final token = ++_speakToken;
    _autoDoneTimer?.cancel();
    _autoDoneTimer = null;
    _activeOnFinished = null;
    // Block cues immediately so nothing starts while we prepare.
    ChessSoundService.setNarrationActive(true);
    await _stopOutputs();
    if (cuePolicy == CuePolicy.waitForCue) {
      await ChessSoundService.waitForActiveCue();
    } else {
      await ChessSoundService.stopAllVoiceClips();
    }
    if (token != _speakToken) return null;
    _activeToken = token;
    _activeOnFinished = onFinished;
    return token;
  }

  void _fail(int token) {
    if (token != _speakToken) return;
    _activeOnFinished = null;
    _activeToken = -1;
    ChessSoundService.setNarrationActive(false);
  }

  Future<void> _stopOutputs() async {
    await _clips.stop();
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

  /// Speaks [text] with the device TTS voice.
  Future<bool> speak(
    String text, {
    required bool isArabic,
    double rate = 0.96,
    VoidCallback? onFinished,
    CuePolicy cuePolicy = CuePolicy.interrupt,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    final token = await _begin(cuePolicy, onFinished);
    if (token == null) return false;
    return _speakTts(trimmed, isArabic: isArabic, rate: rate, token: token);
  }

  Future<bool> _speakTts(
    String trimmed, {
    required bool isArabic,
    required double rate,
    required int token,
  }) async {
    final volume = AudioMix.voiceVolume;
    bool ok = false;
    if (kIsWeb) {
      ok = await speakWebTts(
        trimmed,
        isArabic: isArabic,
        rate: rate,
        volume: volume,
        onFinished: () => _completeActive(token),
      );
    } else {
      try {
        final result = await _channel.invokeMethod<bool>('speak', <String, Object>{
          'text': trimmed,
          'lang': isArabic ? 'ar-SA' : 'en-US',
          'rate': rate.clamp(0.25, 2.0),
          'volume': volume,
        });
        ok = result ?? false;
      } on MissingPluginException {
        ok = false;
      } on PlatformException {
        ok = false;
      }
    }

    if (token != _speakToken) return false;

    if (ok) {
      // Safety net in case platform TTS fails to emit onFinished; it also
      // releases the voice bus for cue clips.
      final charsPerSec = isArabic ? 10.0 : 12.0;
      final estMs = ((trimmed.length / charsPerSec) * 1000 / rate.clamp(0.5, 2.0))
          .round()
          .clamp(1800, 30000);
      _autoDoneTimer?.cancel();
      _autoDoneTimer = Timer(
        Duration(milliseconds: estMs),
        () => _completeActive(token),
      );
    } else {
      _fail(token);
    }
    return ok;
  }

  /// Voiced game review: plays [script] from the offline phrase pack of its
  /// language (seamless clip concatenation). Falls back to TTS of the
  /// caption when the pack cannot voice it (missing pack / clips / decoder).
  Future<bool> speakNarration(
    NarrationScript script, {
    VoidCallback? onFinished,
    CuePolicy cuePolicy = CuePolicy.interrupt,
    bool ttsFallback = true,
  }) async {
    if (script.isEmpty) return false;
    final token = await _begin(cuePolicy, onFinished);
    if (token == null) return false;
    var pack = await ReviewVoicePack.load(script.lang);
    if (pack == null && script.lang == 'ar_eg') {
      pack = await ReviewVoicePack.load('ar');
    }
    if (token != _speakToken) return false;
    if (pack != null && script.voicedLines.isNotEmpty) {
      final ok = await _clips.play(
        pack,
        script.lines,
        volume: AudioMix.voiceVolume,
        onDone: () => _completeActive(token),
      );
      if (token != _speakToken) return false;
      if (ok) return true;
    }
    if (!ttsFallback) {
      _fail(token);
      return false;
    }
    final text = script.voicedLines.isNotEmpty ? script.voicedText : script.text;
    if (text.trim().isEmpty) {
      _fail(token);
      return false;
    }
    return _speakTts(text.trim(), isArabic: script.isArabic, rate: 0.96, token: token);
  }

  /// Warms the clip cache of an upcoming narration (no sound).
  Future<void> prefetchNarration(NarrationScript script) async {
    if (script.voicedLines.isEmpty) return;
    var pack = await ReviewVoicePack.load(script.lang);
    if (pack == null && script.lang == 'ar_eg') {
      pack = await ReviewVoicePack.load('ar');
    }
    if (pack == null) return;
    await _clips.prefetch(pack, script.lines);
  }

  /// Stops every narration and (by default) any coach cue clip.
  Future<void> stop({bool includeCues = true}) async {
    _speakToken++;
    _autoDoneTimer?.cancel();
    _autoDoneTimer = null;
    _activeOnFinished = null;
    _activeToken = -1;
    ChessSoundService.setNarrationActive(false);
    if (includeCues) {
      await ChessSoundService.stopAllVoiceClips();
    }
    await _stopOutputs();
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
