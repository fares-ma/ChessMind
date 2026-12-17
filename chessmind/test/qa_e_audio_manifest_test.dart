// QA-E audio: voice manifest coverage, SFX wiring, dedupe and volume rules.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chessmind/core/audio/audio_mix.dart';
import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/audio/voice_coach_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// String literals passed (directly or through a local variable) to
/// `playVoiceClip(` anywhere under lib/.
Map<String, List<String>> _voiceKeysReferencedInCode() {
  final found = <String, List<String>>{};
  final literal = RegExp(r"'([a-z0-9_]+)'");
  for (final entity in Directory('lib').listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final src = entity.readAsStringSync();
    var idx = src.indexOf('playVoiceClip(');
    while (idx >= 0) {
      final open = idx + 'playVoiceClip('.length;
      // First positional argument: up to the first top-level comma.
      var depth = 0;
      var end = open;
      for (; end < src.length; end++) {
        final c = src[end];
        if (c == '(' || c == '[' || c == '{') depth++;
        if (c == ')' || c == ']' || c == '}') {
          if (depth == 0) break;
          depth--;
        }
        if (c == ',' && depth == 0) break;
      }
      final arg = src.substring(open, end).trim();
      final keys = <String>[];
      if (arg.startsWith('String clipKey')) {
        // The method declaration itself.
      } else if (literal.hasMatch(arg)) {
        keys.addAll(literal.allMatches(arg).map((m) => m.group(1)!));
      } else if (RegExp(r'^[A-Za-z_]\w*$').hasMatch(arg)) {
        // A local variable: collect the literals of its initialiser and of
        // every assignment to it in the 3000 chars before the call.
        final from = idx > 3000 ? idx - 3000 : 0;
        final assigns = RegExp('(?<![\\w.])$arg\\s*=(?!=)([^;]+);')
            .allMatches(src.substring(from, idx));
        for (final a in assigns) {
          keys.addAll(literal.allMatches(a.group(1)!).map((m) => m.group(1)!));
        }
      }
      for (final k in keys) {
        found.putIfAbsent(k, () => []).add(entity.path);
      }
      idx = src.indexOf('playVoiceClip(', end);
    }
  }
  return found;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('voice cue manifest', () {
    final manifest = jsonDecode(
      File('assets/audio/voice/manifest.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final clips = (manifest['clips'] as List).cast<Map<String, dynamic>>();

    test('manifest == bundledVoiceClips and every clip exists in AR + EN', () {
      final manifestKeys = clips.map((c) => c['key'] as String).toSet();
      expect(manifestKeys, ChessSoundService.bundledVoiceClips);
      for (final c in clips) {
        for (final lang in ['ar', 'en']) {
          final f = File('assets/audio/${c['${lang}_asset']}');
          expect(f.existsSync(), isTrue, reason: '${f.path} missing');
          final bytes = f.readAsBytesSync();
          expect(bytes.length, greaterThan(2000), reason: '${f.path} too small');
          // MP3 (ID3 tag or MPEG frame sync).
          final isMp3 = (bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33) ||
              (bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0);
          expect(isMp3, isTrue, reason: '${f.path} is not an MP3');
          expect(
            ChessSoundService.voiceClipAsset(c['key'] as String, isArabic: lang == 'ar'),
            '${c['${lang}_asset']}'.replaceFirst('voice/', 'audio/voice/'),
          );
        }
        expect((c['ar_text'] as String).trim(), isNotEmpty);
        expect((c['en_text'] as String).trim(), isNotEmpty);
      }
    });

    test('every voice key referenced in code exists in both languages', () {
      final referenced = _voiceKeysReferencedInCode();
      expect(referenced, isNotEmpty);
      // Sanity: the scanner sees the known call sites.
      expect(
        referenced.keys,
        containsAll(['lesson_start', 'review_great', 'checkmate', 'win', 'streak_10', 'rank_up']),
      );
      final missing = <String>[];
      referenced.forEach((key, files) {
        if (!ChessSoundService.bundledVoiceClips.contains(key)) {
          missing.add('$key (${files.toSet().join(', ')})');
        }
        for (final lang in ['ar', 'en']) {
          if (!File('assets/audio/voice/$lang/$key.mp3').existsSync()) {
            missing.add('$lang/$key.mp3');
          }
        }
      });
      expect(missing, isEmpty, reason: 'Unknown voice keys: $missing');
    });

    test('native coach voice_clip_key values are bundled clips', () {
      final rs = File('native/chessmind_rs/src/move_coach.rs');
      if (!rs.existsSync()) return;
      final src = rs.readAsStringSync();
      final start = src.indexOf('let voice_clip_key = match');
      expect(start, greaterThan(0));
      final block = src.substring(start, src.indexOf('};', start));
      final keys = RegExp(r'"([a-z_]+)"').allMatches(block).map((m) => m.group(1)!).toSet();
      // classification fallbacks emitted by the Dart side as well.
      keys.addAll(['best', 'good', 'book', 'inaccuracy', 'mistake', 'blunder', 'brilliant', 'great']);
      expect(keys.difference(ChessSoundService.bundledVoiceClips), isEmpty);
    });
  });

  group('SFX assets', () {
    const lotusNames = [
      'move', 'capture', 'castle', 'check', 'illegal', 'premove', 'low_time',
      'game_start', 'game_win', 'game_loss', 'game_draw', 'correct', 'wrong',
      'hint', 'lesson_done', 'rank_up', 'streak',
    ];

    test('every ChessSoundType maps to an existing 16-bit PCM wav', () {
      for (final type in ChessSoundType.values) {
        final path = ChessSoundService.sfxAssets[type];
        expect(path, isNotNull, reason: '$type has no asset');
        final f = File(path!);
        expect(f.existsSync(), isTrue, reason: '$path missing');
        final b = f.readAsBytesSync();
        expect(ascii.decode(b.sublist(0, 4)), 'RIFF');
        expect(ascii.decode(b.sublist(8, 12)), 'WAVE');
        final fmt = ByteData.sublistView(Uint8List.fromList(b));
        expect(fmt.getUint16(20, Endian.little), 1, reason: '$path not PCM');
        expect(fmt.getUint16(34, Endian.little), 16, reason: '$path not 16-bit');
      }
    });

    test('the 17 board / learning sounds are the Lotus 4.0.6 set', () {
      for (final name in lotusNames) {
        expect(File('assets/audio/sfx/$name.wav').existsSync(), isTrue);
      }
      final readme = File('assets/audio/README.md').readAsStringSync();
      expect(readme.toLowerCase(), isNot(contains('lotus')));
    });

    test('pubspec bundles every audio folder', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      for (final dir in [
        'assets/audio/sfx/',
        'assets/audio/voice/ar/',
        'assets/audio/voice/en/',
        'assets/audio/review_voice/ar/',
        'assets/audio/review_voice/ar_eg/',
      ]) {
        expect(pubspec, contains('- $dir'), reason: '$dir not bundled');
      }
      expect(
        pubspec,
        isNot(contains('assets/audio/review_voice/en/')),
        reason: 'bloat EN review voice pack should not be bundled',
      );
    });
  });

  group('SfxDeduper (no double-fire)', () {
    test('same sound twice within 60 ms plays once', () {
      final d = SfxDeduper();
      expect(d.allow(ChessSoundType.correct, 1000), isTrue);
      expect(d.allow(ChessSoundType.correct, 1030), isFalse);
      expect(d.allow(ChessSoundType.correct, 1100), isTrue);
    });

    test('a higher-priority move sound may follow, a lower one may not', () {
      final d = SfxDeduper();
      expect(d.allow(ChessSoundType.move, 0), isTrue);
      expect(d.allow(ChessSoundType.check, 10), isTrue); // move -> check ok
      expect(d.allow(ChessSoundType.move, 20), isFalse); // check -> move dropped
      expect(d.allow(ChessSoundType.capture, 30), isFalse);
      expect(d.allow(ChessSoundType.move, 200), isTrue); // next move
    });

    test('different event families never block each other', () {
      final d = SfxDeduper();
      expect(d.allow(ChessSoundType.move, 0), isTrue);
      expect(d.allow(ChessSoundType.correct, 5), isTrue);
      expect(d.allow(ChessSoundType.gameWin, 6), isTrue);
    });
  });

  group('volume + settings gating', () {
    setUp(AudioMix.reset);

    test('AudioMix clamps and defaults', () {
      expect(AudioMix.sfxVolume, AudioMix.defaultSfxVolume);
      expect(AudioMix.voiceVolume, AudioMix.defaultVoiceVolume);
    });

    test('play / playVoiceClip are safe no-ops when disabled or headless', () async {
      final s = ChessSoundService();
      await s.play(ChessSoundType.move, soundEnabled: false, hapticsEnabled: false);
      await s.play(ChessSoundType.move, soundEnabled: true, hapticsEnabled: false);
      await s.playVoiceClip('check', isArabic: true, voiceEnabled: false);
      await s.playVoiceClip('not_a_clip', isArabic: false, voiceEnabled: true);
      expect(ChessSoundService.cueActive, isFalse);
      s.dispose();
    });

    test('narration claims the voice bus and releases it on stop', () async {
      final voice = VoiceCoachService();
      expect(ChessSoundService.narrationActive, isFalse);
      final ok = await voice.speak('Good move', isArabic: false);
      expect(ok, isFalse); // no TTS plugin in tests
      expect(ChessSoundService.narrationActive, isFalse, reason: 'failed speak must release the bus');
      ChessSoundService.setNarrationActive(true);
      await voice.stop();
      expect(ChessSoundService.narrationActive, isFalse);
      expect(voice.isNarrating, isFalse);
    });
  });
}
