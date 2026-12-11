import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../storage/app_storage.dart';

/// Global output levels of the two audio buses (SFX and voice).
///
/// The values live in static fields so the audio services (created without a
/// `Ref`) can read them on every play; [AudioMixNotifier] keeps them in sync
/// with SharedPreferences and the Settings UI.
class AudioMix {
  const AudioMix._();

  static const String sfxVolumeKey = 'settings_sfx_volume';
  static const String voiceVolumeKey = 'settings_voice_volume';

  static const double defaultSfxVolume = 0.85;
  static const double defaultVoiceVolume = 0.95;

  static double sfxVolume = defaultSfxVolume;
  static double voiceVolume = defaultVoiceVolume;

  static bool _loaded = false;

  static double _clamp(double? v, double fallback) {
    if (v == null || v.isNaN) return fallback;
    return v.clamp(0.0, 1.0).toDouble();
  }

  /// Applies the stored levels from [prefs].
  static void apply(SharedPreferences prefs) {
    sfxVolume = _clamp(prefs.getDouble(sfxVolumeKey), defaultSfxVolume);
    voiceVolume = _clamp(prefs.getDouble(voiceVolumeKey), defaultVoiceVolume);
    _loaded = true;
  }

  /// Loads the stored levels once (cheap after the first call).
  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      apply(await SharedPreferences.getInstance());
    } catch (_) {
      // Headless tests / missing plugin: keep the defaults.
    }
  }

  /// Test hook.
  static void reset() {
    sfxVolume = defaultSfxVolume;
    voiceVolume = defaultVoiceVolume;
    _loaded = false;
  }
}

class AudioMixState {
  const AudioMixState({required this.sfxVolume, required this.voiceVolume});

  final double sfxVolume;
  final double voiceVolume;
}

class AudioMixNotifier extends Notifier<AudioMixState> {
  @override
  AudioMixState build() {
    try {
      AudioMix.apply(ref.watch(sharedPreferencesProvider));
    } catch (_) {}
    return AudioMixState(
      sfxVolume: AudioMix.sfxVolume,
      voiceVolume: AudioMix.voiceVolume,
    );
  }

  void setSfxVolume(double v) {
    AudioMix.sfxVolume = v.clamp(0.0, 1.0).toDouble();
    state = AudioMixState(sfxVolume: AudioMix.sfxVolume, voiceVolume: state.voiceVolume);
    try {
      ref.read(sharedPreferencesProvider).setDouble(AudioMix.sfxVolumeKey, AudioMix.sfxVolume);
    } catch (_) {}
  }

  void setVoiceVolume(double v) {
    AudioMix.voiceVolume = v.clamp(0.0, 1.0).toDouble();
    state = AudioMixState(sfxVolume: state.sfxVolume, voiceVolume: AudioMix.voiceVolume);
    try {
      ref
          .read(sharedPreferencesProvider)
          .setDouble(AudioMix.voiceVolumeKey, AudioMix.voiceVolume);
    } catch (_) {}
  }
}

final audioMixProvider =
    NotifierProvider<AudioMixNotifier, AudioMixState>(AudioMixNotifier.new);
