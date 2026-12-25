import 'dart:convert';

import 'package:test/test.dart';
import 'package:ui_wire/ui_wire.dart';

import 'package:ui_wire/conformance_scripts.dart';

void main() {
  final protocol = jsonDecode(protocolJson) as Map<String, Object?>;

  test('the message table is the one of protocol.json', () {
    final theirs = protocol['messages'] as List;
    expect(wireMessageTypes.length, theirs.length);
    for (var i = 0; i < theirs.length; i++) {
      final m = theirs[i] as Map;
      final mine = wireMessageTypes[i];
      expect(mine.type, m['type']);
      expect(mine.direction, m['direction'], reason: mine.type);
      expect(mine.required, m['required'], reason: mine.type);
      expect(mine.optional, m['optional'], reason: mine.type);
    }
    expect(wireReservedTypes, protocol['reserved']);
    expect(wireVersion, protocol['version']);
  });

  test('the view admission table is the one of protocol.json', () {
    final theirs = [
      for (final r in protocol['admission'] as List)
        if ((r as List)[0] == 'view') r.sublist(1),
    ];
    expect(viewAdmissionTable, theirs);
    expect(viewAdmissionTable.length, 68);
    expect((protocol['admission'] as List).length, 119);
  });

  test(
    'every state has a verdict for every message, unknown and malformed',
    () {
      final whats = [
        for (final m in wireMessageTypes) m.type,
        'unknown',
        'malformed',
      ];
      for (final state in WireLink.values) {
        for (final what in whats) {
          expect(
            viewAdmissionTable
                .where((r) => r[0] == state.name && r[1] == what)
                .length,
            1,
            reason: '${state.name} $what',
          );
        }
      }
      expect(viewVerdict('connected', 'frame').action, Admission.handle);
      expect(viewVerdict('connected', 'hello'), (
        action: Admission.notice,
        reason: 'unknown-message',
      ));
      expect(viewVerdict('connected', 'welcome'), (
        action: Admission.notice,
        reason: 'malformed',
      ));
      expect(viewVerdict('away', 'frame').action, Admission.drop);
      expect(viewVerdict('no-such-state', 'frame').action, Admission.drop);
    },
  );

  test('a message is written as type, required keys, optional keys', () {
    expect(
      encodeMessage('hello', {
        'token': 't',
        'class': 'full',
        'versions': [1],
        'view': null,
      }),
      '{"type":"hello","versions":[1],"class":"full","token":"t"}',
    );
    expect(
      encodeMessage('ack', {'results': 0, 'commit': 3}),
      '{"type":"ack","commit":3,"results":0}',
    );
    expect(encodeMessage('bye'), '{"type":"bye"}');
    expect(() => encodeMessage('events'), throwsA(isA<WireEncodeError>()));
    expect(() => encodeMessage('nope'), throwsA(isA<WireEncodeError>()));
  });

  test('an event is written in key order, with no empty payload', () {
    expect(
      jsonEncode(encodeEvent(id: 1, commit: 2, handle: 3, event: 'press')),
      '{"id":1,"commit":2,"handle":3,"event":"press"}',
    );
    expect(
      jsonEncode(
        encodeEvent(
          id: 4,
          handle: 3,
          event: 'change',
          payload: ['a'],
          queued: true,
        ),
      ),
      '{"id":4,"handle":3,"event":"change","payload":["a"],"queued":true}',
    );
  });

  test('a frame is read into ops, keys and rules', () {
    final m = decodeMessage(
      '{"type":"frame","kind":"tree","commit":1,"seen":0,'
      '"ops":[["create",1,"ui-protocol:text",["content",{"\$kw":"a"}]],["insert",0,1,0]],'
      '"keys":[[1,"k"]],"rules":[{"handle":1,"event":"press","offline":"drop","rate":3}],'
      '"later":true}',
    ) as WireMessage;
    final ops = m['ops'] as List;
    expect((ops[0] as CreateOp).props, {'content': const Kw('a')});
    expect((ops[1] as InsertOp).parent, 0);
    expect((m['keys'] as List).single, (1, 'k'));
    expect((m['rules'] as List).cast<OfflineRule>().single.toJson(), {
      'handle': 1,
      'event': 'press',
      'offline': 'drop',
    });
    expect(m.has('later'), isFalse);
    expect(m.has('from'), isFalse);
  });

  test(
    'what is no message of its type is malformed, an unknown type is unknown',
    () {
      expect(decodeMessage('not json'), isA<MalformedInbound>());
      expect(decodeMessage('[1]'), isA<MalformedInbound>());
      expect(decodeMessage('{"type":1}'), isA<MalformedInbound>());
      expect(
        decodeMessage('{"type":"frame","kind":"tree"}'),
        isA<MalformedInbound>(),
      );
      expect(
        decodeMessage(
          '{"type":"frame","kind":"odd","commit":1,"seen":0,"ops":[]}',
        ),
        isA<MalformedInbound>(),
      );
      expect(
        decodeMessage(
          '{"type":"frame","kind":"ops","commit":1,"seen":0,"ops":[["nop"]]}',
        ),
        isA<MalformedInbound>(),
      );
      expect(
        decodeMessage(
          '{"type":"frame","kind":"ops","commit":1,"seen":0,"ops":[["set",1,"p",{"x":1}]]}',
        ),
        isA<MalformedInbound>(),
      );
      expect(
        decodeMessage('{"type":"ping"}', maxSize: 5),
        isA<MalformedInbound>(),
      );
      for (final t in ['call', 'module', 'whatever']) {
        expect((decodeMessage('{"type":"$t"}') as UnknownInbound).type, t);
      }
    },
  );

  test('a class of a package the view does not know is malformed', () {
    const text =
        '{"type":"frame","kind":"tree","commit":1,"seen":0,"ops":[["create",1,"other:thing",[]]]}';
    expect(
      decodeMessage(text, packages: {'ui-protocol'}),
      isA<MalformedInbound>(),
    );
    expect(decodeMessage(text, packages: {'other'}), isA<WireMessage>());
    expect(decodeMessage(text), isA<WireMessage>());
  });
}
