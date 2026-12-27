// What the scripts of 1.2 do not say: the rules of an asset's address one by
// one, classes of an application's package, and that a run of 1.0 or 1.1 sees
// no change.
import 'dart:convert';

import 'package:test/test.dart';
import 'package:ui_wire/ui_wire.dart';

/// A view on a memory channel, and the suite's end of it.
class End {
  End({Map<String, Object?>? capabilities, int? minor})
    : view = WireView(
        capabilities: capabilities,
        minor: minor,
        reportedProp: (nodeClass, event) =>
            nodeClass == 'ui-protocol:text-input' && event == 'change'
            ? 'value'
            : null,
      ) {
    connect();
  }
  final WireView view;
  late WireChannel run;

  void connect() {
    final (ours, theirs) = MemoryChannel.pair();
    run = ours;
    view.connect(theirs);
  }

  List<Map<String, Object?>> sent() => [
    for (var text = run.receive(); text != null; text = run.receive())
      (jsonDecode(text) as Map).cast(),
  ];

  void send(Map<String, Object?> message) {
    run.send(jsonEncode(message));
    view.pump();
  }

  void welcome(int minor, {List<Object?>? assets, String run = 'r'}) => send({
    'type': 'welcome',
    'version': [1, minor],
    'run': run,
    'view': 1,
    'class': 'full',
    'commit': 1,
    'assets': ?assets,
  });

  void frame(
    List<Object?> ops, {
    List<Object?> keys = const [],
    Object? classes,
    int? from,
    int commit = 1,
  }) => send({
    'type': 'frame',
    'kind': from == null ? 'tree' : 'ops',
    'from': ?from,
    'commit': commit,
    'seen': 0,
    'ops': ops,
    'keys': keys,
    'classes': ?classes,
  });
}

/// Two texts at the root, `a` that can be dragged and `bin`.
const twoTexts = [
  [
    'create',
    2,
    'ui-protocol:text',
    ['drag', 'a'],
  ],
  ['create', 3, 'ui-protocol:text', <Object?>[]],
  ['insert', 0, 2, 0],
  ['insert', 0, 3, 1],
];
const twoKeys = [
  [2, 'a'],
  [3, 'bin'],
];

