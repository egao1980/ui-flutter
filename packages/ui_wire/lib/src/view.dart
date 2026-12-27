/// The view end of the wire: what a view does, with no call into the run
/// (ui-wire 1.0, "The view end", rules 1 to 10; pairing, 1.1; classes, assets
/// and the source of a drop, 1.2).
library;

import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'admission.dart';
import 'assets.dart';
import 'channel.dart';
import 'messages.dart';
import 'values.dart';

/// The link of a view to its run.
enum WireLink { away, connecting, connected, detached }

/// A call the view cannot perform. [reason] is `missing` (no node at the
/// key path), `detached`, or `unknown-event` (no such event id).
class WireError implements Exception {
  WireError(this.reason, this.text);
  final String reason;
  final String text;
  @override
  String toString() => 'ui_wire: $reason: $text';
}

/// A node of the view's tree.
final class WireNode {
  WireNode(this.handle, this.nodeClass, this.props);
  final int handle;

  /// The class's wire name, `package:name`.
  final String nodeClass;

  /// The classes above [nodeClass], nearest first, when the run told them:
  /// it does so for a class this view did not say it knows (1.2).
  List<String> ancestors = const [];

  /// Whether the node is of the class [name], or of one below it as far as
  /// the run told.
  bool isA(String name) => nodeClass == name || ancestors.contains(name);

  /// The key the frame that created the node gave it.
  Object? key;

  /// Prop name to datum, in the order the run wrote them.
  final Map<String, Object?> props;
  final List<WireNode> children = [];
  WireNode? parent;

  final Map<String, int> _sets = {};

  /// How often the run has set the prop [name] since it created the node. It
  /// also counts a set to an equal value: another secret, told as redacted.
  int timesSet(String name) => _sets[name] ?? 0;

  /// The keys from a root down to this node.
  List<Object?> get keyPath => [...?parent?.keyPath, key];
}

/// What became of a fired event. [status] is `sent`, `queued`, `dropped`
/// or `blocked`; only the first two have an [id].
final class FireOutcome {
  const FireOutcome(this.status, [this.id]);
  final String status;
  final int? id;
  @override
  String toString() => id == null ? status : '$status $id';
}

/// What a view reported, by key: said again on every return.
class _Reported<T> {
  /// How many are kept.
  static const int most = 1024;

  /// In the order they came first, each with when it was reported last.
  final Map<String, (T, int, {bool gone})> _all = {};
  int _clock = 0;

  bool get isEmpty => _all.isEmpty;
  Iterable<String> get keys => _all.keys;
  List<T> get values => [for (final (value, _, gone: _) in _all.values) value];

  /// Keeps [value] as the last one of [key]. Beyond [most] the one reported
  /// longest ago goes, and one that is [gone] before any that is not: names
  /// that come and go do not drive out those that stay.
  void put(String key, T value, {bool gone = false}) {
    _all[key] = (value, _clock++, gone: gone);
    if (_all.length <= most) return;
    MapEntry<String, (T, int, {bool gone})>? out;
    for (final e in _all.entries) {
      final before =
          out == null ||
          (e.value.gone == out.value.gone
              ? e.value.$2 < out.value.$2
              : e.value.gone);
      if (before) out = e;
    }
    _all.remove(out!.key);
  }

  /// Another [value] for a [key] that is here, as old as it was.
  void replace(String key, T value) {
    if (_all[key] case (_, final at, :final gone)) {
      _all[key] = (value, at, gone: gone);
    }
  }
}

class _Event {
  _Event(
    this.id,
    this.commit,
    this.handle,
    this.event,
    this.payload,
    this.keyPath,
    this.nodeClass,
    this.prop,
    WireNode? source,
  ) : source = source?.handle,
      sourcePath = source?.keyPath,
      sourceClass = source?.nodeClass;
  final int id;
  int? commit;
  int handle;
  final String event;
  final List<Object?> payload;
  final List<Object?> keyPath;
  final String nodeClass;
  final String? prop;
  bool queued = false;

  /// The node a drop drags.
  int? source;
  final List<Object?>? sourcePath;
  final String? sourceClass;

  Map<String, Object?> toJson({required bool withSource}) => encodeEvent(
    id: id,
    commit: commit,
    handle: handle,
    event: event,
    payload: payload,
    queued: queued,
    source: withSource ? source : null,
  );
}

