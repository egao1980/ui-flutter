/// The node store: the wire view's tree with a listener per node, so that
/// an op rebuilds the widgets of the nodes it touched and no others.
library;

import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:ui_wire/ui_wire.dart';

import 'catalog.dart';

class _Tick extends ChangeNotifier {
  void tick() => notifyListeners();
  bool get listened => hasListeners;
}

/// What became of something the user did, for the shell to show.
typedef UiNotice = ({String kind, String text});

/// What to tell the person of a result that refused an event.
String refusalText(EventResult r) =>
    r.text ?? (r.reason == 'gone' ? 'That action was lost.' : 'Refused.');

/// A wire view and what its widgets listen to.
class UiStore {
  UiStore(this.view, {Catalog? catalog})
    : catalog = catalog ?? Catalog.standard {
    view.onChange = _changed;
  }

  final WireView view;
  final Catalog catalog;

  final Map<int, _Tick> _ticks = {};
  final _Tick _roots = _Tick();
  final _Tick _link = _Tick();
  final _Tick _any = _Tick();
  final Map<int, void Function(EventResult)> _waiting = {};
  final Map<int, Widget> _widgets = {};
  final Map<String, Future<Uint8List?>> _assets = {};
  final Set<String> _failedAssets = {};
  int _resultsSeen = 0;
  WireLink? _lastLink;

  /// Called with a notice: an event that was blocked or dropped, a result
  /// that refused an event.
  void Function(UiNotice notice)? onNotice;

  /// How often each handle was notified. For tests.
  @visibleForTesting
  final Map<int, int> notified = {};

  /// Ticks when the node [handle] changed: its props or its child list.
  Listenable of(int handle) => _ticks.putIfAbsent(handle, _Tick.new);

  /// Ticks when the list of roots changed or the tree was replaced.
  Listenable get roots => _roots;

  /// Ticks when the link, the refusal or the rules changed.
  Listenable get link => _link;

  /// Ticks after every change of the view.
  Listenable get changes => _any;

  /// Calls [tell] with the result of the event [id], once. A refusal is then
  /// [tell]'s to say, and not a notice.
  void whenKnown(int id, void Function(EventResult result) tell) =>
      _waiting[id] = tell;

  /// The one widget instance of a node: the same instance in every build of
  /// its parent, so a parent that rebuilds does not rebuild its children.
  Widget widgetOf(int handle, Widget Function() make) =>
      _widgets.putIfAbsent(handle, make);

  /// The bytes at [url], an address the run declares, loaded once by [load].
  /// Null when it cannot be had; it is tried again after the next `welcome`.
  Future<Uint8List?> asset(
    String url,
    Future<Uint8List?> Function(Uri uri) load,
  ) => _assets.putIfAbsent(url, () async {
    Uint8List? bytes;
    try {
      bytes = await load(Uri.parse(url));
    } catch (_) {}
    if (bytes == null) _failedAssets.add(url);
    return bytes;
  });

  /// Tells [onNotice] of the result of an event that was refused.
  void tellRefusal(EventResult r) =>
      onNotice?.call((kind: r.reason ?? 'refused', text: refusalText(r)));

  void _forgetAssets() {
    final declared = view.assets.values.toSet();
    _assets.removeWhere(
      (url, _) => !declared.contains(url) || _failedAssets.contains(url),
    );
    _failedAssets.clear();
  }

  void _changed() {
    final changes = view.takeChanges();
    if (changes.replaced) {
      _widgets.clear();
      _ticks.removeWhere(
        (handle, tick) => view.node(handle) == null && !tick.listened,
      );
      _roots.tick();
      for (final e in _ticks.entries.toList()) {
        _tick(e.key);
      }
    } else {
      for (final handle in changes.touched) {
        if (handle == 0) {
          _roots.tick();
        } else {
          _tick(handle);
        }
      }
    }
    _widgets.removeWhere((handle, _) => view.node(handle) == null);
    if (view.link != _lastLink) {
      _lastLink = view.link;
      if (view.link == WireLink.connected) _forgetAssets();
      _link.tick();
      // What can be used depends on the link: every control looks again.
      for (final handle in _ticks.keys.toList()) {
        _tick(handle);
      }
    }
    final results = view.results;
    for (; _resultsSeen < results.length; _resultsSeen++) {
      final r = results[_resultsSeen];
      if (_waiting.remove(r.id) case final tell?) {
        tell(r);
      } else if (r.status == 'refused') {
        tellRefusal(r);
      }
    }
    _any.tick();
  }

  void _tick(int handle) {
    notified[handle] = (notified[handle] ?? 0) + 1;
    _ticks[handle]?.tick();
  }

  /// Pumps the view: handles what its channel has. A transport calls this
  /// from its `onActivity`.
  void pump() => view.pump();

  /// Fires [event] on [node] and tells [onNotice] when it was not taken.
  FireOutcome? fire(
    WireNode node,
    String event, [
    List<Object?> payload = const [],
  ]) => _fire(node, event, payload);

  /// The user drops [source] on [target]: the event `drop` with what the
  /// source offers, the position (`before`, `after` or `on`) and the key of
  /// the child of [target] it refers to, or null for [target] itself.
  FireOutcome? drop(
    WireNode source,
    WireNode target, {
    String position = 'on',
    Object? key,
  }) =>
      _fire(target, 'drop', [source.props['drag'], Kw(position), key], source);

  FireOutcome? _fire(
    WireNode node,
    String event,
    List<Object?> payload, [
    WireNode? source,
  ]) {
    try {
      final outcome = view.fireNode(node, event, payload, source);
      if (outcome.status == 'blocked' || outcome.status == 'dropped') {
        onNotice?.call((
          kind: outcome.status,
          text: 'Not available while offline.',
        ));
      }
      return outcome;
    } on WireError catch (e) {
      onNotice?.call((kind: e.reason, text: e.text));
      return null;
    }
  }

  /// Whether the run handles [event] of [node]: its `on-EVENT` prop is set.
  bool handles(WireNode node, String event) => node.props['on-$event'] != null;

  /// Whether a control of [node] for [event] can be used now: the node is
  /// enabled, and while the link is away its offline rule is not `block`.
  bool usable(WireNode node, String event) {
    if (node.props.containsKey('enabled') && node.props['enabled'] == null) {
      return false;
    }
    if (view.link == WireLink.detached) return false;
    if (view.link != WireLink.connected) {
      for (final r in view.rules) {
        if (r.handle == node.handle &&
            r.event == event &&
            r.offline == 'block') {
          return false;
        }
      }
    }
    return true;
  }

  /// Stops listening to the view. Widgets that still listen to the store
  /// hear nothing more.
  void dispose() {
    view.onChange = null;
    onNotice = null;
    _waiting.clear();
  }
}
