import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/ui_flutter.dart';
import 'package:ui_wire/ui_wire.dart';

import 'rig.dart';

// The table "Words" of ui.md, "UFL pairing contract".

ClosedWords wordsAfter(Map<String, Object?> message, {String? pairing}) {
  final (run, theirs) = MemoryChannel.pair();
  final view = WireView(pairing: pairing)..connect(theirs);
  if (message['type'] == 'link') {
    run.send(
      jsonEncode({
        'type': 'welcome',
        'version': [1, 1],
        'run': 'r1',
        'view': 1,
        'class': 'full',
        'commit': 1,
      }),
    );
  }
  run.send(jsonEncode(message));
  view.pump();
  expect(view.link, WireLink.detached);
  return closedWords(view);
}

Map<String, Object?> refused(String reason, [String? text]) => {
  'type': 'refused',
  'reason': reason,
  'text': ?text,
};
Map<String, Object?> detached(String? reason) => {
  'type': 'link',
  'link': 'detached',
  'reason': ?reason,
};

const expired = 'This device has to pair again, with a new code.';
const revoked =
    'The run no longer accepts this device. To come back, pair again with a new code.';

void main() {
  test('a refused code', () {
    expect(wordsAfter(refused('pairing', 'pairing: x'), pairing: 'c'), (
      title: 'Not paired',
      text: 'The pairing code is not accepted. It may be mistyped, used or too old: ask for a new one.',
    ));
    expect(wordsAfter(refused('token', 'token: x'), pairing: 'c'), (
      title: 'Not paired',
      text: 'This run takes no pairing codes. Type a token instead.',
    ));
  });

  test('a credential that is dead, at a hello and in a session', () {
    for (final message in [refused('expired', 'x'), detached('expired')]) {
      expect(wordsAfter(message), (title: 'Credential expired', text: expired));
    }
    for (final message in [refused('revoked', 'x'), detached('revoked')]) {
      expect(wordsAfter(message), (title: 'Credential revoked', text: revoked));
    }
  });

  test('a paired device the run does not know', () {
    final (run, theirs) = MemoryChannel.pair();
    final view = WireView(pairing: 'c')..connect(theirs);
    run.send(
      jsonEncode({
        'type': 'welcome',
        'version': [1, 1],
        'run': 'r1',
        'view': 1,
        'class': 'full',
        'commit': 1,
        'credential': 't',
      }),
    );
    view.pump();
    final (run2, theirs2) = MemoryChannel.pair();
    view.connect(theirs2);
    run2.send(jsonEncode(refused('token', 'token: x')));
    view.pump();
    expect(closedWords(view), (
      title: 'Not paired',
      text: 'The run does not know this device (any more). Pair again with a new code.',
    ));
  });

  test('every other end is told as before', () {
    expect(wordsAfter(refused('token', 'token: not accepted')), (
      title: 'Refused: token',
      text: 'token: not accepted',
    ));
    expect(
      wordsAfter({
        'type': 'refused',
        'reason': 'version',
        'versions': [2, 3],
      }),
      (title: 'Refused: version', text: 'The run speaks: 2, 3'),
    );
    for (final reason in [null, 'closed', 'pairing', 'token']) {
      final message = detached(reason);
      expect(wordsAfter(message), (
        title: 'Closed',
        text: 'The run closed this view.',
      ));
    }
  });

  testWidgets('the closed page shows them', (tester) async {
    final rig = Rig(tester);
    await rig.start(suiteTree(), keys: suiteKeys);
    await rig.send(detached('revoked'));
    expect(find.text('Credential revoked'), findsOneWidget);
    expect(find.text(revoked), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
}
