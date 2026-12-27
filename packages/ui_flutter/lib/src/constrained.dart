/// A `constrained` container behind a wire: the view says the sizes of its
/// children as facts, the run solves the constraints and says where each
/// child goes. Contract: cl-stack docs/capabilities/ui.md, "Layout for a view
/// behind a wire".
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:ui_wire/ui_wire.dart';

import 'node.dart';
import 'store.dart';

/// Whether [node] is a `constrained` container.
bool isConstrained(UiStore store, WireNode node) =>
    store.catalog.widgetOf(node) == 'constrained';

/// Whether [node] is secret, or in a secret node.
bool isSecret(WireNode node) {
  for (WireNode? n = node; n != null; n = n.parent) {
    if (a11yOf(n, 'secret') != null) return true;
  }
  return false;
}

/// Whether the run places the children of [node], a `constrained` container.
/// It tells nobody the constraints of a secret one.
bool isPlaced(UiStore store, WireNode node) =>
    store.view.saysPlaces && isConstrained(store, node) && !isSecret(node);

const _fields = {
  'text-input',
  'textarea',
  'number-input',
  'date-input',
  'combobox',
};

/// [built] with the size it is measured by where that is not its own. A
/// secret node has a fixed one, so that nothing around it tells its length. A
/// field has a fixed width: what is typed in it moves nothing.
Widget measured(NodeContext c, Widget built) {
  final field = _fields.contains(c.widgetNameOf(c.node));
  if (c.a11y('secret') != null) {
    return FixedMeasure(
      width: field ? 200 : 160,
      height: field ? 56 : 24,
      child: built,
    );
  }
  if (!field) return built;
  var inside = false;
  if (c.store.view.saysPlaces) {
    for (var n = c.node.parent; n != null && !inside; n = n.parent) {
      inside = isConstrained(c.store, n);
    }
  }
  // Always there for a field, so that it keeps its state.
  return FixedMeasure(width: inside ? 120 : null, child: built);
}

/// Answers a parent that asks for the natural size of [child] with [width]
/// and [height], where they are given. The layout is the child's own.
class FixedMeasure extends SingleChildRenderObjectWidget {
  const FixedMeasure({super.key, this.width, this.height, super.child});
  final double? width;
  final double? height;

  @override
  RenderFixedMeasure createRenderObject(BuildContext context) =>
      RenderFixedMeasure(width, height);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderFixedMeasure renderObject,
  ) => renderObject.fix(width, height);
}

class RenderFixedMeasure extends RenderProxyBox {
  RenderFixedMeasure(this._width, this._height);
  double? _width;
  double? _height;

  /// Whether nothing of the child shows in what this says.
  bool get opaque => _width != null && _height != null;

  void fix(double? width, double? height) {
    if (width == _width && height == _height) return;
    _width = width;
    _height = height;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _width ?? super.computeMinIntrinsicWidth(height);
  @override
  double computeMaxIntrinsicWidth(double height) =>
      _width ?? super.computeMaxIntrinsicWidth(height);
  @override
  double computeMinIntrinsicHeight(double width) =>
      _height ?? super.computeMinIntrinsicHeight(width);
  @override
  double computeMaxIntrinsicHeight(double width) =>
      _height ?? super.computeMaxIntrinsicHeight(width);
}

/// Whether anything below [object] is measured by a fixed size for a secret.
bool _holdsSecret(RenderObject object) {
  if (object is RenderFixedMeasure && object.opaque) return true;
  var found = false;
  object.visitChildren((child) => found = found || _holdsSecret(child));
  return found;
}

/// Whether the natural size of [object] can be known. Flutter throws for a
/// child that builds itself from its size, and says 0 in a release.
bool _measurable(RenderObject object) {
  if (object is RenderFixedMeasure && object.opaque) return true;
  if (object is RenderConstrainedBoxes) return true;
  if (object is RenderAbstractLayoutBuilderMixin ||
      object is RenderViewportBase ||
      object is RenderListWheelViewport) {
    return false;
  }
  var can = true;
  object.visitChildren((child) => can = can && _measurable(child));
  return can;
}

/// What a container knows of one of its children.
typedef BoxChild = ({
  int handle,
  WirePlace? place,

  /// Not said to the run: a secret, or a container, which the run sizes.
  bool silent,
  bool field,

  /// Takes the height of its place and no more.
  bool tight,
});

/// The children of a `constrained` container: each in its place, and a stack
/// before the run said any.
class ConstrainedBoxes extends MultiChildRenderObjectWidget {
  const ConstrainedBoxes({
    super.key,
    required this.handle,
    required this.of,
    required this.gap,
    required this.horizontal,
    required this.reports,
    required super.children,
  });

