/// A node of the run as a widget, and what a builder is given.
library;

// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ui_wire/ui_wire.dart';

import 'constrained.dart';
import 'drag.dart';
import 'held_drag.dart';
import 'services.dart';
import 'store.dart';

/// Builds the widget of one node.
typedef NodeBuilder = Widget Function(NodeContext c);

/// The store and the builders of the views below it.
class UiScope extends InheritedWidget {
  const UiScope({
    super.key,
    required this.store,
    required this.builders,
    this.services = ViewServices.platform,
    this.held,
    this.layouts,
    required super.child,
  });

  final UiStore store;

  /// Widget name (the catalog's `widget`) to builder.
  final Map<String, NodeBuilder> builders;

  /// What the view does on its own machine: links, file dialogs.
  final ViewServices services;

  /// The drag without a pointer of this view; null when it has none.
  final HeldDrag? held;

  /// Says the sizes of `constrained` containers; null when nobody does.
  final LayoutReports? layouts;

  static UiScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UiScope>()!;

  @override
  bool updateShouldNotify(UiScope old) =>
      old.store != store ||
      old.builders != builders ||
      old.services != services ||
      old.held != held ||
      old.layouts != layouts;
}

/// What a builder reads and does.
class NodeContext {
  NodeContext(this.context, this.scope, this.node);

  final BuildContext context;
  final UiScope scope;
  final WireNode node;

  UiStore get store => scope.store;

  /// The value of a prop, or null.
  Object? prop(String name) => node.props[name];

  /// A prop as text, or null when it is not set.
  String? text(String name) {
    final v = node.props[name];
    return v == null ? null : display(v);
  }

  /// A prop as a number, or null.
  num? number(String name) {
    final v = node.props[name];
    return v is num ? v : null;
  }

  /// Whether a prop is set to anything but NIL.
  bool flag(String name) => node.props[name] != null;

  /// The name of a keyword prop (or the string of a string prop), or null.
  String? keyword(String name) {
    final v = node.props[name];
    return v is Kw ? v.name : (v is String ? v : null);
  }

  /// A member of the plist `a11y`: `label`, `description`, `live`, `hidden`,
  /// `secret` or `merge`; or null.
  Object? a11y(String name) => a11yOf(node, name);

  /// The widgets of the children, each with its handle as key.
  List<Widget> children() => [for (final c in node.children) childOf(c)];

  /// The widget of one node.
  Widget childOf(WireNode n) => store.widgetOf(
    n.handle,
    () => NodeWidget(n.handle, key: ValueKey<int>(n.handle)),
  );

  /// The catalog's widget name of a node, or null when the catalog has
  /// neither its class nor one the run says it is a kind of.
  String? widgetNameOf(WireNode n) => store.catalog.entryOf(n)?.widget;

  /// Whether the run handles [event] here.
  bool handles(String event) => store.handles(node, event);

  /// A callback that fires [event], or null when the run does not handle
  /// it or the control cannot be used now: what `onPressed` takes.
  VoidCallback? firing(String event, [List<Object?> payload = const []]) =>
      handles(event) && store.usable(node, event)
      ? () => fire(event, payload)
      : null;

  /// Fires [event] when the run handles it.
  void fire(String event, [List<Object?> payload = const []]) {
    if (handles(event)) store.fire(node, event, payload);
  }

  ThemeData get theme => Theme.of(context);
}

/// A member of the plist `a11y` of [node], or null.
Object? a11yOf(WireNode node, String name) {
  final plist = node.props['a11y'];
  if (plist is! List) return null;
  for (var i = 0; i + 1 < plist.length; i += 2) {
    if (plist[i] case Kw(name: final n) when n == name) return plist[i + 1];
  }
  return null;
}

/// A datum as the text a person reads.
String display(Object? v) => switch (v) {
  null => '',
  String s => s,
  Kw k => k.name,
  Sym s => s.name,
  double d when d == d.roundToDouble() && d.abs() < 1e15 => d.toStringAsFixed(
    1,
  ),
  List l => l.map(display).join(' '),
  _ => v.toString(),
};

/// The widget of the node with [handle]. It rebuilds when the store says
/// that node changed, and at no other time.
class NodeWidget extends StatefulWidget {
  const NodeWidget(this.handle, {super.key});
  final int handle;

  @override
  State<NodeWidget> createState() => _NodeWidgetState();
}

class _NodeWidgetState extends State<NodeWidget> {
  UiStore? _store;
  HeldDrag? _held;

