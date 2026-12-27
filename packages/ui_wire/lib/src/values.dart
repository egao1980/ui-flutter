/// Wire values: the one table by which Lisp data travels as JSON
/// (ui-wire 1.0, "Wire values").
///
/// | Lisp | JSON | Dart |
/// |------|------|------|
/// | string | string | [String] |
/// | integer below 2^53 | number | [int] |
/// | other integer | `{"$int":"…"}` | [BigInt] |
/// | float | number | [double] |
/// | ratio | `{"$ratio":[n,d]}` | [Ratio] |
/// | `T` | `true` | `true` |
/// | `NIL` | `null` (`false` also decodes to it) | `null` |
/// | keyword | `{"$kw":"name"}` | [Kw] |
/// | other symbol | `{"$sym":"package:name"}` | [Sym] |
/// | character | `{"$char":"c"}` | [Char] |
/// | proper list | array | [List]; the empty one is `NIL` |
/// | dotted pair | `{"$cons":[car,cdr]}` | [Cons] |
/// | vector | `{"$vec":[…]}` | [Vec] |
library;

/// A value or a message that could not be read. [reason] is `malformed`.
class WireDecodeError implements Exception {
  WireDecodeError(this.text, {this.source, this.reason = 'malformed'});
  final String reason;
  final String text;
  final Object? source;
  @override
  String toString() => 'ui_wire: $reason: $text';
}

/// A datum with no wire form. [reason] is `no-wire-form`.
class WireEncodeError implements Exception {
  WireEncodeError(this.text, {this.datum, this.reason = 'no-wire-form'});
  final String reason;
  final String text;
  final Object? datum;
  @override
  String toString() => 'ui_wire: $reason: $text';
}

/// A Lisp keyword, by its wire name (`value` for `:value`).
final class Kw {
  const Kw(this.name);
  final String name;
  @override
  bool operator ==(Object other) => other is Kw && other.name == name;
  @override
  int get hashCode => Object.hash(Kw, name);
  @override
  String toString() => ':$name';
}

/// A Lisp symbol that is no keyword, by the wire names of its package and
/// itself. An uninterned symbol has the package `#`.
final class Sym {
  const Sym(this.package, this.name);

  /// Reads `package:name`. The package ends at the first colon.
  factory Sym.parse(String text) {
    final i = text.indexOf(':');
    if (i <= 0 || i == text.length - 1) {
      throw WireDecodeError('not a symbol name: $text', source: text);
    }
    return Sym(text.substring(0, i), text.substring(i + 1));
  }

  final String package;
  final String name;

  /// `package:name`, as it is written.
  String get wireName => '$package:$name';

  @override
  bool operator ==(Object other) =>
      other is Sym && other.package == package && other.name == name;
  @override
  int get hashCode => Object.hash(Sym, package, name);
  @override
  String toString() => wireName;
}

/// A Lisp ratio. Numerator and denominator are [int] or [BigInt].
/// [Ratio.reduced] makes one in lowest terms, as Lisp has them.
final class Ratio {
  Ratio(this.numerator, this.denominator) {
    if (!_isInteger(numerator) || !_isInteger(denominator)) {
      throw ArgumentError('a ratio is made of integers');
    }
  }
  final Object numerator;
  final Object denominator;

  /// The number [n] / [d], [d] not zero: a [Ratio] in lowest terms with a
  /// denominator above 0, or an integer when [d] divides [n].
  static Object reduced(Object n, Object d) {
    var a = _big(n);
    var b = _big(d);
    if (b.isNegative) {
      a = -a;
      b = -b;
    }
    final g = a.gcd(b);
    a ~/= g;
    b ~/= g;
    return b == BigInt.one
        ? _normalInteger(a)
        : Ratio(_normalInteger(a), _normalInteger(b));
  }

  @override
  bool operator ==(Object other) =>
      other is Ratio &&
      _big(other.numerator) == _big(numerator) &&
      _big(other.denominator) == _big(denominator);
  @override
  int get hashCode => Object.hash(Ratio, _big(numerator), _big(denominator));
  @override
  String toString() => '$numerator/$denominator';
}

/// A Lisp character: one code point.
final class Char {
  Char(this.value) {
    if (value.runes.length != 1) {
      throw ArgumentError('a character is one code point');
    }
  }
  final String value;
  @override
  bool operator ==(Object other) => other is Char && other.value == value;
  @override
  int get hashCode => Object.hash(Char, value);
  @override
  String toString() => '#\\$value';
}

/// A dotted pair, or the head of an improper list.
final class Cons {
  const Cons(this.car, this.cdr);
  final Object? car;
  final Object? cdr;
  @override
  bool operator ==(Object other) =>
      other is Cons && wireEquals(other.car, car) && wireEquals(other.cdr, cdr);
  @override
  int get hashCode => Object.hash(Cons, wireHash(car), wireHash(cdr));
  @override
  String toString() => '($car . $cdr)';
}

/// A Lisp vector that is not a string.
final class Vec {
  const Vec(this.items);
  final List<Object?> items;
  @override
  bool operator ==(Object other) =>
      other is Vec && wireEquals(other.items, items);
  @override
  int get hashCode => Object.hash(Vec, wireHash(items));
  @override
  String toString() => '#$items';
}

