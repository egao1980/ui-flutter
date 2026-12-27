import 'channel.dart';

Future<WireChannel> connect(Uri uri, List<String> protocols, Duration limit) =>
    throw UnsupportedError('no WebSocket on this platform');
