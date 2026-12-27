import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter_shell/launch.dart';
import 'package:ui_flutter_shell/shell.dart';
import 'package:ui_flutter/ui_flutter.dart';
import 'package:ui_wire/ui_wire.dart';

import 'fake_run.dart';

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
        'minor': 2,
        'capabilities': Catalog.standard.capabilities,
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

  testWidgets(
    'a run that takes the connection and stays silent: the shell dials again',
    (tester) async {
      await tester.runAsync(() async {
        final previous = HttpOverrides.current;
        HttpOverrides.global = null;
        addTearDown(() => HttpOverrides.global = previous);
        const limit = Duration(milliseconds: 300);
        final requests = <HttpRequest>[];
        final hellos = <Map>[];
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        Future<void> answer(HttpRequest request) async {
          final socket = await WebSocketTransformer.upgrade(
            request,
            protocolSelector: (p) => p.first,
          );
          socket.listen((data) {
            final m = jsonDecode(data as String) as Map;
            if (m['type'] != 'hello') return;
            hellos.add(m);
            socket.add(jsonEncode(welcome));
            socket.add(jsonEncode(tree(1)));
            // The first link breaks once the shell shows the run.
            if (requests.length == 1) {
              Timer(const Duration(milliseconds: 100), socket.close);
            }
          });
        }

        server.listen((request) {
          requests.add(request);
          // The second and the third dial get no answer.
          if (requests.length == 1 || requests.length > 3) answer(request);
        });
        Future<void> until(bool Function() there) async {
          final clock = Stopwatch()..start();
          while (!there()) {
            expect(clock.elapsed, lessThan(const Duration(seconds: 20)));
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump();
          }
        }

        await tester.pumpWidget(
          ShellApp(
            config: LaunchConfig(
              url: 'ws://127.0.0.1:${server.port}/ws',
              token: 's3cret',
              connect: true,
            ),
            connector: (uri) => connectWebSocket(uri, timeout: limit),
            retry: const [0],
          ),
        );
        await until(() => requests.length == 2);
        await until(() => find.textContaining('Offline').evaluate().isNotEmpty);
        await until(() => hellos.length == 2);
        await until(() => find.textContaining('Offline').evaluate().isEmpty);
        expect(find.text('Live'), findsOneWidget);
        expect(requests.length, 4);
        // The same view, with the token it had, to the address it had.
        expect((hellos.last['view'], hellos.last['token']), (7, 's3cret'));
        for (final request in requests) {
          expect(request.uri.toString(), '/ws');
          expect(request.headers.toString(), isNot(contains('s3cret')));
        }
        // An answer that comes now finds nobody: no hello, and the view stays.
        await answer(requests[1]).catchError((Object _) {});
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await tester.pump();
        expect(hellos.length, 2);
        expect(find.textContaining('Offline'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      });
    },
  );

  testWidgets(
    'a first dial that is not answered ends, and the code is not said',
    (tester) async {
      await tester.runAsync(() async {
        final previous = HttpOverrides.current;
        HttpOverrides.global = null;
        addTearDown(() => HttpOverrides.global = previous);
        final got = <int>[];
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);
        server.listen(
          (socket) => socket.listen(got.addAll, onError: (Object _) {}),
        );
        await tester.pumpWidget(
          ShellApp(
            config: LaunchConfig(url: 'ws://127.0.0.1:${server.port}/ws'),
            connector: (uri) => connectWebSocket(
              uri,
              timeout: const Duration(milliseconds: 200),
            ),
          ),
        );
        final field = find.byKey(const ValueKey('pairing'));
        await tester.enterText(field, 'K7QX-2M9D');
        await tester.tap(find.text('Connect'));
        final clock = Stopwatch()..start();
        while (find.textContaining('No run answers').evaluate().isEmpty) {
          expect(clock.elapsed, lessThan(const Duration(seconds: 10)));
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
        // Not spent: it waits in its field for the next Connect.
        expect(tester.widget<TextField>(field).controller!.text, 'K7QX-2M9D');
        expect(String.fromCharCodes(got), contains('GET /ws'));
        expect(String.fromCharCodes(got), isNot(contains('K7QX')));
      });
    },
  );
}