  final int handle;

  /// One for each of [children].
  final List<BoxChild> of;
  final double gap;

  /// Whether the stack is a row.
  final bool horizontal;
  final LayoutReports? reports;

  @override
  RenderConstrainedBoxes createRenderObject(BuildContext context) =>
      RenderConstrainedBoxes(this);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderConstrainedBoxes renderObject,
  ) => renderObject.widget = this;
}

/// The builder of a `constrained` container whose places the run says.
Widget constrainedBuilder(NodeContext c, {required double gap}) {
  final direction = c.keyword('direction');
  return ConstrainedBoxes(
    handle: c.node.handle,
    gap: gap,
    horizontal: direction == 'horizontal' || direction == 'row',
    reports: c.scope.layouts,
    of: [
      for (final n in c.node.children)
        (
          handle: n.handle,
          place: c.store.view.placeOf(n.handle),
          silent: isConstrained(c.store, n) || isSecret(n),
          field: _fields.contains(c.widgetNameOf(n)),
          tight: isConstrained(c.store, n) || c.widgetNameOf(n) == 'scroll',
        ),
    ],
    children: c.children(),
  );
}

/// The natural size of a child; [height] is that at the width [at].
typedef BoxSize = ({int least, int? natural, int height, double at});

class _BoxData extends ContainerBoxParentData<RenderBox> {
  late BoxChild of;
  BoxSize? size;
  bool clipped = false;
}

class RenderConstrainedBoxes extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _BoxData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _BoxData> {
  RenderConstrainedBoxes(this._widget);

  /// The height that stands for a child whose own cannot be known.
  static const double _unknown = 300;

  ConstrainedBoxes get widget => _widget;
  ConstrainedBoxes _widget;
  set widget(ConstrainedBoxes value) {
    if (!identical(value.reports, _widget.reports)) {
      _widget.reports?._remove(this);
      if (attached) value.reports?._add(this);
    }
    _widget = value;
    markNeedsLayout();
  }

