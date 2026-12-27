/// The conformance player: plays a script of ui-wire's suite
/// (`tests/conformance/view/*.json`, `1.2/view/`, `1.3/view/` and `gallery/`) against a view end, as the README of
/// ui-wire says under "Running the scripts against an end in another
/// language".
library;

import 'dart:convert';

import 'channel.dart';
import 'values.dart';
import 'view.dart';

/// Owns the end under test and does for the player what does not go over
/// the wire.
abstract interface class ConformanceHarness {
  /// Opens a new channel to the end and returns the suite's end of it. The
  /// view has said `hello` on it before this returns.
  WireChannel connect();

  /// Drops the channel, with no `bye`.
  void breakChannel();

  /// Performs a `do` step other than `break` and `connect`. [step] is the
  /// decoded step.
  void perform(String op, Map<String, Object?> step);

  /// Returns when the end is quiet: it handled what it was sent and wrote
  /// every answer.
  void settle();

  /// The state of the view end, as JSON.
  Map<String, Object?> state();

  /// Releases the end, once, when the script is over.
  void close();
}

/// Makes the harness of a script from its `setup` member.
typedef HarnessFactory = ConformanceHarness Function(
  Map<String, Object?> setup,
);

/// The [WireView] a script's `setup` asks for. What an event reports is said
/// by `reports`, rows of an event and a prop for every class, and by
/// `reported`, rows of a class, an event and a prop; then by [reportedProp].
WireView viewFromSetup(
  Map<String, Object?> setup, {
  String? Function(String nodeClass, String event)? reportedProp,
}) {
  final principal = setup['principal'];
  final reported = {
    for (final row in (setup['reported'] as List?) ?? const [])
      ((row as List)[0] as String, row[1] as String): row[2] as String,
  };
  return WireView(
    id: decodeValue(setup['id']),
    viewClass: (setup['class'] as String?) ?? 'full',
    principal: principal,
    token: setup['token'] as String?,
    pairing: setup['pairing'] as String?,
    minor: setup['minor'] as int?,
    capabilities: setup['catalog'] == null
        ? null
        : {'catalog': setup['catalog']},
    versions: [
      for (final v in (setup['versions'] as List?) ?? const [1]) v as int,
    ],
    reports: {
      for (final pair in (setup['reports'] as List?) ?? const [])
        (pair as List)[0] as String: pair[1] as String,
    },
    reportedProp: (nodeClass, event) =>
        reported[(nodeClass, event)] ?? reportedProp?.call(nodeClass, event),
  );
}

/// The harness of a [WireView] over a memory channel: every `do` is a call.
class WireViewHarness implements ConformanceHarness {
  WireViewHarness(Map<String, Object?> setup) : view = viewFromSetup(setup);

  final WireView view;
  WireChannel? _suiteEnd;

  @override
  WireChannel connect() {
    final (ours, theirs) = MemoryChannel.pair();
    _suiteEnd = ours;
    view.connect(theirs);
    return ours;
  }

  @override
  void breakChannel() => _suiteEnd?.close();

  @override
  void perform(String op, Map<String, Object?> step) {
    List<Object?> path() => decodeValue(step['path']) as List<Object?>;
    switch (op) {
      case 'fire':
        view.fire(
          path(),
          step['event'] as String,
          (decodeValue(step['payload']) as List<Object?>?) ?? const [],
        );
      case 'drop':
        final payload = decodeValue(step['payload']) as List<Object?>;
        view.drop(decodeValue(step['source']) as List<Object?>, path(), [
          payload.first,
          payload.elementAtOrNull(1) ?? const Kw('on'),
          payload.elementAtOrNull(2),
        ]);
      case 'resend':
        view.resend(step['id'] as int);
      case 'note':
        final flat = step['data'] as List;
        view.note(path(), {
          for (var i = 0; i < flat.length; i += 2)
            flat[i] as String: decodeValue(flat[i + 1]),
        });
      case 'fact':
        view.setFact(decodeValue(step['name']), decodeValue(step['value']));
      case 'close':
        view.close();
      default:
        throw UnsupportedError('no do step $op for a view end');
    }
  }

  @override
  void settle() {
    view.pump();
  }

  @override
  Map<String, Object?> state() => view.state();

  @override
  void close() {}
}

/// One step that failed. [got] is the message or the state as JSON; for an
/// `expect` null when nothing came and `closed` when the channel is closed;
/// a string, the text of the error, when the harness threw or the step is
/// of no known kind.
final class ConformanceFailure {
  const ConformanceFailure(this.step, this.expected, this.got);

  /// The index of the step, from 0.
  final int step;
  final Object? expected;
  final Object? got;
  @override
  String toString() =>
      'step $step: expected ${jsonEncode(expected)}, got ${jsonEncode(got)}';
}

/// What became of a script.
final class ConformanceReport {
  const ConformanceReport(this.script, this.failures);
  final String script;
  final List<ConformanceFailure> failures;
  bool get passed => failures.isEmpty;
  @override
  String toString() =>
      passed ? '$script: passed' : '$script: ${failures.join('; ')}';
}

