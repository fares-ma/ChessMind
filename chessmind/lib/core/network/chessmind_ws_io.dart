import 'dart:async';
import 'dart:io';

abstract class ChessMindWebSocket {
  Stream<String> get messages;
  Stream<void> get onDone;
  bool get isOpen;
  void send(String data);
  Future<void> close();
}

class _IoChessMindWebSocket implements ChessMindWebSocket {
  _IoChessMindWebSocket(this._ws) {
    _sub = _ws.listen(
      (event) {
        if (event is String && !_msgCtrl.isClosed) {
          _msgCtrl.add(event);
        }
      },
      onDone: () {
        _open = false;
        if (!_doneCtrl.isClosed) _doneCtrl.add(null);
        _msgCtrl.close();
        _doneCtrl.close();
      },
      onError: (_) {
        _open = false;
        if (!_doneCtrl.isClosed) _doneCtrl.add(null);
      },
      cancelOnError: false,
    );
  }

  final WebSocket _ws;
  late final StreamSubscription<dynamic> _sub;
  final StreamController<String> _msgCtrl = StreamController<String>.broadcast();
  final StreamController<void> _doneCtrl = StreamController<void>.broadcast();
  bool _open = true;

  @override
  Stream<String> get messages => _msgCtrl.stream;

  @override
  Stream<void> get onDone => _doneCtrl.stream;

  @override
  bool get isOpen => _open && _ws.readyState == WebSocket.open;

  @override
  void send(String data) {
    if (isOpen) {
      _ws.add(data);
    }
  }

  @override
  Future<void> close() async {
    _open = false;
    await _sub.cancel();
    await _ws.close();
  }
}

Future<ChessMindWebSocket> connectChessMindWebSocket(
  Uri uri, {
  Map<String, dynamic>? headers,
}) async {
  final ws = await WebSocket.connect(uri.toString(), headers: headers);
  ws.pingInterval = const Duration(seconds: 20);
  return _IoChessMindWebSocket(ws);
}
