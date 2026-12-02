import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chessmind/core/audio/chess_sound_service.dart';
import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/data/eco_database_loader.dart';
import 'package:chessmind/data/puzzles_database_loader.dart';
import 'package:chessmind/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class E2EMode {
  E2EMode._();

  static String get current {
    final env = Platform.environment['CHESSMIND_E2E_MODE'] ??
        Platform.environment['E2E_MODE'] ??
        const String.fromEnvironment('CHESSMIND_E2E_MODE');
    final normalized = env.trim().toLowerCase();
    if (normalized == 'live') return 'live';
    if (normalized == 'selftest') return 'selftest';
    return 'predeploy';
  }

  static bool get isLive => current == 'live';
  static bool get isSelftest => current == 'selftest';
  static bool get isPredeploy => current == 'predeploy';
}

class NoopSoundService extends ChessSoundService {
  @override
  Future<void> play(
    ChessSoundType type, {
    required bool soundEnabled,
    required bool hapticsEnabled,
  }) async {}
}

Directory resolveRepoRoot() {
  var dir = Directory.current.absolute;
  for (var i = 0; i < 8; i++) {
    final hasE2e = Directory('${dir.path}${Platform.pathSeparator}e2e_tests').existsSync();
    final hasFlutter = Directory('${dir.path}${Platform.pathSeparator}chessmind').existsSync();
    if (hasE2e && hasFlutter) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError('Could not locate Chess repo root from ${Directory.current.path}');
}

Map<String, dynamic> loadE2EConfig(Directory repoRoot) {
  final explicit = Platform.environment['CHESSMIND_E2E_CONFIG'];
  final fileName = E2EMode.isLive ? 'e2e.live.example.json' : 'e2e.predeploy.json';
  final cfgFile = (explicit != null && explicit.trim().isNotEmpty && File(explicit).existsSync())
      ? File(explicit)
      : File('${repoRoot.path}${Platform.pathSeparator}e2e_tests${Platform.pathSeparator}config${Platform.pathSeparator}$fileName');
  if (!cfgFile.existsSync()) {
    throw StateError('Missing E2E config at ${cfgFile.path}');
  }
  return jsonDecode(cfgFile.readAsStringSync()) as Map<String, dynamic>;
}

String resolveLiveOrMockKey(Map<String, dynamic> cfg, {String user = 'u1'}) {
  if (E2EMode.isLive) {
    final keyEnvVars = cfg['keyEnvVars'] as Map<String, dynamic>? ?? const {};
    final envName = (keyEnvVars[user] as String?) ?? 'CHESSMIND_KEY_1';
    final val = Platform.environment[envName] ?? '';
    if (val.isEmpty) {
      throw StateError('Live mode requires env var $envName');
    }
    return val;
  }
  final mockKeys = cfg['mockKeys'] as Map<String, dynamic>? ?? const {};
  return (mockKeys[user] as String?) ?? 'test-key-$user-predeploy';
}

Future<List<FlutterErrorDetails>> pumpChessMindApp(
  WidgetTester tester, {
  Size viewport = const Size(390, 844),
  String locale = 'ar',
  ThemeMode themeMode = ThemeMode.dark,
  double textScaleFactor = 1.0,
  EcoDatabase? ecoDb,
  PuzzlesDatabase? puzzlesDb,
  Map<String, Object>? extraPrefs,
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  if (textScaleFactor != 1.0) {
    tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  final initialPrefs = <String, Object>{
    'settings_locale': locale,
    'settings_theme': themeMode.index,
    'settings_sound': false,
    'settings_haptics': false,
    ...?extraPrefs,
  };
  SharedPreferences.setMockInitialValues(initialPrefs);
  final prefs = await SharedPreferences.getInstance();

  final capturedErrors = <FlutterErrorDetails>[];
  final prevOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    capturedErrors.add(details);
  };
  try {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          chessEngineProvider.overrideWithValue(LocalDartEngineService()),
          soundServiceProvider.overrideWithValue(NoopSoundService()),
          if (ecoDb != null) ecoDatabaseProvider.overrideWith((ref) async => ecoDb),
          if (puzzlesDb != null) puzzlesDatabaseProvider.overrideWith((ref) async => puzzlesDb),
        ],
        child: const ChessMindApp(),
      ),
    );
    await tester.pumpAndSettle();
  } finally {
    FlutterError.onError = prevOnError;
  }
  return capturedErrors;
}

void expectNoFlutterErrors(List<FlutterErrorDetails> errors, {String context = ''}) {
  final msg = errors.map((e) => e.exceptionAsString()).join('\n');
  expect(errors, isEmpty, reason: 'Unexpected FlutterError(s) $context:\n$msg');
}

