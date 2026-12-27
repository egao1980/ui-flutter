import 'dart:async';
import 'dart:io';

import 'channel.dart';

/// Opens its URL and no other: a hello may hold a credential, and a redirect
/// would take it to whatever address the answer names. (A browser follows none
/// for a WebSocket either.)
class _NoRedirects implements HttpClient {
  _NoRedirects(this._client);
  final HttpClient _client;

  /// All that `WebSocket.connect` asks of its client.
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      (await _client.openUrl(method, url))..followRedirects = false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<WireChannel> connect(
  Uri uri,
  List<String> protocols,
  Duration limit,
) async {
  // A client for this dial alone: closing it by force ends the connection of a
  // server that does not answer.
  final client = HttpClient();
  final opening = WebSocket.connect(
    uri.toString(),
    protocols: protocols,
    customClient: _NoRedirects(client),
  );
  final WebSocket socket;
  try {
    socket = await opening.timeout(limit);
  } catch (_) {
    client.close(force: true);
    // Open all the same, past the limit: nobody has it.
    opening.then<void>((late) => late.close(), onError: (Object _) {}).ignore();
    rethrow;
  }
  client.close();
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
