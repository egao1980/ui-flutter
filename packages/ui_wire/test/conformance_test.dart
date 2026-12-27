import 'dart:convert';

import 'package:test/test.dart';
import 'package:ui_wire/ui_wire.dart';

import 'package:ui_wire/conformance_scripts.dart';

Map<String, Object?> script(String name) =>
    jsonDecode(viewScripts[name.endsWith('.json') ? name : '$name.json']!)
        as Map<String, Object?>;

/// A harness that changes what the view does, to see the player notice.
class Tampered extends WireViewHarness {
  Tampered(super.setup, {this.failOn});
  final String? failOn;
  @override
  void perform(String op, Map<String, Object?> step) {
    if (op == failOn) throw StateError('the harness broke');
    super.perform(op, step);
  }
}

void main() {
  test('the suite has 37 scripts for the view end, 6 of 1.2 and 5 of 1.3', () {
    expect(viewScripts.length, 37);
    for (final name in viewScripts.keys) {
      expect(script(name)['end'], 'view', reason: name);
    }
  });

  group('view scripts against WireView', () {
    for (final name in viewScripts.keys) {
      test(name, () {
        final report = playScript(script(name), WireViewHarness.new);
        expect(report.failures, isEmpty, reason: report.toString());
      });
    }
  });

  test('a setup says what an event reports, for all classes and per class', () {
    final view = viewFromSetup({
      'reports': [
        ['search', 'text'],
      ],
      'reported': [
        ['ui-protocol:checkbox', 'change', 'checked'],
        ['ui-protocol:text-input', 'change', 'value'],
      ],
    });
    final (ours, theirs) = MemoryChannel.pair();
    view.connect(theirs);
    for (final message in [
      {
        'type': 'welcome',
        'version': [1, 0],
        'run': 'r',
        'view': 1,
        'class': 'full',
        'commit': 1,
      },
      {
        'type': 'frame',
        'kind': 'tree',
        'commit': 1,
        'seen': 0,
        'keys': [
          [1, 'news'],
          [2, 'name'],
          [3, 'other'],
        ],
        'ops': [
          ['create', 1, 'ui-protocol:checkbox', <Object?>[]],
          ['create', 2, 'ui-protocol:text-input', <Object?>[]],
          ['create', 3, 'ui-protocol:slider', <Object?>[]],
          ['insert', 0, 1, 0],
          ['insert', 0, 2, 1],
          ['insert', 0, 3, 2],
        ],
      },
    ]) {
      ours.send(jsonEncode(message));
    }
    view.pump();
    view.fire(['news'], 'change', [true]);
    view.fire(['name'], 'change', ['Ada']);
    view.fire(['name'], 'search', ['A']);
    view.fire(['other'], 'change', [3]);
    expect(view.nodeAt(['news'])!.props, {'checked': true});
    expect(view.nodeAt(['name'])!.props, {'value': 'Ada', 'text': 'A'});
    expect(view.nodeAt(['other'])!.props, isEmpty);
  });

  group('the player', () {
    test('patterns', () {
      final binds = <String, Object?>{};
      expect(matchPattern({r'$any': true}, 5, binds), isTrue);
      expect(
        matchPattern(
          {
            'a': {r'$bind': 'x'},
          },
          {
            'a': [1],
            'b': 2,
          },
          binds,
        ),
        isTrue,
      );
      expect(binds['x'], [1]);
      expect(matchPattern({r'$ref': 'x'}, [1], binds), isTrue);
      expect(matchPattern({r'$ref': 'x'}, [2], binds), isFalse);
      expect(matchPattern({'a': null}, <String, Object?>{}, binds), isTrue);
      expect(matchPattern({'a': 1}, <String, Object?>{}, binds), isFalse);
      expect(matchPattern([1, 2], [1, 2, 3], binds), isFalse);
      expect(matchPattern({'a': 1}, 'text', binds), isFalse);
    });

    test('a wrong expectation fails at its step and stops the script', () {
      final s = script('hello');
      final steps = List<Object?>.of(s['steps'] as List);
      steps.insert(1, {
        'expect': {'type': 'ack'},
      });
      final report = playScript({...s, 'steps': steps}, WireViewHarness.new);
      expect(report.passed, isFalse);
      expect(report.failures.single.step, 1);
      expect(report.failures.single.got, isNull);
    });

    test('an unexpected message fails expect-none', () {
      final report = playScript({
        'name': 'x',
        'end': 'view',
        'steps': [
          {'expect-none': true},
        ],
      }, WireViewHarness.new);
      expect(report.failures.single.step, 0);
      expect((report.failures.single.got as Map)['type'], 'hello');
    });

    test('what a harness throws is the failure of its step', () {
      final s = script('fire-ack');
      final at = (s['steps'] as List).indexWhere(
        (x) => (x as Map)['do'] == 'fire',
      );
      final report = playScript(s, (setup) => Tampered(setup, failOn: 'fire'));
      expect(report.failures.single.step, at);
      expect(report.failures.single.got, contains('the harness broke'));
    });

    test('a step of no known kind fails', () {
      final report = playScript({
        'name': 'x',
        'end': 'view',
        'steps': [
          {'dance': 1},
        ],
      }, WireViewHarness.new);
      expect(report.failures.single.got, contains('no known kind'));
    });

    test('a script for the run end is not played', () {
      final report = playScript({
        'name': 'x',
        'end': 'run',
        'steps': [],
      }, WireViewHarness.new);
      expect(report.passed, isFalse);
    });
  });
}
