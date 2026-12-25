import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter_shell/launch.dart';
import 'package:ui_flutter_shell/shell.dart';
import 'package:ui_wire/ui_wire.dart';

/// A run's end of memory channels, one per connect.
class FakeRun {
  final List<MemoryChannel> ends = [];
  final List<Uri> uris = [];
  bool refuse = false;

  Future<WireChannel> connect(Uri uri) async {
    if (refuse) throw StateError('no listener');
    final (ours, theirs) = MemoryChannel.pair();
    ends.add(ours);
    uris.add(uri);
    return theirs;
  }

  Map<String, Object?> next() =>
      (jsonDecode(ends.last.receive()!) as Map).cast<String, Object?>();
  void send(Map<String, Object?> m) => ends.last.send(jsonEncode(m));
}

const welcome = {
  'type': 'welcome',
  'version': [1, 0],
  'run': 'r1',
  'view': 7,
  'class': 'full',
  'commit': 1,
};
Map<String, Object?> tree(int commit) => {
  'type': 'frame',
  'kind': 'tree',
  'commit': commit,
  'seen': 0,
  'ops': [
    [
      'create',
      1,
      'ui-protocol:window',
      ['title', 'Live'],
    ],
    [
      'create',
      2,
      'ui-protocol:button',
      [
        'label',
        'Go',
        'on-click',
        {r'$kw': 'go'},
      ],
    ],
    ['insert', 1, 2, 0],
    ['insert', 0, 1, 0],
  ],
  'keys': [
    [1, 'w'],
    [2, 'go'],
  ],
};

