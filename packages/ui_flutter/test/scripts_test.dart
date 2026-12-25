// The trees of ui-wire's 15 view scripts, shown: each script is played
// against a wire view by ui_wire's player, and the view it leaves is
// mounted. This holds that the widgets take those trees; the wire rules
// themselves are ui_wire's tests.
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/ui_flutter.dart';
import 'package:ui_wire/ui_wire.dart';

import 'package:ui_wire/conformance_scripts.dart';

void main() {
  for (final name in viewScripts.keys) {
    testWidgets('$name leaves a view the widgets show', (tester) async {
      WireViewHarness? harness;
      final report = playScript(
        (jsonDecode(viewScripts[name]!) as Map).cast<String, Object?>(),
        (setup) => harness = WireViewHarness(setup),
      );
      expect(report.failures, isEmpty, reason: '$report');
      final view = harness!.view;
      final store = UiStore(view);
      await tester.pumpWidget(
        MaterialApp(home: UiView(store: store, reportFacts: false)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      // Every node of a shown window that is visible has a widget.
      if (view.link != WireLink.detached && view.tree.isNotEmpty) {
        void walk(WireNode n) {
          if (n.props.containsKey('visible') && n.props['visible'] == null) {
            return;
          }
          expect(
            find.byKey(ValueKey<int>(n.handle)),
            findsWidgets,
            reason: '${n.nodeClass} ${n.handle}',
          );
          n.children.forEach(walk);
        }

        walk(view.tree.first);
      }
    });
  }
}
