/// Drag and drop between the nodes of one view: a node with `drag` is picked
/// up, a node with `on-drop` takes it.
library;

import 'package:flutter/gestures.dart';
// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ui_wire/ui_wire.dart';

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
  if (c.flag('drag') && c.store.usable(c.node, 'drag')) {
    child = _source(c, child);
  }
  return child;
}

Widget _source(NodeContext c, Widget child) {
  final data = _Dragged(c.store, c.node);
  final feedback = _Feedback(_nameOf(c.node), Theme.of(c.context));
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

/// What a node shows of itself, for the picture beside the pointer.
String _nameOf(WireNode n) {
  for (final prop in const ['label', 'title', 'string', 'text', 'alt']) {
    final v = n.props[prop];
    if (v is String && v.isNotEmpty) return v;
  }
  return '…';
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

  NodeContext get c => widget.c;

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
    final horizontal = const {
      'horizontal',
      'row',
    }.contains(c.keyword('direction'));
    for (final (node, box) in _children()) {
      final at = box.globalToLocal(global);
      if (!box.size.contains(at)) continue;
      final rect = box.localToGlobal(Offset.zero, ancestor: own) & box.size;
      final part = horizontal
          ? at.dx / box.size.width
          : at.dy / box.size.height;
      final (position, mark) = switch (part) {
        < 0.25 when horizontal => (
          'before',
          Rect.fromLTWH(rect.left, rect.top, 2, rect.height),
        ),
        < 0.25 => ('before', Rect.fromLTWH(rect.left, rect.top, rect.width, 2)),
        > 0.75 when horizontal => (
          'after',
          Rect.fromLTWH(rect.right - 2, rect.top, 2, rect.height),
        ),
        > 0.75 => (
          'after',
          Rect.fromLTWH(rect.left, rect.bottom - 2, rect.width, 2),
        ),
        _ => ('on', rect),
      };
      return (position: position, child: node, mark: mark);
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
    final landing = _landing;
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
          widget.child,
          if (landing != null)
            Positioned.fromRect(
              rect: landing.mark,
              child: IgnorePointer(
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
