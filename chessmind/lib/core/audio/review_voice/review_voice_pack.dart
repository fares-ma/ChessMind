import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// One phrase clip of a review voice pack.
///
/// Mirrors one entry of `assets/audio/review_voice/<lang>/index.json`:
/// `"<key>": [fileId, samples, encoderDelay, padding]`.
///
/// * `samples` is the gapless PCM length (44.1 kHz) of the clip:
///   `mp3Frames * 1152 - encoderDelay - padding` (verified against all 3013
///   Lotus clips, see `_build/build_review_voice.py`).
/// * `encoderDelay` / `padding` come from the clip's LAME tag; a decoder that
///   does not apply them outputs `encoderDelay + 529` leading junk samples.
class ReviewVoiceClip {
  const ReviewVoiceClip({
    required this.fileId,
    required this.samples,
    this.encoderDelay = 576,
    this.padding = 0,
  });

  final int fileId;
  final int samples;
  final int encoderDelay;
  final int padding;

  /// Decoder delay added by every MPEG Layer III decoder (in samples).
  static const int decoderDelay = 529;

  /// Leading samples to skip when the decoder did not apply the LAME tag.
  int get leadingJunk => encoderDelay + decoderDelay;

  String fileName() => '${fileId.toString().padLeft(4, '0')}.mp3';
}

/// A parsed review voice pack (English = imported Lotus Chess 4.0.6 phrase
/// pack, Arabic = ChessMind's own offline-rendered pack).
class ReviewVoicePack {
  ReviewVoicePack({
    required this.lang,
    required this.rate,
    required this.clips,
    this.pause,
    this.source = '',
  });

  /// Pack language folder (`en` / `ar` / `ar_eg`).
  final String lang;

  /// Sample rate of every clip (44100).
  final int rate;
  final Map<String, ReviewVoiceClip> clips;

  /// Short silence clip used between sentences.
  final ReviewVoiceClip? pause;

  /// Provenance (`lotus_chess_4.0.6` / `chessmind_generated`).
  final String source;

  static const String assetRoot = 'assets/audio/review_voice';

  static String indexAsset(String lang) => '$assetRoot/$lang/index.json';

  String assetPath(ReviewVoiceClip clip) => '$assetRoot/$lang/${clip.fileName()}';

  bool has(String key) => clips.containsKey(key);

  ReviewVoiceClip? operator [](String key) => clips[key];

  double secondsOf(ReviewVoiceClip clip) => clip.samples / rate;

  static ReviewVoiceClip? _clipFrom(Object? raw) {
    if (raw is! List || raw.length < 2) return null;
    final id = raw[0];
    final samples = raw[1];
    if (id is! num || samples is! num) return null;
    return ReviewVoiceClip(
      fileId: id.toInt(),
      samples: samples.toInt(),
      encoderDelay: raw.length > 2 && raw[2] is num ? (raw[2] as num).toInt() : 576,
      padding: raw.length > 3 && raw[3] is num ? (raw[3] as num).toInt() : 0,
    );
  }

  /// Parses an `index.json` document. Throws [FormatException] when invalid.
  static ReviewVoicePack parse(String jsonText, {String? lang}) {
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('review voice index must be an object');
    }
    final rawClips = decoded['clips'];
    if (rawClips is! Map<String, dynamic>) {
      throw const FormatException('review voice index has no clips');
    }
    final clips = <String, ReviewVoiceClip>{};
    rawClips.forEach((key, value) {
      final clip = _clipFrom(value);
      if (clip != null) clips[key] = clip;
    });
    return ReviewVoicePack(
      lang: lang ?? (decoded['lang'] as String? ?? 'en'),
      rate: (decoded['rate'] as num?)?.toInt() ?? 44100,
      clips: clips,
      pause: _clipFrom(decoded['pause']),
      source: decoded['source'] as String? ?? '',
    );
  }

  static final Map<String, Future<ReviewVoicePack?>> _cache = {};

  /// Loads (once) and caches the pack of [lang]; null when the pack is absent.
  static Future<ReviewVoicePack?> load(String lang, {AssetBundle? bundle}) {
    return _cache.putIfAbsent(lang, () async {
      try {
        final text = await (bundle ?? rootBundle).loadString(indexAsset(lang));
        return parse(text, lang: lang);
      } catch (_) {
        // Do not cache a failure (e.g. a flaky network on Web): retry later.
        Future<void>.delayed(Duration.zero, () => _cache.remove(lang));
        return null;
      }
    });
  }

  /// Test hook: forget cached packs.
  static void clearCache() => _cache.clear();
}

