import 'dart:io';
import 'dart:typed_data';

Future<Uint8List?> fetch(Uri uri, int maxBytes, Duration limit) async {
  // A client for this request alone: it has no cookie and no credential of
  // another, and closing it by force ends a request past the limit.
  final client = HttpClient()..userAgent = null;
  try {
    return await _get(client, uri, maxBytes).timeout(limit);
  } finally {
    client.close(force: true);
  }
}

Future<Uint8List?> _get(HttpClient client, Uri uri, int maxBytes) async {
  final request = await client.getUrl(uri);
  request.followRedirects = false;
  final response = await request.close();
  if (response.statusCode != HttpStatus.ok ||
      response.contentLength > maxBytes) {
    return null;
  }
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in response) {
    bytes.add(chunk);
    if (bytes.length > maxBytes) return null;
  }
  return bytes.takeBytes();
}
