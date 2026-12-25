/// The widgets of the ui-protocol 0.7.0 vocabulary, by the catalog's widget
/// names. Material widgets.
library;

// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ui_wire/ui_wire.dart';

import 'node.dart';
import 'service_widgets.dart';
import 'text_field.dart';

/// Widget name to builder, for every `widget` of `catalog.json` and the two
/// degraded forms.
final Map<String, NodeBuilder> standardBuilders = {
  'window': _window,
  'stack': _stack,
  'grid': _grid,
  'card': _card,
  'details': _details,
  'fieldset': _fieldset,
  'tabs': _tabs,
  'code-block': _codeBlock,
  'kv-list': _kvList,
  'badge': _badge,
  'table': _table,
  'form': _column,
  'text-input': (c) => WireTextField(c, kind: TextFieldKind.line),
  'textarea': (c) => WireTextField(c, kind: TextFieldKind.area),
  'number-input': (c) => WireTextField(c, kind: TextFieldKind.number),
  'date-input': (c) => WireTextField(c, kind: TextFieldKind.date),
  'checkbox': _checkbox,
  'select-input': _select,
  'submit-button': _submitButton,
  'button': _button,
  'text': (c) => Text(c.text('string') ?? ''),
  'menu-bar': _menuBar,
  'menu': _menu,
  'menu-item': _menuItem,
  'menu-separator': (c) => const Divider(height: 1),
  'dialog': _dialog,
  'alert': _alert,
  'collection': _collection,
  'link': linkBuilder,
  'file-chooser': fileChooserBuilder,
  'placeholder': (c) => UnknownNode(c.node.nodeClass),
};

const _gap = 8.0;

Widget _column(NodeContext c) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  mainAxisSize: MainAxisSize.min,
  spacing: _gap,
  children: c.children(),
);

/// A pair written as a two-element list or a cons.
(Object?, Object?) _pair(Object? v) => switch (v) {
  [final a, final b] => (a, b),
  Cons(:final car, :final cdr) => (car, cdr),
  _ => (v, v),
};

bool _overlay(NodeContext c, WireNode n) {
  final name = c.widgetNameOf(n);
  return name == 'dialog' || name == 'alert' || name == 'file-chooser';
}

Widget _window(NodeContext c) {
  final menus = <Widget>[];
  final body = <Widget>[];
  final overlays = <Widget>[];
  for (final n in c.node.children) {
    if (_overlay(c, n)) {
      overlays.add(Positioned.fill(child: c.childOf(n)));
    } else if (c.widgetNameOf(n) == 'menu-bar') {
      menus.add(c.childOf(n));
    } else {
      body.add(c.childOf(n));
    }
  }
  final close = c.firing('close');
  return Scaffold(
    appBar: AppBar(
      title: Text(c.text('title') ?? ''),
      actions: [
        if (close != null)
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close',
            onPressed: close,
          ),
      ],
    ),
    body: Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...menus,
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: _gap,
                  children: body,
                ),
              ),
            ),
          ],
        ),
        ...overlays,
      ],
    ),
  );
}

Widget _stack(NodeContext c) {
  final direction = c.keyword('direction');
  final gap = c.number('gap')?.toDouble() ?? _gap;
  if (direction == 'horizontal' || direction == 'row') {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      spacing: gap,
      children: [for (final w in c.children()) Flexible(key: w.key, child: w)],
    );
  }
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    spacing: gap,
    children: c.children(),
  );
}

Widget _grid(NodeContext c) {
  final columns = (c.number('columns')?.toInt() ?? 2).clamp(1, 12);
  final cells = c.children();
  return Column(
    mainAxisSize: MainAxisSize.min,
    spacing: _gap,
    children: [
      for (var i = 0; i < cells.length; i += columns)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: _gap,
          children: [
            for (var j = i; j < i + columns; j++)
              Expanded(
                child: j < cells.length ? cells[j] : const SizedBox.shrink(),
              ),
          ],
        ),
    ],
  );
}

