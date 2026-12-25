// The widgets of the catalog: each builds, each reads the props a recorded
// session gives, and each event of the catalog is fired by its gesture. The
// shapes of props and payloads are those of the golden sessions
// (../ui_wire/test/golden/), which golden_widget_test.dart plays.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/ui_flutter.dart';
import 'package:ui_wire/ui_wire.dart';

import 'rig.dart';

List<Object?> under(int parent, List<int> children) => [
  for (var i = 0; i < children.length; i++) ['insert', parent, children[i], i],
];

void main() {
  test(
    'every widget of the catalog has a builder, and the degraded forms too',
    () {
      final catalog = Catalog.standard;
      for (final entry in catalog.classes.values) {
        expect(
          standardBuilders,
          contains(entry.widget),
          reason: entry.nodeClass,
        );
      }
      expect(standardBuilders, contains(catalog.degradeWithChildren));
      expect(standardBuilders, contains(catalog.degradeLeaf));
      for (final entry in catalog.degraded.entries) {
        expect(standardBuilders, contains(entry.value), reason: entry.key);
        expect(catalog.classes, isNot(contains(entry.key)));
      }
      for (final entry in catalog.classes.values) {
        expect(entry.role, isNotNull, reason: entry.nodeClass);
      }
      expect(catalog.reportedProp('ui-protocol:text-input', 'change'), 'value');
      expect(catalog.reportedProp('ui-protocol:button', 'click'), isNull);
    },
  );

  test('a handler nothing fires is unsupported, with its reason', () {
    final catalog = Catalog.standard;
    expect(catalog.unsupported.keys, [
      'ui-protocol:tray',
      'ui-protocol:tree-item',
      'ui-protocol:window',
    ]);
    for (final MapEntry(key: name, value: handlers)
        in catalog.unsupported.entries) {
      for (final MapEntry(key: prop, value: reason) in handlers.entries) {
        expect(prop, startsWith('on-'), reason: name);
        expect(reason, isNotEmpty, reason: '$name $prop');
        expect(
          catalog[name]?.events.keys ?? const <String>[],
          isNot(contains(prop.substring(3))),
          reason: name,
        );
      }
    }
    for (final entry in catalog.classes.values) {
      expect(
        [...entry.props, ...entry.ignored].where((p) => p.startsWith('on-')),
        isEmpty,
        reason: entry.nodeClass,
      );
    }
    final mine = catalog.withEntry('my:gauge', {'widget': 'gauge'});
    expect(mine.unsupported, catalog.unsupported);
  });

  test('the fields of a form: a checkbox or a switch only while it is on', () {
    WireNode node(String name, Map<String, Object?> props) =>
        WireNode(1, 'ui-protocol:$name', props);
    final form = node('form', {});
    form.children.addAll([
      node('text-input', {'name': 'who', 'value': null}),
      node('switch', {'name': 'off', 'value': 'on', 'checked': null}),
      node('switch', {'name': 'dark', 'value': 'on', 'checked': true}),
      node('checkbox', {'name': 'none', 'value': 'on', 'checked': null}),
    ]);
    expect(formFields(form), [Kw('who'), '', Kw('dark'), 'on']);
  });

  test('an application adds a class to the catalog', () {
    final mine = Catalog.standard.withEntry('my:gauge', {
      'widget': 'gauge',
      'props': ['value'],
    });
    expect(mine['my:gauge']!.widget, 'gauge');
    expect(Catalog.standard['my:gauge'], isNull);
  });

  testWidgets('containers and displays build', (tester) async {
    final rig = Rig(tester);
    await rig.start([
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 'All'],
      ],
      [
        'create',
        2,
        'ui-protocol:stack',
        ['direction', kw('horizontal'), 'gap', 4],
      ],
      [
        'create',
        3,
        'ui-protocol:text',
        ['string', 'left'],
      ],
      [
        'create',
        4,
        'ui-protocol:text',
        ['string', 'right'],
      ],
      [
        'create',
        5,
        'ui-protocol:grid',
        ['columns', 2],
      ],
      [
        'create',
        6,
        'ui-protocol:card',
        ['title', 'Card', 'footer', 'foot'],
      ],
      [
        'create',
        7,
        'ui-protocol:fieldset',
        ['legend', 'Group'],
      ],
      [
        'create',
        8,
        'ui-protocol:code-block',
        ['text', '(+ 1 2)', 'language', 'lisp'],
      ],
      [
        'create',
        9,
        'ui-protocol:kv-list',
        [
          'pairs',
          [
            ['name', 'Ada'],
            ['age', 36],
          ],
        ],
      ],
      [
        'create',
        10,
        'ui-protocol:badge',
        ['text', 'ok', 'status', kw('ok')],
      ],
      [
        'create',
        11,
        'ui-protocol:text',
        ['string', 'in card'],
      ],
      [
        'create',
        12,
        'ui-protocol:text',
        ['string', 'in group'],
      ],
      ...under(2, [3, 4]),
      ...under(5, [6, 7]),
      ...under(6, [11]),
      ...under(7, [12]),
      ...under(1, [2, 5, 8, 9, 10]),
      ['insert', 0, 1, 0],
    ]);
    expect(tester.takeException(), isNull);
    for (final text in [
      'left',
      'right',
      'Card',
      'foot',
      'in card',
      'Group',
      'in group',
      '(+ 1 2)',
      'name',
      'Ada',
      '36',
      'ok',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // A horizontal stack lays out along the row.
    expect(
      tester.getTopLeft(find.text('left')).dx,
      lessThan(tester.getTopLeft(find.text('right')).dx),
    );
    expect(
      tester.getTopLeft(find.text('left')).dy,
      tester.getTopLeft(find.text('right')).dy,
    );
  });

  testWidgets('controls fire what the catalog says', (tester) async {
    final rig = Rig(tester);
    await rig.start([
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 'Controls'],
      ],
      [
        'create',
        2,
        'ui-protocol:checkbox',
        ['label', 'Agree', 'checked', null, 'on-change', kw('a')],
      ],
      [
        'create',
        3,
        'ui-protocol:details',
        ['summary', 'More', 'open', null, 'on-toggle', kw('t')],
      ],
      [
        'create',
        4,
        'ui-protocol:text',
        ['string', 'hidden part'],
      ],
      [
        'create',
        5,
        'ui-protocol:tabs',
        [
          'tabs',
          [
            ['a', 'First'],
            ['b', 'Second'],
          ],
          'active',
          'a',
          'on-select',
          kw('s'),
        ],
      ],
      [
        'create',
        6,
        'ui-protocol:text',
        ['string', 'pane one'],
      ],
      [
        'create',
        7,
        'ui-protocol:text',
        ['string', 'pane two'],
      ],
      [
        'create',
        8,
        'ui-protocol:select-input',
        [
          'options',
          [
            ['s', 'Small'],
            ['l', 'Large'],
          ],
          'value',
          's',
          'on-change',
          kw('size'),
        ],
      ],
      ...under(3, [4]),
      ...under(5, [6, 7]),
      ...under(1, [2, 3, 5, 8]),
      ['insert', 0, 1, 0],
    ]);
    rig.sent();

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(rig.events().single, containsPair('payload', [true]));
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);

    expect(find.text('hidden part'), findsNothing);
    await tester.tap(find.text('More'));
    await tester.pump();
    expect(rig.events().single, containsPair('event', 'toggle'));
    expect(find.text('hidden part'), findsOneWidget);

    expect(find.text('pane one'), findsOneWidget);
    expect(find.text('pane two'), findsNothing);
    await tester.tap(find.text('Second'));
    await tester.pump();
    expect(rig.events().single, containsPair('payload', ['b']));
    expect(find.text('pane two'), findsOneWidget);

    await tester.tap(find.text('Small'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Large').last);
    await tester.pumpAndSettle();
    expect(rig.events().single, containsPair('payload', ['l']));
    expect(find.text('Large'), findsOneWidget);
  });

  testWidgets('a table sorts, pages and activates a row', (tester) async {
    final rig = Rig(tester);
    await rig.start([
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 'Table'],
      ],
      [
        'create',
        2,
        'ui-protocol:table',
        [
          'caption',
          'People',
          'columns',
          [
            [kw('header'), 'Name', kw('name'), 'name', kw('sortable'), true],
            [kw('header'), 'Age', kw('name'), 'age', kw('sortable'), true],
          ],
          'rows',
          [
            [4, 'Ada', '36'],
            [7, 'Bo', '41'],
          ],
          'sort',
          'name',
          'page',
          1,
          'page-size',
          2,
          'on-sort',
          kw('s'),
          'on-page',
          kw('p'),
          'on-activate',
          kw('a'),
        ],
      ],
      ...under(1, [2]),
      ['insert', 0, 1, 0],
    ]);
    rig.sent();
    expect(find.text('People'), findsOneWidget);
    await tester.tap(find.text('Name'));
    await tester.pump();
    expect(rig.events().single, containsPair('payload', ['-name']));
    await tester.tap(find.text('Age'));
    await tester.pump();
    expect(rig.events().single, containsPair('payload', ['age']));
    await tester.tap(find.byTooltip('Next page'));
    await tester.pump();
    expect(rig.events().single, containsPair('payload', [2]));
    await tester.tap(find.text('Bo'));
    await tester.pump();
    // The index the run gave the row, not its place on the page.
    expect(rig.events().single, containsPair('payload', [7]));
  });

  testWidgets('a form submits its named fields, the field kinds build', (
    tester,
  ) async {
    final rig = Rig(tester);
    await rig.start([
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 'Form'],
      ],
      [
        'create',
        2,
        'ui-protocol:form',
        ['on-submit', kw('save')],
      ],
      [
        'create',
        3,
        'ui-protocol:text-input',
        [
          'name',
          'who',
          'label',
          'Who',
          'value',
          'Ada',
          'required',
          true,
          'on-change',
          kw('w'),
          'on-submit',
          kw('enter'),
        ],
      ],
      [
        'create',
        4,
        'ui-protocol:number-input',
        ['name', 'n', 'label', 'N', 'value', '3', 'on-change', kw('n')],
      ],
      [
        'create',
        5,
        'ui-protocol:date-input',
        ['name', 'd', 'label', 'D', 'value', '2026-12-25'],
      ],
      [
        'create',
        6,
        'ui-protocol:textarea',
        ['name', 'note', 'label', 'Note', 'value', '', 'error', 'Too short'],
      ],
      [
        'create',
        7,
        'ui-protocol:checkbox',
        ['name', 'ok', 'label', 'OK', 'checked', true, 'value', 'on'],
      ],
      [
        'create',
        8,
        'ui-protocol:submit-button',
        ['label', 'Send'],
      ],
      ...under(2, [3, 4, 5, 6, 7, 8]),
      ...under(1, [2]),
      ['insert', 0, 1, 0],
    ]);
    rig.sent();
    expect(find.text('Who *'), findsOneWidget);
    expect(find.text('Too short'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'N'), '4x2');
    expect(rig.events().single, containsPair('payload', ['42']));
    await tester.ensureVisible(find.text('Send'));
    await tester.tap(find.text('Send'));
    expect(rig.events().single, {
      'id': 2,
      'commit': 1,
      'handle': 2,
      'event': 'submit',
      'payload': [
        [
          ...[kw('who'), 'Ada', kw('n'), '42', kw('d'), '2026-12-25'],
          ...[kw('note'), '', kw('ok'), 'on'],
        ],
      ],
    });
    await tester.showKeyboard(find.widgetWithText(TextField, 'Who *'));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(rig.events().single, containsPair('event', 'submit'));
  });

  // As ui-act's :submit builds the plist, and as a live run of the gallery's
  // form took it.
  testWidgets('a submit: each kind of field, given and empty', (tester) async {
    final rig = Rig(tester);
    await rig.start([
      ['create', 1, 'ui-protocol:window', []],
      [
        'create',
        2,
        'ui-protocol:form',
        ['on-submit', kw('save')],
      ],
      [
        'create',
        3,
        'ui-protocol:text-input',
        ['name', 'First-Name', 'value', null, 'on-change', kw('n')],
      ],
      [
        'create',
        4,
        'ui-protocol:number-input',
        ['name', 'age', 'value', 36],
      ],
      [
        'create',
        5,
        'ui-protocol:checkbox',
        ['name', 'news', 'checked', null, 'value', 'on', 'on-change', kw('c')],
      ],
      [
        'create',
        6,
        'ui-protocol:select-input',
        [
          ...['name', 'color', 'value', 'red', 'on-change', kw('s')],
          ...[
            'options',
            ['red', 'green'],
          ],
        ],
      ],
      [
        'create',
        7,
        'ui-protocol:select-input',
        [
          ...['name', 'size', 'value', null],
          ...[
            'options',
            ['s', 'm'],
          ],
        ],
      ],
      [
        'create',
        8,
        'ui-protocol:submit-button',
        ['label', 'Send', 'name', 'go', 'value', '1'],
      ],
      ...under(2, [3, 4, 5, 6, 7, 8]),
      ...under(1, [2]),
      ['insert', 0, 1, 0],
    ]);
    rig.sent();
    Future<Object?> submitted() async {
      await tester.tap(find.text('Send'));
      await tester.pump();
      final submit = rig.events().singleWhere((e) => e['event'] == 'submit');
      return (submit['payload'] as List).single;
    }

    // An empty field is "", an unchecked box is left out, and the button is
    // no field.
    expect(await submitted(), [
      ...[kw('first-name'), '', kw('age'), 36],
      ...[kw('color'), 'red', kw('size'), ''],
    ]);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('red'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('green').last);
    await tester.pump(const Duration(seconds: 1));
    // A checked box is its value, not T.
    expect(await submitted(), [
      ...[kw('first-name'), '', kw('age'), 36, kw('news'), 'on'],
      ...[kw('color'), 'green', kw('size'), ''],
    ]);
  });
  testWidgets('menus, a dialog and an alert are part of their window', (
    tester,
  ) async {
    final rig = Rig(tester);
    await rig.start([
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 'Shell', 'on-close', kw('quit')],
      ],
      ['create', 2, 'ui-protocol:menu-bar', []],
      [
        'create',
        3,
        'ui-protocol:menu',
        ['label', 'File'],
      ],
      [
        'create',
        4,
        'ui-protocol:menu-item',
        ['label', 'Open', 'shortcut', 'Ctrl+O', 'on-click', kw('open')],
      ],
      ['create', 5, 'ui-protocol:menu-separator', []],
      [
        'create',
        6,
        'ui-protocol:menu-item',
        ['label', 'Wrap', 'checked', true, 'on-click', kw('wrap')],
      ],
      [
        'create',
        7,
        'ui-protocol:text',
        ['string', 'body'],
      ],
      ...under(3, [4, 5, 6]),
      ...under(2, [3]),
      ...under(1, [2, 7]),
      ['insert', 0, 1, 0],
    ]);
    rig.sent();
    await tester.tap(find.text('File'));
    await tester.pumpAndSettle();
    expect(find.text('Ctrl+O'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(rig.events().single, containsPair('handle', 4));
    await tester.tap(find.byTooltip('Close'));
    expect(rig.events().single, containsPair('event', 'close'));

    // The run opens a dialog: it is shown while its node is there.
    await rig.ops([
      [
        'create',
        8,
        'ui-protocol:dialog',
        [
          'title',
          'Settings',
          'modal',
          true,
          'dismiss',
          kw('any'),
          'on-close',
          kw('shut'),
        ],
      ],
      [
        'create',
        9,
        'ui-protocol:text',
        ['string', 'in dialog'],
      ],
      ['insert', 8, 9, 0],
      ['insert', 1, 8, 2],
    ]);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('in dialog'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(rig.events().single, {
      'id': 3,
      'commit': 2,
      'handle': 8,
      'event': 'close',
    });
    // The view does not close it itself.
    expect(find.text('Settings'), findsOneWidget);
    await rig.ops([
      ['remove', 1, 8],
      ['destroy', 8],
    ]);
    expect(find.text('Settings'), findsNothing);

    await rig.ops([
      [
        'create',
        10,
        'ui-protocol:alert',
        [
          'text',
          'Sure?',
          'title',
          'Ask',
          'kind',
          kw('info'),
          'buttons',
          [cons('Yes', kw('yes')), cons('No', kw('no'))],
          'on-close',
          [kw('answered')],
        ],
      ],
      ['insert', 1, 10, 2],
    ]);
    expect(find.text('Sure?'), findsOneWidget);
    await tester.tap(find.text('No'));
    final answer = rig.events().single;
    expect(answer, containsPair('event', 'button'));
    expect(answer, containsPair('payload', ['No']));
  });

  testWidgets('a collection shows the rows it has and asks for the rest', (
    tester,
  ) async {
    final rig = Rig(tester);
    await rig.start([
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 'List'],
      ],
      [
        'create',
        2,
        'ui-protocol:collection',
        ['total', 1000, 'offset', 0, 'on-range', kw('more')],
      ],
      for (var i = 0; i < 5; i++)
        [
          'create',
          10 + i,
          'ui-protocol:text',
          ['string', 'row $i'],
        ],
      ...under(2, [for (var i = 0; i < 5; i++) 10 + i]),
      ...under(1, [2]),
      ['insert', 0, 1, 0],
    ]);
    await tester.pump();
    expect(find.text('row 0'), findsOneWidget);
    expect(find.text('row 4'), findsOneWidget);
    final range = rig.events().single;
    expect(range['event'], 'range');
    final [first, count] = range['payload'] as List;
    expect(first, 5);
    expect(count, greaterThan(1));
  });
}
