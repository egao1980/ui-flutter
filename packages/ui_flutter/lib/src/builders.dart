/// The widgets of ui-protocol's vocabulary, by the catalog's widget names.
/// Material widgets.
library;

// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ui_wire/ui_wire.dart';

import 'assets.dart';
import 'constrained.dart';
import 'controls.dart';
import 'lists.dart';
import 'node.dart';
import 'service_widgets.dart';
import 'text_field.dart';

/// Widget name to builder, for every `widget` of `catalog.json` and the
/// degraded forms.
final Map<String, NodeBuilder> standardBuilders = {
  'window': _window,
  'stack': _stack,
  'constrained': (c) => isPlaced(c.store, c.node)
      ? constrainedBuilder(c, gap: gapOf(c))
      : _stack(c),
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
  'checkbox': checkboxBuilder,
  'select-input': selectBuilder,
  'submit-button': _submitButton,
  'button': _button,
  'text': (c) => Text(c.text('string') ?? ''),
  'menu-bar': _menuBar,
  'menu': _menu,
  'menu-item': _menuItem,
  'menu-separator': (c) => const Divider(height: 1),
  'dialog': _dialog,
  'alert': _alert,
  'collection': collectionBuilder,
  'link': linkBuilder,
  'file-chooser': fileChooserBuilder,
  'heading': _heading,
  'separator': _separator,
  'progress': _progress,
  'scroll': _scroll,
  'item-list': _itemList,
  'toolbar': _toolbar,
  'split': splitBuilder,
  'slider': sliderBuilder,
  'switch': switchBuilder,
  'radio-group': radioGroupBuilder,
  'popover': _popover,
  'option': optionBuilder,
  'listbox': listboxBuilder,
  'tree': treeBuilder,
  'tree-item': treeItemBuilder,
  'combobox': comboboxBuilder,
  'image': imageBuilder,
  'icon': iconBuilder,
  'placeholder': placeholderBuilder,
  'nothing': (c) => const SizedBox.shrink(),
};

const _gap = 8.0;

Widget _column(NodeContext c) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  mainAxisSize: MainAxisSize.min,
  spacing: _gap,
  children: c.children(),
);

bool _overlay(NodeContext c, WireNode n) {
  final name = c.widgetNameOf(n);
  return name == 'dialog' || name == 'alert' || name == 'file-chooser';
}

bool _isOnly(NodeContext c) =>
    c.store.view.tree
        .where((n) => c.store.catalog.widgetOf(n) != 'nothing')
        .length ==
    1;

Widget _window(NodeContext c) {
  final menus = <Widget>[];
  final body = <Widget>[];
  int? placed;
  final overlays = <Widget>[];
  for (final n in c.node.children) {
    if (_overlay(c, n)) {
      overlays.add(Positioned.fill(child: c.childOf(n)));
    } else if (c.widgetNameOf(n) == 'menu-bar') {
      menus.add(c.childOf(n));
    } else if (c.widgetNameOf(n) == 'menu') {
      // A context menu: shown at the nodes that name it.
      continue;
    } else {
      if (isPlaced(c.store, n)) placed ??= body.length;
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
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: ListenableBuilder(
                    listenable: c.store.roots,
                    builder: (context, _) => WindowColumn(
                      viewport: box.maxHeight - 32,
                      gap: _gap,
                      // The first container of the only window fills it.
                      fill: _isOnly(c) ? placed : null,
                      children: body,
                    ),
                  ),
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
  final gap = gapOf(c);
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
  final gap = gapOf(c);
  return Column(
    mainAxisSize: MainAxisSize.min,
    spacing: gap,
    children: [
      for (var i = 0; i < cells.length; i += columns)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: gap,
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
    final (key, label) = pairOf(list[i]);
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
  // The run sends the active pane, or all: the pane of a tab has its key.
  final panes = c.node.children;
  final pane =
      panes
          .where((n) => active != null && wireEquals(n.key, active))
          .firstOrNull ??
      (panes.length == 1 ? panes.first : panes.elementAtOrNull(index));
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    spacing: _gap,
    children: [
      Wrap(spacing: _gap, children: chips),
      if (pane != null) c.childOf(pane),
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
                display(pairOf(p).$1),
                style: c.theme.textTheme.labelLarge,
              ),
            ),
            Text(display(pairOf(p).$2)),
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

/// A member of a plist, or null.
Object? _member(Object? plist, String name) {
  if (plist is! List) return null;
  for (var i = 0; i + 1 < plist.length; i += 2) {
    if (plist[i] case Kw(name: final n) when n == name) return plist[i + 1];
  }
  return null;
}

Widget _table(NodeContext c) {
  final columns = c.prop('columns');
  final rows = c.prop('rows');
  final names = <String>[];
  final labels = <String>[];
  final sortable = <bool>[];
  final numeric = <bool>[];
  for (final col in columns is List ? columns : const []) {
    final header = _member(col, 'header');
    names.add(display(_member(col, 'name') ?? header));
    labels.add(display(header));
    sortable.add(_member(col, 'sortable') != null);
    final align = _member(col, 'align');
    numeric.add(
      align != null && const {'right', 'end'}.contains(display(align)),
    );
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
  final pages = c.number('page-count')?.toInt();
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
                numeric: numeric[i],
                onSort: canSort && sortable[i]
                    ? (_, _) => c.fire('sort', [
                        sortIndex == i && !descending
                            ? '-${names[i]}'
                            : names[i],
                      ])
                    : null,
              ),
          ],
          rows: [
            // A row is its index among all rows, then its cells.
            for (final row in list.whereType<List<Object?>>())
              if (row.isNotEmpty)
                DataRow(
                  onSelectChanged: canActivate
                      ? (_) => c.fire('activate', [row.first])
                      : null,
                  cells: [
                    for (var i = 1; i <= names.length; i++)
                      DataCell(Text(display(row.elementAtOrNull(i)))),
                  ],
                ),
          ],
        ),
      ),
      if (list.isEmpty && c.flag('empty'))
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(c.text('empty')!),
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
            Text(pages == null ? 'Page $page' : 'Page $page of $pages'),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              tooltip: 'Next page',
              onPressed: pages != null && page >= pages
                  ? null
                  : c.firing('page', [page + 1]),
            ),
          ],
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
    if (name is String && given && !n.isA('ui-protocol:submit-button')) {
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
  leadingIcon: switch ((c.keyword('kind'), c.flag('checked'))) {
    ('radio', true) => const Icon(Icons.radio_button_checked, size: 16),
    ('radio', false) => const Icon(Icons.radio_button_unchecked, size: 16),
    ('check', false) => const Icon(Icons.check_box_outline_blank, size: 16),
    (_, true) => const Icon(Icons.check, size: 16),
    _ => null,
  },
  trailingIcon: c.flag('shortcut') ? Text(c.text('shortcut')!) : null,
  child: Text(c.text('label') ?? ''),
);

