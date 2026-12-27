import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

@JS('fetch')
external JSPromise<_Response> _fetch(String url, _Options options);

extension type _Options._(JSObject _) implements JSObject {
  external factory _Options({
    String credentials,
    String redirect,
    String referrerPolicy,
    JSObject signal,
  });
}

@JS('AbortController')
extension type _Abort._(JSObject _) implements JSObject {
  external factory _Abort();
  external JSObject get signal;
  external void abort();
}

extension type _Response._(JSObject _) implements JSObject {
  external int get status;
  external _Body? get body;
}

extension type _Body._(JSObject _) implements JSObject {
  external _Reader getReader();
}

extension type _Reader._(JSObject _) implements JSObject {
  external JSPromise<_Chunk> read();
}

extension type _Chunk._(JSObject _) implements JSObject {
  external bool get done;
  external JSUint8Array? get value;
}

Future<Uint8List?> fetch(Uri uri, int maxBytes, Duration limit) async {
  final abort = _Abort();
  try {
    return await _get(uri, maxBytes, abort.signal).timeout(limit);
  } finally {
    // Ends a request past a limit; after the last byte it does nothing.
    abort.abort();
  }
}

Future<Uint8List?> _get(Uri uri, int maxBytes, JSObject signal) async {
  final response = await _fetch(
    uri.toString(),
    _Options(
      credentials: 'omit',
      redirect: 'error',
      referrerPolicy: 'no-referrer',
      signal: signal,
    ),
  ).toDart;
  final reader = response.status == 200 ? response.body?.getReader() : null;
  if (reader == null) return null;
  final bytes = BytesBuilder(copy: false);
  while (true) {
    final chunk = await reader.read().toDart;
    if (chunk.done) return bytes.takeBytes();
    bytes.add(chunk.value!.toDart);
    if (bytes.length > maxBytes) return null;
  }
}
