/// The gallery sessions of ui-wire: the programs of ui-protocol's and
/// ui-layout's galleries run with their scripts, against the Dart view end.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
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

Map<String, Object?> session(String name) =>
    jsonDecode(File('test/conformance/gallery/$name.json').readAsStringSync())
        as Map<String, Object?>;

void main() {
  test('the directory holds the twelve sessions and nothing else', () {
    expect([
      for (final f in Directory('test/conformance/gallery').listSync())
        f.uri.pathSegments.last,
    ], unorderedEquals([for (final name in sessions) '$name.json']));
  });

  for (final name in sessions) {
    test('gallery $name', () {
      final script = session(name);
      final steps = script['steps'] as List;
      // The two states of the end are what makes a session worth playing.
      expect(
        [
          for (final step in steps.skip(steps.length - 2))
            (step as Map).keys.single,
        ],
        ['state', 'state'],
      );
      final report = playScript(script, WireViewHarness.new);
      expect(report.failures, isEmpty, reason: report.toString());
    });
  }
}
