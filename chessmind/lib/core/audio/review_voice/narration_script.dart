import 'arabic_review_phrases.dart';

/// One spoken sentence: its caption text and the clip keys that voice it.
class NarrationLine {
  const NarrationLine({
    required this.text,
    required this.keys,
    required this.voiced,
  });

  final String text;

  /// Clip keys, in playback order (empty when [voiced] is false).
  final List<String> keys;

  /// True when every fragment of the sentence exists in the clip pack.
  final bool voiced;

  @override
  String toString() => 'NarrationLine($text, $keys, voiced=$voiced)';
}

/// A narration (one review move) built from pack phrases.
class NarrationScript {
  const NarrationScript({required this.lang, required this.lines});

  /// `en` / `ar` / `ar_eg`.
  final String lang;
  final List<NarrationLine> lines;

  bool get isArabic => lang == 'ar' || lang == 'ar_eg';

  bool get isEgyptian => lang == 'ar_eg';

  bool get isEmpty => lines.isEmpty;

  static final RegExp _terminal = RegExp(r'[.!?:؟،]$');

  /// Joins sentence captions, closing any line that ends on a slot (e.g. an
  /// Arabic move "الحصان إلى إف ثلاثة") so the caption reads naturally.
  static String _join(Iterable<NarrationLine> ls) => ls
      .map((l) => l.text.trim())
      .where((t) => t.isNotEmpty)
      .map((t) => _terminal.hasMatch(t) ? t : '$t.')
      .join(' ');

  /// Full caption (all sentences, voiced or not).
  String get text => _join(lines);

  /// Sentences that can be played from the clip pack.
  List<NarrationLine> get voicedLines =>
      lines.where((l) => l.voiced).toList(growable: false);

  /// Caption of exactly what the clip pack will say.
  String get voicedText => _join(voicedLines);

  /// True when every sentence is voiced by the clip pack.
  bool get fullyVoiced => lines.isNotEmpty && lines.every((l) => l.voiced);
}

/// Builds one [NarrationLine] from pack fragments.
///
/// Fragments whose key is missing from the pack mark the line as unvoiced:
/// the line keeps its caption text but is skipped by the clip player, so a
/// sentence is either spoken completely or not at all (never half a sentence).
class NarrationLineBuilder {
  NarrationLineBuilder(this._has, {this.arabicEgyptian = false});

  final bool Function(String key) _has;
  final bool arabicEgyptian;
  final StringBuffer _text = StringBuffer();
  final List<String> _keys = [];
  bool _voiced = true;

  static final RegExp _noSpaceBefore = RegExp(r"^[,.:;!?']");
  static final RegExp _pawnPush = RegExp(r'^[a-h][1-8]$');
  static final RegExp _checkSuffix = RegExp(r'[+#]+$');
  static final RegExp _harakat = RegExp('[ً-ْٰ]');

  void _appendText(String fragment) {
    if (fragment.isEmpty) return;
    if (_text.isNotEmpty && !_noSpaceBefore.hasMatch(fragment)) {
      _text.write(' ');
    }
    _text.write(fragment);
  }

  void _useKey(String? key) {
    if (key == null || !_has(key)) {
      _voiced = false;
      return;
    }
    _keys.add(key);
  }

  /// A prose fragment of the English (Lotus) pack: key `p:<text>`.
  NarrationLineBuilder phrase(String text) {
    _appendText(text);
    _useKey('p:$text');
    return this;
  }

  /// Candidate keys for a SAN slot, most specific first.
  static List<String> enMoveCandidates(String san, {required bool end}) {
    final pos = end ? 'end' : 'mid';
    final alt = end ? 'mid' : 'end';
    final base = san.replaceAll(_checkSuffix, '');
    if (_pawnPush.hasMatch(base)) {
      // Lotus voices plain pawn pushes ("e4") with the square slot.
      return [
        if (san != base) 's:move:$san|$pos',
        's:square:$base|$pos',
        's:square:$base|$alt',
      ];
    }
    return [
      's:move:$san|$pos',
      if (san != base) 's:move:$base|$pos',
      's:move:$san|$alt',
      if (san != base) 's:move:$base|$alt',
    ];
  }

  /// English SAN slot (`s:move:<SAN>|mid|end`, pawn pushes via squares).
  /// The check/mate suffix may be dropped when only the plain move is voiced
  /// (every sentence that uses a checking move also says "gives check").
  NarrationLineBuilder enMove(String san, {bool end = false, String suffix = ''}) {
    _appendText('$san$suffix');
    String? hit;
    for (final k in enMoveCandidates(san, end: end)) {
      if (_has(k)) {
        hit = k;
        break;
      }
    }
    _useKey(hit);
    return this;
  }