(EcoDatabase, PuzzlesDatabase) loadFlutterAssetsDatabases(Directory repoRoot) {
  final sep = Platform.pathSeparator;
  final ecoBytes = File('${repoRoot.path}${sep}chessmind${sep}assets${sep}data${sep}eco_openings.tsv.gz').readAsBytesSync();
  final puzBytes = File('${repoRoot.path}${sep}chessmind${sep}assets${sep}data${sep}puzzles_cc0.tsv.gz').readAsBytesSync();
  return (EcoDatabase.fromRawBytes(ecoBytes), PuzzlesDatabase.fromRawBytes(puzBytes));
}

String readAllChessmindLibSource(Directory repoRoot) {
  final libDir = Directory('${repoRoot.path}${Platform.pathSeparator}chessmind${Platform.pathSeparator}lib');
  if (!libDir.existsSync()) return '';
  final sb = StringBuffer();
  for (final entity in libDir.listSync(recursive: true)) {
    if (entity is File && entity.path.endsWith('.dart')) {
      sb.writeln('// FILE: ${entity.path}');
      sb.writeln(entity.readAsStringSync());
    }
  }
  return sb.toString();
}

class ApkZipEntry {
  const ApkZipEntry(this.name, this.compressedSize, this.uncompressedSize);
  final String name;
  final int compressedSize;
  final int uncompressedSize;
}

List<ApkZipEntry> readApkZipEntries(File apkFile) {
  final bytes = apkFile.readAsBytesSync();
  final bd = ByteData.sublistView(bytes);

  // Locate End of Central Directory (0x06054b50)
  var eocdOffset = -1;
  final minOff = (bytes.length - 65557).clamp(0, bytes.length);
  for (var i = bytes.length - 22; i >= minOff; i--) {
    if (bytes[i] == 0x50 &&
        bytes[i + 1] == 0x4b &&
        bytes[i + 2] == 0x05 &&
        bytes[i + 3] == 0x06) {
      eocdOffset = i;
      break;
    }
  }
  if (eocdOffset < 0) {
    throw FormatException('Invalid APK ZIP (missing EOCD): ${apkFile.path}');
  }

  final totalEntries = bd.getUint16(eocdOffset + 10, Endian.little);
  var offset = bd.getUint32(eocdOffset + 16, Endian.little);
  final entries = <ApkZipEntry>[];

  for (var i = 0; i < totalEntries && offset + 46 <= bytes.length; i++) {
    final sig = bd.getUint32(offset, Endian.little);
    if (sig != 0x02014b50) break;
    final compSize = bd.getUint32(offset + 20, Endian.little);
    final uncompSize = bd.getUint32(offset + 24, Endian.little);
    final nameLen = bd.getUint16(offset + 28, Endian.little);
    final extraLen = bd.getUint16(offset + 30, Endian.little);
    final commentLen = bd.getUint16(offset + 32, Endian.little);
    final name = utf8.decode(bytes.sublist(offset + 46, offset + 46 + nameLen), allowMalformed: true);
    entries.add(ApkZipEntry(name, compSize, uncompSize));
    offset += 46 + nameLen + extraLen + commentLen;
  }
  return entries;
}

class LoopbackMockServer {
  LoopbackMockServer._(this._server, this.validKeys);

  final HttpServer _server;
  final Map<String, String> validKeys; // key -> userId
  final Map<String, Map<String, dynamic>> _userStates = {};
  final Set<String> _syzygyCache = {};
  int? forceStatusCode;
  bool returnMalformedJson = false;
  int syncPostCount = 0;

  Uri get baseUri => Uri.parse('http://127.0.0.1:${_server.port}');

  static Future<LoopbackMockServer> start({Map<String, String>? keys}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final keyMap = keys ??
        const {
          'test-key-u1-predeploy': 'u1',
          'test-key-u2-predeploy': 'u2',
          'test-key-u3-predeploy': 'u3',
        };
    final mock = LoopbackMockServer._(server, keyMap);
    mock._listen();
    return mock;
  }

  Map<String, dynamic> _defaultState() => {
        'xp': 0,
        'streak_score': 0,
        'last_trained_date': null,
        'learned_lines': <String, dynamic>{},
        'mistake_cards': <String, dynamic>{},
        'course_progress': <String, dynamic>{},
        'endgame_progress': <String, dynamic>{},
        'solved_puzzles': <String>[],
        'profile_stats': <String, dynamic>{},
        'settings': <String, dynamic>{},
      };

