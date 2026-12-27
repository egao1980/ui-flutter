/// Messages of wire version 1.3: the table, reading and writing.
library;

import 'dart:convert';

import 'values.dart';

/// Where a child of a `constrained` container goes, in its container.
typedef WirePlace = ({int left, int top, int width, int height});

/// The wire version this end speaks: `[major, minor]`.
const List<int> wireVersion = [1, 3];

/// One row of the message table.
final class MessageSpec {
  const MessageSpec(this.type, this.direction, this.required, this.optional);
  final String type;

  /// `to-run`, `to-view` or `both`.
  final String direction;
  final List<String> required;
  final List<String> optional;
}

/// The message table, in the order of `protocol.json`.
const List<MessageSpec> wireMessageTypes = [
  MessageSpec(
    'hello',
    'to-run',
    ['versions'],
    [
      'view',
      'class',
      'root',
      'principal',
      'commit',
      'run',
      'token',
      'capabilities',
      'minor',
      'pairing',
    ],
  ),
  MessageSpec('events', 'to-run', ['events'], []),
  MessageSpec('ack', 'to-run', [], ['commit', 'results']),
  MessageSpec('resync', 'to-run', [], ['commit']),
  MessageSpec('facts', 'to-run', ['facts'], []),
  MessageSpec('bye', 'to-run', [], []),
  MessageSpec(
    'welcome',
    'to-view',
    ['version', 'run', 'view', 'class', 'commit'],
    ['root', 'credential', 'expires', 'assets'],
  ),
  MessageSpec('refused', 'to-view', ['reason'], ['versions', 'text']),
  MessageSpec(
    'frame',
    'to-view',
    ['kind', 'commit', 'ops', 'seen'],
    ['from', 'keys', 'rules', 'classes'],
  ),
  MessageSpec('results', 'to-view', ['results'], []),
  MessageSpec('link', 'to-view', ['link'], ['reason']),
  MessageSpec('layout', 'to-view', ['commit', 'rectangles'], []),
  MessageSpec('restoration', 'both', ['entries'], ['replace']),
  MessageSpec('ping', 'both', [], ['n']),
  MessageSpec('pong', 'both', [], ['n']),
  MessageSpec('error', 'both', ['reason'], ['of', 'text']),
];

/// Types a later minor may add. A 1.0 end answers them `unknown-message`.
const List<String> wireReservedTypes = [
  'call',
  'reply',
  'cancel',
  'module',
  'bulk',
];

MessageSpec? _spec(String type) {
  for (final s in wireMessageTypes) {
    if (s.type == type) return s;
  }
  return null;
}

/// The keys of an event object, in the order they are written.
const List<String> _eventKeys = [
  'id',
  'commit',
  'handle',
  'event',
  'payload',
  'queued',
  'saw',
  'source',
];

/// The text of a message: `type`, the required keys, then the optional keys
/// that are there, each group in the table's order. [fields] holds JSON
/// trees (wire values already encoded). An optional key that is null is not
/// written.
String encodeMessage(String type, [Map<String, Object?> fields = const {}]) {
  final spec = _spec(type);
  if (spec == null) {
    throw WireEncodeError(
      'no message type $type',
      datum: type,
      reason: 'malformed',
    );
  }
  final out = <String, Object?>{'type': type};
  for (final k in spec.required) {
    if (!fields.containsKey(k)) {
      throw WireEncodeError(
        '$type lacks $k',
        datum: fields,
        reason: 'malformed',
      );
    }
    out[k] = fields[k];
  }
  for (final k in spec.optional) {
    final v = fields[k];
    if (v != null) out[k] = v;
  }
  return jsonEncode(out);
}

