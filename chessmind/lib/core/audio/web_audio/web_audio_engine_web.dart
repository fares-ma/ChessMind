import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'dart:ui';

@JS('AudioContext')
extension type _Ctx._(JSObject _) implements JSObject {
  external factory _Ctx();
  external String get state;
  external double get currentTime;
  external double get sampleRate;
  external JSObject get destination;
  external JSPromise<JSAny?> resume();
  external JSPromise<_Buf> decodeAudioData(JSArrayBuffer data);
  external _Src createBufferSource();
  external _Gain createGain();
  external _Buf createBuffer(int channels, int length, double sampleRate);
}

/// Used only to decode before the first user gesture: creating a real
/// `AudioContext` that early makes Chrome log an autoplay warning.
@JS('OfflineAudioContext')
extension type _OfflineCtx._(JSObject _) implements JSObject {
  external factory _OfflineCtx(int channels, int length, double sampleRate);
  external JSPromise<_Buf> decodeAudioData(JSArrayBuffer data);
}

extension type _Buf._(JSObject _) implements JSObject {
  external double get duration;
  external int get length;
}

extension type _Param._(JSObject _) implements JSObject {
  external set value(double v);
}

extension type _Gain._(JSObject _) implements JSObject {
  external _Param get gain;
  external JSAny? connect(JSObject destination);
  external void disconnect();
}

extension type _Src._(JSObject _) implements JSObject {
  external set buffer(_Buf? value);
  external JSAny? connect(JSObject destination);
  external void disconnect();
  external void start(double when, double offset, double duration);
  external void stop(double when);
  external set onended(JSFunction? callback);
}

/// One gapless segment of a Web Audio sequence.
class WebAudioSegment {
  const WebAudioSegment({
    required this.cacheKey,
    required this.validSamples,
    required this.leadingJunk,
    required this.sourceRate,
    this.gapAfterSec = 0,
  });

  /// Buffer cache key (already loaded with [WebAudioEngine.ensureBuffer]).
  final String cacheKey;

  /// Gapless length of the clip in source samples (LAME-tag accurate).
  final int validSamples;

  /// Encoder + decoder delay to skip when the browser did not trim it.
  final int leadingJunk;

  /// Sample rate of the source clip (44100).
  final int sourceRate;

  /// Silence inserted after this segment (sentence pause).
  final double gapAfterSec;
}

/// Web Audio API engine (works with dart2js and dart2wasm).
///
/// * Browsers start an `AudioContext` suspended until a user gesture; we
///   install capture-phase `pointerdown`/`touchend`/`keydown` listeners on the
///   window that resume it on the very first gesture (autoplay unlock, also
///   required by iOS Safari), so the first SFX / narration is never lost.
/// * SFX buffers are decoded once and played through fresh
///   `AudioBufferSourceNode`s: zero latency and true polyphony.
/// * Review narration clips are scheduled back-to-back on the audio clock
///   with sample-accurate trimming of the MP3 encoder delay/padding, which is
///   what makes the concatenated sentence seamless (no gaps, no clicks).
class WebAudioEngine {
  WebAudioEngine._();

  static final WebAudioEngine instance = WebAudioEngine._();

  _Ctx? _ctx;
  _OfflineCtx? _offline;
  bool _unlockInstalled = false;
  final LinkedHashMap<String, _Buf> _buffers = LinkedHashMap();
  final Map<String, Future<bool>> _pending = {};
  final List<_Src> _sequence = [];
  _Gain? _sequenceGain;
  int _sequenceToken = 0;
  int _sfxPlayed = 0;
  int _sequencesPlayed = 0;
  int _decodeFailures = 0;
  String _lastSequence = '';
  static const int _maxBuffers = 600;

  bool get isSupported {
    try {
      return globalContext.has('AudioContext');
    } catch (_) {
      return false;
    }
  }

