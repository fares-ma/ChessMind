import 'dart:async';
import 'dart:collection';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../platform/platform_compat.dart';
import '../web_audio/web_audio_engine.dart';
import 'narration_script.dart';
import 'review_voice_pack.dart';

/// One clip of a planned narration.
class ReviewVoiceItem {
  const ReviewVoiceItem(this.key, this.clip, {this.pauseAfter = false});

  final String key;
  final ReviewVoiceClip clip;

  /// Sentence boundary: a short pause follows this clip.
  final bool pauseAfter;
}

/// Plays a narration made of review-voice clips as ONE seamless utterance.
///
/// * Web: clips are decoded with the Web Audio API and scheduled back-to-back
///   on the audio clock, trimming each clip to its gapless length using the
///   LAME delay/padding from the pack index (no gaps, no clicks).
/// * Android / iOS / macOS / Linux: the MPEG frames of all clips (ID3 tag and
///   Xing/Info frame stripped) are concatenated into one CBR stream played
///   with a single [BytesSource]; there is no player switch between clips, so
///   nothing can be cut off or overlap.
/// * Fallback (e.g. Windows, where byte sources are unsupported): clips are
///   played one after the other with a single player.
class ReviewVoicePlayer {
  ReviewVoicePlayer({this.bundle});

  /// Asset bundle override (tests); defaults to [rootBundle].
  final AssetBundle? bundle;
  AudioPlayer? _player;
  StreamSubscription<void>? _completeSub;
  Timer? _safetyTimer;
  int _token = 0;
  bool _playing = false;

  final LinkedHashMap<String, Uint8List> _bytes = LinkedHashMap();
  static const int _maxCachedClips = 400;

  bool get isPlaying => _playing;

  /// Maps voiced narration lines to pack clips (pause after each sentence
  /// except the last one).
  static List<ReviewVoiceItem> plan(ReviewVoicePack pack, List<NarrationLine> lines) {
    final items = <ReviewVoiceItem>[];
    final voiced = lines.where((l) => l.voiced).toList();
    for (var i = 0; i < voiced.length; i++) {
      final keys = voiced[i].keys;
      for (var j = 0; j < keys.length; j++) {
        final clip = pack[keys[j]];
        if (clip == null) continue;
        items.add(ReviewVoiceItem(
          keys[j],
          clip,
          pauseAfter: j == keys.length - 1 && i < voiced.length - 1,
        ));
      }
    }
    return items;
  }

  /// Total spoken duration of [items] in seconds (pauses included).
  static double durationOf(ReviewVoicePack pack, List<ReviewVoiceItem> items) {
    final pause = pack.pause != null ? pack.secondsOf(pack.pause!) : 0.16;
    var total = 0.0;
    for (final it in items) {
      total += pack.secondsOf(it.clip);
      if (it.pauseAfter) total += pause;
    }
    return total;
  }

  Future<Uint8List> _load(String asset) async {
    final hit = _bytes.remove(asset);
    if (hit != null) {
      _bytes[asset] = hit; // LRU touch
      return hit;
    }
    final data = await (bundle ?? rootBundle).load(asset);
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    _bytes[asset] = bytes;
    while (_bytes.length > _maxCachedClips) {
      _bytes.remove(_bytes.keys.first);
    }
    return bytes;
  }

  String _webKey(ReviewVoicePack pack, ReviewVoiceClip clip) => 'rv:${pack.lang}/${clip.fileId}';

  /// Loads (and on Web decodes) the clips ahead of time.
  Future<void> prefetch(ReviewVoicePack pack, List<NarrationLine> lines) async {
    final items = plan(pack, lines);
    try {
      if (kIsWeb && WebAudioEngine.instance.isSupported) {
        await Future.wait(items.map((it) => WebAudioEngine.instance
            .ensureBuffer(_webKey(pack, it.clip), () => _load(pack.assetPath(it.clip)))));
      } else {
        await Future.wait(items.map((it) => _load(pack.assetPath(it.clip))));
      }
    } catch (_) {}
  }

