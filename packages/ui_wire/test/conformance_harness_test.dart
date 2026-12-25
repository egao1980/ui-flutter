/// The line protocol of `dart run ui_wire:conformance_harness`: line by line
/// against [ConformanceServer], and once against the process.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:ui_wire/ui_wire.dart';

/// A server and the lines a peer writes to it.
class Peer {
  final server = ConformanceServer();
  int _id = 0;

  List<Object?> line(String text) => [
    for (final out in server.handle(text)) jsonDecode(out),
  ];

  /// Sends a request; what came, the answer last.
  List<Object?> ask(String op, [Map<String, Object?> members = const {}]) =>
      line(
        jsonEncode({
          'ctl': {'id': ++_id, 'op': op, ...members},
        }),
      );

  List<Object?> wire(int channel, Object? message) => line(
    jsonEncode({
      'wire': message is String ? message : jsonEncode(message),
      'channel': channel,
    }),
  );

  Map<String, Object?> ok([Map<String, Object?> members = const {}]) => {
    'ctl': {'id': _id, 'ok': true, ...members},
  };
}

/// The message of a `wire` line.
Map<String, Object?> message(Object? line) =>
    jsonDecode((line as Map)['wire'] as String) as Map<String, Object?>;

/// The error text of the answer that is the last of [lines].
String refusal(List<Object?> lines) {
  final ctl = (lines.last as Map)['ctl'] as Map;
  expect(ctl['ok'], isFalse);
  return ctl['error'] as String;
}

const welcome = {
  'type': 'welcome',
  'version': [1, 0],
  'run': 'r',
  'view': 1,
  'class': 'full',
  'commit': 1,
};

/// A tree with one text input.
const tree = {
  'type': 'frame',
  'kind': 'tree',
  'commit': 1,
  'seen': 0,
  'keys': [
    [1, 'name'],
  ],
  'ops': [
    [
      'create',
      1,
      'ui-protocol:text-input',
      ['value', ''],
    ],
    ['insert', 0, 1, 0],
  ],
};