typedef _Reporter = ({int id, int handle, String prop});

/// The packages whose classes a view takes by default.
const Set<String> defaultPackages = {'ui-protocol', 'ui-layout'};

/// A view of a run, known to the run through a channel only.
class WireView {
  WireView({
    Object? id,
    this.viewClass = 'full',
    this.root,
    this.principal,
    this._token,
    this._pairing,
    List<int> versions = const [1],
    this.capabilities,
    int? minor,
    Map<String, String> reports = const {},
    this.reportedProp,
    this.packages = defaultPackages,
    this.maxMessageSize = 1048576,
    this.historyLimit = 1024,
    List<List<String?>>? admissionRows,
  }) : _viewId = id,
       _versions = List.of(versions),
       minor = minor ?? wireVersion[1],
       _reports = Map.of(reports),
       _rows = admissionRows;

  /// The view class named in `hello`.
  final String viewClass;

  /// The key path of the subtree asked for, or null for the whole tree.
  final List<Object?>? root;

  /// A name, or `[kind, name]`.
  final Object? principal;

  /// What the next `hello` says as `token`: the one given at the start, then
  /// the credential a pairing gave. In memory only.
  String? get token => _token;
  String? _token;

  /// A pairing code, as it was typed, until it is said or may be spent.
  String? _pairing;
  bool _askedToPair = false;

  /// Whether the last `hello` said a pairing code.
  bool get askedToPair => _askedToPair;
  bool _paired = false;

  /// Whether [token] is a credential that a pairing gave.
  bool get paired => _paired;
  int? _credentialLife;

  /// The seconds the credential of a pairing lives, counted from its
  /// `welcome`, or null: no pairing, or no end.
  int? get credentialLife => _credentialLife;

  /// The minor this view says it speaks: all this library knows, unless an
  /// earlier one was asked for.
  final int minor;

  /// Sent in `hello` as it is: names to wire data. `catalog`, the wire names
  /// of the classes the view has widgets for, has a run of 1.2 tell what any
  /// other class is a kind of.
  final Map<String, Object?>? capabilities;

  /// The prop an event of a node class reports, when the table given as
  /// `reports` does not say. Arguments: the class's wire name, the event.
  final String? Function(String nodeClass, String event)? reportedProp;

  /// The packages a `create` may name a class of; null takes any.
  final Set<String>? packages;

  /// The characters of one inbound message; null is no bound.
  final int? maxMessageSize;

  /// How many sent events are kept for [resend].
  final int historyLimit;

  /// Called after the view changed: a pump that handled something, a fire,
  /// a link change.
  void Function()? onChange;

  final List<List<String?>>? _rows;
  final Map<String, String> _reports;
  List<int> _versions;

  WireChannel? _channel;
  WireLink _link = WireLink.away;
  Object? _viewId;
  String? _runId;
  int? _commit;
  List<int>? _version;
  WireMessage? _refusal;
  String? _detachReason;

  final Map<int, WireNode> _nodes = {};
  final List<WireNode> _roots = [];
  List<OfflineRule> _rules = const [];
  Map<String, String> _assets = const {};
  final Map<String, List<String>> _ancestors = {};

  int _lastId = 0;
  final List<_Event> _sent = [];
  List<_Event> _outbox = [];
  final LinkedHashMap<int, _Event> _history = LinkedHashMap();
  final List<EventResult> _results = [];
  final Set<int> _resultIds = {};
  int _ackedThrough = 0;

  final List<_Reporter> _reporters = [];
  final Map<String, Object?> _held = {};

  final _Reported<(Object?, Object?)> _facts = _Reported();
  final _Reported<(List<Object?>, Map<String, Object?>)> _notes = _Reported();

  /// The notes said again on this channel, by key, that the view did not make
  /// anew since. The run's word on them counts.
  final Set<String> _saidAgain = {};

  /// Whether the run sent its restoration record on this channel.
  bool _recordCame = false;
  List<(List<Object?>, Map<String, Object?>)> _record = const [];

  bool _resyncAsked = false;
  bool _awaitingFrame = false;
  bool _newRun = false;
  bool _needAck = false;
  bool _changed = false;
  bool _treeReplaced = false;
  final Set<int> _touched = {};

