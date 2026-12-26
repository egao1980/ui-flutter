/// The built shell against a live Lisp run: a gesture goes out over the wire
/// and what the run answers comes back on screen.
///
/// Each test needs a fresh run of the demo project's `serve-gallery` (see
/// `app/README.md`), and is skipped when its URL is not given.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ui_flutter_shell/launch.dart';
import 'package:ui_flutter_shell/main.dart' as shell;
import 'package:ui_flutter_shell/shell.dart';
import 'package:ui_wire/ui_wire.dart';

const counterUrl = String.fromEnvironment('UI_WIRE_URL');
const formUrl = String.fromEnvironment('UI_WIRE_FORM_URL');

/// Two counters that ask for a credential, and the live code of each.
const pairUrl = String.fromEnvironment('UI_WIRE_PAIR_URL');
const pairCode = String.fromEnvironment('UI_WIRE_PAIR_CODE');
const linkUrl = String.fromEnvironment('UI_WIRE_LINK_URL');
const linkCode = String.fromEnvironment('UI_WIRE_LINK_CODE');

/// Every text on screen, for the message of a failure.
String onScreen(WidgetTester tester) => [
  for (final e in find.byType(RichText).evaluate())
    (e.widget as RichText).text.toPlainText(),
  for (final e in find.byType(EditableText).evaluate())
    'field: ${(e.widget as EditableText).controller.text}',
].map((t) => '"$t"').join(', ');

/// Pumps until [finder] finds something. The app is driven by a socket, so it
/// never settles by itself.
Future<void> waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration limit = const Duration(seconds: 15),
}) async {
  final clock = Stopwatch()..start();
  while (finder.evaluate().isEmpty) {
    if (clock.elapsed > limit) {
      fail(
        'Waited ${limit.inSeconds} s: $finder. '
        'On screen: ${onScreen(tester)}',
      );
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Starts the shell as `ui_flutter_shell.exe --url=URL --connect` does.
void start(String url) => shell.main(['--url=$url', '--connect']);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Finder button(String label) => find.widgetWithText(ElevatedButton, label);
  bool enabled(WidgetTester tester, String label) =>
      tester.widget<ElevatedButton>(button(label)).enabled;

  group('counter', () {
    testWidgets('taps reach the run and its count comes back', (tester) async {
      start(counterUrl);
      await waitFor(tester, find.text('Count: 0'));
      expect(enabled(tester, '-'), isFalse, reason: onScreen(tester));

      await tester.tap(button('+'));
      await tester.tap(button('+'));
      await waitFor(tester, find.text('Count: 2'));
      expect(enabled(tester, '-'), isTrue, reason: onScreen(tester));

      await tester.tap(button('-'));
      await waitFor(tester, find.text('Count: 1'));
    });
  }, skip: counterUrl.isEmpty ? 'no --dart-define=UI_WIRE_URL=ws://…' : null);

  group('form', () {
    final name = find.widgetWithText(TextField, 'Name');
    final save = find.widgetWithText(FilledButton, 'Save');
    bool newsletter(WidgetTester tester) =>
        tester.widget<Checkbox>(find.byType(Checkbox)).value!;

    Future<void> tapSave(WidgetTester tester) async {
      await tester.ensureVisible(save);
      await tester.pump();
      await tester.tap(save);
    }

    testWidgets('typed text, a toggle and Save reach the run', (tester) async {
      start(formUrl);
      await waitFor(tester, find.text('Not saved'));
      expect(newsletter(tester), isFalse);

      await tester.enterText(name, 'Ada');
      await tester.tap(find.byType(Checkbox));
      await tapSave(tester);
      await waitFor(tester, find.textContaining(RegExp('^Saved ')));

      // This view shows its own input at once, so ask the run: a new view
      // starts from the run's tree.
      await tester.pumpWidget(const SizedBox());
      expect(name, findsNothing);
      start(formUrl);
      await waitFor(tester, find.text('Ada'));
      expect(newsletter(tester), isTrue, reason: onScreen(tester));
    });

    testWidgets('Save carries the values of the fields', (tester) async {
      final age = find.widgetWithText(TextField, 'Age');
      start(formUrl);
      await waitFor(tester, save);
      await tester.enterText(name, 'Grace');
      await tester.enterText(age, '36');
      if (!newsletter(tester)) await tester.tap(find.byType(Checkbox));
      await tester.tap(find.byType(DropdownButton<String>));
      await waitFor(tester, find.text('green'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('green').last);
      await tester.pump(const Duration(milliseconds: 500));
      await tapSave(tester);
      // The run prints name, age, newsletter and colour.
      await waitFor(tester, find.text('Saved Grace, 36, on, green'));

      // An empty field is "", an unchecked box is not in the plist.
      // The menu took the focus, and enterText does not ask for it again in
      // the field it used last.
      await tester.tap(age);
      await tester.pump();
      await tester.enterText(age, '');
      await tester.tap(find.byType(Checkbox));
      await tapSave(tester);
      await waitFor(tester, find.text('Saved Grace, , NIL, green'));
    });
  }, skip: formUrl.isEmpty ? 'no --dart-define=UI_WIRE_FORM_URL=ws://…' : null);

  final codeField = find.byKey(const ValueKey('pairing'));

  Future<void> connect(WidgetTester tester) async {
    final button = find.text('Connect');
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
  }

  /// The paired view is a view like any other: a click and its answer.
  Future<void> paired(WidgetTester tester) async {
    await waitFor(tester, find.text('Count: 0'));
    expect(find.textContaining('gave no credential'), findsNothing);
    await tester.tap(button('+'));
    await waitFor(tester, find.text('Count: 1'));
  }

  group('typed code', () {
    testWidgets('it pairs, after a hello without one is refused', (
      tester,
    ) async {
      start(pairUrl);
      await waitFor(tester, find.textContaining('Refused'));
      await tester.enterText(codeField, pairCode);
      await connect(tester);
      await paired(tester);
    });
  }, skip: pairUrl.isEmpty ? 'no --dart-define=UI_WIRE_PAIR_URL=ws://…' : null);

  group('the code of a link', () {
    testWidgets('it waits for Connect', (tester) async {
      // No option of a desktop shell brings a link, so it is put in here.
      var dials = 0;
      await tester.pumpWidget(
        ShellApp(
          config: const LaunchConfig(
            url: linkUrl,
            pairing: linkCode,
            connect: true,
          ),
          connector: (uri) {
            dials++;
            return connectWebSocket(uri);
          },
        ),
      );
      await waitFor(tester, find.textContaining('Nothing is sent until'));
      final clock = Stopwatch()..start();
      while (clock.elapsed < const Duration(seconds: 3)) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(dials, 0, reason: 'nothing is dialled, so nothing is sent');
      expect(tester.widget<TextField>(codeField).controller!.text, linkCode);
      await connect(tester);
      await paired(tester);
      expect(dials, 1);
    });
  }, skip: linkUrl.isEmpty ? 'no --dart-define=UI_WIRE_LINK_URL=ws://…' : null);
}
