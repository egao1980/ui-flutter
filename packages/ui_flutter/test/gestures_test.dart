// Every event of the catalog is fired by its gesture, with the payload
// ui-protocol takes. The table below is held against the catalog: an event
// with no row fails.
import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/ui_flutter.dart';
import 'package:ui_wire/ui_wire.dart';

import 'rig.dart';

/// A window (handle 1, key `w`) holds node 2 (key `n`) of the class; [more]
/// are further nodes. [act] is the user; the event comes from [handle].
class Case {
  Case(
    this.props,
    this.act, {
    this.payload,
    this.more = const [],
    this.handle = 2,
    this.parent = 1,
  });
  final List<Object?> props;
  final List<Object?> more;
  final Future<void> Function(WidgetTester tester) act;

  /// The payload as JSON, or a matcher; null for none.
  final Object? payload;
  final int handle;

  /// The parent of node 2.
  final int parent;
}

Future<void> Function(WidgetTester) tap(String text) => (tester) async {
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
};

Future<void> Function(WidgetTester) doubleTap(String text) => (tester) async {
  await tester.tap(find.text(text));
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
};

Future<void> Function(WidgetTester) type(String text) =>
    (tester) => tester.enterText(find.byType(TextField), text);

Future<void> enter(WidgetTester tester) async {
  await tester.showKeyboard(find.byType(TextField));
  await tester.testTextInput.receiveAction(TextInputAction.done);
}

Future<void> nothing(WidgetTester tester) => tester.pump();

/// Children of [parent] from handle 3 on: a class and its props each.
List<Object?> children(int parent, List<(String, List<Object?>)> nodes) => [
  for (final (i, (name, props)) in nodes.indexed) ...[
    ['create', 3 + i, 'ui-protocol:$name', props],
    ['insert', parent, 3 + i, i],
  ],
];

const pairs = [
  {
    r'$cons': ['a', 'First'],
  },
  {
    r'$cons': ['b', 'Second'],
  },
];

final table = [
  'columns',
  [
    [kw('header'), 'Name', kw('name'), 'name', kw('sortable'), true],
  ],
  'rows',
  [
    [4, 'Ada'],
  ],
  'page',
  1,
  'page-count',
  2,
];

final options = children(2, [
  ('option', ['label', 'One']),
  ('option', ['label', 'Two']),
]);

