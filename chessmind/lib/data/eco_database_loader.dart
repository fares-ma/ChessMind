import 'dart:convert';
import '../core/platform/platform_compat.dart';
import 'dart:typed_data';

import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'openings_data.dart';

const String _ecoAssetPath = 'assets/data/eco_openings.tsv.gz';
const String _arabicOpeningsAssetPath = 'assets/data/arabic_openings.json.gz';

const Map<String, String> _kFamilyTranslations = <String, String>{
  'Sicilian Defense': 'الدفاع الصقلي',
  'French Defense': 'الدفاع الفرنسي',
  'Caro-Kann Defense': 'دفاع كارو-كان',
  'Italian Game': 'الافتتاح الإيطالي',
  'Ruy Lopez': 'روي لوبيز (الافتتاح الإسباني)',
  'Spanish Opening': 'الافتتاح الإسباني',
  "Queen's Gambit Declined": 'غامبيت الوزير المرفوض',
  "Queen's Gambit Accepted": 'غامبيت الوزير المقبول',
  "Queen's Gambit": 'غامبيت الوزير',
  "King's Indian Defense": 'الدفاع الهندي الملكي',
  "King's Indian Attack": 'الهجوم الهندي الملكي',
  'Nimzo-Indian Defense': 'الدفاع النيمزو-هندي',
  "Queen's Indian Accelerated": 'الدفاع الهندي للوزير المعجل',
  "Queen's Indian Defense": 'الدفاع الهندي للوزير',
  "Pseudo Queen's Indian Defense": 'شبه الدفاع الهندي للوزير',
  'Bogo-Indian Defense': 'دفاع بوغو-هندي',
  'Old Indian Defense': 'الدفاع الهندي القديم',
  'East Indian Defense': 'الدفاع الهندي الشرقي',
  'Indian Defense': 'الدفاع الهندي',
  'Slav Indian': 'الدفاع الهندي السلافي',
  'Neo-Grünfeld Defense': 'دفاع نيو-غرونفيلد',
  'Neo-Grunfeld Defense': 'دفاع نيو-غرونفيلد',
  'Grünfeld Defense': 'دفاع غرونفيلد',
  'Grunfeld Defense': 'دفاع غرونفيلد',
  'Semi-Slav Defense Accepted': 'الدفاع شبه السلافي المقبول',
  'Semi-Slav Defense': 'الدفاع شبه السلافي',
  'Slav Defense': 'الدفاع السلافي',
  'London System': 'نظام لندن',
  'Catalan Opening': 'الافتتاح الكتالوني',
  'Scotch Game': 'الافتتاح الاسكتلندي',
  'Vienna Gambit': 'غامبيت فيينا',
  'Vienna Game': 'افتتاح فيينا',
  "King's Gambit Accepted": 'غامبيت الملك المقبول',
  "King's Gambit Declined": 'غامبيت الملك المرفوض',
  "King's Gambit": 'غامبيت الملك',
  "Petrov's Defense": 'دفاع بتروف',
  'Philidor Defense': 'دفاع فيليدور',
  'Scandinavian Defense': 'الدفاع الإسكندنافي',
  'Pirc Defense': 'دفاع بيرتس',
  'Modern Defense': 'الدفاع الحديث',
  'Alekhine Defense': 'دفاع أليخين',
  'Benoni Defense': 'دفاع بينوني',
  'Benko Gambit Accepted': 'غامبيت بينكو المقبول',
  'Benko Gambit Declined': 'غامبيت بينكو المرفوض',
  'Benko Gambit': 'غامبيت بينكو',
  'Dutch Defense': 'الدفاع الهولندي',
  'Bird Opening': 'افتتاح بيرد',
  "Bird's Opening": 'افتتاح بيرد',
  'English Opening': 'الافتتاح الإنجليزي',
  'English Defense': 'الدفاع الإنجليزي',
  'English Orangutan': 'الافتتاح الإنجليزي أورانغوتان',
  'Réti Opening': 'افتتاح ريتي',
  'Reti Opening': 'افتتاح ريتي',
  'Four Knights Game': 'افتتاح الفرسان الأربعة',
  'Three Knights Opening': 'افتتاح الفرسان الثلاثة',
  "Bishop's Opening": 'افتتاح الفيل',
  'Center Game Accepted': 'افتتاح الوسط المقبول',
  'Center Game': 'افتتاح الوسط',
  'Danish Gambit Accepted': 'غامبيت الدنماركي المقبول',
  'Danish Gambit Declined': 'غامبيت الدنماركي المرفوض',
  'Danish Gambit': 'غامبيت الدنماركي',
  'Evans Gambit': 'غامبيت إيفانز',
  'Colle System': 'نظام كولي',
  'Torre Attack': 'هجوم توري',
  'Trompowsky Attack': 'هجوم ترومبوفسكي',
  'Tarrasch Defense': 'دفاع تاراش',
  'Nimzowitsch Defense': 'دفاع نيمزوفيتش',
  'Nimzo-Larsen Attack': 'هجوم نيمزو-لارسن',
  'Owen Defense': 'دفاع أوين',
  'St. George Defense': 'دفاع سانت جورج',
  'Budapest Defense': 'دفاع بودابست',
  'Budapest Gambit': 'غامبيت بودابست',
  'Latvian Gambit Accepted': 'غامبيت لاتفيا المقبول',
  'Latvian Gambit': 'غامبيت لاتفيا',
  'Elephant Gambit': 'غامبيت الفيل',
  'Englund Gambit Declined': 'غامبيت إنغلوند المرفوض',
  'Englund Gambit': 'غامبيت إنغلوند',
  'Blackmar-Diemer Gambit Accepted': 'غامبيت بلاكمار-ديمر المقبول',
  'Blackmar-Diemer Gambit Declined': 'غامبيت بلاكمار-ديمر المرفوض',
  'Blackmar-Diemer Gambit': 'غامبيت بلاكمار-ديمر',
  'Blumenfeld Countergambit Accepted': 'غامبيت بلومنفيلد المضاد المقبول',
  'Blumenfeld Countergambit': 'غامبيت بلومنفيلد المضاد',
  'Ponziani Opening': 'افتتاح بونزياني',
  'Polish Opening': 'الافتتاح البولندي',
  'Polish Defense': 'الدفاع البولندي',
  'Grob Opening': 'افتتاح غروب',
  "Queen's Pawn Game": 'افتتاح بيدق الوزير',
  "Queen's Pawn": 'بيدق الوزير',
  "King's Pawn Game": 'افتتاح بيدق الملك',
  "King's Pawn Opening": 'افتتاح بيدق الملك',
  "King's Knight Opening": 'افتتاح حصان الملك',
  'Richter-Veresov Attack': 'هجوم ريختر-فيريسوف',
  'Rapport-Jobava System': 'نظام رابورت-جوبافا',
  'Zukertort Opening': 'افتتاح زوكيرتورت',
  'Zukertort Defense': 'دفاع زوكيرتورت',
  'Hungarian Opening': 'الافتتاح المجري',
  'Rubinstein Opening': 'افتتاح روبنشتاين',
  'Mieses Opening': 'افتتاح ميزيس',
  'Horwitz Defense': 'دفاع هورفيتز',
  'Czech Defense': 'الدفاع التشيكي',
  'Mexican Defense': 'الدفاع المكسيكي',
  'Portuguese Opening': 'الافتتاح البرتغالي',
  'Robatsch Defense': 'دفاع روباتش',
  'Hippopotamus Defense': 'دفاع فرس النهر',
  'Rat Defense': 'دفاع الفأر',
  'Lion Defense': 'دفاع الأسد',
  'Wade Defense': 'دفاع ويد',
  'Mikenas Defense': 'دفاع ميكيناس',
  'Marienbad System': 'نظام مارينباد',
  'Yusupov-Rubinstein System': 'نظام يوسوبوف-روبنشتاين',
  "Anderssen's Opening": 'افتتاح أندرسن',
  'Amar Opening': 'افتتاح أمار',
  'Barnes Opening': 'افتتاح بارنز',
  'Barnes Defense': 'دفاع بارنز',
  'Van Geet Opening': 'افتتاح فان غيت',
  "Van't Kruijs Opening": 'افتتاح فانت كرويس',
  'Saragossa Opening': 'افتتاح سرقسطة',
  'Clemenz Opening': 'افتتاح كليمينز',
  'Ware Opening': 'افتتاح وير',
  'Ware Defense': 'دفاع وير',
  'Borg Defense': 'دفاع بورغ',
  'Sodium Attack': 'هجوم الصوديوم',
  'Bongcloud Attack': 'هجوم بونغكلاود',
};

