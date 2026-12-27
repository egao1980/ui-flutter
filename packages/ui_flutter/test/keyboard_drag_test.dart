// Drag and drop without a pointer: cl-stack docs/capabilities/ui.md, "Drag and
// drop without a pointer".
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rig.dart';

/// A window with the stack `list` (2), labelled Tasks, that takes drops and
/// has the texts `a` (3), `b` (4) and `c` (5), of which `c` cannot be dragged;
/// the text `bin` (6), which takes drops; and the button `ok` (7).
List<Object?> board({List<Object?> bin = const [], List<Object?>? b}) => [
  ['create', 1, 'ui-protocol:window', []],
  [
    'create',
    2,
    'ui-protocol:stack',
    [
      'on-drop',
      kw('moved'),
      'a11y',
      [kw('label'), 'Tasks'],
    ],
  ],
  for (final (i, name) in ['a', 'b', 'c'].indexed) ...[
    [
      'create',
      3 + i,
      'ui-protocol:text',
      [
        'string',
        'row $name',
        'drag',
        name == 'c' ? null : [kw('item'), name],
        if (name == 'b') ...?b,
      ],
    ],
    ['insert', 2, 3 + i, i],
  ],
  [
    'create',
    6,
    'ui-protocol:text',
    ['string', 'the bin', 'on-drop', kw('dropped'), ...bin],
  ],
  [
    'create',
    7,
    'ui-protocol:button',
    ['label', 'OK', 'on-click', kw('ok')],
  ],
  ['insert', 1, 2, 0],
  ['insert', 1, 6, 1],
  ['insert', 1, 7, 2],
  ['insert', 0, 1, 0],
];
const keys = [
  [1, 'w'],
  [2, 'list'],
  [3, 'a'],
  [4, 'b'],
  [5, 'c'],
  [6, 'bin'],
  [7, 'ok'],
];

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump();
}

Future<void> chord(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey mod = LogicalKeyboardKey.controlLeft,
}) async {
  await tester.sendKeyDownEvent(mod);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(mod);
  await tester.pump();
  await tester.pump();
}

const x = LogicalKeyboardKey.keyX;
const tab = LogicalKeyboardKey.tab;
const enter = LogicalKeyboardKey.enter;
const space = LogicalKeyboardKey.space;
const escape = LogicalKeyboardKey.escape;
const down = LogicalKeyboardKey.arrowDown;
const up = LogicalKeyboardKey.arrowUp;

/// Whether the focus is on, or in, the thing that shows [text].
bool focused(String text) {
  final at = FocusManager.instance.primaryFocus?.context;
  if (at == null || FocusManager.instance.primaryFocus is FocusScopeNode) {
    return false;
  }
  return find
      .descendant(
        of: find.byElementPredicate((e) => identical(e, at)),
        matching: find.text(text),
      )
      .evaluate()
      .isNotEmpty;
}

/// Goes to [text] with Tab, as a person does.
Future<void> focusOn(WidgetTester tester, String text) async {
  for (var i = 0; i < 30 && !focused(text); i++) {
    await press(tester, tab);
  }
  expect(focused(text), isTrue, reason: 'Tab does not reach "$text"');
}

/// What the view says of the drag, on the screen.
String words(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('drag-words')),
        matching: find.byType(Text),
      ),
    )
    .data!;

/// The payload of the only event sent, without what was dragged.
List<Object?> landed(Rig rig) {
  final event = rig.events().single;
  expect(event['event'], 'drop');
  return [event['handle'], ...(event['payload'] as List).skip(1)];
}

