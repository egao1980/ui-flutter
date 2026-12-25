@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/src/catalog.g.dart';

void main() {
  test('the generated catalog is lib/catalog.json', () {
    expect(catalogJson, File('lib/catalog.json').readAsStringSync());
  });
}
