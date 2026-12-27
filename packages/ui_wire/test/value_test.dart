import 'dart:convert';

import 'package:test/test.dart';
import 'package:ui_wire/conformance_scripts.dart';
import 'package:ui_wire/ui_wire.dart';

/// A name as Lisp has it: upper case, but for what follows a `|`.
String lispName(String name) =>
    name.startsWith('|') ? name.substring(1) : name.toUpperCase();

/// A datum as `values.json` describes it.
Object? describe(Object? v) => switch (v) {
  null => ['nil'],
  true => ['true'],
  final String s => ['string', s],
  final int n => ['integer', '$n'],
  final BigInt n => ['integer', '$n'],
  final double n => ['float', '$n'],
  Ratio(:final numerator, :final denominator) => [
    'ratio',
    describe(numerator),
    describe(denominator),
  ],
  Kw(:final name) => ['keyword', lispName(name)],
  Sym(:final package, :final name) => [
    'symbol',
    package == '#' ? null : lispName(package),
    lispName(name),
  ],
  Char(:final value) => ['character', value],
  final List<Object?> l => ['list', for (final x in l) describe(x)],
  Vec(:final items) => ['vector', for (final x in items) describe(x)],
  Cons(:final car, :final cdr) => ['cons', describe(car), describe(cdr)],
  _ => throw ArgumentError('$v'),
};

void main() {
  // Datum, and its JSON text.
  final vectors = <(Object?, String)>[
    ('text', '"text"'),
    (42, '42'),
    (-7, '-7'),
    (1.5, '1.5'),
    (true, 'true'),
    (null, 'null'),
    (const Kw('value'), r'{"$kw":"value"}'),
    (const Sym('ui-protocol', 'text'), r'{"$sym":"ui-protocol:text"}'),
    (const Sym('#', 'g1'), r'{"$sym":"#:g1"}'),
    (Ratio(1, 3), r'{"$ratio":[1,3]}'),
    (Char('a'), r'{"$char":"a"}'),
    (const Cons(1, 2), r'{"$cons":[1,2]}'),
    (const Vec([1, 'a']), r'{"$vec":[1,"a"]}'),
    (
      [
        1,
        [const Kw('a'), null],
        'x',
      ],
      r'[1,[{"$kw":"a"},null],"x"]',
    ),
    (BigInt.parse('9007199254740992'), r'{"$int":"9007199254740992"}'),
    (
      BigInt.parse('-123456789012345678901234567890'),
      r'{"$int":"-123456789012345678901234567890"}',
    ),
    (const Vec([]), r'{"$vec":[]}'),
  ];

  test('every vector is written as its text and read back', () {
    for (final (datum, text) in vectors) {
      expect(jsonEncode(encodeValue(datum)), text, reason: '$datum');
      expect(
        wireEquals(decodeValue(jsonDecode(text)), datum),
        isTrue,
        reason: text,
      );
    }
  });

  group('the vectors of ui-wire', () {
    final suite = jsonDecode(valuesJson) as Map<String, Object?>;
    List<Map<String, Object?>> rows(String name) => [
      for (final row in suite[name] as List)
        (row as Map).cast<String, Object?>(),
    ];
    // An end in a browser has one kind of number: 2.0 is 2 there.
    Object? is_(Map<String, Object?> row) => switch (row['is']) {
      ['float', final String s] when identical(1, 1.0) => describe(
        double.parse(s),
      ),
      final other => other,
    };

    test('both: read as what they are, and written again', () {
      expect(rows('both'), hasLength(greaterThan(40)));
      for (final row in rows('both')) {
        final json = jsonDecode(row['json'] as String);
        final datum = decodeValue(json);
        expect(describe(datum), is_(row), reason: '${row['json']}');
        expect(encodeValue(datum), json, reason: '${row['json']}');
      }
    });

    test('read: taken, and written in another form', () {
      for (final row in rows('read')) {
        final datum = decodeValue(jsonDecode(row['json'] as String));
        expect(describe(datum), is_(row), reason: '${row['json']}');
        expect(
          describe(decodeValue(encodeValue(datum))),
          is_(row),
          reason: '${row['json']}',
        );
      }
    });

    test('refused: malformed', () {
      for (final row in rows('refused')) {
        // This end looks no symbol up: a class of a package it does not know
        // is refused where a message names it (see message_test).
        if (row['reason'] == 'unknown-symbol') continue;
        expect(row['reason'], 'malformed');
        expect(
          () => decodeValue(jsonDecode(row['json'] as String)),
          throwsA(isA<WireDecodeError>()),
          reason: '${row['json']}',
        );
      }
    });
  });

  test('the empty list is NIL both ways', () {
    expect(decodeValue(<Object?>[]), isNull);
    expect(encodeValue(<Object?>[]), isNull);
    expect(wireEquals(<Object?>[], null), isTrue);
    expect(wireHash(<Object?>[]), wireHash(null));
  });

  test('false is NIL both ways', () {
    expect(decodeValue(false), isNull);
    expect(encodeValue(false), isNull);
    expect(wireEquals([false], [null]), isTrue);
  });

  test('an integer below 2^53 in \$int reads as an int', () {
    expect(decodeValue({r'$int': '12'}), 12);
    expect(encodeValue(BigInt.from(12)), 12);
  });

  test('an object that is no tagged value is malformed', () {
    for (final text in [
      '{"a":1}',
      r'{"$kw":1}',
      r'{"$kw":"a","x":1}',
      r'{"$sym":"noname"}',
      r'{"$int":"12x"}',
      r'{"$ratio":[1]}',
      r'{"$ratio":[1,"a"]}',
      r'{"$char":"ab"}',
      r'{"$cons":[1]}',
      r'{"$vec":1}',
      r'{"$other":1}',
      '{}',
    ]) {
      expect(
        () => decodeValue(jsonDecode(text)),
        throwsA(isA<WireDecodeError>()),
        reason: text,
      );
    }
  });

  test('a datum with no wire form is refused', () {
    expect(() => encodeValue(double.nan), throwsA(isA<WireEncodeError>()));
    expect(() => encodeValue(Object()), throwsA(isA<WireEncodeError>()));
    expect(() => encodeValue({'a': 1}), throwsA(isA<WireEncodeError>()));
  });

  test('equality and hash agree', () {
    expect(const Kw('a'), const Kw('a'));
    expect(const Kw('a').hashCode, const Kw('a').hashCode);
    expect(wireEquals(const Kw('a'), const Sym('keyword', 'a')), isFalse);
    expect(Ratio(1, 3), Ratio(BigInt.one, BigInt.from(3)));
    expect(wireHash([1, null]), wireHash([1, false]));
    expect(wireEquals(const Cons(1, [2]), const Cons(1, [2])), isTrue);
  });
}