  /// Plays [lines] (only the voiced ones). Returns false when nothing could
  /// be played; [onDone] fires once when the narration ends naturally.
  Future<bool> play(
    ReviewVoicePack pack,
    List<NarrationLine> lines, {
    required double volume,
    VoidCallback? onDone,
  }) async {
    await stop();
    final token = _token;
    final items = plan(pack, lines);
    if (items.isEmpty || isFlutterTestEnv) return false;
    _playing = true;

    void finish() {
      if (token != _token || !_playing) return;
      _playing = false;
      _safetyTimer?.cancel();
      _completeSub?.cancel();
      onDone?.call();
    }

    final expected = durationOf(pack, items);
    _safetyTimer = Timer(
      Duration(milliseconds: ((expected + 2.5) * 1000).round()),
      finish,
    );

    try {
      if (kIsWeb && WebAudioEngine.instance.isSupported) {
        final engine = WebAudioEngine.instance;
        final loaded = await Future.wait(items.map((it) =>
            engine.ensureBuffer(_webKey(pack, it.clip), () => _load(pack.assetPath(it.clip)))));
        if (token != _token) return false;
        if (loaded.every((ok) => ok)) {
          final gap = pack.pause != null ? pack.secondsOf(pack.pause!) : 0.16;
          final started = await engine.playSequence(
            [
              for (final it in items)
                WebAudioSegment(
                  cacheKey: _webKey(pack, it.clip),
                  validSamples: it.clip.samples,
                  leadingJunk: it.clip.leadingJunk,
                  sourceRate: pack.rate,
                  gapAfterSec: it.pauseAfter ? gap : 0,
                ),
            ],
            volume: volume,
            onEnded: finish,
          );
          if (token != _token) return false;
          if (started) return true;
        }
      }

      if (isIosPlatform) {
        return await _playSequential(pack, items, volume, token, finish);
      }

      // One concatenated MP3 stream.
      final parts = <Uint8List>[];
      Uint8List? pauseBytes;
      for (final it in items) {
        parts.add(await _load(pack.assetPath(it.clip)));
        if (it.pauseAfter && pack.pause != null) {
          pauseBytes ??= await _load(pack.assetPath(pack.pause!));
          parts.add(pauseBytes);
        }
        if (token != _token) return false;
      }
      final stream = Mp3Frames.concat(parts);
      final player = _player ??= AudioPlayer();
      _completeSub = player.onPlayerComplete.listen((_) => finish());
      try {
        await player.play(BytesSource(stream, mimeType: 'audio/mpeg'), volume: volume);
        return token == _token;
      } catch (_) {
        if (token != _token) return false;
        return await _playSequential(pack, items, volume, token, finish);
      }
    } catch (_) {
      if (token == _token) {
        _playing = false;
        _safetyTimer?.cancel();
      }
      return false;
    }
  }

  Future<bool> _playSequential(
    ReviewVoicePack pack,
    List<ReviewVoiceItem> items,
    double volume,
    int token,
    VoidCallback finish,
  ) async {
    final player = _player ??= AudioPlayer();
    await _completeSub?.cancel();
    var index = 0;
    Future<void> next() async {
      if (token != _token) return;
      if (index >= items.length) {
        finish();
        return;
      }
      final it = items[index++];
      final asset = pack.assetPath(it.clip);
      await player.play(
        AssetSource(asset.substring('assets/'.length)),
        volume: volume,
      );
    }

    _completeSub = player.onPlayerComplete.listen((_) => next());
    try {
      await next();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Stops the narration immediately (no callback).
  Future<void> stop() async {
    _token++;
    _playing = false;
    _safetyTimer?.cancel();
    _safetyTimer = null;
    await _completeSub?.cancel();
    _completeSub = null;
    if (kIsWeb) WebAudioEngine.instance.stopSequence();
    try {
      await _player?.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
    try {
      await _player?.dispose();
    } catch (_) {}
    _player = null;
  }
}
