import 'dart:convert';

import 'package:test/test.dart';
import 'package:ui_wire/ui_wire.dart';

// Wire 1.1 at the view end: ui.md, "UFL pairing contract".

const code = 'k7qx 2m9d';
const credential = '9f2c-the-credential';

Map<String, Object?> welcome({
  List<int> version = const [1, 1],
  Object? credential,
  Object? expires,
}) => {
  'type': 'welcome',
  'version': version,
  'run': 'r1',
  'view': 7,
  'class': 'full',
  'commit': 1,
  'credential': ?credential,
  'expires': ?expires,
};

/// Connects [view] to a new channel. Returns the run's end and the hello.
(MemoryChannel, Map<String, Object?>) dial(WireView view) {
  final (run, theirs) = MemoryChannel.pair();
  view.connect(theirs);
  return (run, (jsonDecode(run.receive()!) as Map).cast<String, Object?>());
}

void main() {
  test('this end speaks 1.1', () {
    expect(wireVersion, [1, 1]);
  });

  test('the keys of 1.1 are written after those of 1.0', () {
    expect(
      encodeMessage('hello', {
        'pairing': 'K7QX-2M9D',
        'minor': 1,
        'token': 't',
        'versions': [1],
      }),
      '{"type":"hello","versions":[1],"token":"t","minor":1,"pairing":"K7QX-2M9D"}',
    );
  });

  test('a credential and a life of another kind make a welcome malformed', () {
    for (final bad in [
      welcome(credential: 7),
      welcome(credential: credential, expires: '60'),
      welcome(credential: credential, expires: 1.5),
    ]) {
      expect(decodeMessage(jsonEncode(bad)), isA<MalformedInbound>());
    }
  });

  test('a hello says its minor, and the token it was given', () {
    final (_, hello) = dial(WireView(token: 't'));
    expect(hello, {
      'type': 'hello',
      'versions': [1],
      'class': 'full',
      'token': 't',
      'minor': 1,
    });
  });

  test('a hello with a code has no token and names no view', () {
    final view = WireView(id: 7, token: 'old', pairing: code);
    final (_, hello) = dial(view);
    expect(hello, {
      'type': 'hello',
      'versions': [1],
      'class': 'full',
      'minor': 1,
      'pairing': code,
    });
    expect(view.askedToPair, isTrue);
  });

  test('the credential of the welcome is the token of the return', () {
    final view = WireView(pairing: code);
    final (run, _) = dial(view);
    run.send(jsonEncode(welcome(credential: credential, expires: 2592000)));
    view.pump();
    expect(view.link, WireLink.connected);
    expect(view.token, credential);
    expect(view.credentialLife, 2592000);
    run.close();
    view.pump();
    final (_, hello) = dial(view);
    expect(hello['token'], credential);
    expect((hello['view'], hello['run']), (7, 'r1'));
    expect(hello.containsKey('pairing'), isFalse);
    expect(view.askedToPair, isFalse);
  });

  test('a credential nobody asked for is ignored', () {
    final view = WireView(token: 'mine');
    final (run, _) = dial(view);
    run.send(jsonEncode(welcome(credential: credential, expires: 60)));
    view.pump();
    expect(view.link, WireLink.connected);
    expect(view.token, 'mine');
    expect(view.credentialLife, isNull);
  });

  test('a run that gives no credential: welcomed, and there is no token', () {
    final view = WireView(token: 'old', pairing: code);
    final (run, _) = dial(view);
    run.send(jsonEncode(welcome(version: [1, 0])));
    view.pump();
    expect(view.link, WireLink.connected);
    expect(view.askedToPair, isTrue);
    expect(view.token, isNull);
    expect(view.credentialLife, isNull);
  });

  test('a code is said on one channel only', () {
    final view = WireView(pairing: code);
    final (run, _) = dial(view);
    run.close();
    view.pump();
    expect(view.link, WireLink.away);
    final (_, hello) = dial(view);
    expect(hello.containsKey('pairing'), isFalse);
    expect(hello.containsKey('token'), isFalse);
  });

  test('after a refusal of the version the code is said again', () {
    final view = WireView(versions: [2], pairing: code);
    final (run, _) = dial(view);
    run.send(
      jsonEncode({
        'type': 'refused',
        'reason': 'version',
        'versions': [1],
      }),
    );
    view.pump();
    view.retry([1]);
    expect((jsonDecode(run.receive()!) as Map)['pairing'], code);
  });

  test('after any other refusal it is not', () {
    final view = WireView(pairing: code);
    final (run, _) = dial(view);
    run.send(jsonEncode({'type': 'refused', 'reason': 'pairing'}));
    view.pump();
    view.retry([1]);
    expect((jsonDecode(run.receive()!) as Map).containsKey('pairing'), isFalse);
  });

  test('the reason of a detach is kept', () {
    final view = WireView(token: 't');
    final (run, _) = dial(view);
    run.send(jsonEncode(welcome()));
    view.pump();
    expect(view.detachReason, isNull);
    run.send(
      jsonEncode({'type': 'link', 'link': 'detached', 'reason': 'revoked'}),
    );
    view.pump();
    expect(view.link, WireLink.detached);
    expect(view.detachReason, 'revoked');
  });

  test('no secret is in the state of a view', () {
    final view = WireView(pairing: code);
    final (run, _) = dial(view);
    expect(jsonEncode(view.state()), isNot(contains(code)));
    run.send(jsonEncode(welcome(credential: credential)));
    view.pump();
    expect(jsonEncode(view.state()), isNot(contains(credential)));
    expect(view.toString(), isNot(contains(credential)));
  });

  test('retry before an answer says nothing: the code is out already', () {
    final view = WireView(pairing: code);
    final (run, _) = dial(view);
    view.retry([1]);
    expect(run.receive(), isNull);
  });

  test('the reason of a detach is of the last session', () {
    final view = WireView(token: 't');
    final (run, _) = dial(view);
    run.send(jsonEncode(welcome()));
    run.send(
      jsonEncode({'type': 'link', 'link': 'detached', 'reason': 'revoked'}),
    );
    view.pump();
    dial(view);
    expect(view.detachReason, isNull);
  });
}
