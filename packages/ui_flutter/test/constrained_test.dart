// A `constrained` container behind a wire: what the view says of its sizes,
// and where the run's answers put the children.
// Contract: cl-stack docs/capabilities/ui.md, "Layout for a view behind a wire".

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/ui_flutter.dart';
import 'package:ui_wire/ui_wire.dart';

import 'rig.dart';

const long = 'one two three four five six seven eight nine ten eleven twelve';
const longer = '$long $long $long';

List<Object?> create(int handle, String type, List<Object?> props) => [
  'create',
  handle,
  type,
  props,
];

List<Object?> text(int handle, String string) =>
    create(handle, 'ui-protocol:text', ['string', string]);

List<Object?> box(int handle) =>
    create(handle, 'ui-layout:constrained', ['constraints', []]);

List<Object?> insert(int parent, int child, int index) => [
  'insert',
  parent,
  child,
  index,
];

/// A window with a container of the nodes [make] creates; [above] stand over
/// it in the window, [inner] are inserted into one of the children.
List<Object?> board(
  List<List<Object?>> make, {
  List<List<Object?>> above = const [],
  List<List<Object?>> inner = const [],
}) => [
  create(1, 'ui-protocol:window', ['title', 'T']),
  box(2),
  ...above,
  ...make,
  ...inner,
  for (final (i, op) in make.indexed) insert(2, op[1] as int, i),
  for (final (i, op) in above.indexed) insert(1, op[1] as int, i),
  insert(1, 2, above.length),
  insert(0, 1, 0),
];

const keys = [
  [1, 'main'],
  [2, 'box'],
  [3, 'a'],
  [4, 'b'],
  [5, 'c'],
];

const a = 'layout:main/box/a';
const b = 'layout:main/box/b';

