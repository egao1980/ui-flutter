import 'dart:convert';

import 'package:test/test.dart';
import 'package:ui_wire/ui_wire.dart';

const welcome =
    '{"type":"welcome","version":[1,0],"run":"r1","view":1,"class":"full","commit":1}';
const tree =
    '{"type":"frame","kind":"tree","commit":1,"seen":0,"ops":['
    '["create",1,"ui-protocol:window",["title","T"]],'
    '["create",2,"ui-protocol:text-input",["value",""]],'
    '["create",3,"ui-protocol:button",["label","Go"]],'
    '["insert",1,2,0],["insert",1,3,1],["insert",0,1,0]],'
    '"keys":[[1,"w"],[2,"name"],[3,"go"]],'
    '"rules":[{"handle":3,"event":"press","offline":"block"}]}';

(WireView, WireChannel) connected({
  Map<String, String> reports = const {'change': 'value'},
}) {
  final (suite, theirs) = MemoryChannel.pair();
  final view = WireView(reports: reports)..connect(theirs);
  suite.receive();
  suite.send(welcome);
  suite.send(tree);
  view.pump();
  suite.receive(); // the ack
  return (view, suite);
}

void main() {
  test('fire says what became of the event', () {
    final (view, suite) = connected();
    expect(view.fire(['w', 'name'], 'change', ['A']).toString(), 'sent 1');
    expect(view.nodeAt(['w', 'name'])!.props['value'], 'A');
    suite.close();
    view.pump();
    expect(view.link, WireLink.away);
    expect(view.fire(['w', 'go'], 'press').status, 'blocked');
    expect(view.fire(['w', 'name'], 'change', ['B']).toString(), 'queued 2');
    expect(view.outbox, [2]);
    expect(
      () => view.fire(['w', 'nope'], 'press'),
      throwsA(isA<WireError>().having((e) => e.reason, 'reason', 'missing')),
    );
  });

  test('a renderer fires on the node it holds, also one with no key', () {
    final (suite, theirs) = MemoryChannel.pair();
    final view = WireView()..connect(theirs);
    suite.send(welcome);
    suite.send(
      '{"type":"frame","kind":"tree","commit":1,"seen":0,"ops":['
      '["create",1,"ui-protocol:button",["label","a"]],'
      '["create",2,"ui-protocol:button",["label","b"]],'
      '["insert",0,1,0],["insert",0,2,1]]}',
    );
    view.pump();
    while (suite.receive() != null) {}
    final second = view.node(2)!;
    expect(view.fireNode(second, 'click').toString(), 'sent 1');
    expect((jsonDecode(suite.receive()!) as Map)['events'], [
      {'id': 1, 'commit': 1, 'handle': 2, 'event': 'click'},
    ]);
    suite.send(
      '{"type":"frame","kind":"ops","commit":2,"from":1,"seen":1,"ops":[["destroy",2]]}',
    );
    view.pump();
    expect(
      () => view.fireNode(second, 'click'),
      throwsA(isA<WireError>().having((e) => e.reason, 'reason', 'missing')),
    );
  });

  test('a node counts what the run set, also to an equal value', () {
    final (view, suite) = connected();
    final go = view.nodeAt(['w', 'go'])!;
    expect(go.timesSet('label'), 0);
    for (final commit in [2, 3]) {
      suite.send(
        '{"type":"frame","kind":"ops","commit":$commit,"from":${commit - 1},'
        '"seen":0,"ops":[["set",3,"label","Go"]]}',
      );
    }
    view.pump();
    expect(go.timesSet('label'), 2);
    expect(go.timesSet('enabled'), 0);
  });

  test('a detached view fires nothing', () {
    final (view, _) = connected();
    view.close();
    expect(
      () => view.fire(['w', 'go'], 'press'),
      throwsA(isA<WireError>().having((e) => e.reason, 'reason', 'detached')),
    );
  });

  test('a send on a channel that broke queues the event', () {
    final (view, suite) = connected();
    suite.close(); // the view has not pumped: it still thinks it is connected
    expect(view.fire(['w', 'name'], 'change', ['A']).status, 'queued');
    expect(view.link, WireLink.away);
  });

  test('the prop an event reports can come from a function of the class', () {
    final (suite, theirs) = MemoryChannel.pair();
    final view = WireView(
      reportedProp: (cls, event) =>
          cls == 'ui-protocol:text-input' && event == 'change' ? 'value' : null,
    )..connect(theirs);
    suite.send(welcome);
    suite.send(tree);
    view.pump();
    view.fire(['w', 'name'], 'change', ['A']);
    view.fire(['w', 'go'], 'change', ['A']);
    expect(view.nodeAt(['w', 'name'])!.props['value'], 'A');
    expect(view.nodeAt(['w', 'go'])!.props.containsKey('value'), isFalse);
  });

  test('changes are told once: the touched handles and a replaced tree', () {
    final (view, suite) = connected();
    expect(view.takeChanges().replaced, isTrue);
    final none = view.takeChanges();
    expect(none.touched, isEmpty);
    expect(none.replaced, isFalse);
    suite.send(
      '{"type":"frame","kind":"ops","commit":2,"from":1,"seen":0,'
      '"ops":[["set",3,"label","Stop"],["destroy",2]]}',
    );
    var calls = 0;
    view.onChange = () => calls++;
    view.pump();
    expect(calls, 1);
    final changes = view.takeChanges();
    expect(changes.replaced, isFalse);
    expect(changes.touched, containsAll([3, 1]));
    expect(view.node(2), isNull);
    expect(view.tree.single.children.single.props['label'], 'Stop');
  });

  test('an op on a handle the view lacks is malformed and changes nothing', () {
    final (view, suite) = connected();
    suite.send(
      '{"type":"frame","kind":"ops","commit":2,"from":1,"seen":0,'
      '"ops":[["set",3,"label","Stop"],["set",9,"label","x"]]}',
    );
    view.pump();
    expect(jsonDecode(suite.receive()!), {
      'type': 'error',
      'reason': 'malformed',
    });
    expect(view.commit, 1);
    expect(view.node(3)!.props['label'], 'Go');
  });

  test('a refusal is kept, and retry says hello again with other majors', () {
    final (suite, theirs) = MemoryChannel.pair();
    final view = WireView(versions: [2])..connect(theirs);
    suite.receive();
    suite.send('{"type":"refused","reason":"version","versions":[1]}');
    view.pump();
    expect(view.link, WireLink.detached);
    expect(view.refusal!['versions'], [1]);
    view.retry([1]);
    expect(jsonDecode(suite.receive()!), {
      'type': 'hello',
      'versions': [1],
      'class': 'full',
      'minor': 3,
    });
    expect(view.link, WireLink.connecting);
    expect(view.refusal, isNull);
  });

  test('the run\'s restoration record is kept', () {
    final (view, suite) = connected();
    suite.send(
      '{"type":"restoration","entries":[[["w","name"],["scroll",12]]]}',
    );
    view.pump();
    final (path, state) = view.restoration.single;
    expect(path, ['w', 'name']);
    expect(state, {'scroll': 12});
    expect(suite.receive(), isNull);
  });

  test(
    'a memory channel tells its peer of a message and of the close',
    () async {
      final (a, b) = MemoryChannel.pair();
      var woke = 0;
      b.onActivity = () => woke++;
      a.send('x');
      await null;
      expect(woke, 1);
      a.close();
      await null;
      expect(woke, 2);
      expect(b.isEof, isFalse);
      expect(b.receive(), 'x');
      expect(b.isEof, isTrue);
      expect(() => b.send('y'), throwsA(isA<WireChannelClosed>()));
    },
  );
}