  // ---- reading ----

  WireLink get link => _link;

  /// The view id: the one asked for, then the one the run gave.
  Object? get viewId => _viewId;
  String? get runId => _runId;

  /// The commit of the last frame applied.
  int? get commit => _commit;

  /// `[major, minor]` of the last `welcome`.
  List<int>? get version => _version;

  /// The root nodes, in the order they are shown.
  List<WireNode> get tree => List.unmodifiable(_roots);
  WireNode? node(int handle) => _nodes[handle];

  /// The node at a key path, or null.
  WireNode? nodeAt(List<Object?> keyPath) {
    var level = _roots;
    WireNode? found;
    for (final key in keyPath) {
      found = null;
      for (final n in level) {
        if (wireEquals(n.key, key)) {
          found = n;
          break;
        }
      }
      if (found == null) return null;
      level = found.children;
    }
    return found;
  }

  /// The assets the run declares, name to URL: those of the last `welcome`
  /// whose URL [isAssetUrl] accepts. A name that is not here has no URL.
  Map<String, String> get assets => Map.unmodifiable(_assets);

  /// Whether the run speaks 1.2 on this channel.
  bool get _speaks2 => _spoken >= 2;

  /// The minor both ends speak on this channel.
  int get _spoken => math.min(minor, _version?[1] ?? 0);

  /// Whether the run says where the children of a `constrained` container go
  /// (1.3). Sizes are of use to no other.
  bool get saysPlaces => _spoken >= 3;

  /// Where the run last put the node [handle], or null. A tree starts without
  /// any.
  WirePlace? placeOf(int handle) => saysPlaces ? _places[handle] : null;
  final Map<int, WirePlace> _places = {};

  void _onLayout(int commit, Map<int, WirePlace> places) {
    // Of a tree that is not here yet: the run says all again after its frame.
    if (commit > (_commit ?? -1)) return;
    for (final MapEntry(key: handle, value: place) in places.entries) {
      final n = _nodes[handle];
      if (n == null) continue;
      _places[handle] = place;
      if (n.parent case final container?) _touched.add(container.handle);
    }
    _layouts++;
    _changed = true;
  }

  /// How many `layout` messages were taken.
  int get layouts => _layouts;
  int _layouts = 0;

  /// The offline table the run sent last.
  List<OfflineRule> get rules => List.unmodifiable(_rules);

  /// The ids of the events that wait for the link, in order.
  List<int> get outbox => [for (final e in _outbox) e.id];

  /// Every result taken, once each, in the order it came.
  List<EventResult> get results => List.unmodifiable(_results);

  /// The restoration record the run sent last: key path and state.
  List<(List<Object?>, Map<String, Object?>)> get restoration =>
      List.unmodifiable(_record);

  /// What this view noted, by key path: the last state of each.
  List<(List<Object?>, Map<String, Object?>)> get notes =>
      List.unmodifiable(_notes.values);

  /// The last `refused` message, or null.
  WireMessage? get refusal => _refusal;

  /// The reason of the `link detached` that ended the view, or null.
  String? get detachReason => _detachReason;

  /// The handles of the nodes changed since the last call, and whether the
  /// whole tree was replaced. For a renderer.
  ({Set<int> touched, bool replaced}) takeChanges() {
    final out = (touched: Set.of(_touched), replaced: _treeReplaced);
    _touched.clear();
    _treeReplaced = false;
    return out;
  }

  /// The state of the view as the conformance suite reads it.
  Map<String, Object?> state() => {
    'link': _link.name,
    'commit': _commit,
    'run': _runId,
    'view': encodeValue(_viewId),
    'outbox': outbox,
    'results': [for (final r in _results) r.toJson()],
    'rules': [for (final r in _rules) r.toJson()],
    'assets': [
      for (final e in _assets.entries) [e.key, e.value],
    ],
    'classes': [
      for (final e in _ancestors.entries)
        if (_nodes.values.any((n) => n.nodeClass == e.key)) [e.key, e.value],
    ],
    'rectangles': [for (final n in _roots) ..._placesBelow(n)],
    'tree': [for (final n in _roots) _nodeJson(n)],
  };

