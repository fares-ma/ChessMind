import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class VoiceCoachService {
  VoiceCoachService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.chessmind.chessmind/tts');

  final MethodChannel _channel;

  Future<bool> speak(
    String text, {
    required bool isArabic,
    double rate = 0.96,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    try {
      final result = await _channel.invokeMethod<bool>('speak', <String, Object>{
        'text': trimmed,
        'lang': isArabic ? 'ar' : 'en-US',
        'rate': rate.clamp(0.25, 2.0),
      });
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Ignore on unsupported / headless platforms.
    } on PlatformException {
      // Ignore native stop errors.
    }
  }

  Future<bool> isAvailable() async {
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
