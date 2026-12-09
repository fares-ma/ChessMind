import 'dart:async';

abstract class ChessMindWebSocket {
  Stream<String> get messages;
  Stream<void> get onDone;
  bool get isOpen;
  void send(String data);
  Future<void> close();
}

Future<ChessMindWebSocket> connectChessMindWebSocket(
  Uri uri, {
  Map<String, dynamic>? headers,
}) {
  throw UnsupportedError('WebSocket is unavailable on this platform');
}