Widget _dialog(NodeContext c) {
  final dismiss = c.keyword('dismiss');
  final close = dismiss == 'none' ? null : c.firing('close');
  // Modal unless the run says NIL.
  final modal = c.flag('modal') || !c.node.props.containsKey('modal');
  return Stack(
    children: [
      if (modal)
        ModalBarrier(
          color: Colors.black45,
          dismissible: dismiss == 'any' && close != null,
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
  final actions = <Widget>[];
  if (buttons is List && buttons.isNotEmpty) {
    // Each button has a handler in the run. The event names the button; it
    // is `button` for all of them, so no `on-button` prop stands for it.
    final usable = c.store.usable(c.node, 'button');
    for (final b in buttons) {
      final label = display(pairOf(b).$1);
      actions.add(
        TextButton(
          onPressed: usable
              ? () => c.store.fire(c.node, 'button', [label])
              : null,
          child: Text(label),
        ),
      );
    }
  } else {
    actions.add(
      TextButton(onPressed: c.firing('close'), child: const Text('OK')),
    );
  }
  return Stack(
    children: [
      const ModalBarrier(color: Colors.black45, dismissible: false),
      Center(
        child: AlertDialog(
          icon: switch (c.keyword('kind')) {
            'question' => const Icon(Icons.help_outline),
            'warning' => const Icon(Icons.warning_amber),
            'error' => const Icon(Icons.error_outline),
            _ => const Icon(Icons.info_outline),
          },
          title: c.flag('title') ? Text(c.text('title')!) : null,
          content: Text(c.text('text') ?? ''),
          actions: actions,
        ),
      ),
    ],
  );
}

Widget _heading(NodeContext c) {
  final level = (c.number('level')?.toInt() ?? 1).clamp(1, 6);
  final text = c.theme.textTheme;
  return Semantics(
    header: true,
    headingLevel: level,
    child: Text(
      c.text('text') ?? '',
      style: switch (level) {
        1 => text.headlineLarge,
        2 => text.headlineMedium,
        3 => text.headlineSmall,
        4 => text.titleLarge,
        5 => text.titleMedium,
        _ => text.titleSmall,
      },
    ),
  );
}

Widget _separator(NodeContext c) => c.keyword('orientation') == 'vertical'
    ? const SizedBox(height: 24, child: VerticalDivider(width: 16))
    : const Divider(height: 16);

Widget _progress(NodeContext c) {
  final value = c.number('value');
  final max = c.number('max') ?? 1;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (c.flag('label')) Text(c.text('label')!),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: LinearProgressIndicator(
          // Indeterminate with no value.
          value: value == null || max <= 0
              ? null
              : (value / max).clamp(0, 1).toDouble(),
          minHeight: 6,
          semanticsLabel: c.text('label'),
        ),
      ),
    ],
  );
}

Widget _scroll(NodeContext c) {
  final direction = c.keyword('direction');
  Widget body = _column(c);
  if (direction == 'horizontal' || direction == 'both') {
    body = SingleChildScrollView(scrollDirection: Axis.horizontal, child: body);
  }
  if (direction != 'horizontal') {
    body = ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 300),
      child: SingleChildScrollView(primary: false, child: body),
    );
  }
  return Semantics(label: c.text('label'), container: true, child: body);
}

Widget _itemList(NodeContext c) {
  final ordered = c.flag('ordered');
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    spacing: 4,
    children: [
      for (final (i, child) in c.children().indexed)
        Row(
          key: child.key,
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          children: [
            Text(ordered ? '${i + 1}.' : '•'),
            Flexible(child: child),
          ],
        ),
    ],
  );
}

Widget _toolbar(NodeContext c) => Semantics(
  label: c.text('label'),
  container: true,
  explicitChildNodes: true,
  child: Material(
    color: c.theme.colorScheme.surfaceContainer,
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Wrap(
        direction: c.keyword('orientation') == 'vertical'
            ? Axis.vertical
            : Axis.horizontal,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: _gap,
        runSpacing: 4,
        children: c.children(),
      ),
    ),
  ),
);

/// Shown where it is in the tree, not over its anchor. It takes no focus and
/// holds nothing back; the run removes it.
Widget _popover(NodeContext c) {
  final dismiss = c.keyword('dismiss') ?? 'any';
  final close = dismiss == 'none' ? null : c.firing('close');
  return TapRegion(
    onTapOutside: dismiss == 'any' && close != null ? (_) => close() : null,
    child: CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): ?close},
      child: Card(
        elevation: 6,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(child: _column(c)),
              if (close != null)
                IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  tooltip: 'Close',
                  onPressed: close,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