  void _listen() {
    _server.listen((HttpRequest req) async {
      try {
        if (returnMalformedJson) {
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.json;
          req.response.write('{truncated_malformed_json');
          await req.response.close();
          return;
        }

        if (forceStatusCode != null) {
          req.response.statusCode = forceStatusCode!;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({
            'error': {'code': 'FORCED_${forceStatusCode!}', 'message': 'Injected status'}
          }));
          await req.response.close();
          return;
        }

        final path = req.uri.path;
        if (path == '/v1/health') {
          await _writeJson(req, 200, {
            'status': 'ok',
            'stockfish_ready': true,
            'puzzles_count': 155240,
            'openings_count': 260000,
            'active_analyses': 0,
            'max_concurrent_analyses': 2,
          });
          return;
        }

        // Auth check
        final apiKey = req.headers.value('x-chessmind-key');
        if (apiKey == null || apiKey.trim().isEmpty) {
          await _writeJson(req, 401, {
            'error': {'code': 'AUTH_MISSING', 'message': 'Missing X-ChessMind-Key'}
          });
          return;
        }
        final userId = validKeys[apiKey];
        if (userId == null) {
          await _writeJson(req, 403, {
            'error': {'code': 'AUTH_INVALID', 'message': 'Invalid X-ChessMind-Key'}
          });
          return;
        }

        if (path == '/v1/engine/analyze' && req.method == 'POST') {
          await utf8.decoder.bind(req).join();
          await _writeJson(req, 200, {
            'eval_cp': 24,
            'mate_in': null,
            'best_move_uci': 'e7e5',
            'pv': ['e7e5', 'g1f3', 'b8c6'],
            'lines': [
              {'rank': 1, 'eval_cp': 24, 'pv': ['e7e5', 'g1f3']},
              {'rank': 2, 'eval_cp': 18, 'pv': ['c7c5', 'g1f3']},
            ],
          });
          return;
        }

        if (path == '/v1/puzzles/query' && req.method == 'GET') {
          await _writeJson(req, 200, {
            'total': 155240,
            'items': [
              {
                'id': 'lotus_fork_1',
                'fen': 'r3k3/8/8/3N4/8/8/8/4K3 w - - 0 1',
                'rating': 1150,
                'moves_uci': ['d5c7', 'e8d8', 'c7a8'],
                'themes': ['fork'],
              }
            ],
          });
          return;
        }

        if (path == '/v1/openings/search' && req.method == 'GET') {
          await _writeJson(req, 200, {
            'total': 1,
            'items': [
              {
                'fen': 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
                'eco': 'B20',
                'name_en': 'Sicilian Defense',
                'name_ar': 'الدفاع الصقلي',
                'elo_band': '1400_1900',
                'white_wins': 1200,
                'draws': 800,
                'black_wins': 1100,
                'total_games': 3100,
                'top_moves': [
                  {'uci': 'c7c5', 'san': 'c5', 'games': 3100}
                ],
              }
            ],
          });
          return;
        }

        if (path == '/v1/syzygy/probe' && req.method == 'GET') {
          final fen = req.uri.queryParameters['fen'] ?? '';
          final cached = _syzygyCache.contains(fen);
          _syzygyCache.add(fen);
          await _writeJson(req, 200, {
            'category': 'win',
            'dtz': 15,
            'dtm': 17,
            'best_move_uci': 'e2e4',
            'moves': [
              {'uci': 'e2e4', 'san': 'e4', 'category': 'win', 'dtz': 15, 'dtm': 17}
            ],
            'cached': cached,
          });
          return;
        }

        if (path == '/v1/sync') {
          final cur = _userStates.putIfAbsent(userId, _defaultState);
          if (req.method == 'GET') {
            await _writeJson(req, 200, {
              'server_updated_at': DateTime.now().toUtc().toIso8601String(),
              'state': cur,
              'conflict_resolutions': <dynamic>[],
            });
            return;
          }
          if (req.method == 'POST') {
            syncPostCount++;
            final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
            final incoming = (body['state'] as Map<String, dynamic>?) ?? const {};
            final curXp = cur['xp'] as int? ?? 0;
            final incXp = incoming['xp'] as int? ?? 0;
            if (incXp > curXp) cur['xp'] = incXp;

            final curStreak = cur['streak_score'] as int? ?? 0;
            final incStreak = incoming['streak_score'] as int? ?? 0;
            if (incStreak > curStreak) cur['streak_score'] = incStreak;

            final solved = <String>{
              ...((cur['solved_puzzles'] as List?)?.cast<String>() ?? const []),
              ...((incoming['solved_puzzles'] as List?)?.cast<String>() ?? const []),
            };
            cur['solved_puzzles'] = solved.toList()..sort();

            for (final key in const ['learned_lines', 'mistake_cards', 'course_progress', 'endgame_progress']) {
              final existingMap = Map<String, dynamic>.from((cur[key] as Map?) ?? const {});
              final incMap = (incoming[key] as Map?) ?? const {};
              for (final entry in incMap.entries) {
                existingMap[entry.key.toString()] = entry.value;
              }
              cur[key] = existingMap;
            }

            await _writeJson(req, 200, {
              'server_updated_at': DateTime.now().toUtc().toIso8601String(),
              'state': cur,
              'conflict_resolutions': <dynamic>[],
            });
            return;
          }
        }

        await _writeJson(req, 404, {
          'error': {'code': 'NOT_FOUND', 'message': 'Route $path not found'}
        });
      } catch (e) {
        await _writeJson(req, 500, {
          'error': {'code': 'INTERNAL', 'message': e.toString()}
        });
      }
    });
  }

  Future<void> _writeJson(HttpRequest req, int status, Map<String, dynamic> data) async {
    req.response.statusCode = status;
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(data));
    await req.response.close();
  }

  Future<void> close() => _server.close(force: true);
}