Widget _card(NodeContext c) => Card(
  child: Padding(
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: _gap,
      children: [
        if (c.flag('title'))
          Text(c.text('title')!, style: c.theme.textTheme.titleMedium),
        ...c.children(),
        if (c.flag('footer'))
          Text(c.text('footer')!, style: c.theme.textTheme.bodySmall),
      ],
    ),
  ),
);

Widget _details(NodeContext c) {
  final open = c.flag('open');
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Semantics(
        button: true,
        expanded: open,
        child: InkWell(
          // With no handler the view still cannot open it: the run owns `open`.
          onTap: c.firing('toggle', [open ? null : true]),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(open ? Icons.expand_more : Icons.chevron_right),
                Text(c.text('summary') ?? ''),
              ],
            ),
          ),
        ),
      ),
      if (open)
        Padding(
          padding: const EdgeInsets.only(left: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: _gap,
            children: c.children(),
          ),
        ),
    ],
  );
}

Widget _fieldset(NodeContext c) => InputDecorator(
  decoration: InputDecoration(
    labelText: c.text('legend'),
    border: const OutlineInputBorder(),
  ),
  child: _column(c),
);

Widget _tabs(NodeContext c) {
  final tabs = c.prop('tabs');
  final list = tabs is List ? tabs : const [];
  final active = c.prop('active');
  var index = 0;
  final chips = <Widget>[];
  for (var i = 0; i < list.length; i++) {
    final (key, label) = _pair(list[i]);
    final selected = wireEquals(key, active);
    if (selected) index = i;
    chips.add(
      ChoiceChip(
        label: Text(display(label)),
        selected: selected,
        onSelected: c.handles('select') && c.store.usable(c.node, 'select')
            ? (_) => c.fire('select', [key])
            : null,
      ),
    );
  }
  final panes = c.children();
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    spacing: _gap,
    children: [
      Wrap(spacing: _gap, children: chips),
      if (index < panes.length) panes[index],
    ],
  );
}

Widget _codeBlock(NodeContext c) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(8),
  color: c.theme.colorScheme.surfaceContainerHighest,
  child: SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: SelectableText(
      c.text('text') ?? '',
      style: const TextStyle(
        fontFamily: 'monospace',
        fontFamilyFallback: ['Consolas', 'Courier New'],
      ),
    ),
  ),
);

Widget _kvList(NodeContext c) {
  final pairs = c.prop('pairs');
  return Table(
    defaultColumnWidth: const IntrinsicColumnWidth(),
    children: [
      for (final p in pairs is List ? pairs : const [])
        TableRow(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 16, bottom: 4),
              child: Text(
                display(_pair(p).$1),
                style: c.theme.textTheme.labelLarge,
              ),
            ),
            Text(display(_pair(p).$2)),
          ],
        ),
    ],
  );
}

Widget _badge(NodeContext c) {
  final scheme = c.theme.colorScheme;
  final (background, foreground) = switch (c.keyword('status')) {
    'ok' || 'success' => (Colors.green.shade100, Colors.green.shade900),
    'warn' || 'warning' => (Colors.amber.shade100, Colors.brown.shade900),
    'error' || 'danger' => (scheme.errorContainer, scheme.onErrorContainer),
    _ => (scheme.secondaryContainer, scheme.onSecondaryContainer),
  };
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(c.text('text') ?? '', style: TextStyle(color: foreground)),
  );
}