  bool _overflows = false;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _BoxData) child.parentData = _BoxData();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _widget.reports?._add(this);
  }

  @override
  void detach() {
    _widget.reports?._remove(this);
    super.detach();
  }

  static _BoxData _data(RenderBox child) => child.parentData! as _BoxData;

  // What the container needs is that of its children as a stack. It does not
  // depend on the places: an answer never changes the container's own size.

  double _most(double Function(RenderBox child) of, {bool sum = false}) {
    var most = 0.0;
    var total = 0.0;
    var count = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final one = _measurable(child) ? of(child) : _unknown;
      most = math.max(most, one);
      total += one;
      count++;
    }
    return sum && count > 0 ? total + (count - 1) * _widget.gap : most;
  }

  double _share(double width) => _widget.horizontal && childCount > 0
      ? math.max(0, (width - (childCount - 1) * _widget.gap) / childCount)
      : width;

  @override
  double computeMinIntrinsicWidth(double height) => _most(
    (child) => child.getMinIntrinsicWidth(double.infinity),
    sum: _widget.horizontal,
  );

  @override
  double computeMaxIntrinsicWidth(double height) => _most(
    (child) => child.getMaxIntrinsicWidth(double.infinity),
    sum: _widget.horizontal,
  );

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _most(
    (child) => child.getMaxIntrinsicHeight(_share(width)),
    sum: !_widget.horizontal,
  );

  Size _sizeIn(BoxConstraints constraints) {
    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : computeMaxIntrinsicWidth(double.infinity);
    return constraints.constrain(
      Size(
        width,
        constraints.hasTightHeight
            ? constraints.maxHeight
            : computeMaxIntrinsicHeight(width),
      ),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _sizeIn(constraints);

  BoxSize? _measure(RenderBox child, BoxChild of) {
    if (of.silent || !_measurable(child)) return null;
    final natural = child.getMaxIntrinsicWidth(double.infinity);
    final at =
        of.place?.width.toDouble() ??
        (of.field ? size.width : math.min(natural.ceilToDouble(), size.width));
    return (
      least: child.getMinIntrinsicWidth(double.infinity).ceil(),
      natural: of.field ? null : natural.ceil(),
      height: child.getMaxIntrinsicHeight(at).ceil(),
      at: at,
    );
  }

  @override
  void performLayout() {
    size = _sizeIn(constraints);
    var end = 0.0;
    var placed = false;
    var i = 0;
    final loose = <RenderBox>[];
    _overflows = false;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = _data(child)..of = _widget.of[i++];
      data.size = _measure(child, data.of);
      data.clipped = false;
      final place = data.of.place;
      if (place == null) {
        loose.add(child);
        continue;
      }
      placed = true;
      final width = place.width.toDouble();
      final height = place.height.toDouble();
      // One that needs more height than it has is cut off, not squeezed.
      child.layout(
        data.of.tight || !_measurable(child)
            ? BoxConstraints.tightFor(width: width, height: height)
            : BoxConstraints(
                minWidth: width,
                maxWidth: width,
                minHeight: height,
              ),
        parentUsesSize: true,
      );
      data
        ..offset = Offset(place.left.toDouble(), place.top.toDouble())
        ..clipped = child.size.height > height;
      end = math.max(end, data.offset.dy + height);
      _overflows |= _leaves(child);
    }
    if (placed) end += _widget.gap;
    final row = _widget.horizontal && !placed;
    var along = end;
    for (final child in loose) {
      child.layout(
        BoxConstraints(maxWidth: row ? _share(size.width) : size.width),
        parentUsesSize: true,
      );
      _data(child).offset = row
          ? Offset(along, math.max(0, (size.height - child.size.height) / 2))
          : Offset(0, along);
      along += (row ? child.size.width : child.size.height) + _widget.gap;
      _overflows |= _leaves(child);
    }
    _widget.reports?._schedule();
  }

  /// Where [child] can be seen, in this box.
  Rect _shown(RenderBox child) {
    final data = _data(child);
    final place = data.of.place;
    return data.offset &
        (data.clipped && place != null
            ? Size(child.size.width, place.height.toDouble())
            : child.size);
  }

  bool _leaves(RenderBox child) {
    final at = _shown(child);
    return at.left < 0 ||
        at.top < 0 ||
        at.right > size.width ||
        at.bottom > size.height;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (var child = lastChild; child != null; child = childBefore(child)) {
      final one = child;
      if (!_shown(one).contains(position)) continue;
      final hit = result.addWithPaintOffset(
        offset: _data(one).offset,
        position: position,
        hitTest: (result, at) => one.hitTest(result, position: at),
      );
      if (hit) return true;
    }
    return false;
  }

  final LayerHandle<ClipRectLayer> _clip = LayerHandle();

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_overflows) {
      _clip.layer = context.pushClipRect(
        needsCompositing,
        offset,
        Offset.zero & size,
        _paint,
        oldLayer: _clip.layer,
      );
    } else {
      _clip.layer = null;
      _paint(context, offset);
    }
  }

  void _paint(PaintingContext context, Offset offset) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final one = child;
      if (_data(one).clipped) {
        context.pushClipRect(
          needsCompositing,
          offset,
          _shown(one),
          (context, offset) =>
              context.paintChild(one, offset + _data(one).offset),
        );
      } else {
        context.paintChild(one, offset + _data(one).offset);
      }
    }
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) {
    if (child is! RenderBox) return null;
    return _overflows || _data(child).clipped
        ? _shown(child).intersect(Offset.zero & size)
        : null;
  }
}

/// A child's height, as it was measured and as the run knows it.
class _Height {
  _Height(this.at, this.height) : said = height;
  double at;
  int height;
  int said;