/// One event as its JSON object. [payload] is wire data, [source] the handle
/// of the node a drop drags (1.2).
Map<String, Object?> encodeEvent({
  required int id,
  required int handle,
  required String event,
  int? commit,
  List<Object?> payload = const [],
  bool queued = false,
  int? source,
}) {
  final all = <String, Object?>{
    'id': id,
    'commit': commit,
    'handle': handle,
    'event': event,
    'payload': payload.isEmpty ? null : encodeValue(payload),
    'queued': queued ? true : null,
    'source': source,
  };
  return {
    for (final k in _eventKeys)
      if (all[k] != null) k: all[k],
  };
}

/// An op of a frame.
sealed class WireOp {
  const WireOp();
}

final class CreateOp extends WireOp {
  const CreateOp(this.handle, this.nodeClass, this.props);
  final int handle;

  /// The class's wire name, `package:name`.
  final String nodeClass;

  /// Prop name to datum, in the op's order.
  final Map<String, Object?> props;
}

final class SetOp extends WireOp {
  const SetOp(this.handle, this.prop, this.value);
  final int handle;
  final String prop;
  final Object? value;
}

final class InsertOp extends WireOp {
  const InsertOp(this.parent, this.child, this.index);
  final int parent;
  final int child;
  final int index;
}

final class RemoveOp extends WireOp {
  const RemoveOp(this.parent, this.child);
  final int parent;
  final int child;
}

final class DestroyOp extends WireOp {
  const DestroyOp(this.handle);
  final int handle;
}

/// One row of a frame's offline table.
final class OfflineRule {
  const OfflineRule(this.handle, this.event, this.offline);
  final int handle;
  final String event;

  /// `queue`, `drop` or `block`.
  final String offline;
  Map<String, Object?> toJson() => {
    'handle': handle,
    'event': event,
    'offline': offline,
  };
}

/// One result of an event.
final class EventResult {
  const EventResult(
    this.id,
    this.status, {
    this.reason,
    this.text,
    this.current,
    this.hasCurrent = false,
    this.local = false,
  });
  final int id;
  final String status;
  final String? reason;
  final String? text;

  /// The run's value now, when [hasCurrent].
  final Object? current;
  final bool hasCurrent;

  /// Made by this view and not by the run (`gone`).
  final bool local;

  Map<String, Object?> toJson() => {
    'id': id,
    'status': status,
    if (reason != null) 'reason': reason,
    if (text != null) 'text': text,
    if (hasCurrent) 'current': encodeValue(current),
  };
}

/// What a text turned out to be.
sealed class Inbound {
  const Inbound();
}

/// Text that is no message of its type (or no message at all).
final class MalformedInbound extends Inbound {
  const MalformedInbound(this.text);
  final String text;
}

/// A message of a type this version does not have.
final class UnknownInbound extends Inbound {
  const UnknownInbound(this.type);
  final String type;
}

/// A message of the table. [fields] holds the keys of its type that were
/// there, read: wire values as data, ops as [WireOp], rules as
/// [OfflineRule], results as [EventResult].
final class WireMessage extends Inbound {
  const WireMessage(this.type, this.fields);
  final String type;
  final Map<String, Object?> fields;
  Object? operator [](String key) => fields[key];
  bool has(String key) => fields.containsKey(key);
}

/// Reads one message. Never throws: text that cannot be used is
/// [MalformedInbound]. [packages] are the Lisp packages a `create` may name
/// a class of (null: any); a class of another package is malformed, as a
/// symbol that does not exist is at a Lisp end, unless the frame tells what it
/// is a kind of. [minor] is that of the channel's `welcome`: a type or a key
/// of a later minor is not read. A `welcome` says its own.
Inbound decodeMessage(
  String text, {
  Set<String>? packages,
  int? maxSize,
  int? minor,
}) {
  if (maxSize != null && text.length > maxSize) return MalformedInbound(text);
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    return MalformedInbound(text);
  }
  if (json is! Map || json['type'] is! String) return MalformedInbound(text);
  final type = json['type'] as String;
  final spec = _spec(type);
  if (spec == null || (type == 'layout' && minor != null && minor < 3)) {
    return UnknownInbound(type);
  }
  try {
    final fields = <String, Object?>{};
    for (final k in spec.required) {
      if (json[k] == null && !(json.containsKey(k) && _nullAllowed(type, k))) {
        throw WireDecodeError('$type lacks $k');
      }
      fields[k] = _field(type, k, json[k]);
    }
    if (fields['version'] case [_, final int said]) minor = said;
    for (final k in spec.optional) {
      if (!json.containsKey(k)) continue;
      if (minor != null && minor < 2 && _since2.contains(k)) continue;
      final present = _presenceMatters(type, k);
      if (json[k] == null && !present) continue;
      fields[k] = _field(type, k, json[k]);
    }
    if (packages != null) _checkClasses(fields, packages);
    return WireMessage(type, fields);
  } on WireDecodeError {
    return MalformedInbound(text);
  }
}

