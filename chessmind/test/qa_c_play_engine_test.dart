import 'package:chessmind/core/engine/chess_engine_service.dart';
import 'package:chessmind/core/storage/app_storage.dart';
import 'package:chessmind/core/storage/secure_secrets_store.dart';
import 'package:chessmind/features/play/play_controller.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Engine that always fails: throws or returns garbage.
class _BrokenEngine extends ChessEngineService {
  _BrokenEngine({this.garbage = false});

  final bool garbage;

  @override
  String get engineDisplayName => 'Broken';

  @override
  bool get isNativeStockfish => false;

  @override
  Future<void> initialize() async {}

  @override
  Future<EngineEvaluation> evaluate(
    String fen, {
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async =>
      throw StateError('engine down');

  @override
  Future<List<EnginePvLine>> evaluateMultiPv(
    String fen, {
    int multiPv = 3,
    int depth = 10,
    int? moveTimeMs,
    bool isChess960 = false,
  }) async {
    if (garbage) {
      return const [EnginePvLine(rank: 1, centipawns: 0, pv: ['a1a8'], depth: 1)];
    }
    throw StateError('engine down');
  }

  @override
  Future<String?> chooseBotMove(
    String fen,
    BotLevel bot, {
    bool isChess960 = false,
  }) async {
    if (garbage) return 'a1a8'; // illegal from any normal position
    throw StateError('engine down');
  }

  @override
  Future<void> dispose() async {}
}

Future<ProviderContainer> _container(ChessEngineService engine) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      secureSecretsProvider.overrideWithValue(SecureSecretsStore.inMemory()),
      chessEngineProvider.overrideWithValue(engine),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('QA-C flag fall (M3)', () {
    test('flag with lone-king opponent is a draw', () {
      final pos = Chess.fromSetup(Setup.parseFen('8/8/4k3/8/8/3QK3/8/8 w - - 0 1'));
      // White flags, Black (bare king) cannot mate -> draw.
      expect(PlayController.flagGameWinner(pos, Side.white), isNull);
      // Black flags, White has a queen -> White wins.
      expect(PlayController.flagGameWinner(pos, Side.black), Side.white);
    });

    test('king + knight / king + bishop cannot win on time', () {
      final kn = Chess.fromSetup(Setup.parseFen('8/8/4k3/8/8/4K3/8/6n1 w - - 0 1'));
      expect(PlayController.flagGameWinner(kn, Side.white), isNull);
      final kb = Chess.fromSetup(Setup.parseFen('8/8/4k3/8/8/4K3/8/6b1 w - - 0 1'));
      expect(PlayController.flagGameWinner(kb, Side.white), isNull);
      // A single pawn can still promote -> the flag loses.
      final kp = Chess.fromSetup(Setup.parseFen('8/8/4k3/8/8/4K3/6p1/8 w - - 0 1'));
      expect(PlayController.flagGameWinner(kp, Side.white), Side.black);
    });
  });

  group('QA-C engine failure never freezes play (M5)', () {
    test('legalEngineMove rejects illegal moves and auto-queens bare promotions', () {
      final start = Chess.initial;
      expect(PlayController.legalEngineMove(start, 'a1a8'), isNull);
      expect(PlayController.legalEngineMove(start, ''), isNull);
      expect(PlayController.legalEngineMove(start, 'zz'), isNull);
      expect(PlayController.legalEngineMove(start, 'e2e4')?.uci, 'e2e4');
      final promo = Chess.fromSetup(Setup.parseFen('8/4P1k1/8/8/8/8/8/4K3 w - - 0 1'));
      expect(PlayController.legalEngineMove(promo, 'e7e8')?.uci, 'e7e8q');
      expect(PlayController.legalEngineMove(promo, 'e7e8n')?.uci, 'e7e8n');
    });

    test('emergencyBotMove prefers mate, then the biggest capture', () {
      final mate = Chess.fromSetup(Setup.parseFen('6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1'));
      expect(PlayController.emergencyBotMove(mate)?.uci, 'a1a8');
      final capture = Chess.fromSetup(Setup.parseFen('4k3/8/8/3q4/8/8/8/3RK3 w - - 0 1'));
      expect(PlayController.emergencyBotMove(capture)?.uci, 'd1d5');
      expect(PlayController.emergencyBotMove(Chess.initial), isNotNull);
    });

    for (final garbage in [false, true]) {
      test('bot still replies when the engine ${garbage ? 'returns illegal moves' : 'throws'}', () async {
        final c = await _container(_BrokenEngine(garbage: garbage));
        final ctrl = c.read(playControllerProvider.notifier);
        // Chess960 skips the opening book so the (broken) engine is consulted.
        ctrl.startNewGame(
          isLocalTwoPlayer: false,
          playerSide: Side.white,
          botLevel: kBotLevels.last,
          timeControl: TimeControlOption.unlimited,
          variant: GameVariant.chess960,
          chess960Position: 518, // classical start
        );
        await ctrl.onUserMove(Move.parse('e2e4')!);
        final st = c.read(playControllerProvider);
        expect(st.history.length, 2, reason: 'bot must answer');
        expect(st.isEngineThinking, isFalse);
        expect(st.position.turn, Side.white);
      });
    }
  });
}
