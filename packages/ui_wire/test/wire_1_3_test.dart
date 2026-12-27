// What the scripts of 1.3 do not say: a run that offers only 1.2, the numbers
// at the edge, and who is told that places changed.
import 'dart:convert';

import 'package:test/test.dart';
import 'package:ui_wire/ui_wire.dart';

void main() {
  late WireView view;
  late MemoryChannel run;

  List<Map<String, Object?>> say(Map<String, Object?> message) {
    run.send(jsonEncode(message));
    view.pump();
    return [
      for (var text = run.receive(); text != null; text = run.receive())
        (jsonDecode(text) as Map).cast<String, Object?>(),
    ];
  }

  void attach(int minor) {
    final (ours, theirs) = MemoryChannel.pair();
    run = ours;
    view = WireView()..connect(theirs);
    say({
      'type': 'welcome',
      'version': [1, minor],
      'run': 'r',
      'view': 1,
      'class': 'full',
      'commit': 1,
      'assets': [
        ['logo', 'https://assets.example/logo.png'],
      ],
    });
    say({
      'type': 'frame',
      'kind': 'tree',
      'commit': 1,
      'seen': 0,
      'ops': [
        ['create', 1, 'ui-layout:constrained', []],
        ['create', 2, 'ui-protocol:text', []],
        ['create', 3, 'ui-protocol:text', []],
        ['insert', 1, 2, 0],
        ['insert', 1, 3, 1],
        ['insert', 0, 1, 0],
      ],
      'keys': [
        [1, 'box'],
        [2, 'a'],
        [3, 'b'],
      ],
    });
    view.takeChanges();
  }

  Map<String, Object?> layout(List<Object?> rows, {int commit = 1}) => {
    'type': 'layout',
    'commit': commit,
    'rectangles': rows,
  };

  test('a run that offers 1.2 gets what 1.2 has, and places nothing', () {
    attach(2);
    expect(view.saysPlaces, isFalse);
    expect(view.assets, contains('logo'));
    expect(
      say(
        layout([
          [
            2,
            [0, 0, 9, 9],
          ],
        ]),
      ).single,
      {'type': 'error', 'reason': 'unknown-message', 'of': 'layout'},
    );
    expect(view.placeOf(2), isNull);
    expect(view.layouts, 0);
    expect(view.link, WireLink.connected);
  });

  test('the ping behind a layout is answered, also behind one not taken', () {
    attach(3);
    for (final message in [
      layout([
        [
          2,
          [0, 0, 9, 9],
        ],
      ]),
      layout([], commit: 7),
      layout([
        [2, null],
      ]),
    ]) {
      say(message);
      expect(say({'type': 'ping', 'n': 5}), [
        {'type': 'pong', 'n': 5},
      ]);
    }
    expect(view.layouts, 1);
  });

  test('the container is told, and the nodes in it are not', () {
    attach(3);
    say(
      layout([
        [
          2,
          [-4, 0, 9, 0],
        ],
      ]),
    );
    expect(view.takeChanges().touched, {1});
    expect(view.placeOf(2), (left: -4, top: 0, width: 9, height: 0));
    expect(view.placeOf(3), isNull);
  });

  test('a number is below 2^53', () {
    attach(3);
    const most = 9007199254740991;
    expect(
      say(
        layout([
          [
            2,
            [most, -most, most, most],
          ],
        ]),
      ),
      isEmpty,
    );
    expect(view.placeOf(2)!.left, most);
    for (final bad in [most + 1, -most - 1]) {
      expect(
        say(
          layout([
            [
              2,
              [bad, 0, 1, 1],
            ],
          ]),
        ).single['reason'],
        'malformed',
      );
    }
  });
}