  /// How often it was said again because an answer gave another width.
  int spent = 0;
}

/// Says the sizes of the `constrained` containers of one view to the run:
/// the facts `layout:PATH:WHAT`. One report is under way at a time. The next
/// one goes when an answer or a frame came, or after [patience]: an answer
/// that changes nothing is not sent.
class LayoutReports {
  LayoutReports(this.store) {
    _layouts = store.view.layouts;
    _commit = store.view.commit;
    store.changes.addListener(_changed);
  }

  final UiStore store;

  static const Duration patience = Duration(milliseconds: 100);

  /// A height that follows its width is said this often after one resize or
  /// frame. Sizes that chase each other end there.
  static const int follows = 2;

  /// A run takes 1024 facts of a view, and a view has some more than these.
  /// Part of a layout would be a wrong one, so of a larger one nothing is
  /// said.
  static const int most = 1000;

  final Set<RenderConstrainedBoxes> _boxes = {};
  final Map<int, Size> _sizes = {};
  final Map<int, _Height> _heights = {};
  Map<String, int> _said = {};
  late int _layouts;
  late int? _commit;
  Timer? _waiting;
  bool _scheduled = false;
  bool _disposed = false;

  void _add(RenderConstrainedBoxes box) => _boxes.add(box);

  void _remove(RenderConstrainedBoxes box) {
    if (_boxes.remove(box)) _schedule();
  }

  void dispose() {
    _disposed = true;
    _waiting?.cancel();
    store.changes.removeListener(_changed);
  }

  void _changed() {
    final view = store.view;
    if (view.layouts == _layouts && view.commit == _commit) return;
    if (view.commit != _commit) _again();
    _layouts = view.layouts;
    _commit = view.commit;
    _waiting?.cancel();
    _waiting = null;
    if (_boxes.isEmpty && _said.isEmpty) return;
    // The sizes are those of the layout to come.
    _schedule();
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _again() {
    for (final height in _heights.values) {
      height.spent = 0;
    }
  }

  void _schedule() {
    if (_scheduled || _disposed) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      _report();
    });
  }

  void _report() {
    if (_disposed || _waiting != null || !store.view.saysPlaces) return;
    if (store.view.link == WireLink.detached) return;
    final now = _measure();
    final facts = <(Object?, Object?)>[
      // What is gone first: it makes room for what is new.
      for (final name in _said.keys)
        if (!now.containsKey(name)) (name, null),
      for (final e in now.entries)
        if (_said[e.key] != e.value) (e.key, e.value),
    ];
    if (facts.isEmpty) return;
    _said = now;
    _waiting = Timer(patience, () {
      _waiting = null;
      _report();
    });
    store.view.setFacts(facts);
  }

  static bool _isOutermost(RenderObject box) {
    for (var up = box.parent; up != null; up = up.parent) {
      if (up is RenderConstrainedBoxes) return false;
    }
    return true;
  }

  Map<String, int> _measure() {
    final view = store.view;
    final boxes = [
      for (final box in _boxes)
        if (box.attached && box.hasSize) box,
    ];
    for (final box in boxes) {
      final handle = box.widget.handle;
      if (_isOutermost(box) && _sizes[handle] != box.size) {
        _sizes[handle] = box.size;
        _again();
      }
    }
    final now = <String, int>{};
    for (final box in boxes) {
      final node = view.node(box.widget.handle);
      if (node == null) continue;
      final parent = node.parent;
      if (parent == null || !isConstrained(store, parent)) {
        if (pathText(node.keyPath) case final path?) {
          now['layout:$path:width'] = box.size.width.floor();
          now['layout:$path:height'] = box.size.height.floor();
        }
      }
      for (
        var child = box.firstChild;
        child != null;
        child = box.childAfter(child)
      ) {
        final data = RenderConstrainedBoxes._data(child);
        final size = data.size;
        final one = view.node(data.of.handle);
        if (size == null || one == null) continue;
        final path = pathText(one.keyPath);
        if (path == null) continue;
        now['layout:$path:min-width'] = size.least;
        if (size.natural case final width?) {
          now['layout:$path:natural-width'] = width;
        }
        now['layout:$path:natural-height'] = _height(data.of.handle, size);
      }
    }
    _heights.removeWhere((handle, _) => view.node(handle) == null);
    _sizes.removeWhere((handle, _) => view.node(handle) == null);
    return now.length > most ? {} : now;
  }

  int _height(int handle, BoxSize size) {
    final known = _heights[handle];
    if (known == null) {
      return (_heights[handle] = _Height(size.at, size.height)).said;
    }
    // At the same width it is the child that changed, and no answer.
    final itself = size.at == known.at && size.height != known.height;
    known
      ..at = size.at
      ..height = size.height;
    if (size.height != known.said && (itself || known.spent < follows)) {
      if (!itself) known.spent++;
      known.said = size.height;
    }
    return known.said;
  }
}