  void _changed() => setState(() {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final UiScope(:store, :held) = UiScope.of(context);
    if (!identical(held, _held)) {
      _held?.gone(widget.handle, context);
      _held = held?..built(widget.handle, context);
    }
    if (!identical(store, _store)) {
      _store?.of(widget.handle).removeListener(_changed);
      _store = store..of(widget.handle).addListener(_changed);
    }
  }

  @override
  void dispose() {
    _held?.gone(widget.handle, context);
    _store?.of(widget.handle).removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = UiScope.of(context);
    final node = scope.store.view.node(widget.handle);
    if (node == null) return const SizedBox.shrink();
    if (node.props.containsKey('visible') && node.props['visible'] == null) {
      return const SizedBox.shrink();
    }
    final catalog = scope.store.catalog;
    final builder =
        scope.builders[catalog.widgetOf(node)] ??
        scope.builders[catalog.fallback(node)];
    final c = NodeContext(context, scope, node);
    Widget built;
    try {
      built = builder == null ? const SizedBox.shrink() : builder(c);
    } catch (_) {
      // A prop of a shape the builder does not expect: nothing throws.
      built = UnknownNode(node.nodeClass);
    }
    return measured(c, _common(c, built));
  }
}

/// What every node may say, around the widget of its class.
Widget _common(NodeContext c, Widget built) {
  built = dragAndDrop(c, built);
  if (c.flag('busy')) built = _Busy(child: built);
  if (c.flag('context-menu')) built = _ContextMenu(c, child: built);
  if (c.text('tooltip') case final tip?) {
    built = Tooltip(message: tip, child: built);
  }
  if (c.a11y('hidden') != null) return ExcludeSemantics(child: built);
  final label = c.a11y('label');
  final description = c.a11y('description');
  final live = c.a11y('live') != null;
  if (label != null || description != null || live) {
    built = Semantics(
      label: label == null ? null : display(label),
      hint: description == null ? null : display(description),
      liveRegion: live,
      child: built,
    );
  }
  return c.a11y('merge') == null ? built : MergeSemantics(child: built);
}

/// A progress ring over a node that waits for the program. The node stays
/// usable: refusing is the program's.
class _Busy extends StatelessWidget {
  const _Busy({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    // The node keeps the size it is given.
    fit: StackFit.passthrough,
    children: [
      child,
      const IgnorePointer(
        child: SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            semanticsLabel: 'Busy',
          ),
        ),
      ),
    ],
  );
}

/// Shows the menu a node names, a child of the node's window, at a secondary
/// click or a long press. The menu's `open` takes the key path of the node.
class _ContextMenu extends StatefulWidget {
  const _ContextMenu(this.c, {required this.child});
  final NodeContext c;
  final Widget child;

  @override
  State<_ContextMenu> createState() => _ContextMenuState();
}

class _ContextMenuState extends State<_ContextMenu> {
  final MenuController _controller = MenuController();
  WireNode? _menu;

  WireNode? _find() {
    final c = widget.c;
    var window = c.node;
    while (window.parent != null) {
      window = window.parent!;
    }
    for (final n in window.children) {
      if (c.store.catalog.widgetOf(n) == 'menu' &&
          wireEquals(n.key, c.prop('context-menu'))) {
        return n;
      }
    }
    return null;
  }

  void _open(Offset position) {
    final menu = _find();
    if (menu == null) return;
    setState(() => _menu = menu);
    _controller.open(position: position);
    final c = widget.c;
    if (c.store.handles(menu, 'open')) {
      c.store.fire(menu, 'open', [c.node.keyPath]);
    }
  }

  @override
  Widget build(BuildContext context) => MenuAnchor(
    controller: _controller,
    menuChildren: [
      for (final n in _menu?.children ?? const <WireNode>[])
        widget.c.childOf(n),
    ],
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (details) => _open(details.localPosition),
      onLongPressStart: (details) => _open(details.localPosition),
      child: widget.child,
    ),
  );
}

/// What stands for a leaf the view cannot show: its text, or its class.
Widget placeholderBuilder(NodeContext c) =>
    UnknownNode(c.node.nodeClass, text: c.text('alt') ?? c.text('label'));

/// What stands for a node the view cannot show.
class UnknownNode extends StatelessWidget {
  const UnknownNode(this.nodeClass, {super.key, this.text});
  final String nodeClass;

  /// What the node says of itself; its class when it says nothing.
  final String? text;

  @override
  Widget build(BuildContext context) => Semantics(
    label: text ?? nodeClass,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(4),
      ),
      child: ExcludeSemantics(
        child: Text(
          text ?? nodeClass,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ),
  );
}