const List<MapEntry<String, String>> _kVariationReplacements = <MapEntry<String, String>>[
  MapEntry('Accelerated Dragon', 'التنين المعجل'),
  MapEntry('Mar del Plata', 'مار ديل بلاتا'),
  MapEntry('Cambridge Springs', 'كامبريدج سبرينغز'),
  MapEntry('Two Knights Defense', 'دفاع الحصانين'),
  MapEntry('Two Knights', 'الحصانين'),
  MapEntry('Four Knights', 'الفرسان الأربعة'),
  MapEntry('Three Knights', 'الفرسان الثلاثة'),
  MapEntry('Fried Liver', 'الكبد المقلي'),
  MapEntry('Giuoco Piano', 'جوكو بيانو'),
  MapEntry('Giuoco Pianissimo', 'جوكو بيانيسيمو'),
  MapEntry('Smith-Morra', 'سميث-مورا'),
  MapEntry('Grand Prix', 'الجائزة الكبرى'),
  MapEntry('Anti-Meran', 'مضاد ميران'),
  MapEntry('Anti-Marshall', 'مضاد مارشال'),
  MapEntry('Main Line', 'الخط الرئيسي'),
  MapEntry('Countergambit', 'غامبيت مضاد'),
  MapEntry('Najdorf', 'نايدورف'),
  MapEntry('Dragon', 'التنين'),
  MapEntry('Sveshnikov', 'سفيشنيكوف'),
  MapEntry('Scheveningen', 'شيفينينغن'),
  MapEntry('Rauzer', 'راوزر'),
  MapEntry('Taimanov', 'تايمانوف'),
  MapEntry('Alapin', 'ألابين'),
  MapEntry('Rossolimo', 'روسوليمو'),
  MapEntry('Moscow', 'موسكو'),
  MapEntry('Kalashnikov', 'كلاشنيكوف'),
  MapEntry('Pelikan', 'بيليكان'),
  MapEntry('Paulsen', 'بولسن'),
  MapEntry('Sozin', 'سوزين'),
  MapEntry('Winawer', 'فيناوير'),
  MapEntry('Tarrasch', 'تاراش'),
  MapEntry('Rubinstein', 'روبنشتاين'),
  MapEntry('Marshall', 'مارشال'),
  MapEntry('Berlin', 'برلين'),
  MapEntry('Morphy', 'مورفي'),
  MapEntry('Steinitz', 'شتاينيتز'),
  MapEntry('Lasker', 'لاسكر'),
  MapEntry('Chigorin', 'تشيغورين'),
  MapEntry('Tartakower', 'تارتاكوور'),
  MapEntry('Ragozin', 'راغوزين'),
  MapEntry('Orthodox', 'الأرثوذكسي'),
  MapEntry('Botvinnik', 'بوتفينيك'),
  MapEntry('Meran', 'ميران'),
  MapEntry('Leningrad', 'لينينغراد'),
  MapEntry('Stonewall', 'الجدار الحجري'),
  MapEntry('Sämisch', 'زاميش'),
  MapEntry('Saemisch', 'زاميش'),
  MapEntry('Fianchetto', 'فيانكيتو'),
  MapEntry('Panov', 'بانوف'),
  MapEntry('Evans', 'إيفانز'),
  MapEntry('Max Lange', 'ماكس لانغه'),
  MapEntry('Nimzowitsch', 'نيمزوفيتش'),
  MapEntry('Petrov', 'بتروف'),
  MapEntry('Philidor', 'فيليدور'),
  MapEntry('Kan', 'كان'),
  MapEntry('Gambit', 'غامبيت'),
  MapEntry('Variation', 'تفريع'),
  MapEntry('Attack', 'هجوم'),
  MapEntry('Defense', 'دفاع'),
  MapEntry('System', 'نظام'),
  MapEntry('Opening', 'افتتاح'),
  MapEntry('Classical', 'الكلاسيكي'),
  MapEntry('Modern', 'الحديث'),
  MapEntry('Advance', 'التقدم'),
  MapEntry('Exchange', 'التبادل'),
  MapEntry('Declined', 'المرفوض'),
  MapEntry('Accepted', 'المقبول'),
  MapEntry('Accelerated', 'المعجل'),
  MapEntry('Deferred', 'المؤجل'),
  MapEntry('Reversed', 'المعكوس'),
  MapEntry('Closed', 'المغلق'),
  MapEntry('Open', 'المفتوح'),
  MapEntry('Line', 'خط'),
  MapEntry('Trap', 'فخ'),
  MapEntry('Mate', 'مات'),
  MapEntry('with', 'مع'),
  MapEntry('and', 'و'),
];