/// [keyPath] as the run prints it in the name of a fact (`ui-path-string`),
/// or null when it has a key whose printed form is not known here.
String? pathText(List<Object?> keyPath) {
  final out = <String>[];
  for (final key in keyPath) {
    final text = switch (key) {
      [Kw(name: 'run-key'), final name] => switch (_printed(name)) {
        final String printed => '@$printed',
        null => null,
      },
      _ => _printed(key),
    };
    if (text == null) return null;
    out.add(text);
  }
  return out.join('/');
}

final _plain = RegExp(r'^(?=.*[a-z])[a-z0-9*+/<>=!?%$&_~-]+$');

String? _printed(Object? key) => switch (key) {
  String() => key,
  int() || BigInt() => '$key',
  Kw(:final name) when _plain.hasMatch(name) => ':${name.toUpperCase()}',
  Sym(package: 'ui-protocol' || 'common-lisp', :final name)
      when _plain.hasMatch(name) =>
    name.toUpperCase(),
  _ => null,
};

/// The children of a window below each other. [fill], the index of one of
/// them or null, is as high as what the others leave of [viewport].
class WindowColumn extends MultiChildRenderObjectWidget {
  const WindowColumn({
    super.key,
    required this.viewport,
    required this.gap,
    this.fill,
    required super.children,
  });

  final double viewport;
  final double gap;
  final int? fill;

  @override
  RenderWindowColumn createRenderObject(BuildContext context) =>
      RenderWindowColumn(viewport, gap, fill);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderWindowColumn renderObject,
  ) {
    if (renderObject.viewport == viewport &&
        renderObject.gap == gap &&
        renderObject.fill == fill) {
      return;
    }
    renderObject
      ..viewport = viewport
      ..gap = gap
      ..fill = fill
      ..markNeedsLayout();
  }
}

class _ColumnData extends ContainerBoxParentData<RenderBox> {}

class RenderWindowColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ColumnData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ColumnData> {
  RenderWindowColumn(this.viewport, this.gap, this.fill);
  double viewport;
  double gap;
  int? fill;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ColumnData) child.parentData = _ColumnData();
  }

  @override
  void performLayout() {
    final loose = BoxConstraints(maxWidth: constraints.maxWidth);
    final children = getChildrenAsList();
    final filling = switch (fill) {
      final i? when i < children.length => children[i],
      _ => null,
    };
    var rest = viewport - math.max(0, children.length - 1) * gap;
    for (final child in children) {
      if (identical(child, filling)) continue;
      child.layout(loose, parentUsesSize: true);
      if (filling == null) continue;
      // The run hears what is left: a secret does not show in it.
      rest -= _holdsSecret(child) && _measurable(child)
          ? child.getMaxIntrinsicHeight(constraints.maxWidth)
          : child.size.height;
    }
    // With no room left it is as high as its contents.
    filling?.layout(
      rest > 0 ? loose.tighten(height: rest) : loose,
      parentUsesSize: true,
    );
    var top = 0.0;
    var width = 0.0;
    for (final child in children) {
      (child.parentData! as _ColumnData).offset = Offset(0, top);
      top += child.size.height + gap;
      width = math.max(width, child.size.width);
    }
    size = constraints.constrain(Size(width, math.max(0, top - gap)));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
