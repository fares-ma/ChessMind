import 'dart:io';

import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/audio/review_voice/review_voice_pack.dart';
import 'package:chessmind/core/audio/review_voice/review_voice_samples.dart';
import 'package:chessmind/core/audio/voice_coach_service.dart';
import 'package:chessmind/core/config/app_edition.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 3 — APK & Asset Bloat Reduction', () {
    test('pubspec excludes assets/engine and assets/audio/review_voice/en while keeping ar Packs', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('- assets/engine/')));
      expect(pubspec, isNot(contains('- assets/audio/review_voice/en/')));
      expect(pubspec, contains('- assets/audio/review_voice/ar/'));
      expect(pubspec, contains('- assets/audio/review_voice/ar_eg/'));
    });

    test('bloated NNUE weights and Lotus EN voice clips are deleted and assets/ < 60 MB', () {
      expect(File('assets/engine/nn-1a298aa575a0.nnue').existsSync(), isFalse);
      expect(Directory('assets/audio/review_voice/en').existsSync(), isFalse);

      final assetFiles = Directory('assets')
          .listSync(recursive: true)
          .whereType<File>()
          .toList();
      final totalBytes = assetFiles.fold<int>(0, (sum, f) => sum + f.lengthSync());
      final totalMb = totalBytes / (1024 * 1024);
      expect(totalMb, lessThan(60.0));
    });

    test('AppEditionConfig.bundleBigNnue defaults to false (on-demand)', () {
      expect(AppEditionConfig.bundleBigNnue, isFalse);
    });

    test('ReviewVoicePack.load(en) safely returns null and VoiceCoachService falls back cleanly', () async {
      final pack = await ReviewVoicePack.load('en');
      expect(pack, isNull);

      final voice = VoiceCoachService();
      final script = ReviewVoiceSamples.sample(
        isArabic: false,
        has: (_) => false,
      );
      final ok = await voice.speakNarration(script);
      expect(ok, isFalse); // headless test env has no platform TTS plugin
      expect(ChessSoundService.narrationActive, isFalse);
      await voice.stop();
    });
  });
}