/// MP3 helpers used to concatenate clips into one gap-free stream.
class Mp3Frames {
  const Mp3Frames._();

  static const List<int> _v1l3Kbps = [
    0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0,
  ];
  static const List<int> _v2l3Kbps = [
    0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0,
  ];
  static const Map<int, List<int>> _rates = {
    3: [44100, 48000, 32000], // MPEG-1
    2: [22050, 24000, 16000], // MPEG-2
    0: [11025, 12000, 8000], // MPEG-2.5
  };

  /// Size of a leading ID3v2 tag (0 when absent).
  static int id3Size(Uint8List b) {
    if (b.length < 10 || b[0] != 0x49 || b[1] != 0x44 || b[2] != 0x33) return 0;
    final size = ((b[6] & 0x7F) << 21) |
        ((b[7] & 0x7F) << 14) |
        ((b[8] & 0x7F) << 7) |
        (b[9] & 0x7F);
    final footer = (b[5] & 0x10) != 0 ? 10 : 0;
    return 10 + size + footer;
  }

  /// Byte length of the Layer III frame starting at [i], or 0 if no frame.
  static int frameLength(Uint8List b, int i) {
    if (i + 4 > b.length) return 0;
    if (b[i] != 0xFF || (b[i + 1] & 0xE0) != 0xE0) return 0;
    final version = (b[i + 1] >> 3) & 0x03; // 3 = MPEG1, 2 = MPEG2, 0 = 2.5
    final layer = (b[i + 1] >> 1) & 0x03; // 1 = Layer III
    if (layer != 1 || version == 1) return 0;
    final bitrateIdx = (b[i + 2] >> 4) & 0x0F;
    final rateIdx = (b[i + 2] >> 2) & 0x03;
    if (rateIdx == 3) return 0;
    final pad = (b[i + 2] >> 1) & 0x01;
    final kbps = version == 3 ? _v1l3Kbps[bitrateIdx] : _v2l3Kbps[bitrateIdx];
    if (kbps == 0) return 0;
    final rate = _rates[version]![rateIdx];
    final coeff = version == 3 ? 144 : 72;
    return (coeff * kbps * 1000) ~/ rate + pad;
  }

  /// Whether the frame at [i] is a Xing/Info (VBR/gapless) header frame.
  static bool isXingFrame(Uint8List b, int i, int len) {
    final end = (i + len).clamp(0, b.length);
    for (var j = i + 4; j + 4 <= end && j < i + 48; j++) {
      final isInfo = b[j] == 0x49 && b[j + 1] == 0x6E && b[j + 2] == 0x66 && b[j + 3] == 0x6F;
      final isXing = b[j] == 0x58 && b[j + 1] == 0x69 && b[j + 2] == 0x6E && b[j + 3] == 0x67;
      if (isInfo || isXing) return true;
    }
    return false;
  }

  /// Returns only the audio frames of an MP3 file: the ID3v2 tag and the
  /// Xing/Info header frame are dropped, so several clips can be appended
  /// into one valid CBR stream without the decoder stopping or re-syncing at
  /// a mid-stream tag (which is what causes clicks/gaps).
  static Uint8List audioFrames(Uint8List file) {
    var i = id3Size(file);
    if (i >= file.length) return Uint8List(0);
    final first = frameLength(file, i);
    if (first > 0 && isXingFrame(file, i, first)) {
      i += first;
    }
    var end = file.length;
    // Drop a trailing ID3v1 tag if present.
    if (end - i >= 128 &&
        file[end - 128] == 0x54 &&
        file[end - 127] == 0x41 &&
        file[end - 126] == 0x47) {
      end -= 128;
    }
    return Uint8List.sublistView(file, i, end);
  }

  /// Counts the Layer III frames of [frames] (as produced by [audioFrames]).
  static int countFrames(Uint8List frames) {
    var i = 0;
    var n = 0;
    while (i < frames.length) {
      final len = frameLength(frames, i);
      if (len <= 0) break;
      n++;
      i += len;
    }
    return n;
  }

  /// Concatenates the audio frames of several MP3 clips (same format).
  static Uint8List concat(Iterable<Uint8List> files) {
    final builder = BytesBuilder(copy: false);
    for (final f in files) {
      builder.add(audioFrames(f));
    }
    return builder.toBytes();
  }
}