void main() {
  test('the addresses an asset may have', () {
    for (final url in [
      'https://assets.example/logo.png',
      'http://assets.example/logo.png',
      'HTTPS://Assets.Example/Logo.png',
      'http://127.0.0.1:8080/a/b.png',
      'http://[::1]:8080/a.png',
      'https://assets.example',
      'https://assets.example/a..b/logo.png',
      'https://assets.example/logo%20one.png',
    ]) {
      expect(isAssetUrl(url), isTrue, reason: url);
    }
    for (final url in [
      '',
      'logo',
      '/logo.png',
      '//assets.example/logo.png',
      'https:/assets.example/logo.png',
      'https:///logo.png',
      'https://',
      'https://:80/logo.png',
      'ftp://assets.example/logo.png',
      'file:///logo.png',
      'data:image/png;base64,AAAA',
      'javascript:alert(1)',
      'https://ada@assets.example/logo.png',
      'https://ada:secret@assets.example/logo.png',
      'https://assets.example/logo.png?key=secret',
      'https://assets.example/logo.png?',
      'https://assets.example/logo.png#secret',
      'https://assets.example/a/../logo.png',
      'https://assets.example/..',
      'https://assets.example/a/%2e%2e/logo.png',
      'https://assets.example/a/.%2E/logo.png',
      r'https://assets.example\@evil.example/logo.png',
      r'https://assets.example/a\..\logo.png',
      'https://assets.example/a/..%5clogo.png',
      'https://assets.example/a b.png',
      'https://assets.example/a\nb.png',
      ' https://assets.example/logo.png',
      'https://assets.example/logo.png\n',
      'https://assets.example:port/logo.png',
    ]) {
      expect(isAssetUrl(url), isFalse, reason: url);
    }
  });

  test('a class of an application, told by the run, is taken', () {
    final end = End()..welcome(2);
    expect(end.sent().single['minor'], 2);
    end.frame(
      [
        ['create', 1, 'my-app:field', <Object?>[]],
        ['insert', 0, 1, 0],
      ],
      keys: [
        [1, 'f'],
      ],
      classes: [
        [
          'my-app:field',
          ['my-app:base', 'ui-protocol:text-input'],
        ],
      ],
    );
    final node = end.view.tree.single;
    expect(node.ancestors, ['my-app:base', 'ui-protocol:text-input']);
    expect(node.isA('ui-protocol:text-input'), isTrue);
    expect(node.isA('ui-protocol:text'), isFalse);
    // It reports what the class it comes from reports.
    end.view.fire(['f'], 'change', ['x']);
    expect(node.props['value'], 'x');
  });

  test('a class of another package that is not told is malformed', () {
    final end = End()..welcome(2);
    end.sent();
    end.frame(
      [
        ['create', 1, 'my-app:field', <Object?>[]],
        ['insert', 0, 1, 0],
      ],
      classes: [
        ['my-app:other', <Object?>[]],
      ],
    );
    expect(end.sent().single, containsPair('reason', 'malformed'));
    expect(end.view.tree, isEmpty);
  });

  for (final classes in [
    'x',
    [1],
    [
      ['my-app:a'],
    ],
    [
      [
        'my-app:a',
        [1],
      ],
    ],
  ]) {
    test('classes of another shape are malformed: $classes', () {
      final end = End()..welcome(2);
      end.sent();
      end.frame(const [], classes: classes);
      expect(end.sent().single, containsPair('reason', 'malformed'));
    });
  }

  test('a run of 1.0 or 1.1 sees no change, whatever it says', () {
    for (final minor in [0, 1]) {
      final end = End(
        capabilities: {
          'catalog': ['ui-protocol:text'],
        },
      )..welcome(minor);
      end.sent();
      // A welcome of an earlier minor has no assets, also none of a bad shape.
      end.connect();
      end.sent();
      end.send({
        'type': 'welcome',
        'version': [1, minor],
        'run': 'r',
        'view': 1,
        'class': 'full',
        'commit': 1,
        'assets': 5,
      });
      expect(end.view.link, WireLink.connected);
      expect(end.view.assets, isEmpty);
      // Nor has a frame classes.
      end.frame(twoTexts, keys: twoKeys, classes: 5);
      expect(end.view.tree, hasLength(2));
      expect(end.view.state()['classes'], isEmpty);
      end.sent();
      end.view.drop(['a'], ['bin'], ['a', const Kw('on'), null]);
      expect(end.sent().single, {
        'type': 'events',
        'events': [
          {
            'id': 1,
            'commit': 1,
            'handle': 3,
            'event': 'drop',
            'payload': [
              'a',
              {r'$kw': 'on'},
              null,
            ],
          },
        ],
      });
      // Sent again it says no more.
      end.view.resend(1);
      final again = end.sent().single['events'] as List;
      expect(again.single as Map, isNot(contains('source')));
      // A class of a package the view does not know is malformed as before.
      end.frame(
        [
          ['create', 9, 'my-app:panel', <Object?>[]],
        ],
        classes: [
          ['my-app:panel', <Object?>[]],
        ],
      );
      expect(end.sent().single, containsPair('reason', 'malformed'));
    }
  });

  test('a view asked to speak 1.1 does, also with a run that says 1.2', () {
    final end = End(minor: 1);
    expect(end.sent().single['minor'], 1);
    end
      ..welcome(
        2,
        assets: [
          ['logo', 'https://assets.example/logo.png'],
        ],
      )
      ..frame(twoTexts, keys: twoKeys);
    expect(end.view.assets, isEmpty);
    end.sent();
    end.view.drop(['a'], ['bin'], ['a', const Kw('on'), null]);
    final event = (end.sent().single['events'] as List).single as Map;
    expect(event, isNot(contains('source')));
  });

  test('a drop that waited says its source only where 1.2 is spoken', () {
    final end = End()
      ..welcome(2)
      ..frame(twoTexts, keys: twoKeys);
    end.run.close();
    end.view.pump();
    end.view.drop(['a'], ['bin'], ['a', const Kw('on'), null]);
    end.connect();
    end.sent();
    end
      ..welcome(1)
      ..frame(twoTexts, keys: twoKeys);
    final events = end.sent().firstWhere((m) => m['type'] == 'events');
    expect((events['events'] as List).single, isNot(contains('source')));
  });

  test('a node that is not in the tree is no source', () {
    final end = End()
      ..welcome(2)
      ..frame(twoTexts, keys: twoKeys);
    final gone = end.view.nodeAt(['a'])!;
    expect(
      () => end.view.drop(['x'], ['bin'], ['a']),
      throwsA(isA<WireError>()),
    );
    end.frame(
      [
        ['remove', 0, 2],
        ['destroy', 2],
      ],
      from: 1,
      commit: 2,
    );
    end.sent();
    expect(
      () => end.view.fireNode(end.view.nodeAt(['bin'])!, 'drop', ['a'], gone),
      throwsA(isA<WireError>()),
    );
    expect(end.sent(), isEmpty);
  });
}