final List<MapEntry<String, String>> _kSortedFamilies =
    _kFamilyTranslations.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));

final List<MapEntry<RegExp, String>> _kCompiledVariationRules =
    _kVariationReplacements
        .map(
          (e) => MapEntry(
            RegExp(
              '(?<![A-Za-z])${RegExp.escape(e.key)}(?![A-Za-z])',
              caseSensitive: false,
            ),
            e.value,
          ),
        )
        .toList(growable: false);

/// Translates an English ECO opening name (e.g.
/// `'Sicilian Defense: Najdorf Variation'`) into clean Arabic without
/// producing broken hybrid strings like `'Caro-Kann Defensive نظام'`.
String translateOpeningNameToArabic(String nameEn) {
  final trimmed = nameEn.trim();
  if (trimmed.isEmpty) return 'افتتاح شطرنجي';

  final colonIdx = trimmed.indexOf(':');
  final rawFamily =
      colonIdx >= 0 ? trimmed.substring(0, colonIdx).trim() : trimmed;
  final rawVariation =
      colonIdx >= 0 ? trimmed.substring(colonIdx + 1).trim() : '';

  final familyAr = _translateFamily(rawFamily);
  if (rawVariation.isEmpty) {
    return familyAr;
  }

  final variationAr = _translateKeywords(rawVariation);
  return '$familyAr: $variationAr';
}