void main() {
  test('command line: a token is taken from standard input only', () {
    final c = parseArgs([
      '--url=ws://h:1/ws',
      '--principal=Ada',
      '--connect',
      '--token-stdin',
    ], readLine: () => 's3cret\n');
    expect(
      (c.url, c.principal, c.token, c.connect),
      ('ws://h:1/ws', 'Ada', 's3cret', true),
    );
    expect(() => parseArgs(['--token=abc']), throwsArgumentError);
    expect(() => parseArgs(['--url=ws://h/ws?token=abc']), throwsArgumentError);
    expect(parseArgs(['--connect']).connect, isFalse);
    expect(parseArgs(['--token-stdin'], readLine: () => null).token, isNull);
  });

  test('a page finds the wire on its own origin', () {
    expect(
      wireUrlOf(Uri.parse('http://127.0.0.1:7000/index.html?x=1#frag')),
      'ws://127.0.0.1:7000/ws',
    );
    expect(
      wireUrlOf(Uri.parse('https://run.example/app/')),
      'wss://run.example/ws',
    );
  });

  testWidgets(
    'the connect screen: the token is obscured and travels in hello only',
    (tester) async {
      final run = FakeRun();
      await tester.pumpWidget(
        ShellApp(config: const LaunchConfig(), connector: run.connect),
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('token')))
            .obscureText,
        isTrue,
      );
      await tester.enterText(
        find.byKey(const ValueKey('url')),
        'ws://127.0.0.1:9000/ws',
      );
      await tester.enterText(find.byKey(const ValueKey('principal')), 'Ada');
      await tester.enterText(find.byKey(const ValueKey('token')), 's3cret');
      await tester.tap(find.text('Connect'));
      await tester.pump();
      expect(run.uris.single.toString(), 'ws://127.0.0.1:9000/ws');
      expect(run.next(), {
        'type': 'hello',
        'versions': [1],
        'class': 'full',
        'principal': 'Ada',
        'token': 's3cret',
      });
      run.send(welcome);
      run.send(tree(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Live'), findsOneWidget);
      // Nothing on screen holds the token.
      expect(find.textContaining('s3cret'), findsNothing);
      await tester.tap(find.text('Go'));
      final sent = [
        for (
          var t = run.ends.last.receive();
          t != null;
          t = run.ends.last.receive()
        )
          jsonDecode(t) as Map,
      ];
      expect(sent.where((m) => m['type'] == 'events').single['events'], [
        {'id': 1, 'commit': 1, 'handle': 2, 'event': 'click'},
      ]);
    },
  );

  testWidgets('an address with a query, a fragment or a password is not used', (
    tester,
  ) async {
    final run = FakeRun();
    await tester.pumpWidget(
      ShellApp(config: const LaunchConfig(), connector: run.connect),
    );
    for (final bad in [
      'ws://h/ws?token=x',
      'ws://h/ws#token=x',
      'ws://u:p@h/ws',
      'http://h/ws',
      'nonsense',
    ]) {
      await tester.enterText(find.byKey(const ValueKey('url')), bad);
      await tester.tap(find.text('Connect'));
      await tester.pump();
      expect(run.uris, isEmpty, reason: bad);
    }
    expect(find.textContaining('must start with'), findsOneWidget);
  });

  testWidgets('no listener: the connect screen says so', (tester) async {
    final run = FakeRun()..refuse = true;
    await tester.pumpWidget(
      ShellApp(
        config: const LaunchConfig(url: 'ws://127.0.0.1:1/ws', connect: true),
        connector: run.connect,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('No run answers'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
  });

  testWidgets(
    'a refused hello returns to the connect screen with the reason, and the token is dropped',
    (tester) async {
      final run = FakeRun();
      await tester.pumpWidget(
        ShellApp(
          config: const LaunchConfig(
            url: 'ws://h/ws',
            token: 'old',
            connect: true,
          ),
          connector: run.connect,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(run.next()['token'], 'old');
      run.send({
        'type': 'refused',
        'reason': 'unauthenticated',
        'text': 'Who are you?',
      });
      await tester.pump();
      await tester.pump();
      expect(
        find.text('Refused: unauthenticated. Who are you?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Connect'));
      await tester.pump();
      expect(run.next().containsKey('token'), isFalse);
    },
  );

  testWidgets(
    'the link drops: the tree stays, and the shell returns as the same view',
    (tester) async {
      final run = FakeRun();
      await tester.pumpWidget(
        ShellApp(
          config: const LaunchConfig(url: 'ws://h/ws', connect: true),
          connector: run.connect,
          retry: const [1],
        ),
      );
      await tester.pump();
      await tester.pump();
      run.next();
      run.send(welcome);
      run.send(tree(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      run.ends.last.close();
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Offline'), findsOneWidget);
      expect(find.text('Live'), findsOneWidget);
      await tester.tap(find.text('Go'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(run.ends.length, 2);
      final hello = run.next();
      expect((hello['view'], hello['run'], hello['commit']), (7, 'r1', 1));
      run.send(welcome);
      run.send(tree(2));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Offline'), findsNothing);
      final sent = [
        for (
          var t = run.ends.last.receive();
          t != null;
          t = run.ends.last.receive()
        )
          jsonDecode(t) as Map,
      ];
      final replay =
          sent.where((m) => m['type'] == 'events').single['events'] as List;
      expect(replay.single, containsPair('queued', true));
    },
  );

  testWidgets('a real WebSocket on the loopback: hello, a tree, an event', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final previous = HttpOverrides.current;
      HttpOverrides.global =
          null; // flutter_test refuses real connections otherwise
      addTearDown(() => HttpOverrides.global = previous);
      final got = StreamController<Map>.broadcast();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        expect(request.uri.path, '/ws');
        final socket = await WebSocketTransformer.upgrade(
          request,
          protocolSelector: (p) => p.first,
        );
        socket.listen((data) {
          final m = jsonDecode(data as String) as Map;
          got.add(m);
          if (m['type'] == 'hello') {
            socket.add(jsonEncode(welcome));
            socket.add(jsonEncode(tree(1)));
          }
        });
      });
      final hello = got.stream.firstWhere((m) => m['type'] == 'hello');
      final ack = got.stream.firstWhere((m) => m['type'] == 'ack');
      await tester.pumpWidget(
        ShellApp(
          config: LaunchConfig(
            url: 'ws://127.0.0.1:${server.port}/ws',
            principal: 'Ada',
            connect: true,
          ),
        ),
      );
      await tester.pump();
      expect(
        (await hello.timeout(const Duration(seconds: 10)))['principal'],
        'Ada',
      );
      expect((await ack.timeout(const Duration(seconds: 10)))['commit'], 1);
      await tester.pump();
      expect(find.text('Live'), findsOneWidget);
      final events = got.stream.firstWhere((m) => m['type'] == 'events');
      await tester.tap(find.text('Go'));
      expect(
        ((await events.timeout(const Duration(seconds: 10)))['events'] as List)
            .single['event'],
        'click',
      );
      // Close the socket here, where its timers are real ones.
      await tester.pumpWidget(const SizedBox());
    });
  });
}