  _Ctx? _ensureCtx() {
    if (_ctx != null) return _ctx;
    if (!isSupported) return null;
    try {
      _ctx = _Ctx();
    } catch (_) {
      _ctx = null;
    }
    return _ctx;
  }

  String get state => _ctx?.state ?? 'none';

  bool get isRunning => _ctx?.state == 'running';

  bool _sawGesture = false;
  bool _publishedRunning = false;

  /// True once the page had a user gesture (sticky activation), so a new
  /// `AudioContext` starts in the running state without autoplay warnings.
  bool get _userActivated {
    if (_sawGesture) return true;
    try {
      final nav = globalContext['navigator'];
      if (nav == null || !nav.isA<JSObject>()) return false;
      final ua = (nav as JSObject)['userActivation'];
      if (ua == null || !ua.isA<JSObject>()) return false;
      final active = (ua as JSObject)['hasBeenActive'];
      return active != null && active.isA<JSBoolean>() && (active as JSBoolean).toDart;
    } catch (_) {
      return false;
    }
  }

  void _unlockFromGesture() {
    _sawGesture = true;
    final c = _ensureCtx();
    if (c == null) return;
    if (c.state == 'running') {
      if (!_publishedRunning) {
        _publishedRunning = true;
        _publish();
      }
      return;
    }
    try {
      c.resume();
      // iOS Safari only unlocks after a buffer is started inside the gesture.
      final src = c.createBufferSource();
      src.buffer = c.createBuffer(1, 1, c.sampleRate);
      src.connect(c.destination);
      src.start(0, 0, 0);
    } catch (_) {}
    _publish();
  }

  /// Installs the one-time autoplay unlock listeners (idempotent).
  void installUnlockListeners() {
    if (_unlockInstalled || !isSupported) return;
    _unlockInstalled = true;
    try {
      final handler = ((JSAny? _) => _unlockFromGesture()).toJS;
      for (final type in const ['pointerdown', 'touchend', 'keydown', 'mousedown']) {
        globalContext.callMethod('addEventListener'.toJS, type.toJS, handler, true.toJS);
      }
    } catch (_) {}
    _publish();
  }

  bool hasBuffer(String cacheKey) => _buffers.containsKey(cacheKey);

  /// Decodes and caches [cacheKey] once. Returns false when decoding fails.
  Future<bool> ensureBuffer(
    String cacheKey,
    Future<Uint8List> Function() loadBytes,
  ) {
    if (_buffers.containsKey(cacheKey)) return Future.value(true);
    return _pending.putIfAbsent(cacheKey, () async {
      try {
        if (!isSupported) return false;
        final bytes = await loadBytes();
        final data = Uint8List.fromList(bytes).buffer.toJS;
        final c = _ctx;
        final _Buf buf;
        if (c != null) {
          buf = await c.decodeAudioData(data).toDart;
        } else {
          final off = _offline ??= _OfflineCtx(1, 1, 44100);
          buf = await off.decodeAudioData(data).toDart;
        }
        _buffers[cacheKey] = buf;
        if (_buffers.length > _maxBuffers) {
          final victim = _buffers.keys.firstWhere(
            (k) => !k.startsWith('sfx:'),
            orElse: () => _buffers.keys.first,
          );
          _buffers.remove(victim);
        }
        return true;
      } catch (_) {
        _decodeFailures++;
        return false;
      } finally {
        _pending.remove(cacheKey);
        _publish();
      }
    });
  }