String _translateFamily(String family) {
  final exact = _kFamilyTranslations[family];
  if (exact != null) return exact;

  // Handle comma-qualified families like "London System, with Bd3".
  final commaIdx = family.indexOf(',');
  if (commaIdx > 0) {
    final head = family.substring(0, commaIdx).trim();
    final tail = family.substring(commaIdx + 1).trim();
    final headAr = _translateFamily(head);
    final tailAr = _translateKeywords(tail);
    return '$headAr، $tailAr';
  }

  for (final entry in _kSortedFamilies) {
    if (family.toLowerCase().startsWith(entry.key.toLowerCase())) {
      final rest = family.substring(entry.key.length).trim();
      if (rest.isEmpty) return entry.value;
      return '${entry.value} ${_translateKeywords(rest)}';
    }
  }

  final translated = _translateKeywords(family);
  if (_containsArabic(translated) && !_hasMixedUntranslatedEnglish(translated)) {
    return translated;
  }
  return '\u2066$family\u2069';
}

String _translateKeywords(String input) {
  var out = input;
  for (final rule in _kCompiledVariationRules) {
    out = out.replaceAll(rule.key, rule.value);
  }
  out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
  // Never emit awkward half-translated hybrids like "Caro-Kann Defensive نظام"
  // or "English تفريع" — isolate the original English variation cleanly in LTR.
  if (!_containsArabic(out) || _hasMixedUntranslatedEnglish(out)) {
    return '\u2066$input\u2069';
  }
  return out;
}

/// True when a candidate Arabic translation still contains untranslated
/// English words (3+ consecutive lowercase/titlecase letters that are not a
/// chess move like `Bc4`, `Nf6`, `Qxd4`).
bool _hasMixedUntranslatedEnglish(String s) {
  final wordRe = RegExp(r'[A-Za-z][A-Za-z-]{2,}');
  for (final m in wordRe.allMatches(s)) {
    final tok = m.group(0) ?? '';
    // Allow chess SAN tokens (e.g. Qxd4, Nf3, O-O)
    if (RegExp(r'^[KQRBN]?[a-h]?[1-8]?x?[a-h][1-8][+#]?$').hasMatch(tok)) {
      continue;
    }
    if (tok == 'O-O' || tok == 'O-O-O') continue;
    return true;
  }
  return false;
}