Widget _table(NodeContext c) {
  final columns = c.prop('columns');
  final rows = c.prop('rows');
  final names = <String>[];
  final labels = <String>[];
  for (final col in columns is List ? columns : const []) {
    final (name, label) = _pair(col);
    names.add(display(name));
    labels.add(display(label));
  }
  if (names.isEmpty) return const SizedBox.shrink();
  final sort = c.text('sort');
  final descending = sort != null && sort.startsWith('-');
  final sortIndex = sort == null
      ? -1
      : names.indexOf(descending ? sort.substring(1) : sort);
  final canSort = c.handles('sort') && c.store.usable(c.node, 'sort');
  final canActivate =
      c.handles('activate') && c.store.usable(c.node, 'activate');
  final page = c.number('page')?.toInt();
  final list = rows is List ? rows : const [];
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (c.flag('caption'))
        Text(c.text('caption')!, style: c.theme.textTheme.titleSmall),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          showCheckboxColumn: false,
          sortColumnIndex: sortIndex < 0 ? null : sortIndex,
          sortAscending: !descending,
          columns: [
            for (var i = 0; i < names.length; i++)
              DataColumn(
                label: Text(labels[i]),
                onSort: canSort
                    ? (_, _) => c.fire('sort', [
                        sortIndex == i && !descending
                            ? '-${names[i]}'
                            : names[i],
                      ])
                    : null,
              ),
          ],
          rows: [
            for (var r = 0; r < list.length; r++)
              DataRow(
                onSelectChanged: canActivate
                    ? (_) => c.fire('activate', [r])
                    : null,
                cells: [
                  for (var i = 0; i < names.length; i++)
                    DataCell(
                      Text(switch (list[r]) {
                        final List row when i < row.length => display(row[i]),
                        _ => '',
                      }),
                    ),
                ],
              ),
          ],
        ),
      ),
      if (page != null)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left),
              tooltip: 'Previous page',
              onPressed: page > 1 ? c.firing('page', [page - 1]) : null,
            ),
            Text('Page $page'),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              tooltip: 'Next page',
              onPressed: c.firing('page', [page + 1]),
            ),
          ],
        ),
    ],
  );
}

Widget _checkbox(NodeContext c) {
  final checked = c.prop('checked');
  final mixed = checked is Kw && checked.name == 'mixed';
  final usable = c.handles('change') && c.store.usable(c.node, 'change');
  return MergeSemantics(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(
          tristate: mixed,
          value: mixed ? null : checked != null,
          onChanged: usable
              ? (v) => c.fire('change', [v == true ? true : null])
              : null,
        ),
        if (c.flag('label')) Text(c.text('label')!),
      ],
    ),
  );
}

Widget _select(NodeContext c) {
  final options = c.prop('options');
  final value = c.text('value');
  final items = <DropdownMenuItem<String>>[];
  for (final o in options is List ? options : const []) {
    final (v, label) = _pair(o);
    items.add(DropdownMenuItem(value: display(v), child: Text(display(label))));
  }
  final known = items.any((i) => i.value == value);
  final usable = c.handles('change') && c.store.usable(c.node, 'change');
  return Row(
    mainAxisSize: MainAxisSize.min,
    spacing: _gap,
    children: [
      if (c.flag('label')) Text(c.text('label')!),
      DropdownButton<String>(
        value: known ? value : null,
        items: items,
        onChanged: usable
            ? (v) {
                if (v != null) c.fire('change', [v]);
              }
            : null,
      ),
    ],
  );
}

Widget _button(NodeContext c) => ElevatedButton(
  onPressed: c.firing('click'),
  child: Text(c.text('label') ?? ''),
);

/// The fields below [form], in tree order, as the plist `on-submit` takes:
/// the name as a keyword, then the value, `''` for none. A checkbox gives
/// its `value` prop, and only while it is checked. A submit button's name
/// is no field.
List<Object?> formFields(WireNode form) {
  final out = <Object?>[];
  void walk(WireNode n) {
    final name = n.props['name'];
    final given = !n.props.containsKey('checked') || n.props['checked'] != null;
    if (name is String && given && n.nodeClass != 'ui-protocol:submit-button') {
      out
        ..add(Kw(name.toLowerCase()))
        ..add(n.props['value'] ?? '');
    }
    n.children.forEach(walk);
  }

  form.children.forEach(walk);
  return out;
}