void main() {
  test('the first line is ready', () {
    expect(ConformanceServer.ready, '{"ctl":{"event":"ready","protocol":1}}');
  });

  test('make answers and connect answers after the hello on its channel', () {
    final peer = Peer();
    expect(peer.ask('make', {'setup': <String, Object?>{}}), [peer.ok()]);
    final lines = peer.ask('connect');
    expect(lines, hasLength(2));
    expect((lines[0] as Map)['channel'], 1);
    expect(message(lines[0])['type'], 'hello');
    expect(lines[1], peer.ok({'channel': 1}));
  });

  test('settle answers after what the view owed', () {
    final peer = Peer()
      ..ask('make', {'setup': <String, Object?>{}})
      ..ask('connect');
    expect(peer.wire(1, welcome), isEmpty);
    expect(peer.wire(1, tree), isEmpty);
    final lines = peer.ask('settle');
    expect(message(lines.first), {'type': 'ack', 'commit': 1, 'results': 0});
    expect(lines.last, peer.ok());
    expect(lines, hasLength(2));
    expect(peer.ask('settle'), [peer.ok()]);
  });

  test('do performs a step, with the values reported per class', () {
    final peer = Peer()
      ..ask('make', {
        'setup': {
          'reported': [
            ['ui-protocol:text-input', 'change', 'value'],
          ],
        },
      })
      ..ask('connect')
      ..wire(1, welcome)
      ..wire(1, tree)
      ..ask('settle');
    final lines = peer.ask('do', {
      'step': {
        'do': 'fire',
        'path': ['name'],
        'event': 'change',
        'payload': ['grün'],
      },
    });
    expect((message(lines.first)['events'] as List).single, {
      'id': 1,
      'commit': 1,
      'handle': 1,
      'event': 'change',
      'payload': ['grün'],
    });
    expect(lines.last, peer.ok());
    final state = ((peer.ask('state').single as Map)['ctl'] as Map)['state'];
    expect((state as Map)['link'], 'connected');
    expect(((state['tree'] as List).single as Map)['props'], ['value', 'grün']);
  });

  test('a text that is no JSON travels as it is', () {
    final peer = Peer()
      ..ask('make', {'setup': <String, Object?>{}})
      ..ask('connect')
      ..wire(1, welcome)
      ..ask('settle')
      ..wire(1, '{"typ');
    final lines = peer.ask('settle');
    expect(message(lines.first)['type'], 'error');
    expect(message(lines.first)['reason'], 'malformed');
  });

  test('a view that closes says bye, then its channel is closed', () {
    final peer = Peer()
      ..ask('make', {'setup': <String, Object?>{}})
      ..ask('connect');
    final lines = peer.ask('do', {
      'step': {'do': 'close'},
    });
    expect(message(lines[0]), {'type': 'bye'});
    expect(lines[1], {
      'ctl': {'event': 'closed', 'channel': 1},
    });
    expect(lines[2], peer.ok());
    expect(lines, hasLength(3));
    // A line that crossed the end of its channel is no error.
    expect(peer.wire(1, welcome), isEmpty);
    expect(peer.server.failed, isFalse);
  });

  test('break ends a channel, and the next connect counts on', () {
    final peer = Peer()
      ..ask('make', {'setup': <String, Object?>{}})
      ..ask('connect')
      ..wire(1, welcome)
      ..wire(1, tree)
      ..ask('settle');
    expect(peer.ask('break', {'channel': 1}), [peer.ok()]);
    expect(peer.ask('settle'), [peer.ok()]);
    Object? link() =>
        (((peer.ask('state').single as Map)['ctl'] as Map)['state']
            as Map)['link'];
    expect(link(), 'away');
    final lines = peer.ask('connect');
    expect((lines[0] as Map)['channel'], 2);
    expect(message(lines[0])['commit'], 1);
    expect(lines[1], peer.ok({'channel': 2}));
    // One process serves many scripts: the channels count on.
    peer.ask('make', {'setup': <String, Object?>{}});
    expect(peer.ask('connect').last, peer.ok({'channel': 3}));
    expect(peer.wire(2, welcome), isEmpty);
  });

  test('close and make end the channels of the view', () {
    Map<String, Object?> closed(int channel) => {
      'ctl': {'event': 'closed', 'channel': channel},
    };
    final peer = Peer()
      ..ask('make', {'setup': <String, Object?>{}})
      ..ask('connect');
    expect(peer.ask('close'), [closed(1), peer.ok()]);
    // The channel is gone: a line that crossed the end is dropped, a break
    // is refused, and it is not closed a second time.
    expect(peer.wire(1, welcome), isEmpty);
    expect(refusal(peer.ask('break', {'channel': 1})), contains('1'));
    peer.ask('make', {'setup': <String, Object?>{}});
    peer.ask('connect');
    peer.ask('connect');
    // A make that replaces the view ends every channel it still had.
    expect(peer.ask('make', {'setup': <String, Object?>{}}), [
      closed(2),
      closed(3),
      peer.ok(),
    ]);
    // A channel that was broken before is not closed again.
    peer
      ..ask('connect')
      ..ask('break', {'channel': 4});
    expect(peer.ask('close'), [peer.ok()]);
    expect(peer.server.failed, isFalse);
  });

  test('a request that fails is answered, and the server serves on', () {
    final peer = Peer();
    expect(refusal(peer.ask('connect')), contains('no view'));
    expect(refusal(peer.ask('make')), contains('setup'));
    peer.ask('make', {'setup': <String, Object?>{}});
    expect(refusal(peer.ask('dance')), contains('dance'));
    expect(refusal(peer.ask('break', {'channel': 9})), contains('9'));
    expect(
      refusal(
        peer.ask('do', {
          'step': {'do': 'dance'},
        }),
      ),
      contains('dance'),
    );
    expect(refusal(peer.ask('do')), contains('step'));
    expect(
      refusal(
        peer.ask('do', {
          'step': {
            'do': 'fire',
            'path': ['nowhere'],
            'event': 'click',
          },
        }),
      ),
      contains('nowhere'),
    );
    expect(peer.ask('connect').last, peer.ok({'channel': 1}));
    expect(peer.ask('close').last, peer.ok());
    expect(refusal(peer.ask('state')), contains('no view'));
    expect(peer.server.failed, isFalse);
  });

  test('a line of no known shape is answered with an error, and ends it', () {
    for (final line in [
      'no json',
      '[]',
      '{}',
      '{"wire":"x"}',
      '{"wire":1,"channel":1}',
      '{"wire":"x","channel":1}',
      '{"wire":"x","channel":1,"ctl":{"id":1,"op":"settle"}}',
      '{"ctl":{"op":"settle"}}',
      '{"ctl":{"id":1}}',
      '{"ctl":5}',
    ]) {
      final server = ConformanceServer();
      final out = jsonDecode(server.handle(line).single) as Map;
      expect((out['ctl'] as Map)['event'], 'error', reason: line);
      expect((out['ctl'] as Map)['error'], isA<String>(), reason: line);
      expect(server.failed, isTrue, reason: line);
    }
  });

  test(
    'the loop: ready first, code 0 at the end, code 2 at a bad line',
    () async {
      final out = <String>[];
      expect(await serveConformance(const Stream.empty(), out.add), 0);
      expect(out, [ConformanceServer.ready]);
      out.clear();
      expect(
        await serveConformance(
          Stream.fromIterable(['bad', '{"ctl":{"id":1,"op":"settle"}}']),
          out.add,
        ),
        2,
      );
      expect(out, hasLength(2));
    },
  );

  test('the process speaks it on standard input and output', () async {
    Future<(int, List<String>)> run(List<String> lines) async {
      final process = await Process.start(Platform.resolvedExecutable, [
        'run',
        'ui_wire:conformance_harness',
      ]);
      final out = process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .toList();
      final err = process.stderr.drain<void>();
      for (final line in lines) {
        process.stdin.add(utf8.encode('$line\n'));
      }
      await process.stdin.close();
      await err;
      final all = await out;
      final ready = all.indexOf(ConformanceServer.ready);
      expect(ready, isNonNegative, reason: all.join('\n'));
      return (await process.exitCode, all.sublist(ready + 1));
    }

    final (code, lines) = await run([
      '{"ctl":{"id":1,"op":"make","setup":{"principal":"grün"}}}',
      '{"ctl":{"id":2,"op":"connect"}}',
    ]);
    expect(code, 0);
    expect(lines, hasLength(3));
    expect(message(jsonDecode(lines[1]))['principal'], 'grün');
    final (bad, error) = await run(['bad']);
    expect(bad, 2);
    expect(error.single, contains('"event":"error"'));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
