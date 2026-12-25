import 'channel.dart';

Future<WireChannel> connect(Uri uri, List<String> protocols) =>
    throw UnsupportedError('no WebSocket on this platform');