  List<Object?> _placesBelow(WireNode n) => [
    if (_places[n.handle] case (
      :final left,
      :final top,
      :final width,
      :final height,
    ))
      [
        encodeValue(n.keyPath),
        [left, top, width, height],
      ],
    for (final c in n.children) ..._placesBelow(c),
  ];

  Map<String, Object?> _nodeJson(WireNode n) => {
    'class': {r'$sym': n.nodeClass},
    'key': encodeValue(n.key),
    'props': [
      for (final e in n.props.entries) ...[e.key, encodeValue(e.value)],
    ],
    'children': [for (final c in n.children) _nodeJson(c)],
  };

  // ---- the channel ----

  /// Says `hello` on [channel], with the view's id, commit and run id when
  /// it has them, or with the pairing code. A code that was said on another
  /// channel may be spent, and is not said again. The link is `connecting`.
  void connect(WireChannel channel) {
    if (_askedToPair) _pairing = null;
    _channel = channel;
    _link = WireLink.connecting;
    _resyncAsked = false;
    _awaitingFrame = false;
    _refusal = null;
    _detachReason = null;
    _sendHello();
    _notify();
  }

  /// After a refusal: says `hello` again with other majors, when the
  /// channel is still open. Before one it does nothing.
  void retry(List<int> versions) {
    if (_refusal == null) return;
    _versions = List.of(versions);
    final ch = _channel;
    if (ch != null && ch.isOpen) {
      _link = WireLink.connecting;
      _refusal = null;
      _sendHello();
      _notify();
    }
  }

  void _sendHello() {
    final p = principal;
    final code = _pairing;
    // The code decides alone, and a view that pairs is a new one.
    final pairs = code != null;
    _askedToPair = pairs;
    if (pairs) {
      _token = null;
      _paired = false;
    }
    _send('hello', {
      'versions': _versions,
      'view': pairs ? null : encodeValue(_viewId),
      'class': viewClass,
      'root': root == null ? null : encodeValue(root),
      'principal': p is String ? p : (p == null ? null : encodeValue(p)),
      'commit': pairs ? null : _commit,
      'run': pairs ? null : _runId,
      'token': _token,
      'capabilities': capabilities == null
          ? null
          : {
              for (final e in capabilities!.entries)
                e.key: encodeValue(e.value),
            },
      'minor': minor,
      'pairing': code,
    });
  }

  bool _send(String type, [Map<String, Object?> fields = const {}]) {
    final ch = _channel;
    if (ch == null) return false;
    try {
      ch.send(encodeMessage(type, fields));
      return true;
    } on WireChannelClosed {
      _goAway();
      return false;
    }
  }

  void _goAway() {
    if (_link == WireLink.connected || _link == WireLink.connecting) {
      _link = WireLink.away;
      _changed = true;
    }
  }

  void _notify() {
    _changed = false;
    onChange?.call();
  }

  /// Handles everything now readable. Returns the number of messages.
  /// A pump that applied a frame or took a result ends with one `ack`.
  int pump() {
    final ch = _channel;
    if (ch == null) return 0;
    var n = 0;
    _needAck = false;
    while (identical(ch, _channel)) {
      final text = ch.receive();
      if (text == null) break;
      n++;
      _handle(text);
    }
    if (ch.isEof) _goAway();
    if (_needAck && _link == WireLink.connected) {
      _send('ack', {'commit': _commit, 'results': _ackedThrough});
    }
    _needAck = false;
    if (n > 0 || _changed) _notify();
    return n;
  }

  void _handle(String text) {
    final inbound = decodeMessage(
      text,
      packages: packages,
      maxSize: maxMessageSize,
      minor: _spoken,
    );
    final (what, of) = switch (inbound) {
      MalformedInbound() => ('malformed', null),
      UnknownInbound(:final type) => ('unknown', type),
      WireMessage(:final type) => (type, type),
    };
    final verdict = viewVerdict(_link.name, what, rows: _rows);
    switch (verdict.action) {
      case Admission.drop:
        return;
      case Admission.notice:
        _send('error', {'reason': verdict.reason ?? 'malformed', 'of': of});
      case Admission.handle:
        if (inbound is WireMessage) _dispatch(inbound);
    }
  }