void main() {
  late Rig rig;

  Future<void> begin(
    WidgetTester tester,
    List<Object?> ops, {
    int minor = 3,
    List<Object?> names = keys,
    Map<String, NodeBuilder> builders = const {},
  }) async {
    rig = Rig(tester, minor: minor, builders: builders);
    await rig.start(ops, keys: names, minor: minor);
    await tester.pump(const Duration(milliseconds: 200));
  }

  /// What the view said of layouts since the last call, a map a message.
  List<Map<String, Object?>> reports() {
    final out = <Map<String, Object?>>[];
    for (final m in rig.sent()) {
      if (m['type'] != 'facts') continue;
      final said = {
        for (final f in (m['facts'] as List).cast<List<Object?>>())
          if ('${f[0]}'.startsWith('layout:')) '${f[0]}': f[1],
      };
      if (said.isNotEmpty) out.add(said);
    }
    return out;
  }

  Map<String, Object?> told() => {for (final r in reports()) ...r};

  Future<void> answer(WidgetTester tester, Map<int, List<int>> places) async {
    rig.view.takeLayout(rig.commit, {
      for (final MapEntry(key: handle, value: [left, top, width, height])
          in places.entries)
        handle: (left: left, top: top, width: width, height: height),
    });
    await tester.pump();
    await tester.pump();
  }

  Rect inBox(WidgetTester tester, Finder finder) => tester
      .getRect(finder)
      .shift(-tester.getTopLeft(find.byType(ConstrainedBoxes).first));

  Future<void> resize(WidgetTester tester, double width, double height) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
    addTearDown(tester.view.reset);
    await tester.pump();
    await tester.pump();
  }

  Future<void> patience(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
  }

  group('what the view says', () {
    testWidgets('sizes, in one message', (tester) async {
      await begin(tester, board([text(3, 'Hello'), text(4, longer)]));
      final all = reports();
      expect(all, hasLength(1));
      final said = all.single;
      expect(said['layout:main/box:width'], 800 - 32);
      expect(said['layout:main/box:height'], 600 - 56 - 32);
      final hello = tester.getSize(find.text('Hello'));
      expect(said['$a:natural-width'], hello.width.ceil());
      expect(said['$a:natural-height'], hello.height.ceil());
      final whole = said['$b:natural-width'] as int;
      expect(whole, greaterThan(768), reason: 'in one line, however wide');
      expect(said['$b:min-width'] as int, lessThan(whole));
    });

    testWidgets('nothing to a run that cannot answer: a stack', (tester) async {
      await begin(tester, board([text(3, 'x'), text(4, 'y')]), minor: 2);
      expect(told(), isEmpty);
      await answer(tester, {
        3: [50, 60, 70, 80],
      });
      expect(find.byType(ConstrainedBoxes), findsNothing);
      final x = tester.getRect(find.text('x'));
      expect(x.topLeft, const Offset(16, 56 + 16));
      expect(tester.getRect(find.text('y')).top, x.bottom + 8);
    });

    testWidgets('the first container has what the others leave of the window', (
      tester,
    ) async {
      await begin(tester, board([text(3, 'x')], above: [text(4, 'above')]));
      final above = tester.getSize(find.text('above')).height;
      expect(told()['layout:main/box:height'], (512 - above - 8).round());
    });

    testWidgets('a container in a container says its children alone', (
      tester,
    ) async {
      await begin(
        tester,
        board([box(3)], inner: [text(4, 'inner'), insert(3, 4, 0)]),
      );
      final said = told();
      expect(said, contains('$a/b:natural-width'));
      expect(said.keys.where((k) => k.startsWith('$a:')), isEmpty);
      await answer(tester, {
        3: [10, 20, 300, 200],
        4: [5, 6, 100, 30],
      });
      expect(inBox(tester, find.text('inner')).topLeft, const Offset(15, 26));
      expect(told().keys.where((k) => k.startsWith('$a:')), isEmpty);
    });

    testWidgets('a field has no natural width, and typing says nothing', (
      tester,
    ) async {
      await begin(
        tester,
        board([
          create(3, 'ui-protocol:text-input', ['label', 'L', 'value', '']),
        ]),
      );
      final said = told();
      expect(said, isNot(contains('$a:natural-width')));
      expect(said, contains('$a:min-width'));
      expect(said, contains('$a:natural-height'));
      await tester.enterText(find.byType(EditableText), long);
      await tester.pump(const Duration(seconds: 1));
      expect(told(), isEmpty);
    });

    testWidgets('what is in a field below a child does not show in its size', (
      tester,
    ) async {
      Future<Map<String, Object?>> facts(String value) async {
        await tester.pumpWidget(const SizedBox());
        await begin(
          tester,
          board(
            [
              create(3, 'ui-protocol:card', ['title', 'Name']),
            ],
            inner: [
              create(4, 'ui-protocol:text-input', [
                'label',
                'L',
                'value',
                value,
              ]),
              insert(3, 4, 0),
            ],
          ),
        );
        return told();
      }

      final empty = await facts('');
      expect(empty, contains('$a:natural-width'));
      expect(await facts(longer), empty);
    });

    testWidgets('a child that cannot be measured has no size, and no error', (
      tester,
    ) async {
      await begin(
        tester,
        board(
          [
            create(3, 'ui-protocol:split', ['direction', null]),
          ],
          inner: [
            text(4, 'left'),
            text(5, 'right'),
            insert(3, 4, 0),
            insert(3, 5, 1),
          ],
        ),
      );
      expect(tester.takeException(), isNull);
      final said = told();
      expect(said, contains('layout:main/box:width'));
      expect(said, isNot(contains('$a:natural-width')));
    });

    testWidgets('what it said of a node that is gone is taken back', (
      tester,
    ) async {
      await begin(tester, board([text(3, 'x'), text(4, 'y')]));
      told();
      await rig.ops([
        ['remove', 2, 4],
        ['destroy', 4],
      ]);
      await tester.pump(const Duration(seconds: 1));
      final said = told();
      expect(said, contains('$b:natural-width'));
      expect(said.values.toSet(), {null});
    });

    testWidgets('keys are written as the run prints them', (tester) async {
      await begin(
        tester,
        board([text(3, 'x'), text(4, 'y')]),
        names: [
          [1, 'main'],
          [
            2,
            {r'$kw': 'box'},
          ],
          [3, 7],
          [
            4,
            [
              {r'$kw': 'run-key'},
              'ed',
            ],
          ],
        ],
      );
      expect(
        told().keys,
        containsAll([
          'layout:main/:BOX:width',
          'layout:main/:BOX/7:natural-width',
          'layout:main/:BOX/@ed:natural-width',
        ]),
      );
    });

    testWidgets('no part of a layout that is too large for a run', (
      tester,
    ) async {
      const many = 400;
      await begin(
        tester,
        board([for (var i = 0; i < many; i++) text(10 + i, 'x$i')]),
        names: [
          [1, 'main'],
          [2, 'box'],
          for (var i = 0; i < many; i++) [10 + i, 'k$i'],
        ],
      );
      expect(told(), isEmpty);
    });
  });

  group('a secret', () {
    Future<Map<String, Object?>> facts(
      WidgetTester tester,
      String value, {
      required bool inside,
    }) async {
      final secret = create(4, 'ui-protocol:text', [
        'string',
        value,
        'a11y',
        [
          {r'$kw': 'secret'},
          true,
        ],
      ]);
      await tester.pumpWidget(const SizedBox());
      await begin(
        tester,
        inside
            ? board(
                [
                  create(3, 'ui-protocol:card', ['title', 'Key']),
                ],
                inner: [secret, insert(3, 4, 0)],
              )
            : board([secret, text(3, 'x')]),
      );
      return told();
    }

    testWidgets('is not measured', (tester) async {
      final said = await facts(tester, 'hunter2', inside: false);
      expect(said.keys.where((k) => k.startsWith('$b:')), isEmpty);
      expect(said, contains('$a:natural-width'));
    });

    testWidgets('gives no width away through what is around it', (
      tester,
    ) async {
      final short = await facts(tester, 'x', inside: true);
      final other = await facts(tester, '$longer\n$longer', inside: true);
      expect(short, contains('$a:natural-width'));
      expect(other, short);
    });

    testWidgets('beside the container does not show in the height left', (
      tester,
    ) async {
      Future<Object?> height(String value) async {
        await tester.pumpWidget(const SizedBox());
        await begin(
          tester,
          board(
            [text(3, 'x')],
            above: [
              create(4, 'ui-protocol:text', [
                'string',
                value,
                'a11y',
                [
                  {r'$kw': 'secret'},
                  true,
                ],
              ]),
            ],
          ),
        );
        return told()['layout:main/box:height'];
      }

      expect(await height('x'), 512 - 24 - 8);
      expect(await height('$longer $longer'), 512 - 24 - 8);
    });
  });

  group('the answer', () {
    testWidgets('puts each child in its rectangle', (tester) async {
      await begin(tester, board([text(3, 'x'), text(4, 'y')]));
      await answer(tester, {
        3: [100, 50, 200, 40],
        4: [310, 5, 60, 70],
      });
      expect(
        inBox(tester, find.text('x')),
        const Rect.fromLTWH(100, 50, 200, 40),
      );
      expect(
        inBox(tester, find.text('y')),
        const Rect.fromLTWH(310, 5, 60, 70),
      );
      // The next one says what is new alone.
      await answer(tester, {
        4: [0, 100, 60, 20],
      });
      expect(inBox(tester, find.text('x')).left, 100);
      expect(inBox(tester, find.text('y')).topLeft, const Offset(0, 100));
    });

    testWidgets('a child without one stands below the others', (tester) async {
      await begin(tester, board([text(3, 'x'), text(4, 'y')]));
      await answer(tester, {
        3: [100, 50, 200, 40],
      });
      expect(inBox(tester, find.text('y')).topLeft, const Offset(0, 98));
    });

    testWidgets('a resize keeps the rectangles until the next answer', (
      tester,
    ) async {
      await begin(tester, board([text(3, 'x')]));
      await answer(tester, {
        3: [100, 50, 200, 40],
      });
      await patience(tester);
      told();
      await resize(tester, 700, 500);
      expect(
        inBox(tester, find.text('x')),
        const Rect.fromLTWH(100, 50, 200, 40),
      );
      expect(told(), {
        'layout:main/box:width': 700 - 32,
        'layout:main/box:height': 500 - 56 - 32,
      }, reason: 'at once, and only what changed');
    });

    testWidgets('what lies outside a rectangle cannot be hit', (tester) async {
      await begin(
        tester,
        board([
          create(3, 'ui-protocol:button', [
            'label',
            'Go',
            'on-click',
            {r'$kw': 'go'},
          ]),
        ]),
      );
      await answer(tester, {
        3: [0, 0, 100, 12],
      });
      rig.sent();
      final corner = tester.getTopLeft(find.byType(ConstrainedBoxes));
      await tester.tapAt(corner + const Offset(50, 25));
      expect(rig.events(), isEmpty);
      await tester.tapAt(corner + const Offset(50, 10));
      expect(rig.events(), hasLength(1));
    });

    testWidgets('of another run is forgotten, of this one kept', (
      tester,
    ) async {
      final ops = board([text(3, 'x')]);
      await begin(tester, ops);
      await answer(tester, {
        3: [100, 50, 200, 40],
      });
      await rig.tree(ops, keys: keys);
      expect(inBox(tester, find.text('x')).left, 100);

      final (ours, theirs) = MemoryChannel.pair();
      rig.suite = ours;
      rig.view.connect(theirs);
      await rig.welcome(minor: 3, run: 'r2');
      await rig.tree(ops, keys: keys);
      expect(inBox(tester, find.text('x')).left, 0);
    });
  });

  group('no storm', () {
    testWidgets('one report waits for its answer, then the last size goes', (
      tester,
    ) async {
      await begin(tester, board([text(3, 'x')]));
      await answer(tester, {
        3: [0, 0, 200, 40],
      });
      await patience(tester);
      told();
      for (var width = 790.0; width >= 700; width -= 10) {
        await resize(tester, width, 600);
      }
      expect(reports(), [
        {'layout:main/box:width': 790 - 32},
      ]);
      await answer(tester, {
        3: [0, 0, 190, 40],
      });
      expect(reports(), [
        {'layout:main/box:width': 700 - 32},
      ]);
    });

    testWidgets('an answer that was not worth sending holds nothing up', (
      tester,
    ) async {
      await begin(tester, board([text(3, 'x')]));
      told();
      await resize(tester, 790, 600);
      await resize(tester, 780, 600);
      expect(told(), {'layout:main/box:width': 790 - 32});
      await patience(tester);
      expect(told(), {'layout:main/box:width': 780 - 32});
    });

    testWidgets('a height that follows its width is one more report', (
      tester,
    ) async {
      await begin(tester, board([text(3, longer)]));
      told();
      await answer(tester, {
        3: [0, 0, 200, 20],
      });
      final said = told();
      expect(said.keys, ['$a:natural-height']);
      final height = said.values.single as int;
      expect(height, greaterThan(20));
      await answer(tester, {
        3: [0, 0, 200, height],
      });
      await tester.pump(const Duration(seconds: 1));
      expect(told(), isEmpty);
      expect(inBox(tester, find.text(longer)).height, height);
    });

    /// A run whose every answer makes the text wrap another way: how many
    /// heights the view says.
    Future<int> chase(WidgetTester tester, int answers) async {
      var heights = 0;
      for (var i = 0; i < answers; i++) {
        await answer(tester, {
          3: [0, 0, i.isEven ? 120 : 400, 20 + i],
        });
        await patience(tester);
        heights += reports()
            .where((r) => r.containsKey('$a:natural-height'))
            .length;
      }
      return heights;
    }

    testWidgets('sizes that chase each other end after two', (tester) async {
      await begin(tester, board([text(3, longer)]));
      told();
      expect(await chase(tester, 10), 2);
      // A resize is a new start, and so is a frame.
      await resize(tester, 700, 600);
      await patience(tester);
      told();
      expect(await chase(tester, 10), inInclusiveRange(1, 2));
      await rig.ops([
        ['set', 3, 'string', '$longer $longer'],
      ]);
      await patience(tester);
      told();
      expect(await chase(tester, 10), inInclusiveRange(1, 2));
    });

    testWidgets('what grows by itself is said however often', (tester) async {
      final tall = ValueNotifier(false);
      addTearDown(tall.dispose);
      await begin(
        tester,
        board([
          create(3, 'ui-protocol:badge', ['text', 'x']),
        ]),
        builders: {
          'badge': (c) => ValueListenableBuilder(
            valueListenable: tall,
            builder: (context, up, child) =>
                Text(up ? '$longer $longer $longer' : longer),
          ),
        },
      );
      await chase(tester, 5);
      await answer(tester, {
        3: [0, 0, 300, 400],
      });
      await patience(tester);
      told();
      for (var i = 0; i < 6; i++) {
        tall.value = !tall.value;
        await patience(tester);
        expect(told(), contains('$a:natural-height'), reason: 'turn $i');
      }
    });
  });

  testWidgets('a closed view leaves no timer', (tester) async {
    await begin(tester, board([text(3, 'x')]));
    await resize(tester, 700, 600);
    await tester.pumpWidget(const SizedBox());
  });

  test('a place for a node that is not there is no place', () {
    final view = WireView(minor: 3)
      ..takeLayout(1, {9: (left: 0, top: 0, width: 1, height: 1)});
    expect(view.placeOf(9), isNull);
  });
}
