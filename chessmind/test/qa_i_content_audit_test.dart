// QA-I content audit guards (see docs/CONTENT_AUDIT.md and
// tool/content_audit/). The engine checks run offline in Python; this test
// keeps the structural / language invariants from regressing.
import 'dart:convert';
import 'dart:io';

import 'package:chessmind/core/platform/platform_compat.dart';
import 'package:chessmind/data/endgames_data.dart';
import 'package:chessmind/data/lotus_courses_loader.dart';
import 'package:chessmind/features/courses/lesson_exercise_logic.dart';
import 'package:chessmind/features/courses/lesson_playout_goals.dart';
import 'package:chessmind/features/courses/lesson_playout_logic.dart';
import 'package:chessmind/features/courses/lesson_snippet_rules.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_test/flutter_test.dart';

const _courseFiles = ['courses_14ch', 'courses_extra_lotus'];
const _endgameFiles = ['endgames_60', 'endgames_lotus'];
const _lrm = '‎';

Map<String, dynamic> _asset(String name) => jsonDecode(
      utf8.decode(
        gzipDecodeBytes(File('assets/data/$name.json.gz').readAsBytesSync()),
      ),
    ) as Map<String, dynamic>;

final _arabic = RegExp(r'[؀-ۿ]');

// ---- mirrors tool/content_audit/check_language.py -------------------------
const _san =
    r'(?:O-O-O|O-O|[KQRBNP]?[a-h]?[1-8]?x?[a-h][1-8](?:=[QRBN])?|[a-h]x?[a-h]?[1-8]?)[+#]?';
final _notationToken = RegExp(
  '^(?:$_san|[a-h][1-8](?:-[a-h][1-8])+|[a-h][1-8][a-h][1-8][qrbn]?|[KQRBNP]|x|[a-h]|'
  r'[KQRBN][a-h1-8]{0,2}[+#]?|I{1,3}|IV|W|L|O|[+\-±]?\d+(?:\.\d+)?|#-?\d+|=[QRBN])$',
);
const _allowedWords = {'King', 'Queen', 'Rook', 'Bishop', 'Knight', 'Pawn'};
final _latinToken = RegExp(r"[A-Za-z][A-Za-z0-9'\-+#=]*");

/// Wrong / inconsistent chess terms (house names: ملك، وزير، رخ، فيل، حصان،
/// بيدق; check = كش; promotion = ترقية).
final _forbiddenTerms = <String, RegExp>{
  'رخ': RegExp(
    r'(?<![؀-ۿ])(?:ال|بال|لل|وال|ك|ب|و|ف|ل)?(?:طور|طابية|قلعة|قلاع)(?:ين|ان|ك|ه|ها|ي|كم)?(?![؀-ۿ])',
  ),
  'حصان': RegExp(
    r'(?<![؀-ۿ])(?:ال|بال|لل|وال|ب|و|ف|ل)?(?:فارس|فرسان)(?:ين|ان|ك|ه|ها|ي|كم)?(?![؀-ۿ])',
  ),
  'وزير': RegExp(
    r'(?<![؀-ۿ])(?:ال|بال|لل|وال|ب|و|ف|ل)?(?:ملكة|ملكات|ملكت(?:ك|ه|ها|كم|نا))(?:ك|ه|ها|ي)?(?![؀-ۿ])',
  ),
  'بيدق': RegExp(
    r'(?<![؀-ۿ])(?:ال|بال|لل|وال|ب|و|ف|ل)?(?:جندي|جنديا|جنديًا|جنديين|جنديان|جنود|عسكري)(?:ك|ه|ها|ي|كم)?(?![؀-ۿ])',
  ),
  'كش': RegExp(
    r'(?<![؀-ۿ])(?:ال|بال|لل|وال|ب|و|ف|ل)?(?:شاه|شاهًا|شاها)(?![؀-ۿ])',
  ),
  'ترقية': RegExp(
    r'(?<![؀-ۿ])(?:ال|بال|لل|وال|ب|و|ف|ل)?(?:ترويج)(?:ه|ها|ك)?(?![؀-ۿ])',
  ),
};