/// Integers at or beyond this magnitude travel as `$int`.
const int _limit = 9007199254740992; // 2^53

/// The longest `$int` an end reads (json-protocol's bound on number length).
const int maxIntDigits = 4300;

final RegExp _decimal = RegExp(r'^-?[0-9]+$');

bool _isInteger(Object? x) => x is int || x is BigInt;
BigInt _big(Object x) => x is BigInt ? x : BigInt.from(x as int);

/// The datum a JSON tree (as `jsonDecode` gives it) stands for.
/// Throws [WireDecodeError] for a tree that is no wire value.
Object? decodeValue(Object? json) {
  if (json == null || json is String) return json;
  if (json is bool) return json ? true : null;
  if (json is num) {
    if (json is double && (json.isNaN || json.isInfinite)) {
      throw WireDecodeError('a number with no wire form', source: json);
    }
    return json;
  }
  if (json is List) {
    return json.isEmpty ? null : [for (final x in json) decodeValue(x)];
  }
  if (json is Map) {
    if (json.length != 1) {
      throw WireDecodeError('an object that is no tagged value', source: json);
    }
    final tag = json.keys.first;
    final body = json.values.first;
    switch (tag) {
      case r'$kw':
        if (body is String) return Kw(body);
      case r'$sym':
        if (body is String) return Sym.parse(body);
      case r'$int':
        if (body is String &&
            body.length <= maxIntDigits &&
            _decimal.hasMatch(body)) {
          return _normalInteger(BigInt.parse(body));
        }
      case r'$ratio':
        if (body is List && body.length == 2) {
          final n = decodeValue(body[0]);
          final d = decodeValue(body[1]);
          if (n != null &&
              d != null &&
              _isInteger(n) &&
              _isInteger(d) &&
              _big(d) != BigInt.zero) {
            return Ratio.reduced(n, d);
          }
        }
      case r'$char':
        if (body is String && body.runes.length == 1) return Char(body);
      case r'$cons':
        if (body is List && body.length == 2) {
          final car = decodeValue(body[0]);
          return switch (decodeValue(body[1])) {
            null => [car],
            final List<Object?> rest => [car, ...rest],
            final cdr => Cons(car, cdr),
          };
        }
      case r'$vec':
        if (body is List) return Vec([for (final x in body) decodeValue(x)]);
    }
    throw WireDecodeError('an object that is no tagged value', source: json);
  }
  throw WireDecodeError('not a wire value', source: json);
}

Object _normalInteger(BigInt n) {
  if (n.isValidInt) {
    final i = n.toInt();
    if (i < _limit && i > -_limit) return i;
  }
  return n;
}

/// The JSON tree (for `jsonEncode`) of a datum.
/// `false` is written as `null`. Throws [WireEncodeError] for a datum with
/// no wire form.
Object? encodeValue(Object? datum) {
  if (datum == null || datum is String) return datum;
  if (datum is bool) return datum ? true : null;
  if (datum is int) {
    if (datum >= _limit || datum <= -_limit) return {r'$int': datum.toString()};
    return datum;
  }
  if (datum is double) {
    if (datum.isNaN || datum.isInfinite) {
      throw WireEncodeError('NaN and infinity have no wire form', datum: datum);
    }
    return datum;
  }
  if (datum is BigInt) {
    final n = _normalInteger(datum);
    return n is int ? n : {r'$int': datum.toString()};
  }
  if (datum is List) {
    return datum.isEmpty ? null : [for (final x in datum) encodeValue(x)];
  }
  if (datum is Kw) return {r'$kw': datum.name};
  if (datum is Sym) return {r'$sym': datum.wireName};
  if (datum is Ratio) {
    return {
      r'$ratio': [encodeValue(datum.numerator), encodeValue(datum.denominator)],
    };
  }
  if (datum is Char) return {r'$char': datum.value};
  if (datum is Cons) {
    return {
      r'$cons': [encodeValue(datum.car), encodeValue(datum.cdr)],
    };
  }
  if (datum is Vec) {
    return {
      r'$vec': [for (final x in datum.items) encodeValue(x)],
    };
  }
  throw WireEncodeError('${datum.runtimeType} has no wire form', datum: datum);
}

/// Whether two data are the same wire value: lists element by element,
/// numbers by `==`, `false` and the empty list as `null`.
bool wireEquals(Object? a, Object? b) {
  if (a == false || a is List && a.isEmpty) a = null;
  if (b == false || b is List && b.isEmpty) b = null;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!wireEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (_isInteger(a) && _isInteger(b)) return _big(a!) == _big(b!);
  return a == b;
}

/// A hash that agrees with [wireEquals].
int wireHash(Object? a) {
  if (a == null || a == false || a is List && a.isEmpty) return 0;
  if (a is List) return Object.hashAll([for (final x in a) wireHash(x)]);
  if (a is BigInt) {
    final n = _normalInteger(a);
    return n.hashCode;
  }
  return a.hashCode;
}