  /// English square slot (`s:square:<sq>|mid|end`) + optional trailing text.
  NarrationLineBuilder enSquare(String square, {bool end = false, String suffix = ''}) {
    _appendText('$square$suffix');
    final pos = end ? 'end' : 'mid';
    final alt = end ? 'mid' : 'end';
    _useKey(_has('s:square:$square|$pos') ? 's:square:$square|$pos' : 's:square:$square|$alt');
    return this;
  }

  /// English file slot (`s:file:f`, spoken as "f-file").
  NarrationLineBuilder enFile(String file, {bool end = false}) {
    _appendText('$file-file${end ? '.' : ''}');
    final pos = end ? 'end' : 'mid';
    final alt = end ? 'mid' : 'end';
    _useKey(_has('s:file:$file|$pos') ? 's:file:$file|$pos' : 's:file:$file|$alt');
    return this;
  }

  /// English number slot (`s:number:<n>|end`).
  NarrationLineBuilder enNumber(int n) {
    _appendText('$n.');
    _useKey('s:number:$n|end');
    return this;
  }

  /// A literal clip of the Arabic pack ([kArabicReviewPhrases] /
  /// [kArabicEgyptianReviewPhrases]).
  NarrationLineBuilder ar(String key, {bool? egyptian}) {
    final useEgyptian = egyptian ?? arabicEgyptian;
    final text = useEgyptian
        ? (kArabicEgyptianReviewPhrases[key] ?? kArabicReviewPhrases[key])
        : kArabicReviewPhrases[key];
    if (text == null) {
      _voiced = false;
      return this;
    }
    _appendText(text.replaceAll(_harakat, ''));
    _useKey(key);
    return this;
  }

  /// Raw caption text that is never voiced by itself (marks line unvoiced).
  NarrationLineBuilder unvoicedText(String text) {
    _appendText(text);
    _voiced = false;
    return this;
  }

  NarrationLine build() => NarrationLine(
        text: _text.toString(),
        keys: _voiced ? List.unmodifiable(_keys) : const [],
        voiced: _voiced && _keys.isNotEmpty,
      );
}

/// Greedy tokenizer: turns a Lotus-style English commentary sentence into
/// clip keys (longest prose fragment first; SAN, squares and files as slots).
/// Returns null when some part of the text cannot be voiced.
class LotusPhraseTokenizer {
  LotusPhraseTokenizer(Iterable<String> keys)
      : _prose = keys
            .where((k) => k.startsWith('p:'))
            .map((k) => k.substring(2))
            .toList()
          ..sort((a, b) => b.length.compareTo(a.length)),
        _keys = keys.toSet();

  final List<String> _prose;
  final Set<String> _keys;

  static final RegExp _slot = RegExp(
    r'^(O-O-O|O-O|[KQRBN][a-h]?[1-8]?x?[a-h][1-8][+#]?|[a-h]x[a-h][1-8](?:=[QRBN])?[+#]?|[a-h][1-8](?:=[QRBN])?[+#]?|[a-h]-file)',
  );

  List<String>? tokenize(String sentence) {
    final out = <String>[];
    var rest = sentence.trim();
    while (rest.isNotEmpty) {
      String? matched;
      for (final p in _prose) {
        if (rest.startsWith(p)) {
          // Require a word boundary after an alphabetic prose fragment.
          final after = rest.length > p.length ? rest[p.length] : ' ';
          if (RegExp(r'[A-Za-z0-9]').hasMatch(after) &&
              RegExp(r'[A-Za-z0-9]$').hasMatch(p)) {
            continue;
          }
          matched = p;
          break;
        }
      }
      if (matched != null) {
        out.add('p:$matched');
        rest = rest.substring(matched.length).trimLeft();
        continue;
      }
      final m = _slot.firstMatch(rest);
      if (m == null) return null;
      final token = m.group(0)!;
      var after = rest.substring(token.length);
      final end = after.startsWith('.');
      if (end) after = after.substring(1);
      String? key;
      if (token.endsWith('-file')) {
        final f = token[0];
        key = _pick(['s:file:$f|${end ? 'end' : 'mid'}', 's:file:$f|${end ? 'mid' : 'end'}']);
      } else {
        key = _pick(NarrationLineBuilder.enMoveCandidates(token, end: end));
      }
      if (key == null) return null;
      out.add(key);
      rest = after.trimLeft();
    }
    return out;
  }

  String? _pick(List<String> candidates) {
    for (final c in candidates) {
      if (_keys.contains(c)) return c;
    }
    return null;
  }
}
