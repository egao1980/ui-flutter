/// An alert: a question, its buttons, and which question an answer is for.
library;

// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ui_wire/ui_wire.dart';

import 'node.dart';
import 'store.dart';

/// The props that make the question. A new handler is a new question too: the
/// next one of a queue may have the words of the one before.
const _asked = ['text', 'title', 'kind', 'buttons'];

/// The label of one button. The run sends `("Run" . HANDLER)` as a list when
/// the handler is a list, and as a pair otherwise.
String _labelOf(Object? button) => display(switch (button) {
  [final label, ...] => label,
  Cons(:final car) => car,
  _ => button,
});

/// One per node, so that a change of what is around the alert, such as its
/// `a11y`, keeps its state.
class _AlertKey extends GlobalKey {
  const _AlertKey(this.store, this.handle) : super.constructor();
  final UiStore store;
  final int handle;

  @override
  bool operator ==(Object other) =>
      other is _AlertKey &&
      identical(other.store, store) &&
      other.handle == handle;

  @override
  int get hashCode => Object.hash(_AlertKey, identityHashCode(store), handle);
}

/// The widget of an `alert`.
///
/// Another question, or the same words after an answer, starts at the first
/// button. A press counts for the question that is drawn, and once: after an
/// answer the buttons wait until the run has said what became of it.
class AlertQuestion extends StatefulWidget {
  AlertQuestion(this.c) : super(key: _AlertKey(c.store, c.node.handle));
  final NodeContext c;

  @override
  State<AlertQuestion> createState() => _AlertQuestionState();
}

class _AlertQuestionState extends State<AlertQuestion> {
  /// The question on the screen: its number, and what tells it from the next.
  int _question = 0;
  late WireNode _node;
  late List<Object?> _values;
  late List<int> _sets;

  /// The event that answered it, while the run has not.
  int? _answer;

  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'alert');
  final FocusNode _first = FocusNode(debugLabel: 'first button of an alert');

  NodeContext get c => widget.c;

  @override
  void initState() {
    super.initState();
    _note();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _choose(_onTop);
    });
  }

  @override
  void didUpdateWidget(AlertQuestion old) {
    super.didUpdateWidget(old);
    if (_another) {
      _askAnew();
    } else {
      _node = c.node;
      _sets = [for (final p in _asked) _node.timesSet(p)];
    }
  }

  @override
  void dispose() {
    _first.dispose();
    _scope.dispose();
    super.dispose();
  }

  void _note() {
    _node = c.node;
    _values = [for (final p in _asked) _node.props[p]];
    _sets = [for (final p in _asked) _node.timesSet(p)];
  }

  /// Whether the node asks something else than what is on the screen. A tree
  /// sent anew has a new node, whose words decide.
  bool get _another {
    final node = c.store.view.node(_node.handle);
    if (node == null) return true;
    for (final (i, p) in _asked.indexed) {
      if (!wireEquals(node.props[p], _values[i])) return true;
      if (identical(node, _node) && node.timesSet(p) != _sets[i]) return true;
    }
    return false;
  }

  void _askAnew() {
    _question++;
    _answer = null;
    _note();
    // The buttons are new ones, so none has the focus. An alert below another
    // one takes it when it gets it back.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _choose(_scope.hasFocus);
    });
  }

  /// Whether nothing modal of the window is drawn over this one.
  bool get _onTop {
    final siblings = _node.parent?.children ?? const <WireNode>[];
    return !siblings
        .skip(siblings.indexOf(_node) + 1)
        .any((n) => const {'alert', 'dialog'}.contains(c.widgetNameOf(n)));
  }

  void _choose(bool focused) {
    if (focused && _scope.focusedChild == null) _first.requestFocus();
  }

  void _press(String event, [List<Object?> payload = const []]) {
    if (_answer != null || _another) return;
    final store = c.store;
    final id = store.fire(c.node, event, payload)?.id;
    if (id == null) return;
    _answer = id;
    store.whenKnown(id, (result) {
      if (result.status == 'refused') store.tellRefusal(result);
      if (mounted && _answer == id) setState(_askAnew);
    });
  }

  @override
  Widget build(BuildContext context) {
    final buttons = c.prop('buttons');
    final labels = [if (buttons is List) ...buttons.map(_labelOf)];
    // Each button has a handler in the run. The event names the button; it
    // is `button` for all of them, so no `on-button` prop stands for it.
    final usable = c.store.usable(c.node, 'button');
    return Stack(
      children: [
        const ModalBarrier(color: Colors.black45, dismissible: false),
        Center(
          child: FocusScope(
            node: _scope,
            onFocusChange: _choose,
            child: AlertDialog(
              icon: switch (c.keyword('kind')) {
                'question' => const Icon(Icons.help_outline),
                'warning' => const Icon(Icons.warning_amber),
                'error' => const Icon(Icons.error_outline),
                _ => const Icon(Icons.info_outline),
              },
              title: c.flag('title') ? Text(c.text('title')!) : null,
              content: Text(c.text('text') ?? ''),
              actions: [
                for (final (i, label) in labels.indexed)
                  TextButton(
                    key: ValueKey((_question, i)),
                    focusNode: i == 0 ? _first : null,
                    onPressed: usable ? () => _press('button', [label]) : null,
                    child: Text(label),
                  ),
                if (labels.isEmpty)
                  TextButton(
                    key: ValueKey((_question, 0)),
                    focusNode: _first,
                    onPressed: c.firing('close') == null
                        ? null
                        : () => _press('close'),
                    child: const Text('OK'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
