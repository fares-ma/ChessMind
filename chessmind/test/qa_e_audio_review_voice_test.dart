// QA-E audio: voiced game review (Lotus EN pack + ChessMind AR pack):
// clip index parsing, MP3 gapless concatenation, phrase assembly, composer.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/audio/review_voice/arabic_review_phrases.dart';
import 'package:chessmind/core/audio/review_voice/narration_script.dart';
import 'package:chessmind/core/audio/review_voice/review_voice_pack.dart';
import 'package:chessmind/core/audio/review_voice/review_voice_player.dart';
import 'package:chessmind/core/audio/review_voice/review_voice_samples.dart';
import 'package:chessmind/core/audio/voice_coach_service.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/features/review/game_review_service.dart';
import 'package:chessmind/features/review/review_narration_composer.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_test/flutter_test.dart';

ReviewVoicePack _pack(String lang) => ReviewVoicePack.parse(
      File('assets/audio/review_voice/$lang/index.json').readAsStringSync(),
      lang: lang,
    );

Uint8List _clipBytes(ReviewVoicePack pack, ReviewVoiceClip clip) =>
    File(pack.assetPath(clip)).readAsBytesSync();

AnalyzedMove _mk(
  String fen,
  String uci, {
  required MoveClassification cls,
  int ply = 21,
  String? best,
  int? cpBefore = 0,
  int? cpAfter = 0,
  int? mateBefore,
  int? mateAfter,
}) {
  final pos = Chess.fromSetup(Setup.parseFen(fen));
  final raw = NormalMove.fromUci(uci);
  final (after, san) = pos.makeSan(pos.normalizeMove(raw));
  return AnalyzedMove(
    ply: ply,
    san: san,
    uci: uci,
    move: raw,
    fenBefore: fen,
    fenAfter: after.fen,
    moverSide: pos.turn,
    evalBefore: EngineEvaluation(centipawns: cpBefore, mateIn: mateBefore),
    evalAfter: EngineEvaluation(centipawns: cpAfter, mateIn: mateAfter),
    bestMoveUci: best,
    centipawnLoss: 0,
    classification: cls,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final en = _pack('en');
  final ar = _pack('ar');
  final arEg = _pack('ar_eg');

  group('Lotus EN review voice pack (index format)', () {
    test('3013 clips: 909 prose + 2104 slots, Lotus provenance', () {
      expect(en.clips.length, 3013);
      expect(en.source, 'lotus_chess_4.0.6');
      expect(en.rate, 44100);
      expect(en.clips.keys.where((k) => k.startsWith('p:')).length, 909);
      expect(en.clips.keys.where((k) => k.startsWith('s:')).length, 2104);
      final raw = jsonDecode(
        File('assets/audio/review_voice/en/index.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(raw['source_version'], 'C666-0cfcd91b');
      expect(en.pause, isNotNull);
      for (final k in en.clips.keys.where((k) => k.startsWith('s:'))) {
        expect(k, matches(RegExp(r'^s:(move|square|file|number):[^|]+\|(mid|end)$')));
      }
    });

    test('every clip file exists; LAME gapless length == index samples', () {
      var checked = 0;
      for (final entry in en.clips.entries) {
        final f = File(en.assetPath(entry.value));
        expect(f.existsSync(), isTrue, reason: '${entry.key} -> ${f.path}');
        // Full verification on a stride (fast); existence for all.
        if (entry.value.fileId % 17 != 0) continue;
        final frames = Mp3Frames.audioFrames(f.readAsBytesSync());
        final n = Mp3Frames.countFrames(frames);
        final c = entry.value;
        expect(n * 1152 - c.encoderDelay - c.padding, c.samples, reason: entry.key);
        checked++;
      }
      expect(checked, greaterThan(150));
    });

    test('parse() rejects malformed indexes', () {
      expect(() => ReviewVoicePack.parse('[]'), throwsFormatException);
      expect(() => ReviewVoicePack.parse('{"rate":44100}'), throwsFormatException);
      final p = ReviewVoicePack.parse('{"lang":"en","clips":{"p:x":[7,100],"bad":[1]}}');
      expect(p.clips.keys, ['p:x']);
      expect(p['p:x']!.fileName(), '0007.mp3');
      expect(p['p:x']!.encoderDelay, 576);
    });
  });

  group('MP3 concatenation (seamless, no mid-stream tags)', () {
    test('audioFrames strips ID3 + Xing/Info and keeps only Layer III frames', () {
      final c = en['p:Best Move.']!;
      final file = _clipBytes(en, c);
      expect(ascii.decode(file.sublist(0, 3)), 'ID3');
      final frames = Mp3Frames.audioFrames(file);
      expect(frames[0], 0xFF);
      expect(frames[1] & 0xE0, 0xE0);
      expect(Mp3Frames.isXingFrame(frames, 0, Mp3Frames.frameLength(frames, 0)), isFalse);
      // Every byte belongs to a frame.
      var i = 0;
      while (i < frames.length) {
        final len = Mp3Frames.frameLength(frames, i);
        expect(len, greaterThan(0), reason: 'desync at $i');
        i += len;
      }
      expect(i, frames.length);
    });

    test('concat of a sentence == sum of clip frames, one CBR format', () {
      final keys = ['s:move:Nf3|mid', 'p:attacks the queen on', 's:square:d4|end'];
      final files = keys.map((k) => _clipBytes(en, en[k]!)).toList();
      final stream = Mp3Frames.concat(files);
      final expected = files.map((f) => Mp3Frames.countFrames(Mp3Frames.audioFrames(f))).reduce((a, b) => a + b);
      expect(Mp3Frames.countFrames(stream), expected);
      expect(Mp3Frames.id3Size(stream), 0);
    });

    test('EN and AR packs share the same MPEG format (one player for both)', () {
      int header(ReviewVoicePack p, ReviewVoiceClip c) {
        final f = Mp3Frames.audioFrames(_clipBytes(p, c));
        // version/layer, bitrate+samplerate (ignore padding/private), mode.
        return (f[1] << 16) | ((f[2] & 0xFC) << 8) | (f[3] & 0xC0);
      }

      final ref = header(en, en['p:Best Move.']!);
      expect(ref, header(en, en.pause!));
      for (final key in ['v:blunder', 'sq:e4', 'pc:N', 'd:misses_mate']) {
        expect(header(ar, ar[key]!), ref, reason: 'ar:$key');
        expect(header(arEg, arEg[key]!), ref, reason: 'ar_eg:$key');
      }
      expect(header(ar, ar.pause!), ref);
      expect(header(arEg, arEg.pause!), ref);
    });
  });

  group('Arabic review voice pack', () {
    test('every Arabic phrase is rendered, offline-generated provenance', () {
      expect(ar.source, 'chessmind_generated');
      for (final key in kArabicReviewPhrases.keys) {
        final c = ar[key];
        expect(c, isNotNull, reason: 'missing AR clip $key');
        expect(File(ar.assetPath(c!)).existsSync(), isTrue, reason: key);
        expect(c.samples, greaterThan(44100 * 0.2), reason: '$key too short');
      }
      // All 64 squares and 6 pieces.
      for (final f in 'abcdefgh'.split('')) {
        for (var r = 1; r <= 8; r++) {
          expect(ar.has('sq:$f$r'), isTrue);
        }
      }
      for (final p in 'KQRBNP'.split('')) {
        expect(ar.has('pc:$p'), isTrue);
      }
    });

    test('every Egyptian Arabic phrase is rendered, offline-generated provenance', () {
      expect(arEg.source, 'chessmind_generated');
      expect(arEg.lang, 'ar_eg');
      for (final key in kArabicEgyptianReviewPhrases.keys) {
        final c = arEg[key];
        expect(c, isNotNull, reason: 'missing AR_EG clip $key');
        expect(File(arEg.assetPath(c!)).existsSync(), isTrue, reason: key);
        expect(c.samples, greaterThan(44100 * 0.2), reason: 'ar_eg $key too short');
      }
      expect(kArabicEgyptianReviewPhrases.keys.toSet(), kArabicReviewPhrases.keys.toSet());
    });
  });

  group('phrase assembly', () {
    test('builder joins fragments with Lotus spacing rules', () {
      final line = NarrationLineBuilder(en.has)
          .enMove('Nf3')
          .phrase('attacks the queen on')
          .enSquare('d4', end: true, suffix: '.')
          .build();
      expect(line.voiced, isTrue);
      expect(line.text, 'Nf3 attacks the queen on d4.');
      expect(line.keys, ['s:move:Nf3|mid', 'p:attacks the queen on', 's:square:d4|end']);
    });

    test('pawn pushes use square slots; missing +/# falls back to the plain move', () {
      expect(
        NarrationLineBuilder(en.has).enMove('e4').phrase('takes space in the centre.').build().keys,
        ['s:square:e4|mid', 'p:takes space in the centre.'],
      );
      // "Bxf7+" is not recorded, "Bxf7" is.
      expect(en.has('s:move:Bxf7+|mid'), isFalse);
      final l = NarrationLineBuilder(en.has).enMove('Bxf7+').phrase('gives check.').build();
      expect(l.voiced, isTrue);
      expect(l.keys.first, 's:move:Bxf7|mid');
    });

    test('a sentence with an unknown fragment is never half-spoken', () {
      final l = NarrationLineBuilder(en.has).enMove('Nf3').phrase('dances a jig.').build();
      expect(l.voiced, isFalse);
      expect(l.keys, isEmpty);
      expect(l.text, 'Nf3 dances a jig.');
    });

    test('greedy tokenizer maps Lotus commentary text to clip keys', () {
      final t = LotusPhraseTokenizer(en.clips.keys);
      expect(t.tokenize('Nf3 attacks the queen on d4.'),
          ['s:move:Nf3|mid', 'p:attacks the queen on', 's:square:d4|end']);
      expect(t.tokenize('The engine prefers Nf3.'), ['p:The engine prefers', 's:move:Nf3|end']);
      expect(t.tokenize('Rd1 moves to the open d-file.'),
          ['s:move:Rd1|mid', 'p:moves to the open', 's:file:d|end']);
      expect(t.tokenize('Best Move.'), ['p:Best Move.']);
      expect(t.tokenize('Nf3 sings.'), isNull);
    });

    test('Arabic captions drop the tashkeel but the clips keep it', () {
      final l = NarrationLineBuilder(ar.has).ar('pc:N').ar('m:to').ar('sq:f3').build();
      expect(l.voiced, isTrue);
      expect(l.text, 'الحصان إلى إف ثلاثة');
      expect(kArabicReviewPhrases['pc:N'], contains('ْ'));
    });

    test('player plan pauses only between sentences', () {
      final script = ReviewVoiceSamples.sample(isArabic: false, has: en.has);
      expect(script.fullyVoiced, isTrue);
      final items = ReviewVoicePlayer.plan(en, script.lines);
      expect(items.length, script.lines.fold<int>(0, (n, l) => n + l.keys.length));
      expect(items.where((i) => i.pauseAfter).length, script.lines.length - 1);
      expect(items.last.pauseAfter, isFalse);
      final secs = ReviewVoicePlayer.durationOf(en, items);
      expect(secs, greaterThan(1.5));
      expect(secs, lessThan(12));
      expect(ReviewVoiceSamples.sample(isArabic: true, has: ar.has).fullyVoiced, isTrue);
      final egSample = ReviewVoiceSamples.sample(
        isArabic: true,
        coachEgyptian: true,
        has: arEg.has,
      );
      expect(egSample.lang, 'ar_eg');
      expect(egSample.isArabic, isTrue);
      expect(egSample.fullyVoiced, isTrue);
    });
  });

  group('ReviewNarrationComposer', () {
    void expectAllKeysExist(NarrationScript s, ReviewVoicePack pack) {
      for (final l in s.lines) {
        expect(l.voiced, isTrue, reason: 'composer must only keep voiced lines: $l');
        for (final k in l.keys) {
          expect(pack.has(k), isTrue, reason: k);
        }
      }
    }

    test('fork: attacks the queen, also attacks the rook (EN + AR)', () {
      final m = _mk('3q3k/4r3/8/8/1N6/8/8/K7 w - - 0 1', 'b4c6', cls: MoveClassification.best);
      final s = ReviewNarrationComposer.compose(m, isArabic: false, has: en.has);
      expectAllKeysExist(s, en);
      expect(s.text, 'Best Move. Nc6 attacks the queen on d8. It also attacks the rook on e7.');
      final a = ReviewNarrationComposer.compose(m, isArabic: true, has: ar.has);
      expectAllKeysExist(a, ar);
      expect(a.lines.last.keys, ['d:attacks_Q', 'sq:d8', 'd:also_attacks_R', 'sq:e7']);
      expect(a.lines[1].keys, ['pc:N', 'm:to', 'sq:c6']);
      expect(a.text, contains('الحصان إلى سي ستة. '), reason: 'move line is closed in the caption');
    });

    test('blunder names the better move', () {
      final m = _mk(
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        'f2f3',
        cls: MoveClassification.blunder,
        ply: 1,
        best: 'e2e4',
      );
      final s = ReviewNarrationComposer.compose(m, isArabic: false, has: en.has);
      expectAllKeysExist(s, en);
      expect(s.lines.first.text, 'f3 is a blunder.');
      expect(s.lines.last.text, anyOf('The engine prefers e4.', 'e4 was better.'));
      final a = ReviewNarrationComposer.compose(m, isArabic: true, has: ar.has);
      expectAllKeysExist(a, ar);
      expect(a.lines.first.keys, ['v:blunder']);
      expect(a.lines.last.keys, ['b:engine_prefers', 'pc:P', 'm:to', 'sq:e4']);
    });

    test('checkmate, castling, recapture, allowed mate', () {
      final mate = _mk(
        'rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 2',
        'd8h4',
        cls: MoveClassification.best,
      );
      final sm = ReviewNarrationComposer.compose(mate, isArabic: false, has: en.has);
      expectAllKeysExist(sm, en);
      expect(sm.text, contains('is checkmate.'));
      final am = ReviewNarrationComposer.compose(mate, isArabic: true, has: ar.has);
      expect(am.lines[1].keys.last, 'm:mate');

      final castle = _mk('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1', 'e1g1', cls: MoveClassification.good);
      final sc = ReviewNarrationComposer.compose(castle, isArabic: false, has: en.has);
      expectAllKeysExist(sc, en);
      expect(sc.text, contains('Castling: the king is safe and the rooks are connected.'));
      final ac = ReviewNarrationComposer.compose(castle, isArabic: true, has: ar.has);
      expect(ac.lines[1].keys, ['m:castle_short']);

      final prev = _mk(
        'rnbqkbnr/ppp1pppp/8/3p4/4P3/8/PPPP1PPP/RNBQKBNR w KQkq d6 0 2',
        'e4d5',
        cls: MoveClassification.book,
        ply: 3,
      );
      final recap = _mk(prev.fenAfter, 'd8d5', cls: MoveClassification.book, ply: 4);
      final sr = ReviewNarrationComposer.compose(recap, previous: prev, isArabic: false, has: en.has);
      expectAllKeysExist(sr, en);
      expect(sr.text, contains('The queen takes back on d5.'));
      final ar2 = ReviewNarrationComposer.compose(recap, previous: prev, isArabic: true, has: ar.has);
      expect(ar2.lines.map((l) => l.keys).expand((k) => k), contains('d:takes_back'));

      final allow = _mk(
        'rnbqkbnr/pppp1ppp/8/4p3/8/5P2/PPPPP1PP/RNBQKBNR w KQkq - 0 2',
        'g2g4',
        cls: MoveClassification.blunder,
        ply: 3,
        best: 'e2e4',
        mateAfter: -1,
      );
      final sa = ReviewNarrationComposer.compose(allow, isArabic: false, has: en.has);
      expectAllKeysExist(sa, en);
      expect(sa.text, contains('g4 allows mate in one.'));
    });

    test('every move of the bundled master games narrates in EN and AR', () {
      final data = jsonDecode(
        utf8.decode(GZipCodec().decode(File('assets/data/master_games_17.json.gz').readAsBytesSync())),
      ) as Map<String, dynamic>;
      final games = (data['items'] as List).cast<Map<String, dynamic>>();
      var moves = 0;
      var enWithMove = 0;
      for (final g in games) {
        Position pos = Chess.fromSetup(Setup.parseFen(
          (g['initial_fen'] as String?)?.trim().isNotEmpty == true
              ? g['initial_fen'] as String
              : Chess.initial.fen,
        ));
        AnalyzedMove? previous;
        final sans = (g['moves_san'] as List).cast<String>();
        for (var i = 0; i < sans.length; i++) {
          final mv = pos.parseSan(sans[i]);
          if (mv == null || mv is! NormalMove) break;
          final cls = MoveClassification.values[i % MoveClassification.values.length];
          final legal = <NormalMove>[
            for (final e in pos.legalMoves.entries)
              for (final to in e.value.squares) NormalMove(from: e.key, to: to),
          ];
          final alt = legal.firstWhere((m) => m.uci != mv.uci, orElse: () => mv);
          final m = _mk(pos.fen, mv.uci, cls: cls, ply: i + 1, best: alt.uci);
          final s = ReviewNarrationComposer.compose(m, previous: previous, isArabic: false, has: en.has);
          final a = ReviewNarrationComposer.compose(m, previous: previous, isArabic: true, has: ar.has);
          final ae = ReviewNarrationComposer.compose(
            m,
            previous: previous,
            isArabic: true,
            coachEgyptian: true,
            has: arEg.has,
          );
          expect(s.lines, isNotEmpty, reason: 'EN ${g['id']} ply ${i + 1}');
          expectAllKeysExist(s, en);
          expectAllKeysExist(a, ar);
          expectAllKeysExist(ae, arEg);
          expect(ae.lang, 'ar_eg');
          // Arabic always voices verdict + the move itself.
          expect(a.lines.length, greaterThanOrEqualTo(2), reason: 'AR ${sans[i]}');
          expect(ae.lines.length, greaterThanOrEqualTo(2), reason: 'AR_EG ${sans[i]}');
          if (s.lines.any((l) => l.keys.any((k) => k.startsWith('s:move:') || k.startsWith('s:square:')))) {
            enWithMove++;
          }
          moves++;
          previous = m;
          pos = pos.play(mv);
        }
      }
      expect(moves, greaterThan(1000));
      // Most narrations name a move/square (verdict-only lines are the rest).
      expect(enWithMove / moves, greaterThan(0.6), reason: '$enWithMove/$moves');
    });
  });

  group('narration channel (headless)', () {
    test('speakNarration never throws and releases the voice bus', () async {
      final voice = VoiceCoachService();
      final script = ReviewVoiceSamples.sample(isArabic: false, has: en.has);
      final ok = await voice.speakNarration(script);
      expect(ok, isFalse); // no audio plugins under flutter test
      expect(ChessSoundService.narrationActive, isFalse);
      expect(await voice.speakNarration(const NarrationScript(lang: 'en', lines: [])), isFalse);
      await voice.stop();
    });
  });
}
