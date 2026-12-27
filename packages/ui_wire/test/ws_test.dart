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

  group('a handshake that is not answered', () {
    const limit = Duration(milliseconds: 200);
    late StreamIterator<Object?> said;
    late Uri silent, slow, away;
    Future<Object?> heard() async {
      await said.moveNext();
      return said.current;
    }

    setUp(() async {
      said = StreamIterator(spawnHybridUri('support/slow_server.dart').stream);
      [silent, slow, away] = [
        for (final port in await heard() as List)
          Uri.parse('ws://127.0.0.1:${(port as num).toInt()}/'),
      ];
    });
    tearDown(() => said.cancel());

    test('ends at the limit, and the connection is let go', () async {
      final clock = Stopwatch()..start();
      await expectLater(
        connectWebSocket(silent, timeout: limit),
        throwsA(isA<TimeoutException>()),
      );
      expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
      expect(await heard(), 'silent:ended');
    });

    test('an answer after the limit opens nothing', () async {
      await expectLater(
        connectWebSocket(slow, timeout: limit),
        throwsA(isA<TimeoutException>()),
      );
      expect(await heard(), 'late:ended:0');
    });

    test('an answer within the limit does', () async {
      final channel = await connectWebSocket(slow);
      // The limit is the handshake's, not the channel's.
      channel.send('x');
      channel.close();
      expect(await heard(), 'late:ended:1');
    });

    test('a redirect is not followed', () async {
      await expectLater(connectWebSocket(away), throwsA(anything));
      await expectLater(
        heard().timeout(const Duration(milliseconds: 300)),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('the limit there is without one given', () {
      expect(handshakeTimeout, const Duration(seconds: 10));
    });
  });
}
