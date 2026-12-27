/// Drag and drop between the nodes of one view: a node with `drag` is picked
/// up, a node with `on-drop` takes it. By pointer here; without one it is
/// `held_drag.dart`.
library;

import 'package:flutter/gestures.dart';
// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ui_wire/ui_wire.dart';

import 'held_drag.dart';
import 'node.dart';
import 'store.dart';

/// What is dragged: a node, and the view it was picked up in. Nothing outside
/// this library makes one, so a drop is always of a drag that began here.
class _Dragged {
  const _Dragged(this.store, this.node);
  final UiStore store;
  final WireNode node;
}

/// [child], the widget of the node of [c], with what the node's `drag` and
/// `on-drop` add.
Widget dragAndDrop(NodeContext c, Widget child) {
  // A window's `on-drop` is for files from the desktop, which are not taken.
  if (c.handles('drop') && c.widgetNameOf(c.node) != 'window') {
    child = _DropTarget(c, child: child);
  }
  if (_draggable(c, c.node)) {
    child = _source(c, child);
    // The focus of an option is its row's, around it.
    if (c.scope.held case final held? when c.widgetNameOf(c.node) != 'option') {
      child = DragKeys(held, c.node, child: child);
    }
  }
  return child;
}

bool _draggable(NodeContext c, WireNode n) =>
    n.props['drag'] != null && c.store.usable(n, 'drag');

/// [child], the row of the node [row] in the list of [c], with the keys that
/// pick the row up while it can be dragged.
Widget rowKeys(NodeContext c, WireNode row, Widget child) => ListenableBuilder(
  key: ValueKey<int>(row.handle),
  listenable: c.store.of(row.handle),
  builder: (context, _) => switch (c.scope.held) {
    final held? when _draggable(c, row) => DragKeys(held, row, child: child),
    _ => child,
  },
);

Widget _source(NodeContext c, Widget child) {
  final data = _Dragged(c.store, c.node);
  final feedback = _Feedback(
    nameOfNode(c.node, inside: true) ?? '…',
    Theme.of(c.context),
  );
  // Each takes the pointers of its kind.
  return _HeldDrag(
    data: data,
    feedback: feedback,
    child: _PointerDrag(
      data: data,
      feedback: feedback,
      child: MouseRegion(cursor: SystemMouseCursors.grab, child: child),
    ),
  );
}

/// A mouse or a pen picks a node up as it moves.
class _PointerDrag extends Draggable<_Dragged> {
  const _PointerDrag({
    required super.data,
    required super.feedback,
    required super.child,
  }) : super(dragAnchorStrategy: pointerDragAnchorStrategy);

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => ImmediateMultiDragGestureRecognizer(
    supportedDevices: {...PointerDeviceKind.values}
      ..remove(PointerDeviceKind.touch),
  )..onStart = onStart;
}

/// A finger that moves scrolls: it picks a node up after a long press.
class _HeldDrag extends LongPressDraggable<_Dragged> {
  const _HeldDrag({
    required super.data,
    required super.feedback,
    required super.child,
  }) : super(dragAnchorStrategy: pointerDragAnchorStrategy);

  @override
  DelayedMultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) =>
      DelayedMultiDragGestureRecognizer(
          supportedDevices: const {PointerDeviceKind.touch},
        )
        ..onStart = (position) {
          final drag = onStart(position);
          if (drag != null) HapticFeedback.selectionClick();
          return drag;
        };
}

class _Feedback extends StatelessWidget {
  const _Feedback(this.text, this.theme);
  final String text;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) => Theme(
    data: theme,
    child: Transform.translate(
      offset: const Offset(12, 12),
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
      ),
    ),
  );
}

/// Where a drop on a node lands: on the node itself, or before, after or on
/// one of its children. [mark] is that place, in the coordinates of the node.
typedef _Landing = ({String position, WireNode? child, Rect mark});

class _DropTarget extends StatefulWidget {
  const _DropTarget(this.c, {required this.child});
  final NodeContext c;
  final Widget child;

  @override
  State<_DropTarget> createState() => _DropTargetState();
}

class _DropTargetState extends State<_DropTarget> {
  _Landing? _landing;

  /// Where a node held without a pointer would land, when that is here.
  Rect? _heldMark;
  HeldDrag? _held;

