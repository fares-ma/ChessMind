import 'dart:async';

enum StockfishState { initial, starting, ready, disposed, error }

enum StockfishFlavor { standard, light, sf16, latestNoNNUE, fairy, variant }

/// Compile-time web stub for `multistockfish`. Never instantiated on web
/// because [StockfishEngineService] automatically selects [LocalDartEngineService]
/// when `kIsWeb` is true.
class Stockfish {
  Stockfish._();

  static const latestNNUE = 'nn-1a298aa575a0.nnue';

  static Future<Stockfish> create({
    StockfishFlavor flavor = StockfishFlavor.standard,
    String? variant,
    String? nnuePath,
    void Function(String line)? onStdout,
  }) async => Stockfish._();

  static Future<Stockfish> stockfishAsync({
    StockfishFlavor flavor = StockfishFlavor.standard,
  }) async => Stockfish._();

  final StreamController<String> _stdout = StreamController<String>.broadcast();
  final _state = WebValueNotifier<StockfishState>(StockfishState.disposed);

  Stream<String> get stdout => _stdout.stream;
  WebValueNotifier<StockfishState> get state => _state;

  set stdin(String cmd) {}

  Future<void> dispose() async {
    await _stdout.close();
  }
}

class WebValueNotifier<T> {
  WebValueNotifier(this.value);
  T value;
}