/// The optional keys of 1.2.
const Set<String> _since2 = {'assets', 'classes'};

void _checkClasses(Map<String, Object?> fields, Set<String> packages) {
  final told = fields['classes'] as Map<String, List<String>>?;
  for (final op in fields['ops'] as List? ?? const []) {
    if (op is! CreateOp) continue;
    final package = Sym.parse(op.nodeClass).package;
    if (!packages.contains(package) &&
        !(told?.containsKey(op.nodeClass) ?? false)) {
      _bad('no package $package');
    }
  }
}

bool _nullAllowed(String type, String key) => false;

/// Optional keys that mean something by being there: `rules` of a frame.
bool _presenceMatters(String type, String key) =>
    type == 'frame' && key == 'rules';

Never _bad(String what) => throw WireDecodeError(what);

int _int(Object? v, String what) => v is int ? v : _bad('$what is no integer');
String _str(Object? v, String what) =>
    v is String ? v : _bad('$what is no string');
List<Object?> _list(Object? v, String what) =>
    v is List ? v : _bad('$what is no array');

/// An integer of less than 2^53, and not under [least].
int _whole(Object? v, String what, {int? least}) {
  final n = _int(v, what);
  const most = 9007199254740992;
  return n < most && n > -most && (least == null || n >= least)
      ? n
      : _bad('$what is out of range');
}

