/// Windows on lists: `collection`, and the lists with a selection. The run
/// sends some rows of a list; the event `range` asks for others.
library;

// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ui_wire/ui_wire.dart';

import 'controls.dart';
import 'drag.dart';
import 'node.dart';
import 'text_field.dart';

/// How many rows a tap on "More…" asks for, and the opening of an item.
const _page = 20;

/// The rows of a list node and where each is in the whole list.
class _Rows {
  _Rows(NodeContext c)
    : nodes = c.node.children,
      _offset = c.number('offset')?.toInt() ?? 0,
      _indices = switch (c.prop('indices')) {
        final List<Object?> l => l.whereType<int>().toList(),
        _ => null,
      } {
    total = c.number('total')?.toInt() ?? end;
  }

  final List<WireNode> nodes;
  final int _offset;
  final List<int>? _indices;

  /// How many rows the list has; those up to the last sent when the run
  /// does not say.
  late final int total;

  /// The index after the last row sent.
  int get end => nodes.isEmpty
      ? _offset
      : (_indices?.elementAtOrNull(nodes.length - 1) ??
                _offset + nodes.length - 1) +
            1;

  /// The row at [index], or null when the run did not send it.
  WireNode? operator [](int index) {
    final indices = _indices;
    final i = indices == null ? index - _offset : indices.indexOf(index);
    return i >= 0 && i < nodes.length ? nodes[i] : null;
  }
}

Widget collectionBuilder(NodeContext c) => _LazyList(c, row: c.childOf);

/// A lazy list. A row the run did not send is a placeholder, and showing one
/// fires `range`.
class _LazyList extends StatefulWidget {
  const _LazyList(this.c, {required this.row});
  final NodeContext c;
  final Widget Function(WireNode row) row;

  @override
  State<_LazyList> createState() => _LazyListState();
}

class _LazyListState extends State<_LazyList> {
  (int, int)? _asked;
  int? _first;
  int _last = 0;

  /// A row the view lacks was built: after this frame, one `range` asks
  /// for every such row of the frame.
  void _ask(int index) {
    if (!widget.c.handles('range')) return;
    if (_first == null) {
      _first = _last = index;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final range = (_first!, _last - _first! + 1);
        _first = null;
        if (!mounted || range == _asked) return;
        _asked = range;
        widget.c.fire('range', [range.$1, range.$2]);
      });
    } else {
      if (index < _first!) _first = index;
      if (index > _last) _last = index;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final rows = _Rows(c);
    final horizontal = c.keyword('direction') == 'horizontal';
    final gap = gapOf(c);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: horizontal ? 120 : 400),
      child: ListView.builder(
        shrinkWrap: true,
        primary: false,
        scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
        itemCount: rows.total,
        itemBuilder: (context, index) {
          final node = rows[index];
          if (node == null) _ask(index);
          return Padding(
            padding: horizontal
                ? EdgeInsets.only(right: gap)
                : EdgeInsets.only(bottom: gap),
            child: node != null
                ? widget.row(node)
                : const SizedBox(
                    height: 32,
                    width: 32,
                    child: Center(child: Text('…')),
                  ),
          );
        },
      ),
    );
  }
}

/// The rows of a list that is not lazy, with a button before and after them
/// where the run has more.
List<Widget> _rowsWithMore(NodeContext c, Widget Function(WireNode row) row) {
  final rows = _Rows(c);
  Widget more(String text, int from, int count) => TextButton(
    onPressed: c.firing('range', [from, count]),
    child: Text(text),
  );
  final first = rows.nodes.isEmpty || rows._indices != null ? 0 : rows._offset;
  final before = first < _page ? first : _page;
  final after = rows.total - rows.end;
  return [
    if (before > 0) more('Earlier…', first - before, before),
    for (final n in rows.nodes) row(n),
    if (after > 0) more('More…', rows.end, after < _page ? after : _page),
  ];
}

// ---- selection ----

/// The keys the prop `selected` of a list holds.
List<Object?> _selected(WireNode list) => switch (list.props['selected']) {
  final List<Object?> l => l,
  _ => const [],
};

/// A row of the list [list] that can be selected and activated as [key].
class _Selectable extends StatelessWidget {
  const _Selectable(
    this.c, {
    required this.list,
    required this.row,
    required this.selection,
    required this.child,
  });
  final NodeContext c;
  final WireNode list;
  final WireNode row;

  /// What stands for the row in a selection.
  final Object? selection;
  final Widget child;

  void _select() {
    final selected = _selected(list);
    final others = [
      for (final k in selected)
        if (!wireEquals(k, selection)) k,
    ];
    final List<Object?> next;
    if (list.props['selection-mode'] case Kw(name: 'multiple')) {
      next = others.length < selected.length
          ? others
          : [...selected, selection];
    } else {
      if (selected.length == 1 && others.isEmpty) return;
      next = [selection];
    }
    c.store.fire(list, 'select', [next]);
  }