// Reference contract validators used for selftest fixtures and v6.0 opaque-box checks
class PlacementValidator {
  static int estimateElo(int score) {
    final clamped = score.clamp(0, 5);
    return 550 + clamped * 220;
  }
}

class EloProjectionValidator {
  static ({int targetElo, int weeks, int safeDaily}) project({
    required int currentElo,
    required int completed,
    required int total,
    required int lessonsPerDay,
  }) {
    final safeDaily = lessonsPerDay < 1 ? 1 : lessonsPerDay;
    final targetElo = currentElo < 950
        ? 1000
        : currentElo < 1150
            ? 1200
            : currentElo < 1450
                ? 1500
                : currentElo < 1750
                    ? 1800
                    : currentElo < 1950
                        ? 2000
                        : currentElo + 150;
    final rem = (total - completed) < 8 ? 8 : (total - completed);
    final weeks = (rem / (safeDaily * 7)).ceil().clamp(2, 16);
    return (targetElo: targetElo, weeks: weeks, safeDaily: safeDaily);
  }
}

class ThreeBoxMasteryState {
  ThreeBoxMasteryState({this.points = 0, this.bucket = 0, this.streak = 0});
  int points;
  int bucket; // 0=Mistake, 1=Unsure, 2=Done
  int streak;

  void record(bool solvedCleanly) {
    if (!solvedCleanly) {
      points = (points - 2).clamp(0, 10);
      bucket = 0;
      streak = 0;
      return;
    }
    if (points < 2) {
      points = 2;
    } else if (points < 4) {
      points = 4;
    } else if (points < 10) {
      points += 1;
    }
    bucket = points >= 6 ? 2 : 1;
    streak += 1;
  }
}

class ForgivingStreakValidator {
  static int compute(int score, String? lastDate, String todayDate) {
    final safe = score < 0 ? 0 : score;
    if (lastDate == null || lastDate.trim().isEmpty) return safe;
    final last = DateTime.tryParse(lastDate);
    final today = DateTime.tryParse(todayDate);
    if (last == null || today == null) return safe;
    final delta = today.difference(last).inDays;
    if (delta <= 1) return safe;
    return (safe - (delta - 1)).clamp(0, 1000000);
  }
}

class RarityTierValidator {
  static const tiers = [
    (key: 'base', games: 0, streak: 0, mastery: 0),
    (key: 'bronze', games: 3, streak: 2, mastery: 6),
    (key: 'silver', games: 8, streak: 5, mastery: 16),
    (key: 'gold', games: 18, streak: 10, mastery: 35),
    (key: 'blooming', games: 35, streak: 18, mastery: 70),
    (key: 'prismatic', games: 60, streak: 30, mastery: 120),
  ];

  static String computeKey(int games, int streak, int mastery) {
    var key = 'base';
    for (final t in tiers) {
      if (games >= t.games && streak >= t.streak && mastery >= t.mastery) {
        key = t.key;
      }
    }
    return key;
  }
}

class _RealHttpOverrides extends HttpOverrides {}

Future<T> runWithRealHttp<T>(Future<T> Function() action) =>
    HttpOverrides.runWithHttpOverrides(action, _RealHttpOverrides());

class OfflineSyncQueueClient {
  final List<Map<String, dynamic>> _pending = [];
  int get pendingCount => _pending.length;

  void enqueue(Map<String, dynamic> stateDelta) => _pending.add(stateDelta);

