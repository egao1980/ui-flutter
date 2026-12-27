// Servers that do not answer a WebSocket handshake as they should, on the VM
// (also for a test that runs in a browser, through spawnHybridUri). It tells
// the ports of three, then what each saw:
//
// - silent: accepts, and never says a word; `silent:ended` when the client let
//   go of the connection.
// - late: answers half a second after it was asked; `late:ended:N` when that
//   connection is over, N the messages that came on it.
// - away: sends the client to another address; `away:followed` when it went.
import 'dart:async';
import 'dart:io';

import 'package:stream_channel/stream_channel.dart';

Future<void> hybridMain(StreamChannel<Object?> channel) async {
  final here = InternetAddress.loopbackIPv4;
  final silent = await ServerSocket.bind(here, 0);
  silent.listen((socket) {
    void ended([Object? _]) => channel.sink.add('silent:ended');
    socket.listen((_) {}, onDone: ended, onError: ended, cancelOnError: true);
  });

  final late = await HttpServer.bind(here, 0);
  late.listen((request) async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    var messages = 0;
    try {
      final socket = await WebSocketTransformer.upgrade(
        request,
        protocolSelector: (protocols) => protocols.first,
      );
      await socket.forEach((_) => messages++);
    } catch (_) {
      // The client is gone already.
    }
    channel.sink.add('late:ended:$messages');
  });

  final other = await HttpServer.bind(here, 0);
  other.listen((request) async {
    channel.sink.add('away:followed');
    await WebSocketTransformer.upgrade(
      request,
      protocolSelector: (protocols) => protocols.first,
    );
  });
  final away = await HttpServer.bind(here, 0);
  away.listen((request) {
    request.response
      ..statusCode = HttpStatus.temporaryRedirect
      ..headers.set('location', 'http://127.0.0.1:${other.port}/')
      ..close();
  });

  channel.sink.add([silent.port, late.port, away.port]);
}
