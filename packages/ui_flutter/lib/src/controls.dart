/// Inputs that are no text field: boxes, choices, a slider, a split.
library;

import 'dart:math' as math;

// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ui_wire/ui_wire.dart';

import 'node.dart';

const _gap = 8.0;

/// The space between children: `none`, `s`, `m` or `l`, or a number.
double gapOf(NodeContext c) =>
    c.number('gap')?.toDouble() ??
    switch (c.keyword('gap')) {
      'none' => 0,
      's' => 4,
      'l' => 16,
      _ => _gap,
    };

/// A pair written as a cons or a two-element list; anything else is both.
(Object?, Object?) pairOf(Object? v) => switch (v) {
  [final a, final b] => (a, b),
  Cons(:final car, :final cdr) => (car, cdr),
  _ => (v, v),
};

/// Whether the user can change this input now.
bool _editable(NodeContext c) =>
    c.handles('change') &&
    c.store.usable(c.node, 'change') &&
    !c.flag('read-only');

/// The label of an input, marked when a value is required.
String? _label(NodeContext c, [String prop = 'label']) {
  final label = c.text(prop);
  return label != null && c.flag('required') ? '$label *' : label;
}

/// [input] with its help and its error below it.
Widget _noted(NodeContext c, Widget input) {
  final error = c.prop('error');
  if (error == null && !c.flag('description')) return input;
  final style = c.theme.textTheme.bodySmall;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      input,
      if (c.flag('description')) Text(c.text('description')!, style: style),
      if (error != null)
        Text(
          error == true ? 'Not valid' : display(error),
          style: style?.copyWith(color: c.theme.colorScheme.error),
        ),
    ],
  );
}

Widget checkboxBuilder(NodeContext c) {
  final checked = c.prop('checked');
  final mixed = checked is Kw && checked.name == 'mixed';
  return _noted(
    c,
    MergeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(
            tristate: mixed,
            value: mixed ? null : checked != null,
            onChanged: _editable(c)
                ? (v) => c.fire('change', [v == true ? true : null])
                : null,
          ),
          if (c.flag('label')) Flexible(child: Text(_label(c)!)),
        ],
      ),
    ),
  );
}

Widget switchBuilder(NodeContext c) => _noted(
  c,
  MergeSemantics(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: _gap,
      children: [
        Switch(
          value: c.flag('checked'),
          onChanged: _editable(c)
              ? (v) => c.fire('change', [v ? true : null])
              : null,
        ),
        if (c.flag('label')) Flexible(child: Text(_label(c)!)),
      ],
    ),
  ),
);

/// The value and the label of each entry of the prop `options`.
List<(String, String)> _options(NodeContext c) {
  final options = c.prop('options');
  return [
    for (final o in options is List ? options : const [])
      if (pairOf(o) case (final value, final label))
        (display(value), display(label)),
  ];
}

Widget selectBuilder(NodeContext c) {
  final value = c.text('value');
  final options = _options(c);
  return _noted(
    c,
    Row(
      mainAxisSize: MainAxisSize.min,
      spacing: _gap,
      children: [
        if (c.flag('label')) Text(_label(c)!),
        DropdownButton<String>(
          value: options.any((o) => o.$1 == value) ? value : null,
          items: [
            for (final (value, label) in options)
              DropdownMenuItem(value: value, child: Text(label)),
          ],
          onChanged: _editable(c)
              ? (v) {
                  if (v != null) c.fire('change', [v]);
                }
              : null,
        ),
      ],
    ),
  );
}

