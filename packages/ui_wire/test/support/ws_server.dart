// A WebSocket server for the channel tests, on the VM (also for a test that
// runs in a browser, through spawnHybridUri). It tells the port, then for
// every text it receives sends back "echo:" and the text; "close" closes.
import 'dart:io';

import 'package:stream_channel/stream_channel.dart';

Future<void> hybridMain(StreamChannel<Object?> channel) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final socket = await WebSocketTransformer.upgrade(
      request,
      protocolSelector: (protocols) => protocols.first,
    );
    socket.add('protocol:${socket.protocol}');
    socket.listen((data) {
      if (data == 'close') {
        socket.close();
      } else {
        socket.add('echo:$data');
      }
    });
  });
  channel.sink.add(server.port);
}
