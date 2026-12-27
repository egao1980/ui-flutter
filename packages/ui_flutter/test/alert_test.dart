/// Which button of an alert Enter presses, and that an answer is for the
/// question it was given to (ui-flutter#39).
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rig.dart';

/// What Lisp sends for `("Run" . (:answer 1 :yes))`: a list, no pair.
List<Object?> ask(int id) => [
  ['Do not run', kw('answer'), id, kw('no')],
  ['Run', kw('answer'), id, kw('yes')],
];

List<Object?> question(int handle, {String text = 'rm x', int id = 1}) => [
  'create',
  handle,
  'ui-protocol:alert',
  [
    ...['text', text, 'title', 'Run?', 'kind', kw('question')],
    ...['buttons', ask(id), 'on-close', null, 'a11y', null],
  ],
];

/// A window with a field and the question 1 in the alert 3.
Future<Rig> asking(WidgetTester tester) async {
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
      'ui-protocol:text-input',
      ['label', 'Name', 'value', ''],
    ],
    question(3),
    ['insert', 1, 2, 0],
    ['insert', 1, 3, 1],
    ['insert', 0, 1, 0],
  ]);
  await tester.pump();
  rig.sent();
  return rig;
}

/// The label of the button that has the focus, or null.
String? chosen() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  String? label;
  void look(Element e) {
    if (e.widget case Text(:final data?)) label ??= data;
    e.visitChildren(look);
  }

  (context as Element).visitChildren(look);
  return label;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

/// The buttons the view has fired since the last call.
List<Object?> answers(Rig rig) => [
  for (final e in rig.events())
    if (e['event'] == 'button') (e['payload'] as List).single,
];