Object? _field(String type, String key, Object? v) {
  switch ((type, key)) {
    case ('welcome', 'version'):
      final l = _list(v, key);
      if (l.length != 2) _bad('version is no pair');
      return [_int(l[0], key), _int(l[1], key)];
    case ('welcome', 'run'):
    case ('welcome', 'class'):
    case ('welcome', 'credential'):
    case ('refused', 'reason'):
    case ('refused', 'text'):
    case ('link', 'reason'):
    case ('error', 'reason'):
    case ('error', 'of'):
    case ('error', 'text'):
      return _str(v, key);
    case ('welcome', 'view'):
      return decodeValue(v);
    case ('welcome', 'commit'):
    case ('welcome', 'expires'):
    case ('frame', 'commit'):
    case ('frame', 'seen'):
    case ('frame', 'from'):
      return _int(v, key);
    case ('welcome', 'root'):
      return [for (final x in _list(v, key)) decodeValue(x)];
    case ('refused', 'versions'):
      return [for (final x in _list(v, key)) _int(x, key)];
    case ('frame', 'kind'):
      final k = _str(v, key);
      if (k != 'tree' && k != 'ops' && k != 'end') _bad('no frame kind $k');
      return k;
    case ('frame', 'ops'):
      return [for (final op in _list(v, key)) _op(op)];
    case ('frame', 'keys'):
      return [
        for (final pair in _list(v, key))
          if (pair is List && pair.length == 2)
            (_int(pair[0], key), decodeValue(pair[1]))
          else
            _bad('keys holds no pair'),
      ];
    case ('frame', 'rules'):
      if (v == null) return const <OfflineRule>[];
      return [
        for (final r in _list(v, key))
          if (r is Map)
            OfflineRule(
              _int(r['handle'], 'handle'),
              _str(r['event'], 'event'),
              _str(r['offline'], 'offline'),
            )
          else
            _bad('a rule is no object'),
      ];
    case ('welcome', 'assets'):
      return [
        for (final pair in _list(v, key))
          if (pair is List && pair.length == 2)
            (_str(pair[0], 'asset'), _str(pair[1], 'asset'))
          else
            _bad('an asset is no pair'),
      ];
    case ('frame', 'classes'):
      final told = <String, List<String>>{};
      for (final pair in _list(v, key)) {
        if (pair is! List || pair.length != 2) _bad('classes holds no pair');
        told[_str(pair[0], 'class')] = [
          for (final name in _list(pair[1], 'classes')) _str(name, 'class'),
        ];
      }
      return told;
    case ('results', 'results'):
      return [
        for (final r in _list(v, key))
          if (r is Map)
            EventResult(
              _int(r['id'], 'id'),
              _str(r['status'], 'status'),
              reason: r['reason'] == null ? null : _str(r['reason'], 'reason'),
              text: r['text'] == null ? null : _str(r['text'], 'text'),
              current: decodeValue(r['current']),
              hasCurrent: r.containsKey('current'),
            )
          else
            _bad('a result is no object'),
      ];
    case ('link', 'link'):
      final l = _str(v, key);
      if (l != 'detached') _bad('no link state $l');
      return l;
    case ('restoration', 'entries'):
      return [
        for (final e in _list(v, key))
          if (e is List && e.length == 2)
            (
              [for (final x in _list(e[0], 'key path')) decodeValue(x)],
              _state(_list(e[1], 'state')),
            )
          else
            _bad('an entry is no pair'),
      ];
    case ('restoration', 'replace'):
      return v == true;
    case ('layout', 'commit'):
      return _whole(v, key, least: 0);
    case ('layout', 'rectangles'):
      final places = <int, WirePlace>{};
      for (final row in _list(v, key)) {
        if (row case [final handle, [final x, final y, final w, final h]]) {
          places[_whole(handle, 'handle', least: 1)] = (
            left: _whole(x, 'left'),
            top: _whole(y, 'top'),
            width: _whole(w, 'width', least: 0),
            height: _whole(h, 'height', least: 0),
          );
        } else {
          _bad('a rectangle is no handle and four numbers');
        }
      }
      return places;
    case ('ping', 'n'):
    case ('pong', 'n'):
      return v;
    default:
      // A type that travels to the run: the view only names it.
      return v;
  }
}

/// A flat array of state name and wire value as a map, in order.
Map<String, Object?> _state(List<Object?> flat) {
  if (flat.length.isOdd) _bad('a state with a name and no value');
  final out = <String, Object?>{};
  for (var i = 0; i < flat.length; i += 2) {
    out[_str(flat[i], 'state name')] = decodeValue(flat[i + 1]);
  }
  return out;
}

WireOp _op(Object? op) {
  if (op is! List || op.isEmpty) _bad('an op is no array');
  switch (op[0]) {
    case 'create' when op.length == 4:
      final cls = _str(op[2], 'class');
      Sym.parse(cls);
      final flat = _list(op[3], 'props');
      if (flat.length.isOdd) _bad('props with a name and no value');
      final props = <String, Object?>{};
      for (var i = 0; i < flat.length; i += 2) {
        props[_str(flat[i], 'prop')] = decodeValue(flat[i + 1]);
      }
      return CreateOp(_int(op[1], 'handle'), cls, props);
    case 'set' when op.length == 4:
      return SetOp(
        _int(op[1], 'handle'),
        _str(op[2], 'prop'),
        decodeValue(op[3]),
      );
    case 'insert' when op.length == 4:
      return InsertOp(
        _int(op[1], 'parent'),
        _int(op[2], 'child'),
        _int(op[3], 'index'),
      );
    case 'remove' when op.length == 3:
      return RemoveOp(_int(op[1], 'parent'), _int(op[2], 'child'));
    case 'destroy' when op.length == 2:
      return DestroyOp(_int(op[1], 'handle'));
  }
  _bad('no such op');
}
