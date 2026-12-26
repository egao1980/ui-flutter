import 'dart:async';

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

String urlText(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(const ValueKey('url')))
    .controller!
    .text;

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
    // Other shapes nobody writes: not used, and not left there either.
    for (final fragment in ['/pairing=X', 'a&pairing=X', 'Pairing=X']) {
      expect(pairingIn(page('http://h/#$fragment')), (
        code: null,
        clean: page('http://h/'),
      ), reason: fragment);
    }
    expect(pairingIn(page('http://h/#pairing=X&a=1'))!.code, 'X');
    for (final other in ['http://h/', 'http://h/#/', 'http://h/?pairing=x']) {
      expect(pairingIn(page(other)), isNull, reason: other);
    }
  });

  test('a command line takes no code', () {
    expect(() => parseArgs(['--pairing=$code']), throwsArgumentError);
    expect(
      () => parseArgs(['--url=ws://h/ws#pairing=$code']),
      throwsArgumentError,
    );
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

  test('what is a code, as it may be typed', () {
    for (final good in [
      code,
      'k7qx 2m9d',
      'K7QX2M9D',
      'oOiI-lL01',
      ' K7QX-2M9D ',
    ]) {
      expect(isPairingCode(good), isTrue, reason: good);
    }
    for (final bad in [
      '',
      'X',
      'K7QX-2M9',
      'K7QX-2M9DD',
      'K7QX-2M9U',
      'K7QX_2M9D',
      '\u212A7QX-2M9D', // the Kelvin sign, which lower-cases to k
      'ab' * 32, // a token
    ]) {
      expect(isPairingCode(bad), isFalse, reason: bad);
    }
  });

  testWidgets('a code from the page waits for Connect', (tester) async {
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
    await tester.pump(const Duration(seconds: 30));
    expect(run.uris, isEmpty, reason: 'nothing is dialled, so nothing is said');
    expect(codeText(tester), code);
    expect(urlText(tester), 'ws://h/ws', reason: 'where Connect goes');
    expect(find.textContaining('Nothing is sent until'), findsOneWidget);
    await tester.tap(find.text('Connect'));
    await settle(tester);
    expect(run.uris.single, Uri.parse('ws://h/ws'));
    expect(run.next()['pairing'], code);
    run.send(paired);
    run.send(tree(1));
    await settle(tester);
    expect(find.text('Live'), findsOneWidget);
    run.send({'type': 'link', 'link': 'detached', 'reason': 'expired'});
    await settle(tester);
    await tester.tap(find.text('Connect again'));
    await settle(tester);
    expect(codeText(tester), isEmpty);
    expect(find.textContaining('Nothing is sent until'), findsNothing);
  });

  for (final bad in ['', 'HELLO', 'K7QX-2M9D-AAAA', 'ab' * 32]) {
    testWidgets('a link with no code in it is said in words: "$bad"', (
      tester,
    ) async {
      final run = FakeRun();
      await start(
        tester,
        run,
        config: LaunchConfig(url: 'ws://h/ws', pairing: bad, connect: true),
      );
      await tester.pump(const Duration(seconds: 30));
      expect(run.uris, isEmpty);
      expect(find.textContaining('holds no pairing code'), findsOneWidget);
      expect(codeText(tester), isEmpty);
      if (bad.isNotEmpty) expect(find.textContaining(bad), findsNothing);
      // The right one can be typed.
      await typeCode(tester);
      expect(run.next()['pairing'], code);
      expect(find.textContaining('holds no pairing code'), findsNothing);
    });
  }

  testWidgets('a link with no code that comes later is said in words too', (
    tester,
  ) async {
    final run = FakeRun();
    final later = StreamController<String>();
    addTearDown(later.close);
    await start(tester, run, pairings: later.stream);
    later.add(code);
    await settle(tester);
    later.add('HELLO');
    await settle(tester);
    expect(find.textContaining('holds no pairing code'), findsOneWidget);
    expect(find.textContaining('Nothing is sent until'), findsNothing);
    expect(codeText(tester), isEmpty, reason: 'the last link counts');
    later.add(code);
    await settle(tester);
    expect(find.textContaining('holds no pairing code'), findsNothing);
    expect(find.textContaining('Nothing is sent until'), findsOneWidget);
    expect(codeText(tester), code);
    expect(run.uris, isEmpty);
  });

  testWidgets('a link that comes before a page connects by itself stops it', (
    tester,
  ) async {
    // Whoever opened the page can change its address at any moment, also
    // between its start and its first frame.
    final run = FakeRun();
    final later = StreamController<String>()..add(code);
    addTearDown(later.close);
    await start(
      tester,
      run,
      config: const LaunchConfig(url: 'ws://h/ws', connect: true),
      pairings: later.stream,
    );
    await tester.pump(const Duration(seconds: 30));
    expect(run.uris, isEmpty);
    expect(codeText(tester), code);
    await tester.tap(find.text('Connect'));
    await settle(tester);
    expect(run.next()['pairing'], code);
  });

  testWidgets('a link that comes while a page connects by itself is not said', (
    tester,
  ) async {
    final dialled = Completer<void>();
    final run = FakeRun()..hold = dialled.future;
    final later = StreamController<String>();
    addTearDown(later.close);
    await start(
      tester,
      run,
      config: const LaunchConfig(url: 'ws://h/ws', connect: true),
      pairings: later.stream,
    );
    later.add(code);
    await settle(tester);
    dialled.complete();
    await settle(tester);
    expect(run.next().containsKey('pairing'), isFalse);
    run.send({'type': 'refused', 'reason': 'token', 'text': 'token: no'});
    await settle(tester);
    await tester.pump(const Duration(seconds: 30));
    expect(run.ends.length, 1, reason: 'the code waits for a press');
    expect(codeText(tester), code);
    expect(find.textContaining('Nothing is sent until'), findsOneWidget);
  });
  final notice = find.textContaining('A link brought this pairing code');

  testWidgets('a link clears what the screen said before it', (tester) async {
    final run = FakeRun();
    final later = StreamController<String>();
    addTearDown(later.close);
    await start(tester, run, pairings: later.stream);
    await typeCode(tester);
    run.send({'type': 'refused', 'reason': 'pairing', 'text': 'no'});
    await settle(tester);
    expect(find.textContaining('is not accepted'), findsOneWidget);
    later.add('AAAA-BBBB');
    await settle(tester);
    expect(notice, findsOneWidget);
    expect(find.textContaining('is not accepted'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('url')), 'http://h/');
    await tester.tap(find.text('Connect'));
    await settle(tester);
    expect(find.textContaining('must start with'), findsOneWidget);
    later.add('CCCC-DDDD');
    await settle(tester);
    expect(find.textContaining('must start with'), findsNothing);
    expect(run.ends.length, 1);
  });

  for (final (what, end) in [
    (
      'refused',
      (FakeRun run) =>
          run.send({'type': 'refused', 'reason': 'pairing', 'text': 'no'}),
    ),
    ('broken', (FakeRun run) => run.ends.last.close()),
  ]) {
    testWidgets('$what, with another link meanwhile: which code it was', (
      tester,
    ) async {
      final dialled = Completer<void>();
      final run = FakeRun()..hold = dialled.future;
      final later = StreamController<String>();
      addTearDown(later.close);
      await start(tester, run, pairings: later.stream);
      await typeCode(tester);
      later.add('AAAA-BBBB');
      await settle(tester);
      expect(notice, findsNothing, reason: 'something is being sent');
      dialled.complete();
      await settle(tester);
      expect(run.next()['pairing'], code);
      end(run);
      await settle(tester);
      expect(codeText(tester), 'AAAA-BBBB');
      expect(notice, findsOneWidget);
      expect(find.textContaining('Before this link: '), findsOneWidget);
    });

    testWidgets('$what, with the same link meanwhile: the code is gone', (
      tester,
    ) async {
      final dialled = Completer<void>();
      final run = FakeRun()..hold = dialled.future;
      final later = StreamController<String>();
      addTearDown(later.close);
      await start(tester, run, pairings: later.stream);
      await typeCode(tester);
      later.add(code);
      await settle(tester);
      dialled.complete();
      await settle(tester);
      end(run);
      await settle(tester);
      expect(codeText(tester), isEmpty);
      expect(notice, findsNothing);
      expect(find.textContaining('Before this link: '), findsNothing);
    });
  }

  testWidgets('the words go with the code of the link', (tester) async {
    final run = FakeRun();
    await start(
      tester,
      run,
      config: const LaunchConfig(url: 'ws://h/ws', pairing: code),
    );
    expect(notice, findsOneWidget);
    await tester.enterText(codeField, 'AAAA-BBBB');
    await tester.pump();
    expect(notice, findsNothing);
  });
  testWidgets('a code that comes later waits in its field for Connect', (
    tester,
  ) async {
    final run = FakeRun();
    final later = StreamController<String>();
    addTearDown(later.close);
    await start(tester, run, pairings: later.stream);
    await tester.enterText(find.byKey(const ValueKey('url')), 'ws://other/ws');
    later.add(code);
    await settle(tester);
    expect(run.ends, isEmpty, reason: 'an address spends nothing by itself');
    expect(codeText(tester), code);
    await tester.tap(find.text('Connect'));
    await settle(tester);
    expect(run.uris.last, Uri.parse('ws://h/ws'), reason: 'its own run');
    expect(run.next()['pairing'], code);
    run.send(paired);
    run.send(tree(1));
    await settle(tester);
    // Attached: it is not used.
    later.add('AAAA-BBBB');
    await settle(tester);
    expect(find.text('Live'), findsOneWidget);
    // Ended: the connect screen, with the next one.
    run.send({'type': 'link', 'link': 'detached', 'reason': 'expired'});
    await settle(tester);
    expect(find.text('Credential expired'), findsOneWidget);
    later.add('CCCC-DDDD');
    await settle(tester);
    expect(codeText(tester), 'CCCC-DDDD');
    expect(run.ends.length, 1);
  });

  testWidgets('a code that comes while the shell dials is not lost', (
    tester,
  ) async {
    final dialled = Completer<void>();
    final run = FakeRun()..hold = dialled.future;
    final later = StreamController<String>();
    addTearDown(later.close);
    await start(tester, run, pairings: later.stream);
    await typeCode(tester);
    later.add('AAAA-BBBB');
    await settle(tester);
    dialled.complete();
    await settle(tester);
    expect(run.next()['pairing'], code);
    run.send({'type': 'refused', 'reason': 'pairing', 'text': 'no'});
    await settle(tester);
    expect(codeText(tester), 'AAAA-BBBB');
  });

  testWidgets('a code that comes to a shell that is away is not lost', (
    tester,
  ) async {
    final run = FakeRun();
    final later = StreamController<String>();
    addTearDown(later.close);
    await start(tester, run, pairings: later.stream);
    await typeCode(tester);
    run.send(paired);
    run.send(tree(1));
    await settle(tester);
    run.ends.last.close();
    await settle(tester);
    later.add('AAAA-BBBB');
    await settle(tester);
    // The run is another one by now and does not know the device.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    run.send({'type': 'refused', 'reason': 'token', 'text': 'token: no'});
    await settle(tester);
    expect(find.textContaining('does not know this device'), findsOneWidget);
    expect(codeText(tester), 'AAAA-BBBB');
  });

  testWidgets('a return refused as expired drops the credential', (
    tester,
  ) async {
    final run = FakeRun();
    await start(tester, run);
    await typeCode(tester);
    run.send(paired);
    await settle(tester);
    run.ends.last.close();
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    run.send({'type': 'refused', 'reason': 'expired', 'text': 'x'});
    await settle(tester);
    expect(find.textContaining('Credential expired.'), findsOneWidget);
    await tester.tap(find.text('Connect'));
    await settle(tester);
    expect(run.next().containsKey('token'), isFalse);
  });

  testWidgets('Connect pressed twice dials once', (tester) async {
    final run = FakeRun();
    await start(tester, run);
    await tester.enterText(codeField, code);
    await tester.tap(find.text('Connect'));
    await tester.idle();
    await tester.tap(find.text('Connect'), warnIfMissed: false);
    await settle(tester);
    expect(run.ends.length, 1);
  });

  testWidgets('a channel that is closed at once: the code may be spent', (
    tester,
  ) async {
    final run = FakeRun()..dead = true;
    await start(tester, run);
    await typeCode(tester);
    await settle(tester);
    expect(find.textContaining('may be spent'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
  });

  testWidgets('a return on a channel that is closed at once is tried again', (
    tester,
  ) async {
    final run = FakeRun();
    await start(tester, run);
    await typeCode(tester);
    run.send(paired);
    run.send(tree(1));
    await settle(tester);
    run.dead = true;
    run.ends.last.close();
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    run.dead = false;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(run.ends.length, 3);
    expect(run.next()['token'], credential);
  });
}
