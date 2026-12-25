import 'dart:async';

import 'package:test/test.dart';
import 'package:ui_wire/ui_wire.dart';

/// The next message of a channel that receives on its own time.
Future<String?> next(WireChannel channel) {
  final done = Completer<String?>();
  void look() {
    if (done.isCompleted) return;
    final text = channel.receive();
    if (text != null) {
      done.complete(text);
    } else if (channel.isEof) {
      done.complete(null);
    }
  }

  channel.onActivity = look;
  look();
  return done.future.timeout(const Duration(seconds: 10));
}

void main() {
  late int port;
  setUpAll(() async {
    port = (await spawnHybridUri('support/ws_server.dart').stream.first as num)
        .toInt();
  });

  test(
    'a WebSocket channel carries text both ways and sees the close',
    () async {
      final channel = await connectWebSocket(
        Uri.parse('ws://127.0.0.1:$port/'),
      );
      expect(await next(channel), 'protocol:ui-wire.1');
      channel.send('{"type":"ping"}');
      expect(await next(channel), 'echo:{"type":"ping"}');
      channel.send('close');
      expect(await next(channel), isNull);
      expect(channel.isOpen, isFalse);
      expect(channel.isEof, isTrue);
      expect(() => channel.send('x'), throwsA(isA<WireChannelClosed>()));
    },
  );

  test('closing this end closes the channel', () async {
    final channel = await connectWebSocket(Uri.parse('ws://127.0.0.1:$port/'));
    channel.close();
    channel.close();
    expect(channel.isOpen, isFalse);
  });

  test('a WebSocket that cannot be opened is an error', () async {
    await expectLater(
      connectWebSocket(Uri.parse('ws://127.0.0.1:9/')),
      throwsA(anything),
    );
  });
}