  /// Plays a cached buffer once (polyphonic). False when not playable yet.
  bool playBuffer(String cacheKey, {double volume = 1.0}) {
    final buf = _buffers[cacheKey];
    if (buf == null) return false;
    // After the first gesture (sticky activation) a new context starts
    // running, so it is safe to create it lazily here.
    final c = _ctx ?? (_userActivated ? _ensureCtx() : null);
    if (c == null) return false;
    if (c.state != 'running') {
      try {
        c.resume();
      } catch (_) {}
      if (c.state == 'suspended') return false;
    }
    try {
      final gain = c.createGain();
      gain.gain.value = volume.clamp(0.0, 1.0);
      gain.connect(c.destination);
      final src = c.createBufferSource();
      src.buffer = buf;
      src.connect(gain);
      src.onended = ((JSAny? _) {
        try {
          src.disconnect();
          gain.disconnect();
        } catch (_) {}
      }).toJS;
      src.start(0, 0, buf.duration);
      _sfxPlayed++;
      _publish();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Schedules [segments] back-to-back (sample accurate). Returns false when
  /// the context is locked or a buffer is missing (caller falls back).
  Future<bool> playSequence(
    List<WebAudioSegment> segments, {
    double volume = 1.0,
    VoidCallback? onEnded,
  }) async {
    stopSequence();
    final token = _sequenceToken;
    final c = _ctx ?? (_userActivated ? _ensureCtx() : null);
    if (c == null || segments.isEmpty) return false;
    if (c.state != 'running') {
      try {
        await c.resume().toDart.timeout(const Duration(milliseconds: 300));
      } catch (_) {}
      if (token != _sequenceToken) return false;
      if (c.state != 'running') return false;
    }
    if (segments.any((s) => !_buffers.containsKey(s.cacheKey))) return false;
    try {
      final gain = c.createGain();
      gain.gain.value = volume.clamp(0.0, 1.0);
      gain.connect(c.destination);
      _sequenceGain = gain;
      var t = c.currentTime + 0.06;
      final plan = <String>[];
      for (var i = 0; i < segments.length; i++) {
        final s = segments[i];
        final buf = _buffers[s.cacheKey]!;
        final valid = s.validSamples / s.sourceRate;
        final junk = s.leadingJunk / s.sourceRate;
        // Browsers differ: some apply the LAME gapless tag, some do not.
        final extra = buf.duration - valid;
        final offset = extra >= junk - 0.0015 ? junk : 0.0;
        final dur = (buf.duration - offset) < valid ? (buf.duration - offset) : valid;
        if (dur <= 0) continue;
        final src = c.createBufferSource();
        src.buffer = buf;
        src.connect(gain);
        src.start(t, offset, dur);
        _sequence.add(src);
        plan.add('${s.cacheKey}@${offset.toStringAsFixed(4)}+${dur.toStringAsFixed(3)}');
        t += dur + s.gapAfterSec;
      }
      if (_sequence.isEmpty) return false;
      final last = _sequence.last;
      last.onended = ((JSAny? _) {
        if (token != _sequenceToken) return;
        _releaseSequence();
        onEnded?.call();
      }).toJS;
      _sequencesPlayed++;
      _lastSequence = plan.join(' | ');
      _publish();
      return true;
    } catch (_) {
      _releaseSequence();
      return false;
    }
  }

  void _releaseSequence() {
    for (final s in _sequence) {
      try {
        s.onended = null;
        s.disconnect();
      } catch (_) {}
    }
    _sequence.clear();
    try {
      _sequenceGain?.disconnect();
    } catch (_) {}
    _sequenceGain = null;
  }

  /// Stops the current narration sequence immediately.
  void stopSequence() {
    _sequenceToken++;
    for (final s in _sequence) {
      try {
        s.onended = null;
        s.stop(0);
      } catch (_) {}
    }
    _releaseSequence();
  }

  Map<String, Object?> debugInfo() => {
        'supported': isSupported,
        'state': state,
        'unlockInstalled': _unlockInstalled,
        'buffers': _buffers.length,
        'sfxPlayed': _sfxPlayed,
        'sequencesPlayed': _sequencesPlayed,
        'decodeFailures': _decodeFailures,
        'lastSequence': _lastSequence,
      };

  /// Exposes engine stats as `window.__cmAudio` (JSON) for QA in the browser.
  void _publish() {
    try {
      globalContext.setProperty('__cmAudio'.toJS, jsonEncode(debugInfo()).toJS);
    } catch (_) {}
  }
}