  void _dispatch(WireMessage m) {
    switch (m.type) {
      case 'welcome':
        _onWelcome(m);
      case 'refused':
        _refusal = m;
        // With no version in common the run has judged nothing.
        if (m['reason'] != 'version') _pairing = null;
        _link = WireLink.detached;
        _changed = true;
      case 'frame':
        _onFrame(m);
      case 'results':
        for (final r in m['results'] as List) {
          final result = r as EventResult;
          if (!_resultIds.contains(result.id)) _take(result);
        }
      case 'link':
        _link = WireLink.detached;
        _detachReason = m['reason'] as String?;
        _changed = true;
      case 'restoration':
        _record = [
          for (final e in m['entries'] as List)
            e as (List<Object?>, Map<String, Object?>),
        ];
        // The first on a channel is what the run held when the view came. A
        // later one says that an entry another wrote stays.
        if (_recordCame) {
          for (final entry in _record) {
            final key = jsonEncode(encodeValue(entry.$1));
            if (_saidAgain.contains(key)) _notes.replace(key, entry);
          }
        }
        _recordCame = true;
        _changed = true;
      case 'layout':
        _onLayout(
          m['commit'] as int,
          (m['rectangles'] as Map).cast<int, WirePlace>(),
        );
      case 'ping':
        _send('pong', {'n': m['n']});
      default:
        // pong, error: a notice. Nothing to do.
        break;
    }
  }

  // ---- welcome and frames ----

  void _onWelcome(WireMessage m) {
    _version = (m['version'] as List).cast<int>();
    _assets = {
      if (_speaks2)
        for (final (name, url)
            in (m['assets'] as List? ?? const []).cast<(String, String)>())
          if (isAssetUrl(url)) name: url,
    };
    _pairing = null;
    if (_askedToPair) {
      _token = m['credential'] as String?;
      _paired = _token != null;
      _credentialLife = _token == null ? null : m['expires'] as int?;
    }
    final run = m['run'] as String;
    _newRun = _runId != null && _runId != run;
    if (_newRun) _commit = null;
    _runId = run;
    _viewId = m['view'];
    _link = WireLink.connected;
    _resyncAsked = false;
    _awaitingFrame = true;
    _recordCame = false;
    _saidAgain.clear();
    _changed = true;
  }

  void _onFrame(WireMessage m) {
    final kind = m['kind'] as String;
    final commit = m['commit'] as int;
    final seen = m['seen'] as int;
    final from = m['from'] as int?;
    final ops = (m['ops'] as List).cast<WireOp>();
    final keys = {
      for (final (h, k)
          in (m['keys'] as List? ?? const []).cast<(int, Object?)>())
        h: k,
    };

    final classes = m['classes'] as Map<String, List<String>>? ?? const {};

    if (kind == 'tree') {
      if (!_fits(ops, const {})) return _malformed();
      _ancestors
        ..clear()
        ..addAll(classes);
      _applyTree(ops, keys, seen);
      _rules = m.has('rules')
          ? (m['rules'] as List).cast<OfflineRule>()
          : const [];
    } else if (kind == 'end') {
      if (from == _commit && _fits(ops, _nodes.keys.toSet())) {
        _ancestors.addAll(classes);
        _applyOps(ops, keys, seen);
      } else {
        _nodes.clear();
        _roots.clear();
        _treeReplaced = true;
      }
      _commit = commit;
      _link = WireLink.detached;
      _changed = true;
      return;
    } else {
      final mine = _commit;
      if (mine != null && from == mine) {
        if (!_fits(ops, _nodes.keys.toSet())) return _malformed();
        _ancestors.addAll(classes);
        _applyOps(ops, keys, seen);
        if (m.has('rules')) _rules = (m['rules'] as List).cast<OfflineRule>();
      } else if (mine != null && commit <= mine) {
        return; // a frame the view already has
      } else {
        if (!_resyncAsked) {
          _resyncAsked = true;
          _send('resync', {'commit': mine});
        }
        return;
      }
    }
    _commit = commit;
    _resyncAsked = false;
    _needAck = true;
    _changed = true;
    if (_awaitingFrame) {
      _awaitingFrame = false;
      _afterReturn();
    }
  }

  void _malformed() {
    _send('error', {'reason': 'malformed'});
  }