final cases = <String, Case>{
  'details.toggle': Case(['summary', 'More'], tap('More'), payload: [true]),
  'tabs.select': Case(
    ['tabs', pairs, 'active', 'a'],
    tap('Second'),
    payload: ['b'],
  ),
  'table.sort': Case(table, tap('Name'), payload: ['name']),
  'table.page': Case(table, (tester) async {
    await tester.tap(find.byTooltip('Next page'));
  }, payload: [2]),
  'table.activate': Case(table, tap('Ada'), payload: [4]),
  'form.submit': Case(
    [],
    tap('Go'),
    more: children(2, [
      ('text-input', ['name', 'who', 'value', 'Ada']),
      ('submit-button', ['label', 'Go']),
    ]),
    payload: [
      [kw('who'), 'Ada'],
    ],
  ),
  'text-input.change': Case([], type('x'), payload: ['x']),
  'text-input.submit': Case(['value', 'Ada'], enter, payload: ['Ada']),
  'textarea.change': Case([], type('x'), payload: ['x']),
  'number-input.change': Case([], type('5'), payload: ['5']),
  'date-input.change': Case([], type('2026-12-25'), payload: ['2026-12-25']),
  'checkbox.change': Case([], (tester) async {
    await tester.tap(find.byType(Checkbox));
  }, payload: [true]),
  'switch.change': Case([], (tester) async {
    await tester.tap(find.byType(Switch));
  }, payload: [true]),
  'radio-group.change': Case(
    ['options', pairs, 'value', 'a'],
    tap('Second'),
    payload: ['b'],
  ),
  'slider.change': Case(['value', 0, 'min', 0, 'max', 10, 'step', 1], (
    tester,
  ) async {
    await tester.tap(find.byType(Slider));
  }, payload: [5]),
  'split.change': Case(
    ['direction', kw('horizontal'), 'position', 30],
    (tester) async {
      await tester.drag(find.byTooltip('Resize'), const Offset(200, 0));
      await tester.pump();
    },
    more: children(2, [
      ('text', ['string', 'left']),
      ('text', ['string', 'right']),
    ]),
    payload: [allOf(isA<int>(), greaterThan(40), lessThan(70))],
  ),
  'select-input.change': Case(['options', pairs, 'value', 'a'], (tester) async {
    await tap('First')(tester);
    await tap('Second')(tester);
  }, payload: ['b']),
  'submit-button.click': Case(['label', 'Go'], tap('Go')),
  'button.click': Case(['label', 'Go'], tap('Go')),
  'link.click': Case(['label', 'Docs'], tap('Docs')),
  'menu-item.click': Case(
    ['label', 'Open'],
    (tester) async {
      await tap('File')(tester);
      await tap('Open')(tester);
    },
    more: [
      ['create', 3, 'ui-protocol:menu-bar', []],
      [
        'create',
        4,
        'ui-protocol:menu',
        ['label', 'File'],
      ],
      ['insert', 3, 4, 0],
      ['insert', 1, 3, 0],
    ],
    parent: 4,
  ),
  'menu.open': Case(
    ['label', 'Actions'],
    (tester) async {
      await tester.tap(find.text('Target'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('Mute'), findsOneWidget);
    },
    more: [
      ...children(2, [
        ('menu-item', ['label', 'Mute']),
      ]),
      [
        'create',
        9,
        'ui-protocol:button',
        ['label', 'Target', 'context-menu', 'n'],
      ],
      ['insert', 1, 9, 0],
    ],
    payload: [
      ['w', 'k9'],
    ],
  ),
  'dialog.close': Case(['title', 'T', 'modal', true], (tester) async {
    await tester.tap(find.byTooltip('Close dialog'));
  }),
  'alert.close': Case(['text', 'Done'], tap('OK')),
  'popover.close': Case([], (tester) async {
    await tester.tap(find.byTooltip('Close'));
  }),
  'file-chooser.choose': Case(
    ['mode', kw('open')],
    nothing,
    payload: [
      ['a.txt'],
    ],
  ),
  'file-chooser.cancel': Case(['mode', kw('open')], tap('Cancel')),
  'collection.range': Case(
    ['total', 9, 'offset', 0],
    nothing,
    more: options,
    payload: [2, 7],
  ),
  'listbox.select': Case(
    [
      'selection-mode',
      kw('multiple'),
      'selected',
      ['k3'],
    ],
    tap('Two'),
    more: options,
    payload: [
      ['k3', 'k4'],
    ],
  ),
  'listbox.activate': Case(
    [],
    doubleTap('Two'),
    more: options,
    payload: ['k4'],
  ),
  'listbox.range': Case(
    ['total', 9, 'offset', 0],
    nothing,
    more: options,
    payload: [2, 7],
  ),
  'combobox.search': Case([], type('on'), more: options, payload: ['on']),
  'combobox.change': Case([], tap('Two'), more: options, payload: ['k4']),
  'combobox.range': Case(
    ['total', 9, 'offset', 0],
    tap('More…'),
    more: options,
    payload: [2, 7],
  ),
  'tree.select': Case(
    ['selection-mode', kw('single')],
    tap('Leaf'),
    more: treeItems,
    payload: [
      [
        ['k3', 'k4'],
      ],
    ],
  ),
  'tree.activate': Case(
    [],
    doubleTap('Leaf'),
    more: treeItems,
    payload: [
      ['k3', 'k4'],
    ],
  ),
  'tree.range': Case(
    ['total', 40, 'offset', 0],
    tap('More…'),
    more: treeItems,
    payload: [1, 20],
  ),
  'tree-item.toggle': Case(
    ['label', 'Inbox', 'total', null],
    (tester) async {
      await tester.tap(find.byTooltip('Expand'));
    },
    more: underTree,
    parent: 3,
    payload: [true],
  ),
  'tree-item.range': Case(
    ['label', 'Inbox', 'total', null],
    (tester) async {
      await tester.tap(find.byTooltip('Expand'));
    },
    more: underTree,
    parent: 3,
    payload: [0, 20],
  ),
};

final treeItems = [
  [
    'create',
    3,
    'ui-protocol:tree-item',
    ['label', 'Branch', 'total', 1, 'expanded', true],
  ],
  [
    'create',
    4,
    'ui-protocol:tree-item',
    ['label', 'Leaf', 'total', 0],
  ],
  ['insert', 3, 4, 0],
  ['insert', 2, 3, 0],
];

const underTree = [
  ['create', 3, 'ui-protocol:tree', <Object?>[]],
  ['insert', 1, 3, 0],
];

Future<Rig> mount(
  WidgetTester tester,
  String name,
  String event,
  Case c,
) async {
  final rig = Rig(
    tester,
    services: event != 'choose'
        ? ViewServices.none
        : ViewServices(
            openUrl: (_) async => false,
            chooseFiles: (_) async => ['a.txt'],
            canChooseFiles: true,
          ),
  );
  await rig.start(
    [
      ['create', 1, 'ui-protocol:window', []],
      [
        'create',
        2,
        'ui-protocol:$name',
        [...c.props, 'on-$event', kw('it')],
      ],
      ...c.more,
      ['insert', c.parent, 2, 0],
      ['insert', 0, 1, 0],
    ],
    keys: const [
      [1, 'w'],
      [2, 'n'],
      [3, 'k3'],
      [4, 'k4'],
      [9, 'k9'],
    ],
  );
  return rig;
}

void main() {
  test('the table has every event of the catalog', () {
    expect(
      {...cases.keys, 'window.close', 'window.resize', 'window.focus'},
      {
        for (final entry in Catalog.standard.classes.values)
          for (final event in entry.events.keys)
            '${entry.nodeClass.split(':').last}.$event',
      },
    );
  });

  for (final MapEntry(key: name, value: c) in cases.entries) {
    testWidgets(name, (tester) async {
      final [node, event] = name.split('.');
      final rig = await mount(tester, node, event, c);
      // What the view asks for by itself as it is first shown is its gesture.
      if (c.act != nothing) rig.sent();
      await c.act(tester);
      expect(tester.takeException(), isNull);
      final fired = rig.events().single;
      expect(fired, containsPair('event', event));
      expect(fired, containsPair('handle', c.handle));
      expect(fired['payload'], c.payload);
      final prop = Catalog.standard.reportedProp('ui-protocol:$node', event);
      if (prop != null) {
        // The view shows what it reports.
        expect(
          encodeValue(rig.view.node(c.handle)!.props[prop]),
          (c.payload! as List).single,
        );
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('window.close, window.resize and window.focus', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rig = Rig(tester);
    await rig.start([
      [
        'create',
        1,
        'ui-protocol:window',
        ['on-close', kw('c'), 'on-resize', kw('r'), 'on-focus', kw('f')],
      ],
      ['insert', 0, 1, 0],
    ]);
    rig.sent();
    await tester.tap(find.byTooltip('Close'));
    expect(rig.events().single, containsPair('event', 'close'));
    tester.view.physicalSize = const Size(700, 500);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final resized = rig.events().single;
    expect(resized, containsPair('event', 'resize'));
    expect(resized, containsPair('payload', [700, 500]));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(rig.events().single, {
      ...{'id': 3, 'commit': 1, 'handle': 1, 'event': 'focus'},
      'payload': [null],
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(rig.events().single, containsPair('payload', [true]));
  });

  testWidgets('a list with no handler asks for nothing', (tester) async {
    for (final name in ['collection', 'listbox']) {
      final rig = await mount(tester, name, 'nothing', cases['$name.range']!);
      await tester.pump();
      expect(rig.events(), isEmpty, reason: name);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