  Future<bool> flush(Uri baseUri, String apiKey) => runWithRealHttp(() async {
    final http = HttpClient();
    try {
      while (_pending.isNotEmpty) {
        final next = _pending.first;
        final req = await http.postUrl(baseUri.resolve('/v1/sync'));
        req.headers.set('X-ChessMind-Key', apiKey);
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode({
          'schema_version': 1,
          'client_app': 'flutter',
          'device_id': 'flutter-e2e-test',
          'platform': 'android',
          'client_updated_at': DateTime.now().toUtc().toIso8601String(),
          'state': next,
        }));
        final resp = await req.close();
        await resp.drain<void>();
        if (resp.statusCode != 200) return false;
        _pending.removeAt(0);
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      http.close(force: true);
    }
  });
}

bool containsArabicUnicode(String? text) =>
    text != null && RegExp(r'[\u0600-\u06FF]').hasMatch(text);

Map<String, dynamic> readGzipJson(File file) {
  final raw = file.readAsBytesSync();
  final text = (raw.length >= 2 && raw[0] == 0x1F && raw[1] == 0x8B)
      ? utf8.decode(gzip.decode(raw))
      : utf8.decode(raw);
  return jsonDecode(text) as Map<String, dynamic>;
}

class CoursesBundleStats {
  const CoursesBundleStats({
    required this.chapters,
    required this.sections,
    required this.lessons,
    required this.snippets,
    required this.typeCounts,
    required this.quizzes,
    required this.arrows,
    required this.circles,
    required this.arabicCoverage,
    required this.chapterIds,
  });

  final int chapters;
  final int sections;
  final int lessons;
  final int snippets;
  final Map<String, int> typeCounts;
  final int quizzes;
  final int arrows;
  final int circles;
  final double arabicCoverage;
  final List<String> chapterIds;
}

CoursesBundleStats inspectCoursesBundle(Map<String, dynamic> json) {
  final chaptersList = (json['chapters'] as List).cast<Map<String, dynamic>>();
  final chapterIds = <String>[];
  var sections = 0;
  var lessons = 0;
  var snippets = 0;
  var quizzes = 0;
  var arrows = 0;
  var circles = 0;
  var arabicTotal = 0;
  var arabicPresent = 0;
  final typeCounts = <String, int>{};

  for (final ch in chaptersList) {
    chapterIds.add(ch['chapter'] as String);
    for (final sec in (ch['sections'] as List).cast<Map<String, dynamic>>()) {
      sections++;
      for (final el in (sec['elements'] as List).cast<Map<String, dynamic>>()) {
        lessons++;
        final data = el['data'] as Map<String, dynamic>;
        for (final sn in (data['snippets'] as List).cast<Map<String, dynamic>>()) {
          snippets++;
          final t = sn['type'] as String;
          typeCounts[t] = (typeCounts[t] ?? 0) + 1;

          final comment = sn['comment'] as String?;
          if (comment != null && comment.trim().isNotEmpty) {
            arabicTotal++;
            if (containsArabicUnicode(sn['comment_ar'] as String?)) {
              arabicPresent++;
            }
          }
          if (sn['quiz'] is Map<String, dynamic>) {
            quizzes++;
            final q = sn['quiz'] as Map<String, dynamic>;
            final opts = q['options'] as List;
            final idx = q['correct_option_index'] as int;
            expect(opts.length, greaterThanOrEqualTo(2));
            expect(idx, inInclusiveRange(0, opts.length - 1));
          }
          if (sn['arrows'] is Map<String, dynamic>) arrows++;
          if (sn['circles'] is Map<String, dynamic>) circles++;
        }
      }
    }
  }

  return CoursesBundleStats(
    chapters: chaptersList.length,
    sections: sections,
    lessons: lessons,
    snippets: snippets,
    typeCounts: typeCounts,
    quizzes: quizzes,
    arrows: arrows,
    circles: circles,
    arabicCoverage: arabicTotal == 0 ? 1.0 : arabicPresent / arabicTotal,
    chapterIds: chapterIds,
  );
}

String? lookupArabicWithTrim(Map<String, dynamic> translations, String key) {
  final exact = translations[key];
  if (exact is String && exact.trim().isNotEmpty) return exact;
  final trimmed = key.trim();
  final hit = translations[trimmed];
  if (hit is String && hit.trim().isNotEmpty) return hit;
  for (final entry in translations.entries) {
    if (entry.key.trim() == trimmed && entry.value is String && (entry.value as String).trim().isNotEmpty) {
      return entry.value as String;
    }
  }
  return null;
}