final _notationRun = RegExp(
  r'[A-Za-z0-9+#=!?.\-/±]*\d[A-Za-z0-9+#=!?.\-/±]*(?:\s+[A-Za-z0-9+#=!?.\-/±]*\d[A-Za-z0-9+#=!?.\-/±]*)*',
);

List<String> _strayEnglish(String ar) => [
      for (final m in _latinToken.allMatches(ar))
        if (!_notationToken.hasMatch(m[0]!.replaceAll(RegExp(r'\.+$'), '')) &&
            !_allowedWords.contains(m[0]!.replaceAll(RegExp(r'\.+$'), '')))
          m[0]!,
    ];

bool _hasEnglishWords(String en) => _latinToken.allMatches(en).any((m) {
      final t = m[0]!.replaceAll(RegExp(r'\.+$'), '');
      return !_notationToken.hasMatch(t) &&
          t.replaceAll(RegExp('[^A-Za-z]'), '').length >= 3;
    });

/// Notation runs that RTL layout can reorder ("Qh5+", "+0.30", "#-1",
/// "1.e4 e5") and that are not pinned with LRM marks.
List<String> _unisolatedRuns(String text) {
  final out = <String>[];
  for (final m in _notationRun.allMatches(text)) {
    var run = m[0]!;
    var end = m.end;
    while (run.endsWith('.') && !RegExp(r'\d\.\d+$').hasMatch(run)) {
      run = run.substring(0, run.length - 1);
      end--;
    }
    if (run.isEmpty) continue;
    const neutral = '+#=!?-±';
    final needs = neutral.contains(run[0]) ||
        neutral.contains(run[run.length - 1]) ||
        (run.contains(' ') && RegExp('[A-Za-z]').hasMatch(run)) ||
        RegExp(r'^\d+\.+[A-Za-z]').hasMatch(run);
    if (!needs) continue;
    final isolated = m.start > 0 &&
        text[m.start - 1] == _lrm &&
        end < text.length &&
        text[end] == _lrm;
    if (!isolated) out.add(run);
  }
  return out;
}

// ---- text pairs -------------------------------------------------------------
class _Pair {
  _Pair(this.loc, this.en, this.ar);
  final String loc;
  final String en;
  final String? ar;
}

void _addPair(List<_Pair> out, String loc, Map<String, dynamic> m, String enKey,
    String arKey) {
  final en = m[enKey];
  final ar = m[arKey];
  if (en is String) {
    out.add(_Pair(loc, en, ar is String ? ar : null));
  } else if (en is List) {
    final arList = ar is List ? ar : const [];
    for (var k = 0; k < en.length; k++) {
      out.add(_Pair('$loc[$k]', en[k] as String,
          k < arList.length ? arList[k] as String : null));
    }
  }
}

List<_Pair> _allPairs() {
  final out = <_Pair>[];
  for (final f in _courseFiles) {
    final course = _asset(f);
    for (final ch in (course['chapters'] as List).cast<Map<String, dynamic>>()) {
      if (ch.containsKey('title_en')) {
        _addPair(out, '$f:${ch['chapter']}', ch, 'title_en', 'title_ar');
      }
      for (final sec in (ch['sections'] as List).cast<Map<String, dynamic>>()) {
        final sloc = '$f:${ch['chapter']}/${sec['section_title']}';
        _addPair(out, sloc, sec, 'display_title', 'display_title_ar');
        _addPair(out, sloc, sec, 'introduction', 'introduction_ar');
        for (final el in (sec['elements'] as List).cast<Map<String, dynamic>>()) {
          final data = el['data'] as Map<String, dynamic>;
          final lid = '$sloc/${data['name']}';
          _addPair(out, lid, data, 'display_name', 'display_name_ar');
          final sns = (data['snippets'] as List).cast<Map<String, dynamic>>();
          for (var i = 0; i < sns.length; i++) {
            final sn = sns[i];
            _addPair(out, '$lid#$i', sn, 'comment', 'comment_ar');
            final q = sn['quiz'];
            if (q is Map<String, dynamic>) {
              _addPair(out, '$lid#$i', q, 'options', 'options_ar');
            }
            _addPair(out, '$lid#$i', sn, 'reasons', 'reasons_ar');
          }
        }
      }
    }
  }
  for (final f in _endgameFiles) {
    for (final it in (_asset(f)['items'] as List).cast<Map<String, dynamic>>()) {
      for (final k in ['title', 'description', 'hint', 'group', 'chapter', 'section']) {
        if (it.containsKey('${k}_en')) {
          _addPair(out, '$f:${it['id']}.$k', it, '${k}_en', '${k}_ar');
        }
      }
    }
  }
  return out;
}

