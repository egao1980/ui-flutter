// What a returning view says again, and how much it keeps for that
// (ui-wire 0.12.0, rule 6).
import 'dart:convert';

import 'package:test/test.dart';
import 'package:ui_wire/ui_wire.dart';

void main() {
  late WireView view;
  late MemoryChannel run;

  List<Map<String, Object?>> sent() {
    final out = <Map<String, Object?>>[];
    for (var text = run.receive(); text != null; text = run.receive()) {
      out.add((jsonDecode(text) as Map).cast<String, Object?>());
    }
    return out;
  }

  void tell(Map<String, Object?> message) {
    run.send(jsonEncode(message));
    view.pump();
  }

  void arrive({String id = 'r1'}) {
    final (ours, theirs) = MemoryChannel.pair();
    run = ours;
    view.connect(theirs);
    tell({
      'type': 'welcome',
      'version': [1, 0],
      'run': id,
      'view': 1,
      'class': 'full',
      'commit': 1,
    });
    sent();
    tell({
      'type': 'frame',
      'kind': 'tree',
      'commit': 1,
      'seen': 0,
      'ops': [
        ['create', 1, 'ui-protocol:window', []],
        ['insert', 0, 1, 0],
      ],
      'keys': [
        [1, 'w'],
      ],
    });
  }

  void leave() {
    run.close();
    view.pump();
  }

  Map<Object?, Object?> facts(List<Map<String, Object?>> messages) => {
    for (final m in messages)
      if (m['type'] == 'facts')
        for (final f in (m['facts'] as List).cast<List<Object?>>()) f[0]: f[1],
  };

  setUp(() => view = WireView());

  test('several facts are one message, and are said again as one', () {
    arrive();
    sent();
    view.setFacts([('a', 1), ('b', 2)]);
    expect(sent().map((m) => m['type']), ['facts']);
    leave();
    arrive();
    final again = sent();
    expect(again.where((m) => m['type'] == 'facts'), hasLength(1));
    expect(facts(again), {'a': 1, 'b': 2});
  });

  test('a run that started again gets them too', () {
    arrive();
    view.setFact('a', 1);
    leave();
    arrive(id: 'r2');
    expect(facts(sent()), {'a': 1});
  });

  test('of more than 1024 facts the one reported longest ago goes', () {
    arrive();
    for (var i = 0; i < 1024; i++) {
      view.setFact('f$i', i);
    }
    view
      ..setFact('f0', 'again')
      ..setFact('new', 1);
    leave();
    arrive();
    final again = facts(sent());
    expect(again, hasLength(1024));
    expect(again, containsPair('f0', 'again'));
    expect(again, contains('new'));
    expect(again, isNot(contains('f1')));
  });

  test('a withdrawn fact goes before one that stands', () {
    arrive();
    view.setFact('width', 800);
    for (var i = 0; i < 3000; i++) {
      view
        ..setFact('row$i', i)
        ..setFact('row$i', null);
    }
    leave();
    arrive();
    final again = facts(sent());
    expect(again, hasLength(1024));
    expect(again, containsPair('width', 800));
    expect(again, containsPair('row2999', null));
  });

  test('of more than 1024 notes the one made longest ago goes', () {
    arrive();
    for (var i = 0; i < 1025; i++) {
      view.note(['w', i], {'caret': i});
    }
    expect(view.notes, hasLength(1024));
    expect(view.notes.first.$1, ['w', 1]);
  });

  test('a note made after the return stays, whatever the run says', () {
    arrive();
    view
      ..note(['w'], {'caret': 1})
      ..note(['v'], {'caret': 1});
    leave();
    arrive();
    void record() => tell({
      'type': 'restoration',
      'entries': [
        [
          ['w'],
          ['caret', 40],
        ],
        [
          ['v'],
          ['caret', 40],
        ],
      ],
    });
    record();
    expect(view.notes.map((n) => n.$2['caret']), [1, 1]);
    view.note(['w'], {'caret': 2});
    record();
    expect(view.notes.map((n) => n.$2['caret']), [2, 40]);
  });
}