Widget radioGroupBuilder(NodeContext c) {
  final editable = _editable(c);
  void choose(String? value) {
    if (value != null) c.fire('change', [value]);
  }

  return _noted(
    c,
    Semantics(
      label: c.text('legend'),
      container: true,
      explicitChildNodes: true,
      child: RadioGroup<String>(
        groupValue: c.text('value'),
        onChanged: choose,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (c.flag('legend'))
              ExcludeSemantics(child: Text(_label(c, 'legend')!)),
            for (final (value, label) in _options(c))
              MergeSemantics(
                key: ValueKey<String>(value),
                child: InkWell(
                  onTap: editable ? () => choose(value) : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Radio<String>(value: value, enabled: editable),
                      Text(label),
                      const SizedBox(width: _gap),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

Widget sliderBuilder(NodeContext c) {
  final min = c.number('min') ?? 0;
  final max = math.max(min, c.number('max') ?? 100);
  final step = c.number('step');
  final value = (c.number('value') ?? min).clamp(min, max);
  final whole = min is int && (step == null || step is int);

  /// A number of the kind the program gave: whole when its steps are.
  num given(double v) => whole || v == v.roundToDouble() ? v.round() : v;

  return _noted(
    c,
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (c.flag('label')) Text('${_label(c)}: ${display(value)}'),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Slider(
            value: value.toDouble(),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: step == null || step <= 0 || max == min
                ? null
                : math.max(1, ((max - min) / step).round()),
            label: display(value),
            onChanged: _editable(c)
                ? (v) {
                    final next = given(v);
                    if (next != value) c.fire('change', [next]);
                  }
                : null,
          ),
        ),
      ],
    ),
  );
}

Widget splitBuilder(NodeContext c) => _Split(c);

/// Two panes and a divider. The divider follows the pointer here; the run
/// hears the position when it is let go.
class _Split extends StatefulWidget {
  const _Split(this.c);
  final NodeContext c;

  @override
  State<_Split> createState() => _SplitState();
}

class _SplitState extends State<_Split> {
  static const _bar = 16.0;

  /// The position under the pointer, while it drags.
  double? _dragged;

  void _end() {
    final dragged = _dragged;
    if (dragged == null) return;
    final position = dragged.round();
    setState(() => _dragged = null);
    if (position != widget.c.number('position')) {
      widget.c.fire('change', [position]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final vertical = c.keyword('direction') == 'vertical';
    final editable = c.handles('change') && c.store.usable(c.node, 'change');
    final position = _dragged ?? (c.number('position') ?? 50).toDouble();
    final panes = c.children();
    if (panes.length < 2) {
      return Column(mainAxisSize: MainAxisSize.min, children: panes);
    }
    return LayoutBuilder(
      builder: (context, box) {
        final given = vertical ? box.maxHeight : box.maxWidth;
        final extent = given.isFinite ? given : 400.0;
        final free = math.max(1.0, extent - _bar);
        void drag(DragUpdateDetails details) => setState(
          () => _dragged = (position + details.primaryDelta! / free * 100)
              .clamp(1, 99),
        );
        final bar = Tooltip(
          message: 'Resize',
          child: MouseRegion(
            cursor: vertical
                ? SystemMouseCursors.resizeRow
                : SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: editable && !vertical ? drag : null,
              onHorizontalDragEnd: editable && !vertical ? (_) => _end() : null,
              onVerticalDragUpdate: editable && vertical ? drag : null,
              onVerticalDragEnd: editable && vertical ? (_) => _end() : null,
              child: SizedBox(
                width: vertical ? extent : _bar,
                height: vertical ? _bar : 48,
                child: Icon(
                  vertical ? Icons.drag_handle : Icons.drag_indicator,
                  size: _bar,
                ),
              ),
            ),
          ),
        );
        final first = free * position.clamp(1, 99) / 100;
        final rest = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          children: panes.sublist(1),
        );
        return vertical
            ? SizedBox(
                height: extent,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: first,
                      child: SingleChildScrollView(
                        primary: false,
                        child: panes.first,
                      ),
                    ),
                    bar,
                    Expanded(
                      child: SingleChildScrollView(primary: false, child: rest),
                    ),
                  ],
                ),
              )
            : SizedBox(
                width: extent,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: first, child: panes.first),
                    bar,
                    Expanded(child: rest),
                  ],
                ),
              );
      },
    );
  }
}