  /// Whether the ops name only handles that exist when they run.
  bool _fits(List<WireOp> ops, Set<int> handles) {
    final known = Set.of(handles);
    for (final op in ops) {
      switch (op) {
        case CreateOp(:final handle):
          if (handle <= 0 || !known.add(handle)) return false;
        case SetOp(:final handle):
          if (!known.contains(handle)) return false;
        case InsertOp(:final parent, :final child, :final index):
          if (parent != 0 && !known.contains(parent)) return false;
          if (!known.contains(child) || index < 0 || parent == child) {
            return false;
          }
        case RemoveOp(:final parent, :final child):
          if (parent != 0 && !known.contains(parent)) return false;
          if (!known.contains(child)) return false;
        case DestroyOp(:final handle):
          if (!known.remove(handle)) return false;
      }
    }
    return true;
  }

  String _heldKey(int handle, String prop) => '$handle\u0000$prop';

  bool _waits(int handle, String prop, int seen) => _reporters.any(
    (r) => r.handle == handle && r.prop == prop && r.id > seen,
  );

  void _applyTree(List<WireOp> ops, Map<int, Object?> keys, int seen) {
    // The view's own values of props it reported and has no result for.
    final own = <_Reporter, Object?>{};
    if (_newRun) {
      _reporters.clear();
    } else {
      for (final r in _reporters) {
        final n = _nodes[r.handle];
        if (r.id > seen && n != null) own[r] = n.props[r.prop];
      }
    }
    _held.clear();
    _nodes.clear();
    _roots.clear();
    _treeReplaced = true;
    _places.clear();
    _touched.clear();
    _applyOps(ops, keys, -1, hold: false);
    for (final e in own.entries) {
      final n = _nodes[e.key.handle];
      if (n == null) continue;
      _held[_heldKey(n.handle, e.key.prop)] = n.props[e.key.prop];
      n.props[e.key.prop] = e.value;
    }
  }

  void _applyOps(
    List<WireOp> ops,
    Map<int, Object?> keys,
    int seen, {
    bool hold = true,
  }) {
    for (final op in ops) {
      switch (op) {
        case CreateOp(:final handle, :final nodeClass, :final props):
          final n = WireNode(handle, nodeClass, Map.of(props))
            ..key = keys[handle]
            ..ancestors = _ancestors[nodeClass] ?? const [];
          _nodes[handle] = n;
          _touched.add(handle);
        case SetOp(:final handle, :final prop, :final value):
          final sets = _nodes[handle]!._sets;
          sets[prop] = (sets[prop] ?? 0) + 1;
          if (hold && _waits(handle, prop, seen)) {
            _held[_heldKey(handle, prop)] = value;
          } else {
            _nodes[handle]!.props[prop] = value;
            _held.remove(_heldKey(handle, prop));
            _touched.add(handle);
          }
        case InsertOp(:final parent, :final child, :final index):
          final c = _nodes[child]!;
          _detach(c);
          final p = parent == 0 ? null : _nodes[parent]!;
          final list = p?.children ?? _roots;
          list.insert(index > list.length ? list.length : index, c);
          c.parent = p;
          _touched.add(parent);
        case RemoveOp(:final parent, :final child):
          _detach(_nodes[child]!);
          _touched.add(parent);
        case DestroyOp(:final handle):
          final n = _nodes[handle]!;
          _detach(n);
          _forget(n);
      }
    }
  }

  void _detach(WireNode n) {
    final p = n.parent;
    if (p != null) {
      p.children.remove(n);
      _touched.add(p.handle);
    } else if (_roots.remove(n)) {
      _touched.add(0);
    }
    n.parent = null;
  }

  void _forget(WireNode n) {
    _nodes.remove(n.handle);
    _places.remove(n.handle);
    for (final c in n.children) {
      _forget(c);
    }
  }