bool _containsArabic(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

class _EcoTrieNode {
  final Map<String, _EcoTrieNode> children = <String, _EcoTrieNode>{};
  String? san;
  OpeningLine? line;
  int count = 0;
  OpeningLine? sample;

  /// The ECO data encodes castling king-takes-rook (`e1h1`) while played
  /// moves may be standard UCI (`e1g1`) or vice versa. Try the exact move
  /// first, then the other castling encoding, so opening detection and
  /// candidate moves keep working after castling.
  _EcoTrieNode? child(String uci) =>
      children[uci] ??
      (_castlingAlias[uci] == null ? null : children[_castlingAlias[uci]!]);

  static const Map<String, String> _castlingAlias = {
    'e1g1': 'e1h1',
    'e1h1': 'e1g1',
    'e1c1': 'e1a1',
    'e1a1': 'e1c1',
    'e8g8': 'e8h8',
    'e8h8': 'e8g8',
    'e8c8': 'e8a8',
    'e8a8': 'e8c8',
  };
}

/// Fast O(moves) prefix-trie backed database of ECO opening lines.
class EcoDatabase {
  EcoDatabase._(this.allLines, this._root);

  /// Constructs an [EcoDatabase] from [lines], indexing all moves in a prefix trie.
  factory EcoDatabase.fromLines(List<OpeningLine> lines) {
    final root = _EcoTrieNode();
    for (final line in lines) {
      if (line.movesUci.isEmpty) continue;
      var cur = root;
      for (var i = 0; i < line.movesUci.length; i++) {
        final uci = line.movesUci[i];
        final child = cur.children.putIfAbsent(uci, _EcoTrieNode.new);
        if (child.san == null && i < line.movesSan.length) {
          child.san = line.movesSan[i];
        }
        child.count += 1;
        child.sample ??= line;
        cur = child;
      }
      cur.line ??= line;
    }
    return EcoDatabase._(List<OpeningLine>.unmodifiable(lines), root);
  }

  final List<OpeningLine> allLines;
  final _EcoTrieNode _root;

  /// Fallback database containing only the curated [kOpeningLines].
  static final EcoDatabase fallback = EcoDatabase.fromLines(kOpeningLines);

  /// Decodes a gzipped ECO TSV (`<eco>\t<nameEn>\t<uci>\t<san>`) into an [EcoDatabase].
  static EcoDatabase fromRawBytes(Uint8List gzBytes) => _decodeAndBuild(gzBytes);

  /// Loads and builds the CC0 ECO database + Arabic opening dictionary on a background isolate.
  static Future<EcoDatabase> loadFromAsset() async {
    try {
      final data = await rootBundle.load(_ecoAssetPath);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      Uint8List? arabicGzBytes;
      try {
        final arData = await rootBundle.load(_arabicOpeningsAssetPath);
        arabicGzBytes = arData.buffer.asUint8List(
          arData.offsetInBytes,
          arData.lengthInBytes,
        );
      } catch (_) {}

      if (kIsWeb) {
        return _decodeAndBuild(bytes, arabicOpeningsGz: arabicGzBytes);
      }
      return await runCompute(
        () => _decodeAndBuild(bytes, arabicOpeningsGz: arabicGzBytes),
      );
    } catch (_) {
      return fallback;
    }
  }

  /// Detects the deepest matching opening in **O(playedUci.length)** via the trie.
  OpeningLine? detect(
    List<String> playedUci, {
    List<OpeningLine> extraLines = const [],
  }) {
    if (playedUci.isEmpty) return null;

    OpeningLine? best;
    var bestLen = 0;
    var cur = _root;
    for (var i = 0; i < playedUci.length; i++) {
      final next = cur.child(playedUci[i]);
      if (next == null) break;
      cur = next;
      if (cur.line != null) {
        best = cur.line;
        bestLen = i + 1;
      }
    }

    if (extraLines.isNotEmpty) {
      for (final line in extraLines) {
        final len = line.movesUci.length;
        if (len == 0 || len > playedUci.length || len <= bestLen) continue;
        var matches = true;
        for (var i = 0; i < len; i++) {
          if (line.movesUci[i] != playedUci[i]) {
            matches = false;
            break;
          }
        }
        if (matches) {
          best = line;
          bestLen = len;
        }
      }
    }

    return best;
  }

  /// Returns next book moves after [prefixUci] sorted by popularity (`count` desc).
  List<({String uci, String san, int count, OpeningLine? sample})> candidates(
    List<String> prefixUci, {
    List<OpeningLine> extraLines = const [],
  }) {
    _EcoTrieNode? cur = _root;
    for (final move in prefixUci) {
      cur = cur?.child(move);
      if (cur == null) break;
    }

    final merged =
        <String, ({String san, int count, OpeningLine? sample})>{};

    if (cur != null) {
      for (final entry in cur.children.entries) {
        final node = entry.value;
        merged[entry.key] = (
          san: node.san ?? entry.key,
          count: node.count,
          sample: node.sample,
        );
      }
    }

    if (extraLines.isNotEmpty) {
      for (final line in extraLines) {
        if (line.movesUci.length <= prefixUci.length) continue;
        var matches = true;
        for (var i = 0; i < prefixUci.length; i++) {
          if (line.movesUci[i] != prefixUci[i]) {
            matches = false;
            break;
          }
        }
        if (!matches) continue;
        final nextUci = line.movesUci[prefixUci.length];
        final nextSan = prefixUci.length < line.movesSan.length
            ? line.movesSan[prefixUci.length]
            : nextUci;
        final existing = merged[nextUci];
        if (existing == null) {
          merged[nextUci] = (san: nextSan, count: 1, sample: line);
        } else {
          merged[nextUci] = (
            san: existing.san,
            count: existing.count + 1,
            sample: existing.sample ?? line,
          );
        }
      }
    }

    final result = merged.entries
        .map(
          (e) => (
            uci: e.key,
            san: e.value.san,
            count: e.value.count,
            sample: e.value.sample,
          ),
        )
        .toList()
      ..sort((a, b) {
        final cmp = b.count.compareTo(a.count);
        return cmp != 0 ? cmp : a.san.compareTo(b.san);
      });
    return result;
  }

  /// Searches openings by ECO code, English name, or Arabic name.
  List<OpeningLine> search(
    String query, {
    Side? side,
    List<OpeningLine> extraLines = const [],
    int limit = 60,
  }) {
    final q = query.trim().toLowerCase();
    final results = <OpeningLine>[];

    void scan(List<OpeningLine> source) {
      for (final line in source) {
        if (results.length >= limit) return;
        if (side != null && line.side != side) continue;
        if (q.isEmpty ||
            line.eco.toLowerCase().contains(q) ||
            line.nameEn.toLowerCase().contains(q) ||
            line.nameAr.toLowerCase().contains(q)) {
          results.add(line);
        }
      }
    }

    if (extraLines.isNotEmpty) scan(extraLines);
    scan(allLines);
    return results;
  }
}

Map<String, String> _decodeArabicOpeningsMap(Uint8List? gzBytes) {
  if (gzBytes == null) return const {};
  try {
    final decoded =
        jsonDecode(utf8.decode(gzipDecodeBytes(gzBytes))) as Map<String, dynamic>;
    final tr = decoded['translations'];
    if (tr is! Map<String, dynamic>) return const {};
    final out = <String, String>{};
    for (final e in tr.entries) {
      if (e.value is String && (e.value as String).trim().isNotEmpty) {
        out[e.key.trim().toLowerCase()] = (e.value as String).trim();
      }
    }
    return out;
  } catch (_) {
    return const {};
  }
}

String _resolveArabicOpeningName(
  String nameEn,
  Map<String, String> arabicDict,
) {
  if (arabicDict.isNotEmpty) {
    final direct = arabicDict[nameEn.trim().toLowerCase()];
    if (direct != null && direct.isNotEmpty) return direct;
    final colonIdx = nameEn.indexOf(':');
    if (colonIdx > 0) {
      final fam = nameEn.substring(0, colonIdx).trim();
      final sub = nameEn.substring(colonIdx + 1).trim();
      final famAr = arabicDict[fam.toLowerCase()];
      final subAr = arabicDict[sub.toLowerCase()];
      if (famAr != null && subAr != null) return '$famAr: $subAr';
      if (famAr != null) {
        final subParts = sub.split(',');
        if (subParts.length > 1) {
          final translatedParts = <String>[];
          var allClean = true;
          for (final rawP in subParts) {
            final p = rawP.trim();
            final hit = arabicDict[p.toLowerCase()];
            if (hit != null && hit.isNotEmpty) {
              translatedParts.add(hit);
            } else {
              allClean = false;
              translatedParts.add('\u2066$p\u2069');
            }
          }
          if (allClean) {
            return '$famAr: ${translatedParts.join('، ')}';
          }
          return '$famAr: \u2066$sub\u2069';
        }
        return '$famAr: ${translateOpeningNameToArabic(sub)}';
      }
    }
  }
  return translateOpeningNameToArabic(nameEn);
}

EcoDatabase _decodeAndBuild(Uint8List gzBytes, {Uint8List? arabicOpeningsGz}) {
  final rawBytes = gzipDecodeBytes(gzBytes);
  final tsv = utf8.decode(rawBytes);
  final arabicDict = _decodeArabicOpeningsMap(arabicOpeningsGz);

  final merged = <OpeningLine>[...kOpeningLines];
  final seenUci = <String>{
    for (final line in kOpeningLines) line.movesUci.join(' '),
  };

  var index = 0;
  for (final rawLine in const LineSplitter().convert(tsv)) {
    if (rawLine.isEmpty) continue;
    final parts = rawLine.split('\t');
    if (parts.length < 4) continue;

    final eco = parts[0].trim();
    final nameEn = parts[1].trim();
    final uciStr = parts[2].trim();
    final sanStr = parts[3].trim();
    if (eco.isEmpty || nameEn.isEmpty || uciStr.isEmpty) continue;
    if (!seenUci.add(uciStr)) continue;

    final movesUci = uciStr.split(' ');
    final movesSan = sanStr.isEmpty ? movesUci : sanStr.split(' ');
    final nameAr = _resolveArabicOpeningName(nameEn, arabicDict);
    final category = _categoryForEco(eco);
    final side = _inferSide(nameEn);
    final difficulty = ((movesUci.length / 2).ceil()).clamp(1, 3);

    merged.add(
      OpeningLine(
        id: 'cc0_${eco.toLowerCase()}_$index',
        eco: eco,
        nameAr: nameAr,
        nameEn: nameEn,
        side: side,
        category: category,
        movesUci: movesUci,
        movesSan: movesSan,
        ideaAr:
            'خط افتتاحي مصنف (\u2066$eco\u2069): $nameAr عبر النقلات \u2066${movesSan.take(6).join(' ')}\u2069.',
        ideaEn: 'ECO $eco line: $nameEn (${movesSan.take(6).join(' ')}).',
        keyTrapAr: 'راجع تسلسل النقلات بدقة وتجنب الأخطاء التكتيكية المبكرة.',
        keyTrapEn: 'Follow move-order precision and watch for early tactical traps.',
        difficulty: difficulty,
      ),
    );
    index++;
  }

  return EcoDatabase.fromLines(merged);
}

String _categoryForEco(String eco) {
  if (eco.isEmpty) return 'flank';
  switch (eco[0].toUpperCase()) {
    case 'A':
      return 'flank';
    case 'B':
      return 'semiOpen';
    case 'C':
      return 'open';
    case 'D':
      return 'closed';
    case 'E':
      return 'indian';
    default:
      return 'flank';
  }
}

const List<String> _kBlackOpeningMarkers = <String>[
  'sicilian',
  'french',
  'caro-kann',
  'scandinavian',
  'pirc',
  'modern',
  'alekhine',
  'petroff',
  'petrov',
  'philidor',
  "king's indian defense",
  'nimzo-indian',
  "queen's indian",
  'bogo-indian',
  'grunfeld',
  'grünfeld',
  'benoni',
  'benko',
  'dutch',
  'semi-slav',
  'slav',
  "queen's gambit declined",
  "queen's gambit accepted",
  'berlin defense',
  'marshall',
  'owen',
  'st. george',
  'budapest',
];

Side _inferSide(String nameEn) {
  final lower = nameEn.toLowerCase();
  if (lower.contains("king's indian attack")) {
    return Side.white;
  }
  for (final marker in _kBlackOpeningMarkers) {
    if (lower.contains(marker)) {
      return Side.black;
    }
  }
  return Side.white;
}

/// Asynchronous provider loading the full 3,865+ line CC0 ECO opening database.
final ecoDatabaseProvider = FutureProvider<EcoDatabase>(
  (ref) => EcoDatabase.loadFromAsset(),
);
