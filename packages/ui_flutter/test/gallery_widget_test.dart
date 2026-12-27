/// ui-wire's gallery sessions against a mounted `UiView`: the player drives the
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
  'workbench',
  'dialog',
];

/// The sessions declare no assets: a placeholder stands for each picture.
const undeclared = {'ui-protocol:image', 'ui-protocol:icon'};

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
    checkBuilt();
  }

  /// Throws when a class of the catalog is not shown by its widget.
  void checkBuilt() {
    // A builder that throws is caught, and a placeholder takes its place.
    for (final e in find.byType(UnknownNode).evaluate()) {
      final nodeClass = (e.widget as UnknownNode).nodeClass;
      if (Catalog.standard.classes.containsKey(nodeClass) &&
          !undeclared.contains(nodeClass)) {
        throw StateError('$nodeClass was not built');
      }
    }
  }
}

/// The prop that is on the screen as it is, by class.
const shownText = {
  'ui-protocol:window': 'title',
  'ui-protocol:text': 'string',
  'ui-protocol:heading': 'text',
  'ui-protocol:badge': 'text',
  'ui-protocol:code-block': 'text',
  'ui-protocol:button': 'label',
  'ui-protocol:submit-button': 'label',
  'ui-protocol:link': 'label',
  'ui-protocol:checkbox': 'label',
  'ui-protocol:switch': 'label',
  'ui-protocol:option': 'label',
  'ui-protocol:tree-item': 'label',
  'ui-protocol:text-input': 'value',
  'ui-protocol:fieldset': 'legend',
  'ui-protocol:card': 'title',
  'ui-protocol:dialog': 'title',
  'ui-protocol:alert': 'text',
};

/// The texts a user sees of [node] and below it: not of what is invisible,
/// closed, or in a menu nobody opened. The rows of a `collection` are left
/// out: a lazy list builds those it has scrolled to, and the script asks for
/// rows without a scroll.
Iterable<String> textsOf(WireNode node) sync* {
  final props = node.props;
  if (props.containsKey('visible') && props['visible'] == null) return;
  if (const {
    'ui-protocol:menu',
    'ui-protocol:menu-bar',
    'ui-protocol:tray',
    'ui-protocol:collection',
  }.contains(node.nodeClass)) {
    return;
  }
  final text = props[shownText[node.nodeClass]];
  if (text != null && display(text).isNotEmpty) yield display(text);
  final closed = switch (node.nodeClass) {
    'ui-protocol:details' => props['open'] == null,
    'ui-protocol:tree-item' => props['expanded'] == null,
    _ => false,
  };
  if (closed) return;
  for (final child in node.children) {
    yield* textsOf(child);
  }
}

/// How many steps of [script] change the tree.
int treeChanges(Map<String, Object?> script) => [
  for (final step in script['steps'] as List)
    if (step case {'send': {'type': 'frame', 'ops': [_, ...]}}) step,
].length;

void main() {
  for (final name in sessions) {
    testWidgets('gallery $name', (tester) async {
      final script = jsonDecode(
        File('../ui_wire/test/conformance/gallery/$name.json')
            .readAsStringSync(),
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
      expect(harness.frames, greaterThanOrEqualTo(treeChanges(script)));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      harness.checkBuilt();
      // The last tree is on the screen: the texts of the window shown.
      final window = harness.view.tree.firstWhere(
        (n) => Catalog.standard.widgetOf(n) != 'nothing',
      );
      final texts = textsOf(window).toList();
      expect(texts, isNotEmpty);
      for (final text in texts.toSet()) {
        // As often as the tree has it: a heading may say what the title does.
        final times = texts.where((t) => t == text).length;
        expect(find.text(text), findsAtLeast(times), reason: text);
      }
      await tester.pumpWidget(const SizedBox());
      store.dispose();
    });
  }
}
