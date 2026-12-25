/// The golden sessions against a mounted `UiView`: the player drives the
/// wire view, and after each step the widgets draw what it holds.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/ui_flutter.dart';
import 'package:ui_wire/ui_wire.dart';

const sessions = [
  'counter',
  'form',
  'todo',
  'browser',
  'windows',
  'clock',
  'unlabelled',
  'catalog',
  'vocabulary',
  'selection',
];

/// The session says what the user does. A widget that asks for something by
/// itself, as a list does for rows it lacks, is not heard.
class SilentStore extends UiStore {
  SilentStore(super.view);

  @override
  FireOutcome? fire(
    WireNode node,
    String event, [
    List<Object?> payload = const [],
  ]) => null;
}

/// Draws a frame after each step. What a widget throws is the failure of
/// the step.
class WidgetHarness extends WireViewHarness {
  WidgetHarness(super.setup, this.tester);
  final WidgetTester tester;
  int frames = 0;

  @override
  void settle() {
    super.settle();
    final binding = tester.binding;
    // The player is synchronous, so the frame is drawn here, not awaited.
    if (binding.hasScheduledFrame) {
      binding.handleBeginFrame(null);
      binding.handleDrawFrame();
      frames++;
    }
    final thrown = tester.takeException();
    if (thrown != null) throw StateError('a widget threw: $thrown');
    // A builder that throws is caught, and a placeholder takes its place.
    for (final e in find.byType(UnknownNode).evaluate()) {
      final nodeClass = (e.widget as UnknownNode).nodeClass;
      if (Catalog.standard.classes.containsKey(nodeClass)) {
        throw StateError('$nodeClass was not built');
      }
    }
  }
}

void main() {
  for (final name in sessions) {
    testWidgets('golden $name', (tester) async {
      final script = jsonDecode(
        File('../ui_wire/test/golden/$name.json').readAsStringSync(),
      ) as Map<String, Object?>;
      final harness = WidgetHarness(
        (script['setup'] as Map).cast<String, Object?>(),
        tester,
      );
      final store = SilentStore(harness.view);
      await tester.pumpWidget(
        MaterialApp(
          home: UiView(
            store: store,
            services: ViewServices.none,
            reportFacts: false,
          ),
        ),
      );
      final report = playScript(script, (_) => harness);
      expect(report.failures, isEmpty, reason: report.toString());
      expect(harness.frames, greaterThan(0));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      store.dispose();
    });
  }
}
