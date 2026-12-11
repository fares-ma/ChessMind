import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui';

@JS('SpeechSynthesisUtterance')
extension type _JsUtterance._(JSObject _) implements JSObject {
  external factory _JsUtterance(String text);
  external set lang(String value);
  external set rate(double value);
  external set volume(double value);
  external set voice(JSObject? value);
  external set onend(JSFunction? callback);
  external set onerror(JSFunction? callback);
}

JSObject? _pickPreferredVoice(JSObject synthObj, bool isArabic) {
  try {
    final voicesAny = synthObj.callMethod('getVoices'.toJS);
    if (voicesAny == null || !voicesAny.isA<JSArray>()) return null;
    final list = (voicesAny as JSArray).toDart;
    JSObject? fallback;
    JSObject? preferred;
    for (final item in list) {
      if (item == null || !item.isA<JSObject>()) continue;
      final v = item as JSObject;
      final langProp = v['lang'];
      final lang = langProp != null && langProp.isA<JSString>()
          ? (langProp as JSString).toDart.toLowerCase()
          : '';
      final nameProp = v['name'];
      final name = nameProp != null && nameProp.isA<JSString>()
          ? (nameProp as JSString).toDart.toLowerCase()
          : '';
      if (isArabic) {
        if (lang.startsWith('ar-sa')) {
          return v;
        }
        if (lang.startsWith('ar-eg') ||
            (lang.startsWith('ar') && name.contains('natural'))) {
          preferred ??= v;
        }
        if (lang.startsWith('ar')) {
          fallback ??= v;
        }
      } else {
        if (lang.startsWith('en-us') &&
            (name.contains('natural') || name.contains('google') || name.contains('andrew'))) {
          return v;
        }
        if (lang.startsWith('en-us')) preferred ??= v;
        if (lang.startsWith('en')) fallback ??= v;
      }
    }
    return preferred ?? fallback;
  } catch (_) {
    return null;
  }
}

Future<bool> speakWebTts(
  String text, {
  required bool isArabic,
  required double rate,
  double volume = 1.0,
  VoidCallback? onFinished,
}) async {
  try {
    if (!globalContext.has('speechSynthesis') ||
        !globalContext.has('SpeechSynthesisUtterance')) {
      return false;
    }
    final synth = globalContext['speechSynthesis'];
    if (synth == null || !synth.isA<JSObject>()) return false;
    final synthObj = synth as JSObject;
    synthObj.callMethod('cancel'.toJS);
    final utt = _JsUtterance(text);
    utt.lang = isArabic ? 'ar-SA' : 'en-US';
    utt.rate = rate.clamp(0.25, 2.0);
    utt.volume = volume.clamp(0.0, 1.0);
    final chosen = _pickPreferredVoice(synthObj, isArabic);
    if (chosen != null) {
      utt.voice = chosen;
    }
    if (onFinished != null) {
      var notified = false;
      void completeOnce() {
        if (notified) return;
        notified = true;
        onFinished();
      }
      utt.onend = ((JSAny? _) => completeOnce()).toJS;
      utt.onerror = ((JSAny? _) => completeOnce()).toJS;
    }
    synthObj.callMethod('speak'.toJS, utt);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> stopWebTts() async {
  try {
    if (!globalContext.has('speechSynthesis')) return;
    final synth = globalContext['speechSynthesis'];
    if (synth != null && synth.isA<JSObject>()) {
      (synth as JSObject).callMethod('cancel'.toJS);
    }
  } catch (_) {}
}

Future<bool> isWebTtsAvailable() async {
  try {
    return globalContext.has('speechSynthesis') &&
        globalContext.has('SpeechSynthesisUtterance');
  } catch (_) {
    return false;
  }
}
