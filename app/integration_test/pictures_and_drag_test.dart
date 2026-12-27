/// Pictures and drags in the desktop shell on live runs: a declared picture is
/// loaded and drawn, a file is dragged with a mouse, and one with the keyboard
/// alone. Slow enough to follow in a film. The keys and the mouse are
/// Flutter's own, so nothing of the desktop is touched.
///
/// The runs are those of `tests/live-test.lisp`: the gallery's `:vocabulary`
/// with a picture under `logo.png`, and its `:selection`. Skipped without
/// their URLs.
library;

import 'dart:ui' show PointerDeviceKind;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ui_flutter_shell/main.dart' as shell;

const picturesUrl = String.fromEnvironment('UI_WIRE_PICTURES_URL');
const dragUrl = String.fromEnvironment('UI_WIRE_DRAG_URL');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    WidgetsApp.debugAllowBannerOverride = false;
    addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);
  });

  Future<void> hold(WidgetTester tester, int ms) async {
    final clock = Stopwatch()..start();
    while (clock.elapsedMilliseconds < ms) {
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    final clock = Stopwatch()..start();
    while (finder.evaluate().isEmpty) {
      if (clock.elapsed.inSeconds >= 15) fail('Waited 15 s: $finder');
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  testWidgets('a picture the run declares is loaded and drawn', (tester) async {
    shell.main(['--url=$picturesUrl', '--connect']);
    await waitFor(
      tester,
      find.byWidgetPredicate((w) => w is RawImage && w.image != null),
    );
    // For whoever films the screen: tests/live-test.lisp passes it on.
    // ignore: avoid_print
    print('DEMO: ready');
    await hold(tester, 3000);
  }, skip: picturesUrl.isEmpty);

  testWidgets('a file is dragged with a mouse, then one with the keyboard', (
    tester,
  ) async {
    shell.main(['--url=$dragUrl', '--connect']);
    await waitFor(tester, find.text('nothing filed'));
    await hold(tester, 1000);

    final from = tester.getCenter(find.text('b.txt'));
    final to = tester.getCenter(find.text('Archive'));
    final mouse = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 1; i <= 20; i++) {
      await mouse.moveTo(Offset.lerp(from, to, i / 20)!);
      await hold(tester, 60);
    }
    expect(find.byKey(const ValueKey('drop-mark')), findsOneWidget);
    await hold(tester, 600);
    await mouse.up();
    await waitFor(tester, find.text('filed b in archive'));
    await hold(tester, 1500);

    Future<void> press(LogicalKeyboardKey key, {bool ctrl = false}) async {
      const control = LogicalKeyboardKey.controlLeft;
      const command = LogicalKeyboardKey.metaLeft;
      final apple = Theme.of(tester.element(find.text('Archive'))).platform.name
          .endsWith('OS');
      if (ctrl) await tester.sendKeyDownEvent(apple ? command : control);
      await tester.sendKeyEvent(key);
      if (ctrl) await tester.sendKeyUpEvent(apple ? command : control);
      await hold(tester, 1200);
    }

    await press(LogicalKeyboardKey.tab);
    await press(LogicalKeyboardKey.keyX, ctrl: true);
    expect(find.textContaining('Holding a.txt. On Archive.'), findsOneWidget);
    expect(find.byKey(const ValueKey('drop-mark')), findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    expect(find.text('Let go of a.txt.'), findsOneWidget);
    expect(find.text('filed b in archive'), findsOneWidget);
    await press(LogicalKeyboardKey.keyX, ctrl: true);
    await press(LogicalKeyboardKey.enter);
    await waitFor(tester, find.text('a.txt was put down on Archive.'));
    await waitFor(tester, find.text('filed a in archive'));
    await hold(tester, 1500);
    // ignore: avoid_print
    print('DEMO: done');
  }, skip: dragUrl.isEmpty);
}
