/// The gestures of the demo's video, slow enough to follow: connect, count,
/// and, when the counter's run is replaced on the same port by the form's,
/// fill the form and save. Every text waited for comes from the run.
///
/// It prints a `DEMO:` line where the recorder has to act. The recorder is
/// `harness/ui-flutter/record.ps1` of cl-stack-demos. Skipped when
/// `--dart-define=UI_WIRE_DEMO_URL=ws://…` is not given.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ui_flutter_shell/main.dart' as shell;

const url = String.fromEnvironment('UI_WIRE_DEMO_URL');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'the demo',
    (tester) async {
      WidgetsApp.debugAllowBannerOverride = false;
      addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);

      /// Shows the app for [ms], drawing its frames.
      Future<void> hold(int ms) async {
        final clock = Stopwatch()..start();
        while (clock.elapsedMilliseconds < ms) {
          await tester.pump(const Duration(milliseconds: 30));
        }
      }

      Future<void> waitFor(Finder finder, {int seconds = 15}) async {
        final clock = Stopwatch()..start();
        while (finder.evaluate().isEmpty) {
          if (clock.elapsed.inSeconds >= seconds) {
            fail('Waited $seconds s: $finder');
          }
          await tester.pump(const Duration(milliseconds: 30));
        }
      }

      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await hold(900);
      }

      Future<void> type(String label, String text) async {
        final field = find.widgetWithText(TextField, label);
        await tap(field);
        for (var i = 1; i <= text.length; i++) {
          await tester.enterText(field, text.substring(0, i));
          await hold(180);
        }
        await hold(400);
      }

      shell.main(['--url=$url']);
      await waitFor(find.text('Connect'));
      // ignore: avoid_print
      print('DEMO: ready');
      await hold(4000);
      await tap(find.text('Connect'));

      final plus = find.widgetWithText(ElevatedButton, '+');
      final minus = find.widgetWithText(ElevatedButton, '-');
      await waitFor(find.text('Count: 0'));
      await hold(1000);
      for (var n = 1; n <= 3; n++) {
        await tap(plus);
        await waitFor(find.text('Count: $n'));
      }
      await tap(minus);
      await waitFor(find.text('Count: 2'));
      await hold(1200);

      // ignore: avoid_print
      print('DEMO: replace the run');
      await waitFor(find.textContaining('Offline'), seconds: 30);
      // The shell returns by itself.
      await waitFor(find.text('Not saved'), seconds: 60);
      await hold(1500);

      await type('Name', 'Grace');
      await type('Age', '36');
      await tap(find.byType(Checkbox));
      await tap(find.byType(DropdownButton<String>));
      await tap(find.text('green').last);
      await tap(find.widgetWithText(FilledButton, 'Save'));
      await waitFor(find.text('Saved Grace, 36, on, green'));
      await hold(3000);
      // ignore: avoid_print
      print('DEMO: done');
      // The window stays until the recorder has stopped.
      await hold(4000);
    },
    skip: url.isEmpty,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
