// The answer to the hello has a limit, and passing it only tells the person.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter_shell/launch.dart';
import 'package:ui_flutter_shell/shell.dart';

import 'fake_run.dart';

const code = 'K7QX-2M9D';
const limit = Duration(seconds: 20);
final field = find.byKey(const ValueKey('pairing'));
final silent = find.textContaining('has not answered');
final keepWaiting = find.text('Keep waiting');
final goBack = find.text('Go back');

Future<void> start(
  WidgetTester tester,
  FakeRun run, {
  LaunchConfig config = const LaunchConfig(url: 'ws://h/ws', connect: true),
  Stream<String>? pairings,
}) async {
  await tester.pumpWidget(
    ShellApp(
      config: config,
      connector: run.connect,
      retry: const [1],
      pairings: pairings,
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// The messages the view sent on the last channel.
List<Map<String, Object?>> said(FakeRun run) => [
  for (var t = run.ends.last.receive(); t != null; t = run.ends.last.receive())
    (jsonDecode(t) as Map).cast<String, Object?>(),
];

void main() {
  testWidgets('past the limit the shell says so, and does nothing by itself', (
    tester,
  ) async {
    final run = FakeRun();
    await start(tester, run);
    await tester.pump(limit - const Duration(seconds: 1));
    expect(silent, findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('20 seconds'), findsOneWidget);
    expect(keepWaiting, findsOneWidget);
    // No second dial, no second hello, and the channel is still there.
    await tester.pump(const Duration(minutes: 10));
    expect(run.ends, hasLength(1));
    expect([for (final m in said(run)) m['type']], ['hello']);
    expect(run.ends.single.isOpen, isTrue);
  });

  testWidgets('a busy run that answers late is shown', (tester) async {
    final run = FakeRun();
    await start(tester, run);
    await tester.pump(limit);
    expect(silent, findsOneWidget);
    run.send(welcome);
    run.send(tree(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(silent, findsNothing);
    expect(find.text('Live'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    expect(silent, findsNothing);
    expect(run.ends, hasLength(1));
  });

  testWidgets('keep waiting: it is said again after as long', (tester) async {
    final run = FakeRun();
    await start(tester, run);
    await tester.pump(limit);
    await tester.tap(keepWaiting);
    await tester.pump();
    expect(silent, findsNothing);
    await tester.pump(limit);
    expect(find.textContaining('40 seconds'), findsOneWidget);
    expect(run.ends, hasLength(1));
  });

  testWidgets('a code: it may be spent, and it is not said again', (
    tester,
  ) async {
    final run = FakeRun();
    await start(tester, run, config: const LaunchConfig(url: 'ws://h/ws'));
    await tester.enterText(field, code);
    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(said(run).single['pairing'], code);
    await tester.pump(limit);
    expect(find.textContaining('may be spent'), findsOneWidget);
    expect(find.textContaining(code), findsNothing);
    await tester.tap(goBack);
    await tester.pump();
    expect(find.text('Connect'), findsOneWidget);
    expect(find.textContaining('may be spent'), findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect([for (final m in said(run)) m['type']], ['bye']);
    expect(run.ends.single.isOpen, isFalse);
    await tester.pump(const Duration(minutes: 1));
    expect(run.ends, hasLength(1));
  });

  testWidgets('a token is forgotten by going back, and the shell says so', (
    tester,
  ) async {
    final run = FakeRun();
    await start(
      tester,
      run,
      config: const LaunchConfig(
        url: 'ws://h/ws',
        token: 's3cret',
        connect: true,
      ),
    );
    await tester.pump(limit);
    await tester.tap(goBack);
    await tester.pump();
    expect(find.textContaining('Give the token again'), findsOneWidget);
    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(run.next().containsKey('token'), isFalse);
  });

  testWidgets('a return that is not answered: the tree stays, and waits', (
    tester,
  ) async {
    final run = FakeRun();
    await start(tester, run);
    run.send(welcome);
    run.send(tree(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    run.ends.last.close();
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Go'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(run.ends, hasLength(2));
    expect(silent, findsNothing);
    await tester.pump(limit);
    expect(silent, findsOneWidget);
    expect(find.text('Live'), findsOneWidget);
    expect(find.textContaining('lost if you go back'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    expect(run.ends, hasLength(2));
    // The answer comes after all: what was done meanwhile is sent.
    run.send(welcome);
    run.send(tree(2));
    await tester.pump();
    await tester.pump();
    expect(silent, findsNothing);
    expect(said(run).where((m) => m['type'] == 'events'), hasLength(1));
  });

  testWidgets('a link that breaks takes the words with it', (tester) async {
    final run = FakeRun();
    await start(tester, run);
    await tester.pump(limit);
    expect(silent, findsOneWidget);
    run.ends.last.close();
    await tester.pump();
    await tester.pump();
    expect(silent, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a link that comes while the shell waits is not lost', (
    tester,
  ) async {
    final run = FakeRun();
    final links = StreamController<String>();
    addTearDown(links.close);
    await start(tester, run, pairings: links.stream);
    await tester.pump(limit);
    links.add(code);
    await tester.pump();
    await tester.tap(goBack);
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, code);
    expect(find.textContaining('Before this link:'), findsOneWidget);
    expect(run.ends, hasLength(1));
  });

  testWidgets('a real server that opens the WebSocket and never answers', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final previous = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previous);
      var dials = 0;
      final got = <Map>[];
      final over = Completer<void>();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        dials++;
        final socket = await WebSocketTransformer.upgrade(
          request,
          protocolSelector: (p) => p.first,
        );
        socket.listen(
          (data) => got.add(jsonDecode(data as String) as Map),
          onDone: over.complete,
        );
      });
      await tester.pumpWidget(
        ShellApp(
          config: LaunchConfig(url: 'ws://127.0.0.1:${server.port}/ws'),
          answerLimit: const Duration(milliseconds: 300),
        ),
      );
      await tester.enterText(field, code);
      await tester.tap(find.text('Connect'));
      final clock = Stopwatch()..start();
      while (silent.evaluate().isEmpty) {
        expect(clock.elapsed, lessThan(const Duration(seconds: 10)));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
      expect(got.single['pairing'], code);
      await tester.tap(goBack);
      await tester.pump();
      await over.future.timeout(const Duration(seconds: 10));
      expect(got.last['type'], 'bye');
      expect(dials, 1);
      expect(find.text('Connect'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
