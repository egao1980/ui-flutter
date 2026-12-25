/// A channel over a WebSocket: one text message is one wire message.
///
/// The transport is chosen at compile time: `dart:io` where it exists,
/// the browser's `WebSocket` (through `dart:js_interop`, so both the
/// JavaScript and the WebAssembly build) elsewhere.
library;

import 'channel.dart';
import 'ws_stub.dart'
    if (dart.library.io) 'ws_io.dart'
    if (dart.library.js_interop) 'ws_web.dart'
    as impl;

/// The WebSocket subprotocol of wire major 1.
const String wireSubprotocol = 'ui-wire.1';

/// Opens a WebSocket to [uri] (`ws:` or `wss:`) and completes with the
/// channel once it is open. Completes with an error when it cannot be
/// opened. [protocols] are the subprotocols offered.
Future<WireChannel> connectWebSocket(
  Uri uri, {
  List<String> protocols = const [wireSubprotocol],
}) => impl.connect(uri, protocols);