  /// After the frame that follows a `welcome` (rules 6 and 7).
  void _afterReturn() {
    if (_newRun) {
      _newRun = false;
      for (final e in List.of(_sent)) {
        _take(EventResult(e.id, 'refused', reason: 'gone', local: true));
      }
      _sent.clear();
      _reporters.clear();
      _held.clear();
      final kept = <_Event>[];
      for (final e in _outbox) {
        final n = nodeAt(e.keyPath);
        final path = e.sourcePath;
        final source = path == null ? null : nodeAt(path);
        if (n != null &&
            n.nodeClass == e.nodeClass &&
            source?.nodeClass == e.sourceClass) {
          e.handle = n.handle;
          e.source = source?.handle;
          e.commit = null;
          kept.add(e);
          _report(e, n);
        } else {
          _take(EventResult(e.id, 'refused', reason: 'gone', local: true));
        }
      }
      _outbox = kept;
    }
    // What was sent on a channel that broke may never have been read.
    if (!_facts.isEmpty) _sayFacts(_facts.values);
    if (!_notes.isEmpty) {
      _saidAgain.addAll(_notes.keys);
      _send('restoration', {
        'entries': [
          for (final (path, state) in _notes.values) _entry(path, state),
        ],
      });
    }
    if (_sent.isNotEmpty || _outbox.isNotEmpty) {
      for (final e in _outbox) {
        e.queued = true;
      }
      final all = [..._sent, ..._outbox];
      if (_send('events', {
        'events': [for (final e in all) e.toJson(withSource: _speaks2)],
      })) {
        for (final e in _outbox) {
          _remember(e);
        }
        _sent.addAll(_outbox);
        _outbox = [];
      }
    }
  }

  List<Object?> _entry(List<Object?> path, Map<String, Object?> state) => [
    encodeValue(path),
    [
      for (final e in state.entries) ...[e.key, encodeValue(e.value)],
    ],
  ];

  // ---- results ----

  void _take(EventResult r) {
    _results.add(r);
    _resultIds.add(r.id);
    _sent.removeWhere((e) => e.id == r.id);
    while (_resultIds.contains(_ackedThrough + 1)) {
      _ackedThrough++;
    }
    final mine = _reporters.where((x) => x.id == r.id).toList();
    _reporters.removeWhere((x) => x.id == r.id);
    for (final x in mine) {
      if (_reporters.any((o) => o.handle == x.handle && o.prop == x.prop)) {
        continue;
      }
      final key = _heldKey(x.handle, x.prop);
      if (!_held.containsKey(key)) continue;
      final value = _held.remove(key);
      final n = _nodes[x.handle];
      // Applied: the run has the view's value and owes it no op.
      // Refused: the value the run sent meanwhile is shown.
      if (r.status != 'applied' && n != null) {
        n.props[x.prop] = value;
        _touched.add(n.handle);
      }
    }
    _needAck = true;
    _changed = true;
  }

  // ---- what the user does ----

  String? _reported(WireNode n, String event) {
    final said = _reports[event];
    if (said != null) return said;
    for (final name in [n.nodeClass, ...n.ancestors]) {
      final prop = reportedProp?.call(name, event);
      if (prop != null) return prop;
    }
    return null;
  }

  void _report(_Event e, WireNode n) {
    final prop = e.prop;
    if (prop == null || e.payload.isEmpty) return;
    n.props[prop] = e.payload.first;
    _reporters.add((id: e.id, handle: n.handle, prop: prop));
    _touched.add(n.handle);
  }

  void _remember(_Event e) {
    _history[e.id] = e;
    while (_history.length > historyLimit) {
      _history.remove(_history.keys.first);
    }
  }

  /// The user acts on the node at [keyPath] (rule 3).
  ///
  /// Connected: the event is sent at once. Away: the offline table decides.
  /// When the event reports a prop, the view's tree takes the first payload
  /// value for it. Throws [WireError] `missing` or `detached`.
  FireOutcome fire(
    List<Object?> keyPath,
    String event, [
    List<Object?> payload = const [],
  ]) {
    if (_link == WireLink.detached) {
      throw WireError('detached', 'the view is detached');
    }
    final n = nodeAt(keyPath);
    if (n == null) throw WireError('missing', 'no node at $keyPath');
    return fireNode(n, event, payload);
  }

  /// The user drops the node at [sourcePath] on the one at [targetPath]: the
  /// event `drop` with [payload], the source's `drag`, then the position
  /// (`before`, `after` or `on`) and the key of the child it refers to. A run
  /// of 1.2 is told the source. Throws as [fire] does, for either node.
  FireOutcome drop(
    List<Object?> sourcePath,
    List<Object?> targetPath,
    List<Object?> payload,
  ) {
    final source = nodeAt(sourcePath);
    if (source == null) throw WireError('missing', 'no node at $sourcePath');
    final target = nodeAt(targetPath);
    if (target == null) throw WireError('missing', 'no node at $targetPath');
    return fireNode(target, 'drop', payload, source);
  }