  NodeContext get c => widget.c;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final held = UiScope.of(context).held;
    if (identical(held, _held)) return;
    _held?.removeListener(_follow);
    _held = held?..addListener(_follow);
    _follow();
  }

  @override
  void dispose() {
    _held?.removeListener(_follow);
    super.dispose();
  }

  /// Puts the mark where the place is once the frame is laid out.
  void _follow() {
    if (_held?.place?.target != c.node.handle && _heldMark == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final mark = _markOfHeld();
      if (mark != _heldMark) setState(() => _heldMark = mark);
    });
  }

  Rect? _markOfHeld() {
    final place = _held?.place;
    if (place == null || place.target != c.node.handle) return null;
    final own = context.findRenderObject()! as RenderBox;
    if (place.child == null) return Offset.zero & own.size;
    for (final (node, box) in _children()) {
      if (node.handle != place.child) continue;
      return _mark(
        place.position,
        box.localToGlobal(Offset.zero, ancestor: own) & box.size,
      );
    }
    return null;
  }

  bool get _horizontal =>
      const {'horizontal', 'row'}.contains(c.keyword('direction'));

  /// The mark of [position] at a child that is at [rect].
  Rect _mark(String position, Rect rect) => switch (position) {
    'before' when _horizontal => Rect.fromLTWH(
      rect.left,
      rect.top,
      2,
      rect.height,
    ),
    'before' => Rect.fromLTWH(rect.left, rect.top, rect.width, 2),
    'after' when _horizontal => Rect.fromLTWH(
      rect.right - 2,
      rect.top,
      2,
      rect.height,
    ),
    'after' => Rect.fromLTWH(rect.left, rect.bottom - 2, rect.width, 2),
    _ => rect,
  };

  bool _takes(Object? data) =>
      data is _Dragged &&
      identical(data.store, c.store) &&
      data.node.handle != c.node.handle &&
      c.store.usable(c.node, 'drop');

  /// The boxes of the children of the node, as they are laid out now.
  Iterable<(WireNode, RenderBox)> _children() {
    final wanted = {for (final n in c.node.children) n.handle: n};
    final found = <(WireNode, RenderBox)>[];
    void visit(Element element) {
      final shown = element.widget;
      if (shown is NodeWidget) {
        final node = wanted[shown.handle];
        final box = element.findRenderObject();
        if (node != null && box is RenderBox && box.hasSize) {
          found.add((node, box));
        }
        // What is below another node is no child of this one.
        return;
      }
      element.visitChildElements(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  /// The place at [global]. The first and the last quarter of a child are
  /// before and after it, as in ui-backend-webview.
  _Landing _at(Offset global) {
    final own = context.findRenderObject()! as RenderBox;
    for (final (node, box) in _children()) {
      final at = box.globalToLocal(global);
      if (!box.size.contains(at)) continue;
      final rect = box.localToGlobal(Offset.zero, ancestor: own) & box.size;
      final part = _horizontal
          ? at.dx / box.size.width
          : at.dy / box.size.height;
      final position = switch (part) {
        < 0.25 => 'before',
        > 0.75 => 'after',
        _ => 'on',
      };
      return (position: position, child: node, mark: _mark(position, rect));
    }
    return (position: 'on', child: null, mark: Offset.zero & own.size);
  }

  void _drop(_Dragged dragged, Offset global) {
    final landing = _at(global);
    c.store.drop(
      dragged.node,
      c.node,
      position: landing.position,
      key: landing.child?.key,
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final mark = _landing?.mark ?? _heldMark;
    return DragTarget<Object>(
      onWillAcceptWithDetails: (details) => _takes(details.data),
      onMove: (details) {
        if (!_takes(details.data)) return;
        final landing = _at(details.offset);
        if (landing != _landing) setState(() => _landing = landing);
      },
      onLeave: (_) => setState(() => _landing = null),
      onAcceptWithDetails: (details) {
        setState(() => _landing = null);
        _drop(details.data as _Dragged, details.offset);
      },
      builder: (context, _, _) => Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (_) {
              _follow();
              return false;
            },
            child: widget.child,
          ),
          if (mark != null)
            Positioned.fromRect(
              rect: mark,
              child: IgnorePointer(
                key: const ValueKey('drop-mark'),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: color, width: 2),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