/// Whether [value] matches [pattern], both JSON trees. `{"$any": true}`
/// matches anything; `{"$bind": "x"}` matches and remembers; `{"$ref": "x"}`
/// is the remembered value; `null` also matches a key that is not there; an
/// array matches in full; keys the pattern leaves out are not compared.
bool matchPattern(Object? pattern, Object? value, Map<String, Object?> binds) {
  if (pattern is Map) {
    if (pattern.length == 1) {
      if (pattern.containsKey(r'$any')) return true;
      if (pattern.containsKey(r'$bind')) {
        binds[pattern[r'$bind'] as String] = value;
        return true;
      }
      if (pattern.containsKey(r'$ref')) {
        return _same(binds[pattern[r'$ref']], value);
      }
    }
    if (value is! Map) return false;
    for (final e in pattern.entries) {
      if (!matchPattern(e.value, value[e.key], binds)) return false;
    }
    return true;
  }
  if (pattern is List) {
    if (value is! List || value.length != pattern.length) return false;
    for (var i = 0; i < pattern.length; i++) {
      if (!matchPattern(pattern[i], value[i], binds)) return false;
    }
    return true;
  }
  return pattern == value;
}

bool _same(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && _same(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_same(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// The message with each `{"$ref": "x"}` replaced by the remembered value.
Object? _substitute(Object? tree, Map<String, Object?> binds) {
  if (tree is Map) {
    if (tree.length == 1 && tree.containsKey(r'$ref')) {
      return binds[tree[r'$ref']];
    }
    return {for (final e in tree.entries) e.key: _substitute(e.value, binds)};
  }
  if (tree is List) return [for (final x in tree) _substitute(x, binds)];
  return tree;
}

/// The node of a state's `tree` at a key path, or null.
Map<String, Object?>? _nodeAt(Object? tree, List<Object?> path) {
  var level = tree as List? ?? const [];
  Map<String, Object?>? found;
  for (final key in path) {
    found = null;
    for (final n in level) {
      if (n is Map && _same(n['key'], key)) {
        found = n.cast<String, Object?>();
        break;
      }
    }
    if (found == null) return null;
    level = found['children'] as List? ?? const [];
  }
  return found;
}

Object? _prop(Map<String, Object?> node, String prop) {
  final flat = node['props'] as List? ?? const [];
  for (var i = 0; i + 1 < flat.length; i += 2) {
    if (flat[i] == prop) return flat[i + 1];
  }
  return null;
}

/// Plays one script (the decoded JSON of a `view/*.json` file) against the
/// end [makeHarness] makes. Stops at the first step that fails. Nothing a
/// harness does is thrown: it is the failure of its step.
ConformanceReport playScript(
  Map<String, Object?> script,
  HarnessFactory makeHarness,
) {
  final name = (script['name'] as String?) ?? '?';
  final steps = (script['steps'] as List?) ?? const [];
  final binds = <String, Object?>{};
  ConformanceReport fail(int i, Object? expected, Object? got) =>
      ConformanceReport(name, [ConformanceFailure(i, expected, got)]);

  if (script['end'] != 'view') {
    return fail(-1, 'a script for the view end', script['end']);
  }
  final ConformanceHarness harness;
  WireChannel channel;
  try {
    harness = makeHarness(
      ((script['setup'] as Map?) ?? const {}).cast<String, Object?>(),
    );
    channel = harness.connect();
    harness.settle();
  } catch (e) {
    return fail(-1, 'a view end that says hello', '$e');
  }
  try {
    for (var i = 0; i < steps.length; i++) {
      final step = (steps[i] as Map).cast<String, Object?>();
      try {
        if (step.containsKey('send')) {
          final message = step['send'];
          final text = message is String
              ? message
              : jsonEncode(_substitute(message, binds));
          if (channel.isOpen) channel.send(text);
        } else if (step.containsKey('expect')) {
          final text = channel.receive();
          if (text == null) {
            return fail(i, step['expect'], channel.isEof ? 'closed' : null);
          }
          final got = jsonDecode(text);
          if (!matchPattern(step['expect'], got, binds)) {
            return fail(i, step['expect'], got);
          }
        } else if (step.containsKey('expect-none')) {
          final text = channel.receive();
          if (text != null) return fail(i, null, jsonDecode(text));
        } else if (step.containsKey('expect-closed')) {
          final text = channel.receive();
          if (text != null) return fail(i, 'closed', jsonDecode(text));
          if (channel.isOpen) return fail(i, 'closed', null);
        } else if (step.containsKey('do')) {
          final op = step['do'] as String;
          switch (op) {
            case 'break':
              harness.breakChannel();
            case 'connect':
              channel = harness.connect();
            default:
              harness.perform(op, step);
          }
        } else if (step.containsKey('state')) {
          final want = (step['state'] as Map).cast<String, Object?>();
          final state = harness.state();
          for (final e in want.entries) {
            switch (e.key) {
              case 'values':
                for (final v in e.value as List) {
                  final [path, prop, pattern] = v as List;
                  final node = _nodeAt(state['tree'], path as List);
                  if (node == null ||
                      !matchPattern(
                        pattern,
                        _prop(node, prop as String),
                        binds,
                      )) {
                    return fail(i, {
                      'values': [v],
                    }, state);
                  }
                }
              case 'missing':
                for (final path in e.value as List) {
                  if (_nodeAt(state['tree'], path as List) != null) {
                    return fail(i, {
                      'missing': [path],
                    }, state);
                  }
                }
              default:
                if (!matchPattern(e.value, state[e.key], binds)) {
                  return fail(i, {e.key: e.value}, state);
                }
            }
          }
        } else {
          return fail(
            i,
            'a step of a known kind',
            'a step of no known kind: ${step.keys.join(', ')}',
          );
        }
        harness.settle();
      } catch (e) {
        return fail(i, step, '$e');
      }
    }
    return ConformanceReport(name, const []);
  } finally {
    try {
      harness.close();
    } catch (_) {}
  }
}