  bool _can(String event) =>
      c.store.handles(list, event) &&
      c.store.usable(list, event) &&
      c.store.usable(row, event);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // The selection is a prop of the list, not of the row.
    listenable: c.store.of(list.handle),
    builder: (context, _) {
      final none = switch (list.props['selection-mode']) {
        Kw(name: 'none') => true,
        _ => false,
      };
      final selected = _selected(list).any((k) => wireEquals(k, selection));
      return Semantics(
        selected: selected,
        child: InkWell(
          onTap: !none && _can('select') ? _select : null,
          onDoubleTap: _can('activate')
              ? () => c.store.fire(list, 'activate', [selection])
              : null,
          child: Ink(
            color: selected
                ? Theme.of(context).colorScheme.secondaryContainer
                : null,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: child,
          ),
        ),
      );
    },
  );
}

Widget optionBuilder(NodeContext c) {
  final enabled = c.store.usable(c.node, 'select');
  final label = Text(
    c.text('label') ?? '',
    style: enabled ? null : TextStyle(color: c.theme.disabledColor),
  );
  if (!c.flag('description')) return label;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      label,
      Text(c.text('description')!, style: c.theme.textTheme.bodySmall),
    ],
  );
}

/// [body] below the label of a list.
Widget _labelled(NodeContext c, Widget body) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  mainAxisSize: MainAxisSize.min,
  children: [
    if (c.flag('label'))
      Text(c.text('label')!, style: c.theme.textTheme.labelLarge),
    body,
  ],
);

Widget listboxBuilder(NodeContext c) => _labelled(
  c,
  _LazyList(
    c,
    row: (n) => rowKeys(
      c,
      n,
      _Selectable(
        c,
        list: c.node,
        row: n,
        selection: n.key,
        child: c.childOf(n),
      ),
    ),
  ),
);

Widget treeBuilder(NodeContext c) => _labelled(
  c,
  Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: _rowsWithMore(c, c.childOf),
  ),
);

/// An item and, while it is expanded, the items below it.
Widget treeItemBuilder(NodeContext c) {
  WireNode? tree = c.node.parent;
  while (tree != null && c.widgetNameOf(tree) != 'tree') {
    tree = tree.parent;
  }
  // The run says 0 for a leaf and nothing when it does not know yet.
  final branch = c.node.props.containsKey('total')
      ? c.prop('total') != 0
      : c.node.children.isNotEmpty;
  final open = branch && c.flag('expanded');
  final canToggle = c.store.usable(c.node, 'toggle');
  final label = Text(c.text('label') ?? '');
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (branch)
            IconButton(
              icon: Icon(open ? Icons.expand_more : Icons.chevron_right),
              tooltip: open ? 'Collapse' : 'Expand',
              onPressed:
                  canToggle &&
                      (c.handles('toggle') || (!open && c.handles('range')))
                  ? () {
                      c.fire('toggle', [open ? null : true]);
                      // An item that was never opened has no rows yet.
                      if (!open && c.node.children.isEmpty) {
                        c.fire('range', [0, _page]);
                      }
                    }
                  : null,
            )
          else
            const SizedBox(width: 40, height: 32),
          Flexible(
            child: tree == null
                ? label
                : _Selectable(
                    c,
                    list: tree,
                    row: c.node,
                    // From the tree down.
                    selection: c.node.keyPath.sublist(tree.keyPath.length),
                    child: label,
                  ),
          ),
        ],
      ),
      if (open)
        Padding(
          padding: const EdgeInsets.only(left: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: _rowsWithMore(c, c.childOf),
          ),
        ),
    ],
  );
}

Widget comboboxBuilder(NodeContext c) => _Combobox(c);

/// A text field, and below it the options the run sent for its text.
class _Combobox extends StatefulWidget {
  const _Combobox(this.c);
  final NodeContext c;

  @override
  State<_Combobox> createState() => _ComboboxState();
}

class _ComboboxState extends State<_Combobox> {
  /// The searched text at which an option was chosen, until it changes.
  String? _chosenAt;

  /// What the field shows: the text searched for, or the chosen option.
  String get _text {
    final c = widget.c;
    final text = c.text('text') ?? '';
    if (_chosenAt != text) _chosenAt = null;
    if (text.isNotEmpty && _chosenAt == null) return text;
    final value = c.prop('value');
    for (final n in c.node.children) {
      if (value != null && wireEquals(n.key, value)) {
        return display(n.props['label']);
      }
    }
    return display(value);
  }

  void _choose(WireNode option) {
    setState(() => _chosenAt = widget.c.text('text') ?? '');
    widget.c.fire('change', [option.key]);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final free = c.flag('free');
    final canChoose =
        c.handles('change') &&
        c.store.usable(c.node, 'change') &&
        !c.flag('read-only');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        WireTextField(
          c,
          kind: TextFieldKind.line,
          value: _text,
          // With `free` a text that is no option is a value too.
          event: free && !c.handles('search') ? 'change' : 'search',
          submitEvent: free ? 'change' : 'submit',
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 200),
          child: SingleChildScrollView(
            primary: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: _rowsWithMore(
                c,
                (n) => rowKeys(
                  c,
                  n,
                  Semantics(
                    selected: wireEquals(n.key, c.prop('value')),
                    child: InkWell(
                      onTap: canChoose && c.store.usable(n, 'select')
                          ? () => _choose(n)
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: c.childOf(n),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