Iterable<(String, Map<String, dynamic>)> _snippets(String file) sync* {
  final course = _asset(file);
  for (final ch in (course['chapters'] as List).cast<Map<String, dynamic>>()) {
    for (final sec in (ch['sections'] as List).cast<Map<String, dynamic>>()) {
      for (final el in (sec['elements'] as List).cast<Map<String, dynamic>>()) {
        final data = el['data'] as Map<String, dynamic>;
        final sns = (data['snippets'] as List).cast<Map<String, dynamic>>();
        for (var i = 0; i < sns.length; i++) {
          yield ('$file:${ch['chapter']}/${sec['section_title']}/${data['name']}#$i', sns[i]);
        }
      }
    }
  }
}

/// Parses [uci] in [pos], auto-queening a bare pawn push to the last rank.
NormalMove? _legal(Position pos, String uci) {
  final m = Move.parse(uci);
  if (m is! NormalMove) return null;
  if (pos.isLegal(m)) return m;
  final q = NormalMove(from: m.from, to: m.to, promotion: Role.queen);
  if (m.promotion == null && pos.isLegal(q)) return q;
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('QA-I content audit: positions and moves', () {
    test('every snippet FEN parses; puzzles / key positions / playouts are legal games', () {
      var checked = 0;
      for (final f in _courseFiles) {
        for (final (loc, sn) in _snippets(f)) {
          final fen = sn['fen'] as String;
          final setup = Setup.parseFen(fen); // throws on a malformed FEN
          checked++;
          final type = sn['type'] as String? ?? 'lesson';
          if (const {'puzzle', 'key_position', 'playable_exercise'}.contains(type)) {
            final pos = Chess.fromSetup(setup);
            expect(pos.isGameOver, isFalse, reason: '$loc starts in a finished game');
          }
        }
      }
      expect(checked, greaterThan(5900));
    });

    test('every scripted move (puzzles, model solutions) is legal', () {
      var moves = 0;
      for (final f in _courseFiles) {
        for (final (loc, sn) in _snippets(f)) {
          final line = (sn['moves'] as List?)?.cast<String>() ?? const [];
          if (line.isEmpty) continue;
          Position pos = Chess.fromSetup(Setup.parseFen(sn['fen'] as String));
          for (final uci in line) {
            final m = _legal(pos, uci);
            expect(m, isNotNull, reason: '$loc: $uci illegal in ${pos.fen}');
            pos = pos.play(m!);
            moves++;
          }
        }
      }
      expect(moves, greaterThan(800));
    });

    test('every green answer arrow of key positions / move-to-play is a legal move', () {
      var arrows = 0;
      for (final f in _courseFiles) {
        for (final (loc, sn) in _snippets(f)) {
          final type = sn['type'] as String?;
          if (type != 'key_position' && type != 'move_to_play') continue;
          final board = ExerciseBoard.fromFen(sn['fen'] as String);
          final greens = answerArrowMoves(
            (sn['arrows'] as Map<String, dynamic>? ?? const {}).cast<String, String>(),
          );
          for (final m in greens) {
            arrows++;
            final ok = board.isLegal(m) || (board.moves[m.from]?.contains(m.to) ?? false);
            expect(ok, isTrue, reason: '$loc: answer arrow ${m.uci} is not a legal move');
          }
        }
      }
      expect(arrows, greaterThan(600));
    });

    test('every lesson of the 16 chapters stays completable', () async {
      final db = await LotusCoursesDatabase.loadWithExtras();
      expect(db.totalChapters, 16);
      for (final l in db.chapters.expand((c) => c.allLessons)) {
        for (final sn in l.snippets) {
          expect(snippetIsCompletable(snippetSpecOf(sn)), isTrue, reason: '${l.id} ${sn.fen}');
        }
      }
    });

    test('quizzes are well formed', () {
      var n = 0;
      for (final f in _courseFiles) {
        for (final (loc, sn) in _snippets(f)) {
          final q = sn['quiz'];
          if (q is! Map<String, dynamic>) continue;
          n++;
          final opts = (q['options'] as List).cast<String>();
          final ar = (q['options_ar'] as List).cast<String>();
          final idx = q['correct_option_index'] as int;
          expect(idx, inInclusiveRange(0, opts.length - 1), reason: loc);
          expect(ar.length, opts.length, reason: loc);
          expect(opts.toSet().length, opts.length, reason: '$loc duplicate options');
        }
      }
      expect(n, 180);
    });

    test('endgame drills: legal, not finished, the player is to move', () {
      for (final f in _endgameFiles) {
        for (final it in (_asset(f)['items'] as List).cast<Map<String, dynamic>>()) {
          final pos = Chess.fromSetup(Setup.parseFen(it['fen'] as String));
          expect(pos.isGameOver, isFalse, reason: it['id'] as String);
          expect(pos.turn == Side.white ? 'w' : 'b', it['player_side'], reason: it['id'] as String);
          Position p = pos;
          for (final uci in (it['solution_uci'] as List?)?.cast<String>() ?? const <String>[]) {
            final m = _legal(p, uci);
            expect(m, isNotNull, reason: '${it['id']}: $uci');
            p = p.play(m!);
          }
        }
      }
    });
  });

  group('QA-I content audit: engine-backed goals', () {
    Position pos(String fen) => Chess.fromSetup(Setup.parseFen(fen));

    test('verified goals override the material rule', () {
      expect(kVerifiedPlayoutGoals.length, 32);
      for (final e in kVerifiedPlayoutGoals.entries) {
        final p = pos('${e.key} - - 0 1');
        expect(playoutGoalKey(p), e.key);
        expect(PlayoutGoal.forPosition(p).kind, e.value, reason: e.key);
      }
      // A won race the lesson teaches: promote, not just "hold".
      expect(PlayoutGoal.forPosition(pos('8/8/1P2k3/8/8/1p1K4/8/8 w - - 0 1')).kind,
          PlayoutGoalKind.promote);
      // The drawn breakthrough (0.00 at depth 70): hold, not promote.
      expect(PlayoutGoal.forPosition(pos('8/K7/7p/8/5kPP/8/8/8 w - - 0 1')).kind,
          PlayoutGoalKind.hold);
    });

    test('stopping a pawn with a lone minor piece: capturing it is a success', () {
      final goal = PlayoutGoal.forPosition(pos('B7/8/2K5/8/8/3kp3/8/8 w - - 0 1'));
      expect(goal.kind, PlayoutGoalKind.hold);
      // Bishop takes the last pawn -> insufficient material -> draw held.
      final after = pos('8/8/2K5/8/8/3k4/8/7B b - - 0 1');
      expect(after.isInsufficientMaterial, isTrue);
      expect(
        goal.judge(after, afterLearnerMove: true, learnerMoves: 3).reason,
        PlayoutReason.drawHeld,
      );
      final knight = PlayoutGoal.forPosition(pos('8/8/4N3/8/1K6/7k/2p5/8 w - - 0 1'));
      expect(knight.kind, PlayoutGoalKind.hold);
    });

    test('Lotus drills: stored goal = in-app goal, target matches', () {
      final drills = decodeEndgamesGz(
        File('assets/data/endgames_lotus.json.gz').readAsBytesSync(),
      );
      for (final d in drills) {
        final kind = PlayoutGoal.forPosition(pos(d.fen)).kind;
        expect(kind.name, d.goalKind, reason: d.id);
        expect(d.goal, kind == PlayoutGoalKind.hold ? EndgameGoal.draw : EndgameGoal.win,
            reason: d.id);
      }
    });

    test('fallback kEndgameDrills match the fixed endgames_60 asset', () {
      final asset = {
        for (final d in decodeEndgamesGz(
          File('assets/data/endgames_60.json.gz').readAsBytesSync(),
        ))
          d.id: d,
      };
      for (final d in kEndgameDrills) {
        final a = asset[d.id];
        expect(a, isNotNull, reason: d.id);
        expect(d.fen, a!.fen, reason: d.id);
        expect(d.playerSide, a.playerSide, reason: d.id);
        expect(d.goal, a.goal, reason: d.id);
        expect([d.titleAr, d.titleEn, d.goalAr, d.goalEn, d.tipAr, d.tipEn],
            [a.titleAr, a.titleEn, a.goalAr, a.goalEn, a.tipAr, a.tipEn],
            reason: d.id);
      }
      // The two Vancura drills now start from a drawn (holdable) position.
      expect(asset['rook_vancura']!.fen, 'R7/6k1/P7/8/8/1K6/8/5r2 b - - 0 1');
      expect(asset['rook_vancura_draw']!.fen, 'R7/6k1/P7/8/8/1r6/2K5/8 b - - 0 1');
    });
  });

  group('QA-I content audit: language', () {
    final pairs = _allPairs();

    test('enumerates every visible text', () {
      expect(pairs.length, greaterThan(5000));
    });

    test('no empty or untranslated Arabic', () {
      final bad = <String>[];
      for (final p in pairs) {
        if (p.en.trim().isEmpty) continue;
        final ar = p.ar;
        if (ar == null || ar.trim().isEmpty) {
          if (_hasEnglishWords(p.en)) bad.add('${p.loc}: missing Arabic for "${p.en}"');
          continue;
        }
        if (!_arabic.hasMatch(ar) && _hasEnglishWords(p.en)) {
          bad.add('${p.loc}: untranslated "$ar"');
        }
      }
      expect(bad, isEmpty, reason: bad.take(20).join('\n'));
    });

    test('Arabic texts carry no stray English (chess notation is fine)', () {
      final bad = <String>[];
      for (final p in pairs) {
        final ar = p.ar;
        if (ar == null) continue;
        final words = _strayEnglish(ar);
        if (words.isNotEmpty) bad.add('${p.loc}: $words in "$ar"');
      }
      expect(bad, isEmpty, reason: bad.take(20).join('\n'));
    });

    test('English texts carry no Arabic', () {
      final bad = [
        for (final p in pairs)
          if (_arabic.hasMatch(p.en)) '${p.loc}: ${p.en}',
      ];
      expect(bad, isEmpty, reason: bad.take(20).join('\n'));
    });

    test('house piece names: رخ not طور/قلعة, حصان not فارس, وزير not ملكة, بيدق not جندي, كش not شاه', () {
      final bad = <String>[];
      for (final p in pairs) {
        final ar = p.ar;
        if (ar == null) continue;
        _forbiddenTerms.forEach((good, rx) {
          for (final m in rx.allMatches(ar)) {
            bad.add('${p.loc}: "${m[0]}" should be $good in "$ar"');
          }
        });
      }
      expect(bad, isEmpty, reason: bad.take(20).join('\n'));
    });

    test('notation like Qh5+, +0.30, #-1 is pinned LTR with LRM marks', () {
      final bad = <String>[];
      for (final p in pairs) {
        final ar = p.ar;
        if (ar == null) continue;
        final runs = _unisolatedRuns(ar);
        if (runs.isNotEmpty) bad.add('${p.loc}: $runs in "$ar"');
      }
      expect(bad, isEmpty, reason: bad.take(20).join('\n'));
      // The rule itself.
      expect(_unisolatedRuns('ابدأ بـ Qh5+ الآن'), ['Qh5+']);
      expect(_unisolatedRuns('ابدأ بـ ${_lrm}Qh5+$_lrm الآن'), isEmpty);
      expect(_unisolatedRuns('المربع e4 مهم'), isEmpty);
    });
  });
}
