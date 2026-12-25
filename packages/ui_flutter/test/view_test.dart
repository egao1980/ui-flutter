// Widget tests of UiView on the trees of ui-wire's conformance suite.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/ui_flutter.dart';
import 'package:ui_wire/ui_wire.dart';

import 'rig.dart';

void main() {
  testWidgets('the suite tree is shown, and a tap is an event', (tester) async {
    final rig = Rig(tester);
    await rig.start(suiteTree(), keys: suiteKeys);
    expect(find.text('Conformance'), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Save'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Name'), findsOneWidget);
    rig.sent();
    await tester.tap(find.text('Save'));
    expect(rig.events(), [
      {'id': 1, 'commit': 1, 'handle': 3, 'event': 'click'},
    ]);
  });

  testWidgets(
    'typed text is a change event, and the run\'s set waits for its result',
    (tester) async {
      final rig = Rig(tester);
      await rig.start(suiteTree(), keys: suiteKeys);
      rig.sent();
      await tester.enterText(find.byType(TextField), 'Ada');
      expect(rig.events().single, {
        'id': 1,
        'commit': 1,
        'handle': 2,
        'event': 'change',
        'payload': ['Ada'],
      });
      // A set the run made before it saw the event is not shown.
      await rig.ops([
        ['set', 2, 'value', 'X'],
      ]);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Ada',
      );
      // Refused: the run's value is shown.
      await rig.result(1, 'refused', text: 'No.');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'X',
      );
      expect(find.text('No.'), findsOneWidget);
    },
  );

  testWidgets('a set rebuilds the widget of its node and no other', (
    tester,
  ) async {
    final built = <int, int>{};
    NodeBuilder counting(NodeBuilder inner) => (c) {
      built[c.node.handle] = (built[c.node.handle] ?? 0) + 1;
      return inner(c);
    };
    final rig = Rig(
      tester,
      builders: {
        for (final e in standardBuilders.entries) e.key: counting(e.value),
      },
    );
    await rig.start(suiteTree(), keys: suiteKeys);
    final before = Map.of(built);
    await rig.ops([
      ['set', 4, 'string', '1'],
    ]);
    expect(find.text('1'), findsOneWidget);
    expect(built[4], before[4]! + 1);
    for (final handle in [1, 2, 3]) {
      expect(built[handle], before[handle], reason: 'node $handle');
    }
  });

  testWidgets(
    'an insert rebuilds the parent and keeps the state of the children that stay',
    (tester) async {
      final rig = Rig(tester);
      await rig.start(suiteTree(), keys: suiteKeys);
      await tester.enterText(find.byType(TextField), 'kept');
      final state = tester.state(find.byType(WireTextField));
      rig.store.notified.clear();
      await rig.ops(
        [
          [
            'create',
            5,
            'ui-protocol:text',
            ['string', 'first'],
          ],
          ['insert', 1, 5, 0],
          ['remove', 1, 4],
          ['destroy', 4],
        ],
        keys: [
          [5, 'first'],
        ],
      );
      expect(find.text('first'), findsOneWidget);
      expect(find.text('0'), findsNothing);
      expect(tester.state(find.byType(WireTextField)), same(state));
      expect(find.text('kept'), findsOneWidget);
      expect(rig.store.notified.keys, isNot(contains(2)));
      expect(rig.store.notified.keys, isNot(contains(3)));
      // The order on screen is the order of the tree.
      expect(
        tester.getTopLeft(find.text('first')).dy,
        lessThan(tester.getTopLeft(find.byType(TextField)).dy),
      );
    },
  );

  testWidgets(
    'a class the catalog lacks is a stack with children and a placeholder without',
    (tester) async {
      final rig = Rig(tester);
      await rig.start([
        [
          'create',
          1,
          'ui-protocol:window',
          ['title', 'T'],
        ],
        [
          'create',
          2,
          'ui-protocol:gizmo',
          ['speed', 3],
        ],
        [
          'create',
          3,
          'ui-layout:constrained',
          ['constraints', []],
        ],
        [
          'create',
          4,
          'ui-protocol:text',
          ['string', 'inside'],
        ],
        [
          'create',
          5,
          'ui-protocol:button',
          ['label', 'in', 'on-click', kw('x')],
        ],
        ['insert', 3, 4, 0],
        ['insert', 3, 5, 1],
        ['insert', 1, 2, 0],
        ['insert', 1, 3, 1],
        ['insert', 0, 1, 0],
      ]);
      expect(tester.takeException(), isNull);
      expect(find.byType(UnknownNode), findsOneWidget);
      expect(find.text('ui-protocol:gizmo'), findsOneWidget);
      expect(find.text('inside'), findsOneWidget);
      rig.sent();
      await tester.tap(find.text('in'));
      expect(rig.events().single['handle'], 5);
    },
  );

  testWidgets('a prop of a shape a widget does not expect throws nothing', (
    tester,
  ) async {
    final rig = Rig(tester);
    await rig.start([
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 7],
      ],
      [
        'create',
        2,
        'ui-protocol:table',
        ['rows', 'oops', 'columns', 5],
      ],
      [
        'create',
        3,
        'ui-protocol:select-input',
        [
          'options',
          {r'$kw': 'none'},
          'value',
          [],
        ],
      ],
      [
        'create',
        4,
        'ui-protocol:tabs',
        ['tabs', 3, 'active', null],
      ],
      [
        'create',
        5,
        'ui-protocol:kv-list',
        ['pairs', 'x'],
      ],
      [
        'create',
        6,
        'ui-protocol:stack',
        ['direction', 9, 'gap', 'wide'],
      ],
      [
        'create',
        7,
        'ui-protocol:text',
        [
          'string',
          {
            r'$ratio': [1, 3],
          },
        ],
      ],
      [
        'create',
        8,
        'ui-protocol:collection',
        ['total', 'many'],
      ],
      for (var h = 2; h <= 8; h++) ['insert', 1, h, h - 2],
      ['insert', 0, 1, 0],
    ]);
    expect(tester.takeException(), isNull);
    expect(find.text('1/3'), findsOneWidget);
  });

  testWidgets(
    'a node that is not visible is not shown, one that is not enabled cannot be used',
    (tester) async {
      final rig = Rig(tester);
      await rig.start([
        [
          'create',
          1,
          'ui-protocol:window',
          ['title', 'T'],
        ],
        [
          'create',
          2,
          'ui-protocol:button',
          ['label', 'Hidden', 'on-click', kw('a'), 'visible', null],
        ],
        [
          'create',
          3,
          'ui-protocol:button',
          ['label', 'Off', 'on-click', kw('b'), 'enabled', null],
        ],
        [
          'create',
          4,
          'ui-protocol:button',
          ['label', 'Mute'],
        ],
        ['insert', 1, 2, 0],
        ['insert', 1, 3, 1],
        ['insert', 1, 4, 2],
        ['insert', 0, 1, 0],
      ]);
      expect(find.text('Hidden'), findsNothing);
      expect(
        tester
            .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Off'))
            .enabled,
        isFalse,
      );
      // No handler: the run would not hear it.
      expect(
        tester
            .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Mute'))
            .enabled,
        isFalse,
      );
      await rig.ops([
        ['set', 2, 'visible', true],
      ]);
      expect(find.text('Hidden'), findsOneWidget);
    },
  );

  testWidgets('a value of the run does not interrupt an IME composition', (
    tester,
  ) async {
    final rig = Rig(tester);
    await rig.start(suiteTree(), keys: suiteKeys);
    await tester.showKeyboard(find.byType(TextField));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'に',
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange(start: 0, end: 1),
      ),
    );
    await tester.pump();
    // The run took the event, then set another value.
    await rig.result(1, 'applied');
    await rig.ops([
      ['set', 2, 'value', 'X'],
    ], seen: 1);
    final state = tester.state<WireTextFieldState>(find.byType(WireTextField));
    expect(state.controller.text, 'に');
    expect(state.controller.value.composing, const TextRange(start: 0, end: 1));
    expect(state.pending, 'X');
    // The composition ends: the value is shown.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'に',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(state.controller.text, 'X');
    expect(state.pending, isNull);
  });

  testWidgets('the view reports its facts, and a size once it settles', (
    tester,
  ) async {
    final rig = Rig(tester);
    await rig.start(suiteTree(), keys: suiteKeys);
    final facts = <String, Object?>{
      for (final m in rig.sent())
        if (m['type'] == 'facts')
          for (final f in m['facts'] as List)
            ((f as List)[0] as Map)[r'$kw'] as String: f[1],
    };
    expect(facts['width'], 800);
    expect(facts['height'], 600);
    expect(facts['theme'], kw('light'));
    expect(facts['platform'], kw(platformName));
    expect(facts['text-scale'], 1);
    // Nothing is sent again while nothing changes.
    await tester.pump(const Duration(seconds: 1));
    expect(rig.sent().where((m) => m['type'] == 'facts'), isEmpty);
  });

  testWidgets('a resize is reported to a window that handles it', (
    tester,
  ) async {
    final rig = Rig(tester);
    await rig.start(
      [
        [
          'create',
          1,
          'ui-protocol:window',
          [
            'title',
            'T',
            'on-resize',
            [kw('resized')],
          ],
        ],
        ['insert', 0, 1, 0],
      ],
      keys: [
        [1, 'w'],
      ],
    );
    rig.sent();
    tester.view.physicalSize = const Size(1000, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final sent = rig.sent();
    expect(
      [
        for (final m in sent)
          if (m['type'] == 'facts') (m['facts'] as List).single,
      ],
      [
        [kw('width'), 1000],
        [kw('height'), 500],
      ],
    );
    final event = sent.where((m) => m['type'] == 'events').single;
    expect(
      (event['events'] as List).single,
      containsPair('payload', [1000, 500]),
    );
  });

  testWidgets(
    'away: the tree stays, a banner shows, a blocked control is off, the rest queues',
    (tester) async {
      final rig = Rig(tester);
      await rig.start(
        suiteTree(),
        keys: suiteKeys,
        rules: [
          {'handle': 3, 'event': 'click', 'offline': 'block'},
        ],
      );
      await rig.drop();
      expect(rig.view.link, WireLink.away);
      expect(find.textContaining('Offline'), findsOneWidget);
      expect(find.text('Conformance'), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Save'))
            .enabled,
        isFalse,
      );
      await tester.enterText(find.byType(TextField), 'later');
      expect(rig.view.outbox, [1]);
    },
  );

  testWidgets('detached: a closed page; refused: the reason and the versions', (
    tester,
  ) async {
    final rig = Rig(tester);
    await rig.start(suiteTree(), keys: suiteKeys);
    await rig.send({'type': 'link', 'link': 'detached'});
    expect(find.text('Closed'), findsOneWidget);
    expect(find.text('Conformance'), findsNothing);

    final other = Rig(tester);
    await tester.pumpWidget(MaterialApp(home: UiView(store: other.store)));
    await other.send({
      'type': 'refused',
      'reason': 'version',
      'versions': [2],
    });
    expect(find.text('Refused: version'), findsOneWidget);
    expect(find.textContaining('The run speaks: 2'), findsOneWidget);
  });

  testWidgets('two windows: one is shown, the other is in the switcher', (
    tester,
  ) async {
    final rig = Rig(tester);
    await rig.start([
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 'One'],
      ],
      [
        'create',
        2,
        'ui-protocol:window',
        ['title', 'Two'],
      ],
      [
        'create',
        3,
        'ui-protocol:text',
        ['string', 'in two'],
      ],
      ['insert', 2, 3, 0],
      ['insert', 0, 1, 0],
      ['insert', 0, 2, 1],
    ]);
    expect(find.text('in two'), findsNothing);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Two').last);
    await tester.pumpAndSettle();
    expect(find.text('in two'), findsOneWidget);
  });

  testWidgets('semantics: labels, states and the tap target guidelines', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final rig = Rig(tester);
    await rig.start([
      ...suiteTree(),
      [
        'create',
        5,
        'ui-protocol:checkbox',
        ['label', 'Agree', 'checked', true, 'on-change', kw('c')],
      ],
      [
        'create',
        6,
        'ui-protocol:button',
        [
          'label',
          'Icon',
          'on-click',
          kw('i'),
          'a11y',
          [kw('label'), 'Do the thing'],
        ],
      ],
      ['insert', 1, 5, 3],
      ['insert', 1, 6, 4],
    ], keys: suiteKeys);
    expect(
      tester.getSemantics(find.widgetWithText(ElevatedButton, 'Save')),
      isSemantics(
        label: 'Save',
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    expect(find.bySemanticsLabel('Name'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Agree')),
      isSemantics(isChecked: true, hasCheckedState: true, hasTapAction: true),
    );
    expect(find.bySemanticsLabel(RegExp('Do the thing')), findsWidgets);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
