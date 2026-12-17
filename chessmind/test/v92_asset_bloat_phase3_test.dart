import 'dart:io';

import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/audio/review_voice/review_voice_pack.dart';
import 'package:chessmind/core/audio/review_voice/review_voice_samples.dart';
import 'package:chessmind/core/audio/voice_coach_service.dart';
import 'package:chessmind/core/config/app_edition.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 3 — Full Self-Contained Offline Assets', () {
    test('pubspec bundles assets/engine and assets/audio/review_voice/(en|ar|ar_eg)', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('- assets/engine/'));
      expect(pubspec, contains('- assets/audio/review_voice/en/'));
      expect(pubspec, contains('- assets/audio/review_voice/ar/'));
      expect(pubspec, contains('- assets/audio/review_voice/ar_eg/'));
    });

    test('Big NNUE weights and EN/AR voice clips exist locally for 100% offline use', () {
      final nnue = File('assets/engine/nn-1a298aa575a0.nnue');
      expect(nnue.existsSync(), isTrue);
      expect(nnue.lengthSync(), greaterThan(90 * 1024 * 1024));
      expect(Directory('assets/audio/review_voice/en').existsSync(), isTrue);
      expect(Directory('assets/audio/review_voice/ar').existsSync(), isTrue);
      expect(Directory('assets/audio/review_voice/ar_eg').existsSync(), isTrue);
    });

    test('AppEditionConfig.bundleBigNnue defaults to true (self-contained APK)', () {
      expect(AppEditionConfig.bundleBigNnue, isTrue);
    });

    test('ReviewVoicePack.load(en) loads 3013 clips and VoiceCoachService releases bus', () async {
      final pack = await ReviewVoicePack.load('en');
      expect(pack, isNotNull);
      expect(pack!.clips.length, 3013);

      final voice = VoiceCoachService();
      final script = ReviewVoiceSamples.sample(
        isArabic: false,
        has: pack.has,
      );
      final ok = await voice.speakNarration(script);
      expect(ok, isFalse); // headless test env has no platform TTS/audio plugin
      expect(ChessSoundService.narrationActive, isFalse);
      await voice.stop();
    });
  });
}
