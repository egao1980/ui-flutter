import 'dart:async';
import 'dart:js_interop';

import 'channel.dart';

@JS('WebSocket')
extension type _Socket._(JSObject _) implements JSObject {
  external factory _Socket(String url, JSArray<JSString> protocols);
  external void send(String data);
  external void close();
  external set onopen(JSFunction? f);
  external set onmessage(JSFunction? f);
  external set onclose(JSFunction? f);
  external set onerror(JSFunction? f);
}

extension type _Message._(JSObject _) implements JSObject {
  external JSAny? get data;
}

Future<WireChannel> connect(Uri uri, List<String> protocols, Duration limit) {
  final socket = _Socket(
    uri.toString(),
    [for (final p in protocols) p.toJS].toJS,
  );
  final opened = Completer<WireChannel>();
  final channel = BufferedChannel(
    onSend: (text) => socket.send(text),
    onClose: () => socket.close(),
  );
  // Closing a socket that is still opening ends its dial, and it never opens.
  final timer = Timer(limit, () {
    if (opened.isCompleted) return;
    opened.completeError(
      TimeoutException('the server did not answer the handshake', limit),
    );
    socket.close();
  });
  socket.onopen = ((JSAny _) {
    if (opened.isCompleted) return;
    timer.cancel();
    opened.complete(channel);
  }).toJS;
  socket.onmessage = ((_Message m) {
    final data = m.data;
    channel.deliver(data.isA<JSString>() ? (data as JSString).toDart : '');
  }).toJS;
  socket.onclose = ((JSAny _) {
    timer.cancel();
    channel.transportClosed();
    if (!opened.isCompleted) {
      opened.completeError(
        StateError('the WebSocket to $uri could not be opened'),
      );
    }
  }).toJS;
  socket.onerror = ((JSAny _) {}).toJS;
  return opened.future;
}