void main() {
  const tab = LogicalKeyboardKey.tab;
  const enter = LogicalKeyboardKey.enter;

  testWidgets('a question starts at its first button', (tester) async {
    final rig = await asking(tester);
    expect(chosen(), 'Do not run');
    await press(tester, tab);
    expect(chosen(), 'Run');
    await press(tester, tab);
    expect(chosen(), 'Do not run', reason: 'Tab stays in the alert');
    await press(tester, enter);
    expect(answers(rig), ['Do not run']);
  });

  for (final (name, change, first) in [
    ('text', ['set', 3, 'text', 'rm -rf /'], 'Do not run'),
    ('title', ['set', 3, 'title', 'Really?'], 'Do not run'),
    ('kind', ['set', 3, 'kind', kw('warning')], 'Do not run'),
    (
      'buttons',
      [
        'set',
        3,
        'buttons',
        [cons('No', kw('no')), cons('Yes', kw('yes'))],
      ],
      'No',
    ),
    // The words of the first question, asked again: only the handlers differ.
    (
      'the next one in the same words',
      ['set', 3, 'buttons', ask(2)],
      'Do not run',
    ),
    // A secret: the view is told that it changed and not to what.
    ('the same words, told again', ['set', 3, 'text', 'rm x'], 'Do not run'),
  ]) {
    testWidgets('another question starts at the first button: $name', (
      tester,
    ) async {
      final rig = await asking(tester);
      await press(tester, tab);
      expect(chosen(), 'Run');
      await rig.ops([change]);
      await tester.pump();
      expect(chosen(), first);
      await press(tester, enter);
      expect(answers(rig), [first]);
    });
  }

  testWidgets('a redraw of the same question keeps the choice', (tester) async {
    final rig = await asking(tester);
    await press(tester, tab);
    // Another node, a prop that is no part of the question, a new child of
    // the window, a frame with nothing in it.
    for (final ops in [
      [
        ['set', 2, 'label', 'Full name'],
      ],
      [
        [
          'set',
          3,
          'a11y',
          [kw('label'), 'why'],
        ],
      ],
      [
        ['set', 3, 'a11y', null],
        [
          'create',
          4,
          'ui-protocol:text',
          ['string', 'more'],
        ],
        ['insert', 1, 4, 0],
      ],
      <Object?>[],
    ]) {
      await rig.ops(ops);
      await tester.pump();
      expect(chosen(), 'Run', reason: '$ops');
    }
    await press(tester, enter);
    expect(answers(rig), ['Run']);
  });

  testWidgets('the same question in a new tree keeps the choice', (
    tester,
  ) async {
    final rig = await asking(tester);
    await press(tester, tab);
    Future<void> again(String text) => rig.tree([
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 'T'],
      ],
      question(3, text: text),
      ['insert', 1, 3, 0],
      ['insert', 0, 1, 0],
    ]);
    await again('rm x');
    await tester.pump();
    expect(chosen(), 'Run');
    await again('rm y');
    await tester.pump();
    expect(chosen(), 'Do not run');
    await press(tester, enter);
    expect(answers(rig), ['Do not run']);
  });

  testWidgets('Enter twice at once answers one question', (tester) async {
    final rig = await asking(tester);
    await press(tester, tab);
    await tester.sendKeyEvent(enter);
    await tester.sendKeyEvent(enter);
    await tester.pump();
    await press(tester, enter);
    expect(answers(rig), ['Run'], reason: 'the run has not answered yet');
    // The run asks the next one, in the same words.
    await rig.ops([
      ['set', 3, 'buttons', ask(2)],
    ]);
    await rig.result(1, 'applied');
    await tester.pump();
    expect(chosen(), 'Do not run');
    await press(tester, enter);
    expect(answers(rig), ['Do not run']);
  });

  testWidgets('a program that asks the very same thing again', (tester) async {
    final rig = await asking(tester);
    await press(tester, tab);
    await press(tester, enter);
    expect(answers(rig), ['Run']);
    // Nothing the view is told changes: the result is all it hears.
    await rig.result(1, 'applied');
    await tester.pump();
    expect(chosen(), 'Do not run');
    await press(tester, enter);
    expect(answers(rig), ['Do not run']);
  });

  testWidgets('a refused answer is told, and can be given again', (
    tester,
  ) async {
    final rig = await asking(tester);
    await press(tester, enter);
    rig.sent();
    await rig.result(1, 'refused', text: 'Not now.');
    await tester.pump();
    expect(find.text('Not now.'), findsOneWidget);
    await press(tester, enter);
    expect(answers(rig), ['Do not run']);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('an answer whose result was lost with the link', (tester) async {
    final rig = await asking(tester);
    await press(tester, tab);
    await press(tester, enter);
    await rig.drop();
    await rig.connect();
    rig.sent();
    // The same run: the view says the answer again, and hears of it.
    await rig.welcome();
    await rig.ops([]);
    expect(answers(rig), ['Run'], reason: 'the event is sent once more');
    await press(tester, enter);
    expect(answers(rig), isEmpty, reason: 'and it is still one answer');
    await rig.result(1, 'applied');
    await tester.pump();
    await press(tester, enter);
    expect(answers(rig), ['Do not run']);
    // Another run in its place never got the answer: the view says so.
    await rig.drop();
    await rig.connect();
    await rig.welcome(run: 'r2');
    await rig.tree([
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 'T'],
      ],
      question(3),
      ['insert', 1, 3, 0],
      ['insert', 0, 1, 0],
    ]);
    await tester.pump();
    expect(find.text('That action was lost.'), findsOneWidget);
    rig.sent();
    expect(chosen(), 'Do not run');
    await press(tester, enter);
    expect(answers(rig), ['Do not run']);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a press before the question was drawn is no answer to it', (
    tester,
  ) async {
    final rig = await asking(tester);
    await press(tester, tab);
    // The change is here and no frame has shown it yet.
    rig.suite.send(
      '{"type":"frame","kind":"ops","from":1,"commit":2,"seen":0,"keys":[],'
      '"ops":[["set",3,"text","rm -rf /"]]}',
    );
    rig.view.pump();
    await tester.sendKeyEvent(enter);
    expect(answers(rig), isEmpty);
    await tester.tap(find.text('Run'));
    expect(answers(rig), isEmpty);
    await tester.pump();
    await tester.pump();
    expect(chosen(), 'Do not run');
    await press(tester, enter);
    expect(answers(rig), ['Do not run']);
  });

  testWidgets('a question under another', (tester) async {
    final rig = await asking(tester);
    await rig.ops([
      question(5, text: 'over it', id: 7),
      ['insert', 1, 5, 2],
    ]);
    await tester.pump();
    await press(tester, tab);
    // The one below changes: the choice in the one on top stays.
    await rig.ops([
      ['set', 3, 'text', 'rm y'],
    ]);
    await tester.pump();
    expect(chosen(), 'Run');
    await press(tester, enter);
    expect(rig.events().single, containsPair('handle', 5));
    await rig.ops([
      ['remove', 1, 5],
      ['destroy', 5],
    ]);
    await tester.pump();
    expect(chosen(), 'Do not run');
    await press(tester, enter);
    expect(rig.events().single, containsPair('handle', 3));
  });

  testWidgets('the focus goes back when the alert is gone', (tester) async {
    final rig = await asking(tester);
    await rig.ops([
      ['remove', 1, 3],
      ['destroy', 3],
    ]);
    await tester.showKeyboard(find.byType(EditableText));
    final field = FocusManager.instance.primaryFocus;
    await rig.ops([
      question(5),
      ['insert', 1, 5, 1],
    ]);
    await tester.pump();
    expect(chosen(), 'Do not run');
    await rig.ops([
      ['remove', 1, 5],
      ['destroy', 5],
    ]);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, field);
  });
}
