import 'dart:typed_data';
import 'dart:ui';

/// One gapless segment of a Web Audio sequence.
class WebAudioSegment {
  const WebAudioSegment({
    required this.cacheKey,
    required this.validSamples,
    required this.leadingJunk,
    required this.sourceRate,
    this.gapAfterSec = 0,
  });

  final String cacheKey;
  final int validSamples;
  final int leadingJunk;
  final int sourceRate;
  final double gapAfterSec;
}

/// Non-web stub: Web Audio is unavailable, callers fall back to audioplayers.
class WebAudioEngine {
  WebAudioEngine._();

  static final WebAudioEngine instance = WebAudioEngine._();

  bool get isSupported => false;
  bool get isRunning => false;
  String get state => 'unsupported';

  void installUnlockListeners() {}

  Future<bool> ensureBuffer(String cacheKey, Future<Uint8List> Function() loadBytes) async =>
      false;

  bool hasBuffer(String cacheKey) => false;

  bool playBuffer(String cacheKey, {double volume = 1.0}) => false;

  Future<bool> playSequence(
    List<WebAudioSegment> segments, {
    double volume = 1.0,
    VoidCallback? onEnded,
  }) async =>
      false;

  void stopSequence() {}

  Map<String, Object?> debugInfo() => const {'supported': false};
}
