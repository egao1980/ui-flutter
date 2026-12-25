import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter_shell/launch.dart';
import 'package:ui_flutter_shell/shell.dart';

import 'fake_run.dart';

// The shell's part of ui.md, "UFL pairing contract".

const code = 'K7QX-2M9D';
const credential = '9f2c-the-credential';
final paired = <String, Object?>{
  ...welcome,
  'version': [1, 1],
  'credential': credential,
  'expires': 2592000,
};

final codeField = find.byKey(const ValueKey('pairing'));
String codeText(WidgetTester tester) =>
    tester.widget<TextField>(codeField).controller!.text;

/// The shell, connected (or trying to) as [config] says.
Future<void> start(
  WidgetTester tester,
  FakeRun run, {
  LaunchConfig config = const LaunchConfig(url: 'ws://h/ws'),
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

Future<void> typeCode(WidgetTester tester, [String text = code]) async {
  await tester.enterText(codeField, text);
  await tester.tap(find.text('Connect'));
  await tester.pump();
}

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  test('a code in the fragment of a page', () {
    Uri page(String text) => Uri.parse(text);
    expect(pairingIn(page('http://h:1/#pairing=K7QX-2M9D')), (
      code: code,
      clean: page('http://h:1/'),
    ));
    expect(pairingIn(page('http://h/app/?theme=dark#pairing=K7QX-2M9D')), (
      code: code,
      clean: page('http://h/app/?theme=dark'),
    ));
    // Nothing to use, and still nothing that stays in the address.
    for (final fragment in ['pairing=', 'pairing=%E0%A4%A']) {
      expect(pairingIn(page('http://h/').replace(fragment: fragment)), (
        code: null,
        clean: page('http://h/'),
      ), reason: fragment);
    }
    for (final other in ['http://h/', 'http://h/#/', 'http://h/?pairing=x']) {
      expect(pairingIn(page(other)), isNull, reason: other);
    }
  });

  test('a command line takes no code', () {
    expect(() => parseArgs(['--pairing=$code']), throwsArgumentError);
  });

  testWidgets('a typed code pairs, and the shell returns with the credential', (
    tester,
  ) async {
    final run = FakeRun();
    await start(tester, run);
    expect(find.textContaining('not stored'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('token')), 'old');
    await typeCode(tester, ' k7qx 2m9d ');
    final hello = run.next();
    expect(hello['pairing'], 'k7qx 2m9d');
    expect(hello['minor'], 1);
    expect(hello.containsKey('token'), isFalse);
    run.send(paired);
    run.send(tree(1));
    await settle(tester);
    expect(find.text('Live'), findsOneWidget);
    expect(find.textContaining('credential'), findsNothing);

    run.ends.last.close();
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    final again = run.next();
    expect((again['token'], again['view']), (credential, 7));
    expect(again.containsKey('pairing'), isFalse);
  });

  testWidgets('a refused code: words, and the field is empty for another', (
    tester,
  ) async {
    final run = FakeRun();
    await start(tester, run);
    await typeCode(tester);
    run.send({'type': 'refused', 'reason': 'pairing', 'text': 'pairing: no'});
    await settle(tester);
    expect(
      find.textContaining('The pairing code is not accepted.'),
      findsOneWidget,
    );
    expect(codeText(tester), isEmpty);
    await typeCode(tester, 'AAAA-BBBB');
    expect(run.next()['pairing'], 'AAAA-BBBB');
  });

  testWidgets('a run that takes no codes: a token is asked for', (
    tester,
  ) async {
    final run = FakeRun();
    await start(tester, run);
    await typeCode(tester);
    run.send({'type': 'refused', 'reason': 'token', 'text': 'token: no'});
    await settle(tester);
    expect(find.textContaining('takes no pairing codes'), findsOneWidget);
  });

  testWidgets('a revoked credential: the view ends, and a new code pairs', (
    tester,
  ) async {
    final run = FakeRun();
    await start(tester, run);
    await typeCode(tester);
    run.send(paired);
    run.send(tree(1));
    await settle(tester);
    run.send({'type': 'link', 'link': 'detached', 'reason': 'revoked'});
    await settle(tester);
    expect(find.text('Credential revoked'), findsOneWidget);
    expect(find.text('Live'), findsNothing);
    await tester.tap(find.text('Connect again'));
    await settle(tester);
    await typeCode(tester, 'AAAA-BBBB');
    final hello = run.next();
    expect(hello['pairing'], 'AAAA-BBBB');
    expect(hello.containsKey('view'), isFalse);
    expect(hello.containsKey('token'), isFalse);
  });

  testWidgets('the link breaks before the answer: no second try', (
    tester,
  ) async {
    final run = FakeRun();
    await start(tester, run);
    await typeCode(tester);
    run.ends.last.close();
    await settle(tester);
    expect(find.textContaining('may be spent'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(run.ends.length, 1);
  });

  testWidgets('no run answers: the code was not said and stays', (
    tester,
  ) async {
    final run = FakeRun()..refuse = true;
    await start(tester, run);
    await typeCode(tester);
    await settle(tester);
    expect(find.textContaining('No run answers'), findsOneWidget);
    expect(codeText(tester), code);
  });

  testWidgets('welcomed without a credential: the shell says so', (
    tester,
  ) async {
    final run = FakeRun();
    await start(tester, run);
    await typeCode(tester);
    run.send(welcome);
    run.send(tree(1));
    await settle(tester);
    expect(find.text('Live'), findsOneWidget);
    expect(find.textContaining('gave no credential'), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss'));
    await settle(tester);
    expect(find.textContaining('gave no credential'), findsNothing);
  });

  testWidgets('a code from the page connects at once', (tester) async {
    final run = FakeRun();
    await start(
      tester,
      run,
      config: const LaunchConfig(
        url: 'ws://h/ws',
        pairing: code,
        connect: true,
      ),
    );
    expect(run.next()['pairing'], code);
    run.send(paired);
    run.send(tree(1));
    await settle(tester);
    expect(find.text('Live'), findsOneWidget);
  });

  testWidgets('a code that comes later is used when no view is attached', (
    tester,
  ) async {
    final run = FakeRun();
    final later = StreamController<String>();
    addTearDown(later.close);
    await start(tester, run, pairings: later.stream);
    later.add(code);
    await settle(tester);
    expect(run.next()['pairing'], code);
    run.send(paired);
    run.send(tree(1));
    await settle(tester);
    // Attached: a second one is not used.
    later.add('AAAA-BBBB');
    await settle(tester);
    expect(run.ends.length, 1);
    expect(find.text('Live'), findsOneWidget);
    // Ended: the next one is.
    run.send({'type': 'link', 'link': 'detached', 'reason': 'expired'});
    await settle(tester);
    expect(find.text('Credential expired'), findsOneWidget);
    later.add('CCCC-DDDD');
    await settle(tester);
    expect(run.ends.length, 2);
    expect(jsonEncode(run.next()), contains('CCCC-DDDD'));
  });
}
