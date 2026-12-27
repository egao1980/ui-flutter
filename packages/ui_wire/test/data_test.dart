@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:ui_wire/src/admission.g.dart';

import 'package:ui_wire/conformance_scripts.dart';

// The generated Dart is what the files say (run from packages/ui_wire).
void main() {
  test('the embedded suite is the files', () {
    expect(
      protocolJson,
      File('test/conformance/protocol.json').readAsStringSync(),
    );
    expect(valuesJson, File('test/conformance/values.json').readAsStringSync());
    final files = [
      for (final directory in ['view', '1.2/view', '1.3/view'])
        ...Directory('test/conformance/$directory')
            .listSync()
            .whereType<File>(),
    ];
    expect(files.length, viewScripts.length);
    for (final f in files) {
      expect(
        viewScripts[f.uri.pathSegments.last],
        f.readAsStringSync(),
        reason: f.path,
      );
    }
  });

  test('the generated admission rows are the view rows of protocol.json', () {
    final protocol = jsonDecode(
      File('test/conformance/protocol.json').readAsStringSync(),
    ) as Map;
    expect(viewAdmissionRows, [
      for (final r in protocol['admission'] as List)
        if ((r as List)[0] == 'view') r.sublist(1),
    ]);
  });

  test('no copied file has a carriage return', () {
    for (final f in Directory(
      'test/conformance',
    ).listSync(recursive: true).whereType<File>()) {
      if (f.path.endsWith('.json')) {
        expect(f.readAsBytesSync().contains(13), isFalse, reason: f.path);
      }
    }
  });

  test('the core library does not import dart:io', () {
    for (final f in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (f.path.endsWith('ws_io.dart')) continue;
      expect(
        f.readAsStringSync().contains("'dart:io'"),
        isFalse,
        reason: f.path,
      );
    }
  });
}