Widget _submitButton(NodeContext c) {
  WireNode? form = c.node.parent;
  while (form != null && c.widgetNameOf(form) != 'form') {
    form = form.parent;
  }
  final submits =
      form != null &&
      c.store.handles(form, 'submit') &&
      c.store.usable(form, 'submit');
  final click = c.firing('click');
  return FilledButton(
    onPressed: click == null && !submits
        ? null
        : () {
            click?.call();
            if (submits) c.store.fire(form!, 'submit', [formFields(form)]);
          },
    child: Text(c.text('label') ?? ''),
  );
}

Widget _menuBar(NodeContext c) => Row(
  children: [Expanded(child: MenuBar(children: c.children()))],
);

Widget _menu(NodeContext c) => SubmenuButton(
  menuChildren: c.children(),
  child: Text(c.text('label') ?? ''),
);

Widget _menuItem(NodeContext c) => MenuItemButton(
  onPressed: c.firing('click'),
  leadingIcon: c.flag('checked') ? const Icon(Icons.check, size: 16) : null,
  trailingIcon: c.flag('shortcut') ? Text(c.text('shortcut')!) : null,
  child: Text(c.text('label') ?? ''),
);

Widget _dialog(NodeContext c) {
  final close = c.firing('close');
  final dismissAny = c.keyword('dismiss') == 'any';
  return Stack(
    children: [
      ModalBarrier(
        color: Colors.black45,
        dismissible: dismissAny && close != null,
        onDismiss: close,
        semanticsLabel: 'Dismiss',
      ),
      Center(
        child: CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): ?close},
          child: FocusScope(
            autofocus: true,
            child: Semantics(
              scopesRoute: true,
              explicitChildNodes: true,
              label: c.text('title'),
              child: Dialog(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    spacing: _gap,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              c.text('title') ?? '',
                              style: c.theme.textTheme.titleLarge,
                            ),
                          ),
                          if (close != null)
                            IconButton(
                              icon: const Icon(Icons.close),
                              tooltip: 'Close dialog',
                              onPressed: close,
                            ),
                        ],
                      ),
                      ...c.children(),
                    ],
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

Widget _alert(NodeContext c) {
  final buttons = c.prop('buttons');
  final usable = c.handles('close') && c.store.usable(c.node, 'close');
  final actions = <Widget>[];
  if (buttons is List && buttons.isNotEmpty) {
    for (final b in buttons) {
      final (label, value) = switch (b) {
        [final l, final v] => (l, v),
        Cons(:final car, :final cdr) => (car, cdr),
        _ => (b, b),
      };
      actions.add(
        TextButton(
          onPressed: usable ? () => c.fire('close', [value]) : null,
          child: Text(display(label)),
        ),
      );
    }
  } else {
    actions.add(
      TextButton(
        onPressed: usable ? () => c.fire('close') : null,
        child: const Text('OK'),
      ),
    );
  }
  return Stack(
    children: [
      const ModalBarrier(color: Colors.black45, dismissible: false),
      Center(
        child: AlertDialog(
          title: c.flag('title') ? Text(c.text('title')!) : null,
          content: Text(c.text('text') ?? ''),
          actions: actions,
        ),
      ),
    ],
  );
}

Widget _collection(NodeContext c) => _Collection(c);

/// A lazy list: `total` rows, of which the run sent the children at
/// `offset` and on. A row outside that window is a placeholder, and asking
/// for one fires `range`.
class _Collection extends StatefulWidget {
  const _Collection(this.c);
  final NodeContext c;
  @override
  State<_Collection> createState() => _CollectionState();
}

class _CollectionState extends State<_Collection> {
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
    final children = c.node.children;
    final offset = c.number('offset')?.toInt() ?? 0;
    final total = c.number('total')?.toInt() ?? (offset + children.length);
    final horizontal = c.keyword('direction') == 'horizontal';
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: horizontal ? 120 : 400),
      child: ListView.builder(
        shrinkWrap: true,
        scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
        itemCount: total,
        itemBuilder: (context, index) {
          final i = index - offset;
          if (i >= 0 && i < children.length) return c.childOf(children[i]);
          _ask(index);
          return const SizedBox(
            height: 32,
            width: 32,
            child: Center(child: Text('…')),
          );
        },
      ),
    );
  }
}
