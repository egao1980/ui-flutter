import 'dart:io';

import 'channel.dart';

Future<WireChannel> connect(Uri uri, List<String> protocols) async {
  final socket = await WebSocket.connect(uri.toString(), protocols: protocols);
  late final BufferedChannel channel;
  channel = BufferedChannel(onSend: socket.add, onClose: () => socket.close());
  socket.listen(
    (data) {
      // A binary message is no wire message: the view answers malformed.
      channel.deliver(data is String ? data : '');
    },
    onDone: channel.transportClosed,
    onError: (Object _) => channel.transportClosed(),
    cancelOnError: true,
  );
  return channel;
}
