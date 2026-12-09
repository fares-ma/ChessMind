import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'chessmind_ws_stub.dart' show ChessMindWebSocket;

export 'chessmind_ws_stub.dart' show ChessMindWebSocket;

@JS('WebSocket')
extension type _BrowserWebSocket._(JSObject _) implements JSObject {
  external factory _BrowserWebSocket(String url);
  external int get readyState;
  external void send(String data);
  external void close([int? code, String? reason]);
  external set onopen(JSFunction? fn);
  external set onmessage(JSFunction? fn);
  external set onclose(JSFunction? fn);
  external set onerror(JSFunction? fn);
}

extension type _JsMessageEvent._(JSObject _) implements JSObject {
  external JSAny? get data;
}

class _WebChessMindWebSocket implements ChessMindWebSocket {
  _WebChessMindWebSocket(this._ws) {
    _ws.onmessage = ((JSAny event) {
      final data = (event as _JsMessageEvent).data;
      if (data != null && data.isA<JSString>() && !_msgCtrl.isClosed) {
        _msgCtrl.add((data as JSString).toDart);
      }
    }).toJS;

    _ws.onclose = ((JSAny _) {
      _open = false;
      if (!_doneCtrl.isClosed) _doneCtrl.add(null);
      if (!_msgCtrl.isClosed) _msgCtrl.close();
      if (!_doneCtrl.isClosed) _doneCtrl.close();
    }).toJS;

    _ws.onerror = ((JSAny _) {
      _open = false;
      if (!_doneCtrl.isClosed) _doneCtrl.add(null);
    }).toJS;
  }

  final _BrowserWebSocket _ws;
  final StreamController<String> _msgCtrl = StreamController<String>.broadcast();
  final StreamController<void> _doneCtrl = StreamController<void>.broadcast();
  bool _open = true;

  @override
  Stream<String> get messages => _msgCtrl.stream;

  @override
  Stream<void> get onDone => _doneCtrl.stream;

  @override
  bool get isOpen => _open && _ws.readyState == 1;

  @override
  void send(String data) {
    if (isOpen) {
      _ws.send(data);
    }
  }

  @override
  Future<void> close() async {
    _open = false;
    try {
      _ws.close(1000, 'closed');
    } catch (_) {}
    if (!_msgCtrl.isClosed) await _msgCtrl.close();
    if (!_doneCtrl.isClosed) await _doneCtrl.close();
  }
}

Future<ChessMindWebSocket> connectChessMindWebSocket(
  Uri uri, {
  Map<String, dynamic>? headers,
}) async {
  final ws = _BrowserWebSocket(uri.toString());
  final completer = Completer<ChessMindWebSocket>();

  ws.onopen = ((JSAny _) {
    if (!completer.isCompleted) {
      // If no ?token= in URL and bearer header provided, send first-frame auth.
      if (!uri.queryParameters.containsKey('token') && headers != null) {
        final key = headers['X-ChessMind-Key'] ?? headers['Authorization'];
        if (key is String && key.isNotEmpty) {
          final rawTok = key.startsWith('Bearer ') ? key.substring(7) : key;
          ws.send(jsonEncode({'type': 'auth', 'token': rawTok}));
        }
      }
      completer.complete(_WebChessMindWebSocket(ws));
    }
  }).toJS;

  ws.onerror = ((JSAny _) {
    if (!completer.isCompleted) {
      completer.completeError(StateError('WebSocket connection failed'));
    }
  }).toJS;

  ws.onclose = ((JSAny _) {
    if (!completer.isCompleted) {
      completer.completeError(StateError('WebSocket closed before opening'));
    }
  }).toJS;

  return completer.future.timeout(const Duration(seconds: 10));
}