void main() {
  late Rig rig;
  Future<void> begin(
    WidgetTester tester,
    List<Object?> ops, {
    List<Object?> names = keys,
    List<Object?>? rules,
  }) async {
    rig = Rig(tester);
    await rig.start(ops, keys: names, minor: 2, rules: rules);
    rig.sent();
  }

  group('picking up', () {
    testWidgets('Ctrl+X, and the event is the one a pointer sends', (
      tester,
    ) async {
      await begin(tester, board());
      await focusOn(tester, 'row a');
      await chord(tester, x);
      expect(
        find.textContaining('Holding row a. Before row b, in Tasks.'),
        findsOneWidget,
      );
      expect(rig.events(), isEmpty);
      await press(tester, enter);
      expect(rig.events().single, {
        'id': 1,
        'commit': 1,
        'handle': 2,
        'event': 'drop',
        'payload': [
          [kw('item'), 'a'],
          kw('before'),
          'b',
        ],
        'source': 3,
      });
      expect(find.textContaining('Holding'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    for (final key in [enter, space]) {
      testWidgets('${key.keyLabel}, on a node with no action of its own', (
        tester,
      ) async {
        await begin(tester, board());
        await focusOn(tester, 'row a');
        await press(tester, key);
        expect(find.textContaining('Holding row a'), findsOneWidget);
      });
    }

    testWidgets('Command on an Apple system, and Ctrl elsewhere', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await begin(tester, board());
        await focusOn(tester, 'row a');
        await chord(tester, x);
        expect(find.textContaining('Holding'), findsNothing);
        await chord(tester, x, mod: LogicalKeyboardKey.metaLeft);
        expect(find.textContaining('Holding'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('a node with no drag has no stop and no key', (tester) async {
      await begin(tester, board());
      for (var i = 0; i < 12; i++) {
        await press(tester, tab);
        expect(focused('row c'), isFalse);
      }
      await focusOn(tester, 'OK');
      await chord(tester, x);
      expect(find.textContaining('Holding'), findsNothing);
    });

    testWidgets('a button that can be dragged is one stop, and still clicks', (
      tester,
    ) async {
      await begin(
        tester,
        [
          ['create', 1, 'ui-protocol:window', []],
          [
            'create',
            2,
            'ui-protocol:button',
            ['label', 'Card', 'on-click', kw('open'), 'drag', kw('card')],
          ],
          [
            'create',
            3,
            'ui-protocol:text',
            ['string', 'the bin', 'on-drop', kw('dropped')],
          ],
          ['insert', 1, 2, 0],
          ['insert', 1, 3, 1],
          ['insert', 0, 1, 0],
        ],
        names: [
          [1, 'w'],
          [2, 'card'],
          [3, 'bin'],
        ],
      );
      await focusOn(tester, 'Card');
      await press(tester, enter);
      expect(rig.events().single['event'], 'click');
      await chord(tester, x);
      expect(find.textContaining('Holding Card. On the bin.'), findsOneWidget);
      await press(tester, space);
      expect(landed(rig), [3, kw('on'), null]);
      expect(focused('Card'), isTrue);
    });

    testWidgets('a button that is disabled leaves the stop to its node', (
      tester,
    ) async {
      await begin(tester, [
        ...board(),
        [
          'create',
          8,
          'ui-protocol:button',
          ['label', 'Card', 'on-click', kw('open'), 'drag', kw('card')],
        ],
        ['insert', 1, 8, 3],
      ]);
      final card = find.widgetWithText(ElevatedButton, 'Card');
      final state = tester.state(card);
      await rig.ops([
        ['set', 8, 'on-click', null],
      ]);
      await tester.pump();
      // The same widget: what is in a node keeps its state.
      expect(tester.state(card), same(state));
      await focusOn(tester, 'Card');
      await press(tester, enter);
      expect(find.textContaining('Holding Card.'), findsOneWidget);
    });

    testWidgets('in a text field Ctrl+X is the field’s', (tester) async {
      await begin(
        tester,
        [
          ['create', 1, 'ui-protocol:window', []],
          [
            'create',
            2,
            'ui-protocol:text-input',
            [
              'name',
              'n',
              'value',
              'some text',
              'on-change',
              kw('c'),
              'drag',
              kw('d'),
            ],
          ],
          [
            'create',
            3,
            'ui-protocol:text',
            ['string', 'the bin', 'on-drop', kw('dropped')],
          ],
          ['insert', 1, 2, 0],
          ['insert', 1, 3, 1],
          ['insert', 0, 1, 0],
        ],
        names: [
          [1, 'w'],
          [2, 'field'],
          [3, 'bin'],
        ],
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await chord(tester, x);
      expect(find.textContaining('Holding'), findsNothing);
      // The node has a stop of its own, before the field.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await press(tester, tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await chord(tester, x);
      expect(find.textContaining('Holding an item'), findsOneWidget);
    });

    testWidgets('with no target nothing is held, and the view says so', (
      tester,
    ) async {
      await begin(tester, [
        ['create', 1, 'ui-protocol:window', []],
        [
          'create',
          2,
          'ui-protocol:text',
          ['string', 'alone', 'drag', kw('x')],
        ],
        ['insert', 1, 2, 0],
        ['insert', 0, 1, 0],
      ]);
      await focusOn(tester, 'alone');
      await chord(tester, x);
      expect(find.text('Nothing here takes alone.'), findsOneWidget);
      expect(focused('alone'), isTrue);
    });
  });

  group('the places', () {
    testWidgets(
      'of a target: itself, before and on each child, after the last',
      (tester) async {
        await begin(tester, board());
        await focusOn(tester, 'row b');
        await chord(tester, x);
        await press(tester, LogicalKeyboardKey.home);
        final said = <String>[];
        for (var i = 0; i < 9; i++) {
          said.add(words(tester));
          await press(tester, down);
        }
        // Not on the row that is held, and no way past the last.
        expect(said, [
          'On Tasks.',
          'Before row a, in Tasks.',
          'On row a, in Tasks.',
          'Before row b, in Tasks.',
          'Before row c, in Tasks.',
          'On row c, in Tasks.',
          'After row c, in Tasks.',
          'After row c, in Tasks.',
          'After row c, in Tasks.',
        ]);
        await press(tester, enter);
        expect(landed(rig), [2, kw('after'), 'c']);
      },
    );

    testWidgets('left and right are up and down', (tester) async {
      await begin(tester, board());
      await focusOn(tester, 'row a');
      await chord(tester, x);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(words(tester), 'On row b, in Tasks.');
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(words(tester), 'Before row b, in Tasks.');
      await press(tester, up);
      expect(words(tester), 'Before row a, in Tasks.');
      await press(tester, LogicalKeyboardKey.end);
      expect(words(tester), 'After row c, in Tasks.');
    });

    testWidgets('Tab goes round the targets', (tester) async {
      await begin(tester, board());
      await focusOn(tester, 'row a');
      await chord(tester, x);
      await press(tester, tab);
      expect(words(tester), 'On the bin.');
      await press(tester, tab);
      expect(words(tester), 'On Tasks.');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await press(tester, tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(words(tester), 'On the bin.');
      await chord(tester, LogicalKeyboardKey.keyV);
      expect(landed(rig), [6, kw('on'), null]);
    });

    testWidgets('a disabled target is left out', (tester) async {
      await begin(tester, board(bin: ['enabled', null]));
      await focusOn(tester, 'row a');
      await chord(tester, x);
      await press(tester, tab);
      expect(words(tester), 'On Tasks.');
    });

    testWidgets('a target that is not shown is left out', (tester) async {
      await begin(tester, board(bin: ['visible', null]));
      await focusOn(tester, 'row a');
      await chord(tester, x);
      await press(tester, tab);
      expect(words(tester), 'On Tasks.');
    });

    testWidgets('only what a dialog holds, while one is open', (tester) async {
      await begin(tester, [
        ...board(),
        [
          'create',
          20,
          'ui-protocol:dialog',
          ['title', 'Sort'],
        ],
        [
          'create',
          21,
          'ui-protocol:text',
          ['string', 'inner', 'drag', kw('i')],
        ],
        [
          'create',
          22,
          'ui-protocol:text',
          ['string', 'tray', 'on-drop', kw('t')],
        ],
        ['insert', 20, 21, 0],
        ['insert', 20, 22, 1],
        ['insert', 1, 20, 3],
      ]);
      await focusOn(tester, 'inner');
      await chord(tester, x);
      expect(find.textContaining('On tray.'), findsOneWidget);
      // The only target: Tab stays, and nothing is said again.
      await press(tester, tab);
      expect(words(tester), startsWith('Holding inner. On tray.'));
      // The dialog has Escape too: it is the drag's now.
      await press(tester, escape);
      expect(find.text('Let go of inner.'), findsOneWidget);
      expect(find.text('Sort'), findsOneWidget);
    });

    testWidgets('a mark is where the place is', (tester) async {
      await begin(tester, board());
      await focusOn(tester, 'row a');
      await chord(tester, x);
      final mark = find.byKey(const ValueKey('drop-mark'));
      final b = tester.getRect(find.text('row b'));
      expect(tester.getRect(mark).top, b.top);
      expect(tester.getRect(mark).height, 2);
      await press(tester, down);
      expect(tester.getRect(mark).height, b.height);
      await press(tester, escape);
      expect(mark, findsNothing);
    });
  });

  group('while a node is held', () {
    testWidgets('Escape lets go: no event, and the focus is where it was', (
      tester,
    ) async {
      await begin(tester, board());
      await focusOn(tester, 'row b');
      await chord(tester, x);
      await press(tester, down);
      await press(tester, escape);
      expect(find.text('Let go of row b.'), findsOneWidget);
      expect(focused('row b'), isTrue);
      expect(rig.events(), isEmpty);
      // The words go after a while.
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('Let go of row b.'), findsNothing);
    });

    testWidgets('other keys do nothing', (tester) async {
      await begin(tester, board());
      await focusOn(tester, 'row a');
      await chord(tester, x);
      await press(tester, LogicalKeyboardKey.keyQ);
      await chord(tester, x);
      await press(tester, LogicalKeyboardKey.pageDown);
      expect(words(tester), startsWith('Holding row a.'));
      expect(rig.events(), isEmpty);
    });

    testWidgets('Enter held down does not go on to what gets the focus', (
      tester,
    ) async {
      await begin(tester, board());
      await focusOn(tester, 'row a');
      await tester.sendKeyDownEvent(enter);
      await tester.pump();
      await tester.sendKeyRepeatEvent(enter);
      await tester.pump();
      await tester.sendKeyUpEvent(enter);
      expect(rig.events(), isEmpty);
      await tester.sendKeyDownEvent(enter);
      await tester.pump();
      await tester.sendKeyRepeatEvent(enter);
      await tester.pump();
      await tester.sendKeyUpEvent(enter);
      expect(rig.events(), hasLength(1));
      expect(find.textContaining('Holding'), findsNothing);
    });

    testWidgets('a press of the pointer lets go', (tester) async {
      await begin(tester, board());
      await focusOn(tester, 'row a');
      await chord(tester, x);
      await tester.tap(find.text('OK'));
      await tester.pump();
      expect(find.text('Let go of row a.'), findsOneWidget);
      expect(rig.events().single['event'], 'click');
    });

    testWidgets('the focus taken away lets go', (tester) async {
      await begin(tester, board());
      await focusOn(tester, 'row a');
      await chord(tester, x);
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      await tester.pump();
      expect(find.text('Let go of row a.'), findsOneWidget);
    });

    testWidgets('the node goes: the view says so', (tester) async {
      await begin(tester, board());
      await focusOn(tester, 'row a');
      await chord(tester, x);
      await rig.ops([
        ['remove', 2, 3],
        ['destroy', 3],
      ]);
      await tester.pump();
      expect(find.text('row a is gone.'), findsOneWidget);
      await press(tester, enter);
      expect(rig.events(), isEmpty);
    });

    testWidgets('the place goes: the target itself, then the first target', (
      tester,
    ) async {
      await begin(tester, board());
      await focusOn(tester, 'row a');
      await chord(tester, x);
      await rig.ops([
        ['remove', 2, 4],
        ['destroy', 4],
      ]);
      await tester.pump();
      expect(words(tester), 'On Tasks.');
      await rig.ops([
        ['set', 2, 'on-drop', null],
      ]);
      await tester.pump();
      expect(words(tester), 'On the bin.');
      await rig.ops([
        ['set', 6, 'on-drop', null],
      ]);
      await tester.pump();
      expect(find.text('Nothing here takes row a.'), findsOneWidget);
    });

    testWidgets('a change elsewhere says nothing again', (tester) async {
      await begin(tester, board());
      await focusOn(tester, 'row a');
      await chord(tester, x);
      await press(tester, down);
      await rig.ops([
        ['set', 7, 'label', 'Fine'],
      ]);
      await tester.pump();
      expect(words(tester), 'On row b, in Tasks.');
    });
  });

  group('the answer', () {
    Future<void> put(WidgetTester tester) async {
      await focusOn(tester, 'row a');
      await chord(tester, x);
      await press(tester, enter);
    }

    testWidgets('the run took it', (tester) async {
      await begin(tester, board());
      await put(tester);
      expect(find.textContaining('was put down'), findsNothing);
      await rig.result(1, 'applied');
      await tester.pump();
      expect(
        find.text('row a was put down before row b, in Tasks.'),
        findsOneWidget,
      );
    });

    testWidgets('a rule refused it, and the view says why', (tester) async {
      await begin(tester, board());
      await put(tester);
      await rig.result(1, 'refused', text: 'Ada may not move this.');
      await tester.pump();
      expect(
        find.text('row a was not put down: Ada may not move this.'),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(focused('row a'), isTrue);
    });

    testWidgets('away: it waits for the link', (tester) async {
      await begin(tester, board());
      await rig.drop();
      await put(tester);
      expect(
        find.text(
          'row a will be put down before row b, in Tasks when the link returns.',
        ),
        findsOneWidget,
      );
      expect(rig.view.outbox, [1]);
    });

    testWidgets('away: a target that needs the link is left out', (
      tester,
    ) async {
      await begin(
        tester,
        board(),
        rules: [
          {'handle': 2, 'event': 'drop', 'offline': 'block'},
        ],
      );
      await rig.drop();
      await focusOn(tester, 'row a');
      await chord(tester, x);
      expect(words(tester), startsWith('Holding row a. On the bin.'));
    });

    testWidgets('the run moves the node: the focus goes with it', (
      tester,
    ) async {
      await begin(tester, board());
      await put(tester);
      await rig.result(1, 'applied');
      await rig.ops([
        ['insert', 2, 3, 2],
      ], seen: 1);
      await tester.pump();
      await tester.pump();
      expect(focused('row a'), isTrue);
      // The way back goes from where it is now.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await press(tester, tab);
      expect(focused('row b'), isTrue);
      await press(tester, tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(focused('OK'), isTrue);
    });

    testWidgets('a browser drops the focus of what the run moved: it is back', (
      tester,
    ) async {
      await begin(tester, board());
      await put(tester);
      await rig.result(1, 'applied');
      await rig.ops([
        ['insert', 2, 3, 2],
      ], seen: 1);
      await tester.pump();
      // As the web engine does when the element with the focus is moved.
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      await tester.pump();
      expect(focused('row a'), isTrue);

      // Once, and not against the person.
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      await tester.pump();
      expect(focused('row a'), isFalse);
    });

    testWidgets('a press of the pointer after a drop keeps the focus off', (
      tester,
    ) async {
      await begin(tester, board());
      await put(tester);
      await rig.result(1, 'applied');
      await tester.pump();
      await tester.tapAt(const Offset(400, 400));
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      await tester.pump();
      expect(focused('row a'), isFalse);
    });

    testWidgets('the run builds it anew: the focus goes to the target', (
      tester,
    ) async {
      await begin(tester, board());
      await put(tester);
      await rig.result(1, 'applied');
      await rig.ops(
        [
          ['remove', 2, 3],
          ['destroy', 3],
          [
            'create',
            30,
            'ui-protocol:text',
            ['string', 'row a', 'drag', kw('a')],
          ],
          ['insert', 2, 30, 1],
        ],
        seen: 1,
        keys: [
          [30, 'a'],
        ],
      );
      await tester.pump();
      await tester.pump();
      // Its first stop: the target has none of its own.
      expect(focused('row b'), isTrue);
    });
  });

  group('lists and trees', () {
    List<Object?> listbox(int count) => [
      ['create', 1, 'ui-protocol:window', []],
      [
        'create',
        2,
        'ui-protocol:listbox',
        [
          'label',
          'Mail',
          'selection-mode',
          kw('single'),
          'selected',
          null,
          'on-select',
          kw('s'),
          'on-activate',
          kw('act'),
          'on-drop',
          kw('d'),
        ],
      ],
      for (var i = 0; i < count; i++) ...[
        [
          'create',
          100 + i,
          'ui-protocol:option',
          ['label', 'mail $i', 'drag', i],
        ],
        ['insert', 2, 100 + i, i],
      ],
      ['insert', 1, 2, 0],
      ['insert', 0, 1, 0],
    ];
    List<Object?> names(int count) => [
      [1, 'w'],
      [2, 'l'],
      for (var i = 0; i < count; i++) [100 + i, i],
    ];

    testWidgets('a row is one stop, and its keys still select', (tester) async {
      await begin(tester, listbox(3), names: names(3));
      await focusOn(tester, 'mail 0');
      final first = FocusManager.instance.primaryFocus;
      await press(tester, tab);
      expect(focused('mail 1'), isTrue);
      expect(FocusManager.instance.primaryFocus, isNot(first));
      await press(tester, space);
      expect(rig.events().single, containsPair('event', 'select'));
      expect(find.textContaining('Holding'), findsNothing);
      await chord(tester, x);
      expect(find.textContaining('Holding mail 1.'), findsOneWidget);
      // Space puts down now, and selects nothing.
      await press(tester, space);
      expect(landed(rig), [2, kw('before'), 2]);
      expect(focused('mail 1'), isTrue);
    });

    testWidgets('a row that is not built yet is a place', (tester) async {
      await begin(tester, listbox(200), names: names(200));
      await focusOn(tester, 'mail 0');
      await chord(tester, x);
      expect(find.text('mail 199'), findsNothing);
      await press(tester, LogicalKeyboardKey.end);
      for (var i = 0; i < 60; i++) {
        await tester.pump();
      }
      expect(find.text('mail 199').hitTestable(), findsOneWidget);
      expect(words(tester), 'After mail 199, in Mail.');
      await press(tester, LogicalKeyboardKey.home);
      await press(tester, down);
      for (var i = 0; i < 60; i++) {
        await tester.pump();
      }
      expect(find.text('mail 0').hitTestable(), findsOneWidget);
      await press(tester, enter);
      expect(landed(rig), [2, kw('before'), 0]);
    });

    testWidgets(
      'an item of a tree goes to another; a closed one has no places',
      (tester) async {
        List<Object?> item(int h, String label, {bool open = false}) => [
          'create',
          h,
          'ui-protocol:tree-item',
          [
            'label',
            label,
            'expanded',
            open ? true : null,
            'drag',
            h,
            'on-drop',
            kw('d'),
          ],
        ];
        await begin(
          tester,
          [
            ['create', 1, 'ui-protocol:window', []],
            [
              'create',
              2,
              'ui-protocol:tree',
              [
                'selection-mode',
                kw('single'),
                'selected',
                null,
                'on-select',
                kw('s'),
              ],
            ],
            item(3, 'Open', open: true),
            item(4, 'inside'),
            item(5, 'Closed'),
            item(6, 'unseen'),
            ['insert', 3, 4, 0],
            ['insert', 5, 6, 0],
            ['insert', 2, 3, 0],
            ['insert', 2, 5, 1],
            ['insert', 1, 2, 0],
            ['insert', 0, 1, 0],
          ],
          names: [
            [1, 'w'],
            [2, 't'],
            [3, 'open'],
            [4, 'inside'],
            [5, 'closed'],
            [6, 'unseen'],
          ],
        );
        await focusOn(tester, 'inside');
        await chord(tester, x);
        expect(
          find.textContaining('Holding inside. After inside, in Open.'),
          findsOneWidget,
        );
        await press(tester, tab);
        expect(words(tester), 'On Closed.');
        await press(tester, down);
        expect(words(tester), 'On Closed.');
        await press(tester, enter);
        expect(landed(rig), [5, kw('on'), null]);
      },
    );
  });

  group('names', () {
    testWidgets('a card is called by what is in it', (tester) async {
      await begin(tester, [
        ['create', 1, 'ui-protocol:window', []],
        [
          'create',
          2,
          'ui-protocol:stack',
          ['drag', kw('card')],
        ],
        [
          'create',
          3,
          'ui-protocol:text',
          ['string', 'Fix the door'],
        ],
        [
          'create',
          4,
          'ui-protocol:stack',
          ['on-drop', kw('d')],
        ],
        ['insert', 2, 3, 0],
        ['insert', 1, 2, 0],
        ['insert', 1, 4, 1],
        ['insert', 0, 1, 0],
      ]);
      await focusOn(tester, 'Fix the door');
      await chord(tester, x);
      expect(
        find.textContaining('Holding Fix the door. On the group.'),
        findsOneWidget,
      );
    });

    testWidgets('a secret is an item, on the screen and in the tree', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await begin(
        tester,
        board(
          b: [
            'a11y',
            [kw('secret'), true],
          ],
        ),
      );
      await focusOn(tester, 'row a');
      await chord(tester, x);
      expect(
        words(tester),
        startsWith('Holding row a. Before an item, in Tasks.'),
      );
      await press(tester, escape);
      await focusOn(tester, 'row b');
      await chord(tester, x);
      expect(words(tester), startsWith('Holding an item.'));
      await press(tester, enter);
      await rig.result(1, 'applied');
      await tester.pump();
      expect(words(tester), startsWith('An item was put down'));
      semantics.dispose();
    });
  });

  group('the accessibility tree', () {
    testWidgets('says that a node can be moved, and with which keys', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await begin(tester, board());
      final node = tester.getSemantics(find.text('row a'));
      expect(node.label, 'row a');
      expect(node.hint, contains('Ctrl+X picks it up'));
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(
        tester.getSemantics(find.text('row c')).hint,
        isNot(contains('picks it up')),
      );
      semantics.dispose();
    });

    testWidgets('has each state as a live region, and works with no key', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await begin(tester, board());
      SemanticsNode bar() =>
          tester.getSemantics(find.byKey(const ValueKey('drag-words')));
      void act(SemanticsNode node, SemanticsAction action) =>
          tester.binding.performSemanticsAction(
            SemanticsActionEvent(
              type: action,
              nodeId: node.id,
              viewId: tester.view.viewId,
            ),
          );
      act(tester.getSemantics(find.text('row a')), SemanticsAction.tap);
      await tester.pump();
      await tester.pump();
      expect(bar().label, contains('Holding row a. Before row b, in Tasks.'));
      expect(bar(), isSemantics(isLiveRegion: true, isFocused: true));
      act(bar(), SemanticsAction.increase);
      await tester.pump();
      await tester.pump();
      expect(bar().label, 'On row b, in Tasks.');
      act(bar(), SemanticsAction.decrease);
      await tester.pump();
      await tester.pump();
      expect(bar().label, 'Before row b, in Tasks.');
      act(bar(), SemanticsAction.dismiss);
      await tester.pump();
      await tester.pump();
      expect(bar().label, 'Let go of row a.');
      expect(bar(), isSemantics(isLiveRegion: true));
      act(tester.getSemantics(find.text('row a')), SemanticsAction.tap);
      await tester.pump();
      await tester.pump();
      act(bar(), SemanticsAction.tap);
      await tester.pump();
      expect(landed(rig), [2, kw('before'), 'b']);
      semantics.dispose();
    });
  });
}
