import 'dart:convert';

import 'package:test/test.dart';
import 'package:ui_wire/ui_wire.dart';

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
    (<Object?>[], '[]'),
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
