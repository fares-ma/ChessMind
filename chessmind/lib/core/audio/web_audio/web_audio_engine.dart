/// Web Audio engine (autoplay unlock, zero-latency SFX, gapless clip
/// sequences). On non-web platforms a stub reports `isSupported == false`.
library;

export 'web_audio_engine_stub.dart'
    if (dart.library.js_interop) 'web_audio_engine_web.dart';