  /// [fire] for a node of this view's tree, for a renderer that holds the
  /// node (a key path is ambiguous among siblings with no key). [source] is
  /// the node of this tree that a drop drags. Throws [WireError] `missing`
  /// when either is no longer in the tree.
  FireOutcome fireNode(
    WireNode n,
    String event, [
    List<Object?> payload = const [],
    WireNode? source,
  ]) {
    if (_link == WireLink.detached) {
      throw WireError('detached', 'the view is detached');
    }
    if (!identical(_nodes[n.handle], n)) {
      throw WireError('missing', 'node ${n.handle} is not in the tree');
    }
    if (source != null && !identical(_nodes[source.handle], source)) {
      throw WireError('missing', 'node ${source.handle} is not in the tree');
    }
    final ch = _channel;
    if (_link == WireLink.connected && (ch == null || !ch.isOpen)) _goAway();
    final prop = _reported(n, event);
    if (_link == WireLink.connected) {
      final e = _Event(
        _lastId + 1,
        _commit,
        n.handle,
        event,
        List.of(payload),
        n.keyPath,
        n.nodeClass,
        prop,
        source,
      );
      if (_send('events', {
        'events': [e.toJson(withSource: _speaks2)],
      })) {
        _lastId = e.id;
        _sent.add(e);
        _remember(e);
        _report(e, n);
        _notify();
        return FireOutcome('sent', e.id);
      }
    }
    var rule = 'queue';
    for (final r in _rules) {
      if (r.handle == n.handle && r.event == event) rule = r.offline;
    }
    if (rule == 'drop' || rule == 'block') {
      _notify();
      return FireOutcome(rule == 'drop' ? 'dropped' : 'blocked');
    }
    final e = _Event(
      ++_lastId,
      _commit,
      n.handle,
      event,
      List.of(payload),
      n.keyPath,
      n.nodeClass,
      prop,
      source,
    );
    _outbox.add(e);
    _report(e, n);
    _notify();
    return FireOutcome('queued', e.id);
  }

  /// Sends an event again under its id, also one that has its result.
  void resend(int id) {
    final e = _history[id];
    if (e == null) {
      throw WireError('unknown-event', 'no event $id to send again');
    }
    if (_link == WireLink.connected) {
      _send('events', {
        'events': [e.toJson(withSource: _speaks2)],
      });
    }
  }

  /// Notes restoration state for the node at [keyPath]: names to wire data.
  /// Connected, it is sent at once. Every return says the last state of each
  /// key path again.
  void note(List<Object?> keyPath, Map<String, Object?> state) {
    final key = jsonEncode(encodeValue(keyPath));
    final entry = _entry(keyPath, state);
    _notes.put(key, (List.of(keyPath), Map.of(state)));
    _saidAgain.remove(key);
    if (_link == WireLink.connected) {
      _send('restoration', {
        'entries': [entry],
      });
    }
  }

  /// Reports a view fact. A null value retracts it. Connected, it is sent at
  /// once. Every return says the last value of each name again.
  void setFact(Object? name, Object? value) => setFacts([(name, value)]);

  /// Reports several facts, (name, value) each, in one message, so that the
  /// run sees them together.
  void setFacts(List<(Object?, Object?)> facts) {
    if (facts.isEmpty) return;
    final keys = [for (final (name, _) in facts) jsonEncode(encodeValue(name))];
    for (final (_, value) in facts) {
      encodeValue(value);
    }
    for (final (i, fact) in facts.indexed) {
      _facts.put(keys[i], fact, gone: fact.$2 == null);
    }
    if (_link == WireLink.connected) _sayFacts(facts);
  }

  void _sayFacts(List<(Object?, Object?)> facts) => _send('facts', {
    'facts': [
      for (final (name, value) in facts)
        [encodeValue(name), encodeValue(value)],
    ],
  });

  /// Closes the view on purpose: `bye`, and the channel is closed.
  void close() {
    final ch = _channel;
    if (ch != null && ch.isOpen) {
      if (_link == WireLink.connected || _link == WireLink.connecting) {
        _send('bye');
      }
      ch.close();
    }
    _link = WireLink.detached;
    _notify();
  }
}
