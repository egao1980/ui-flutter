// What nodes show: the degraded classes, the props every node reads, and the
// props of inputs that no gesture test looks at.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/ui_flutter.dart';

import 'rig.dart';

/// A window with [nodes] (class and props) in it, handles from 2, keys `kN`.
Future<Rig> show(
  WidgetTester tester,
  List<(String, List<Object?>)> nodes,
) async {
  final rig = Rig(tester);
  await rig.start(
    [
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 'Win'],
      ],
      for (final (i, (name, props)) in nodes.indexed) ...[
        ['create', i + 2, 'ui-protocol:$name', props],
        ['insert', 1, i + 2, i],
      ],
      ['insert', 0, 1, 0],
    ],
    keys: [
      [1, 'w'],
      for (final (i, _) in nodes.indexed) [i + 2, 'k${i + 2}'],
    ],
  );
  expect(tester.takeException(), isNull);
  return rig;
}

void main() {
  testWidgets('a degraded class is shown by its rule', (tester) async {
    for (final MapEntry(key: name, value: rule)
        in Catalog.standard.degraded.entries) {
      final rig = Rig(tester);
      await rig.start([
        ['create', 1, 'ui-protocol:window', []],
        ['create', 2, name, []],
        [
          'create',
          3,
          'ui-protocol:text',
          ['string', 'inside'],
        ],
        if (rule != 'placeholder') ['insert', 2, 3, 0],
        ['insert', 1, 2, 0],
        ['insert', 0, 1, 0],
      ]);
      expect(tester.takeException(), isNull, reason: name);
      expect(
        find.text('inside'),
        rule == 'stack' ? findsOneWidget : findsNothing,
        reason: name,
      );
      expect(
        find.byType(UnknownNode),
        rule == 'placeholder' ? findsOneWidget : findsNothing,
        reason: name,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a placeholder says what it stands for', (tester) async {
    await show(tester, [
      ('image', ['source', 'logo.png', 'alt', 'Logo']),
      ('icon', ['name', 'save', 'label', 'Saved']),
      ('drawing-view', []),
    ]);
    expect(find.text('Logo'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('ui-protocol:drawing-view'), findsOneWidget);
  });

  testWidgets('a root that is shown as nothing is no window', (tester) async {
    final rig = Rig(tester);
    await rig.start([
      ['create', 1, 'ui-protocol:tray', []],
      [
        'create',
        2,
        'ui-protocol:window',
        ['title', 'Main'],
      ],
      ['insert', 0, 1, 0],
      ['insert', 0, 2, 1],
    ]);
    expect(find.text('Main'), findsOneWidget);
    expect(find.byType(DropdownButton<int>), findsNothing);
  });

  testWidgets('a11y names, describes and hides a node', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, [
      (
        'button',
        [
          ...['label', 'x', 'on-click', kw('go')],
          ...[
            'a11y',
            [kw('label'), 'Remove a', kw('description'), 'For good'],
          ],
        ],
      ),
      (
        'text',
        [
          ...['string', 'decoration'],
          ...[
            'a11y',
            [kw('hidden'), true],
          ],
        ],
      ),
    ]);
    expect(find.bySemanticsLabel(RegExp('Remove a')), findsOneWidget);
    expect(find.bySemanticsLabel('decoration'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a secret is not shown as it is typed', (tester) async {
    await show(tester, [
      (
        'text-input',
        [
          ...['value', 'x', 'on-change', kw('c')],
          ...[
            'a11y',
            [kw('secret'), true],
          ],
        ],
      ),
    ]);
    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isTrue,
    );
  });

  // A textarea has several lines, which Flutter does not obscure.
  const secret = [
    'a11y',
    [
      {r'$kw': 'secret'},
      true,
    ],
  ];
  String drawn(WidgetTester tester) => tester
      .state<EditableTextState>(find.byType(EditableText))
      .renderEditable
      .text!
      .toPlainText();

  testWidgets('a secret textarea shows marks as it is typed', (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = await show(tester, [
      ('textarea', ['label', 'Key', 'on-change', kw('c'), ...secret]),
    ]);
    rig.sent();
    await tester.enterText(find.byType(TextField), 'zan zi\nbar');
    await tester.pump();
    expect(drawn(tester), '••••••\n•••');
    expect(rig.events().single['payload'], ['zan zi\nbar']);
    final node = tester.getSemantics(find.byType(EditableText));
    expect(node.toStringDeep(), isNot(contains('zan')));
    expect(find.text('Key'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a secret textarea is not copied or cut', (tester) async {
    final copied = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') copied.add(call.arguments);
        return null;
      },
    );
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    for (final marked in [false, true]) {
      copied.clear();
      await show(tester, [
        ('textarea', ['on-change', kw('c'), if (marked) ...secret]),
      ]);
      await tester.enterText(find.byType(TextField), 'zanzibar');
      await press(LogicalKeyboardKey.keyA);
      await press(LogicalKeyboardKey.keyC);
      expect(copied, marked ? isEmpty : hasLength(1), reason: 'copy, $marked');
      await press(LogicalKeyboardKey.keyX);
      expect(copied, marked ? isEmpty : hasLength(2), reason: 'cut, $marked');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a field that becomes secret hides what is typed in it', (
    tester,
  ) async {
    for (final name in ['textarea', 'text-input']) {
      final rig = await show(tester, [
        (name, ['on-change', kw('c')]),
      ]);
      await tester.enterText(find.byType(TextField), 'zanzibar');
      await tester.pump();
      expect(drawn(tester), 'zanzibar', reason: name);
      await rig.ops([
        ['set', 2, ...secret],
      ]);
      await tester.pump();
      expect(drawn(tester), '••••••••', reason: name);
      await tester.pumpWidget(const SizedBox());
    }
  });

  // As ui-protocol 0.14.0 sends it: each node below the mark carries it too.
  testWidgets('fields two levels below a secret container', (tester) async {
    for (final name in [
      'textarea',
      'text-input',
      'number-input',
      'date-input',
    ]) {
      final rig = Rig(tester);
      await rig.start([
        ['create', 1, 'ui-protocol:window', []],
        ['create', 2, 'ui-protocol:stack', secret],
        ['create', 3, 'ui-protocol:stack', secret],
        [
          'create',
          4,
          'ui-protocol:$name',
          ['on-change', kw('c'), ...secret],
        ],
        ['insert', 3, 4, 0],
        ['insert', 2, 3, 0],
        ['insert', 1, 2, 0],
        ['insert', 0, 1, 0],
      ]);
      await tester.enterText(find.byType(TextField), '1999');
      await tester.pump();
      expect(drawn(tester), '••••', reason: name);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('tooltip and busy, on any node', (tester) async {
    await show(tester, [
      ('text', ['string', 'plain', 'tooltip', 'More about it']),
      ('button', ['label', 'Save', 'busy', true]),
    ]);
    expect(find.byTooltip('More about it'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('an input says required, read-only, its help and its error', (
    tester,
  ) async {
    await show(tester, [
      (
        'text-input',
        [
          ...['label', 'Owner', 'value', 'Ada', 'on-change', kw('c')],
          ...['read-only', true, 'description', 'Set by the account'],
        ],
      ),
      ('select-input', ['label', 'Size', 'required', true, 'error', 'Choose']),
      ('checkbox', ['label', 'Terms', 'error', 'Needed']),
      ('number-input', ['label', 'Age', 'min', 18, 'max', 99]),
    ]);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).readOnly,
      true,
    );
    for (final text in [
      'Set by the account',
      'Size *',
      'Choose',
      'Needed',
      '18 to 99',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('displays and containers of 0.8.0 build', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, [
      ('heading', ['text', 'Top', 'level', 1]),
      ('separator', ['orientation', kw('horizontal')]),
      ('separator', ['orientation', kw('vertical')]),
      ('progress', ['value', 3, 'max', 12, 'label', 'Volume']),
      ('progress', ['label', 'Unknown']),
    ]);
    final top = tester.getSemantics(find.text('Top')).getSemanticsData();
    expect(top.headingLevel, 1);
    expect(top.flagsCollection.isHeader, isTrue);
    final bars = tester
        .widgetList<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        )
        .toList();
    expect([for (final b in bars) b.value], [0.25, null]);
    semantics.dispose();
  });

  testWidgets('a list has its marks, a scroll and a toolbar their children', (
    tester,
  ) async {
    final rig = Rig(tester);
    await rig.start([
      ['create', 1, 'ui-protocol:window', []],
      for (final (i, name) in [
        'item-list',
        'item-list',
        'scroll',
        'toolbar',
      ].indexed) ...[
        [
          'create',
          10 + i,
          'ui-protocol:$name',
          ['ordered', i == 1 ? true : null, 'label', 'L$i'],
        ],
        [
          'create',
          20 + i,
          'ui-protocol:text',
          ['string', 'child $i'],
        ],
        ['insert', 10 + i, 20 + i, 0],
        ['insert', 1, 10 + i, i],
      ],
      ['insert', 0, 1, 0],
    ]);
    expect(tester.takeException(), isNull);
    for (var i = 0; i < 4; i++) {
      expect(find.text('child $i'), findsOneWidget);
    }
    expect(find.text('•'), findsOneWidget);
    expect(find.text('1.'), findsOneWidget);
  });

  testWidgets('the pane of the active tab is the one with its key', (
    tester,
  ) async {
    // A run sends the active pane only.
    final rig = Rig(tester);
    await rig.start(
      [
        ['create', 1, 'ui-protocol:window', []],
        [
          'create',
          2,
          'ui-protocol:tabs',
          [
            'tabs',
            [cons('a', 'First'), cons('b', 'Second')],
            'active',
            'b',
          ],
        ],
        [
          'create',
          3,
          'ui-protocol:text',
          ['string', 'pane two'],
        ],
        ['insert', 2, 3, 0],
        ['insert', 1, 2, 0],
        ['insert', 0, 1, 0],
      ],
      keys: [
        [3, 'b'],
      ],
    );
    expect(find.text('pane two'), findsOneWidget);
  });

  testWidgets('a table with no rows says so, the last page has no next', (
    tester,
  ) async {
    await show(tester, [
      (
        'table',
        [
          ...[
            'columns',
            [
              [kw('header'), 'Name', kw('name'), 'name'],
            ],
          ],
          ...['rows', <Object?>[], 'empty', 'No rows'],
          ...['page', 2, 'page-count', 2, 'on-page', kw('p')],
        ],
      ),
    ]);
    expect(find.text('No rows'), findsOneWidget);
    IconButton button(String tooltip) => tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(IconButton),
      ),
    );
    expect(button('Next page').onPressed, isNull);
    expect(button('Previous page').onPressed, isNotNull);
  });

  testWidgets('a popover closes at a tap outside, unless it says none', (
    tester,
  ) async {
    for (final (dismiss, events) in [(null, 1), ('request', 0), ('none', 0)]) {
      final rig = await show(tester, [
        (
          'popover',
          [
            'on-close',
            kw('c'),
            if (dismiss != null) ...['dismiss', kw(dismiss)],
          ],
        ),
      ]);
      rig.sent();
      await tester.tapAt(const Offset(700, 550));
      await tester.pump();
      expect(rig.events().length, events, reason: '$dismiss');
      expect(
        find.byTooltip('Close'),
        dismiss == 'none' ? findsNothing : findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a combobox shows what was chosen', (tester) async {
    final rig = Rig(tester);
    await rig.start(
      [
        ['create', 1, 'ui-protocol:window', []],
        [
          'create',
          2,
          'ui-protocol:combobox',
          ['text', '', 'on-change', kw('c'), 'on-search', kw('s')],
        ],
        [
          'create',
          3,
          'ui-protocol:option',
          ['label', 'Apricot'],
        ],
        ['insert', 2, 3, 0],
        ['insert', 1, 2, 0],
        ['insert', 0, 1, 0],
      ],
      keys: [
        [3, 'apricot'],
      ],
    );
    rig.sent();
    await tester.enterText(find.byType(TextField), 'ap');
    await tester.pump();
    expect(rig.events().single, containsPair('event', 'search'));
    await tester.tap(find.text('Apricot'));
    await tester.pump();
    expect(rig.events().single, containsPair('payload', ['apricot']));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Apricot',
    );
  });
}
