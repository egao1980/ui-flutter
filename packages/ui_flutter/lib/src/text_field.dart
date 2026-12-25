/// Text input: the user's text is the view's until the run's result comes
/// (the wire holds sets behind unacknowledged input), and a value the run
/// does send never interrupts an IME composition.
library;

import 'dart:async';

// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'node.dart';

enum TextFieldKind { line, area, number, date }

class WireTextField extends StatefulWidget {
  const WireTextField(
    this.c, {
    super.key,
    required this.kind,
    this.value,
    this.event = 'change',
    this.submitEvent = 'submit',
  });
  final NodeContext c;
  final TextFieldKind kind;

  /// The text of the run, when it is not the prop `value`.
  final String? value;

  /// The event of the text as it is typed.
  final String event;

  /// The event of the Enter key.
  final String submitEvent;

  @override
  State<WireTextField> createState() => WireTextFieldState();
}

class WireTextFieldState extends State<WireTextField> {
  late final TextEditingController controller;
  final FocusNode _focus = FocusNode();

  /// A value of the run that waits for the composition to end.
  String? _pending;
  bool _applying = false;

  /// The value that waits, for tests.
  @visibleForTesting
  String? get pending => _pending;

  String get _value => widget.value ?? widget.c.text('value') ?? '';

  bool get _composing {
    final r = controller.value.composing;
    return r.isValid && !r.isCollapsed;
  }

  @override
  void initState() {
    super.initState();
    controller = TextEditingController(text: _value)
      ..addListener(_controllerChanged);
    _focus.addListener(_focusChanged);
  }

  @override
  void didUpdateWidget(WireTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    _take(_value);
  }

  /// The node's value is [value] now.
  void _take(String value) {
    if (value == controller.text) {
      _pending = null;
    } else if (_composing) {
      _pending = value;
    } else {
      _write(value);
    }
  }

  void _write(String value) {
    _pending = null;
    final at = controller.selection.baseOffset;
    _applying = true;
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(
        offset: at < 0 || at > value.length ? value.length : at,
      ),
    );
    _applying = false;
  }

  void _controllerChanged() {
    final pending = _pending;
    if (_applying || pending == null || _composing) return;
    // The composition ended: the run's value is shown now.
    scheduleMicrotask(() {
      if (mounted && _pending == pending && !_composing) _write(pending);
    });
  }

  void _focusChanged() {
    final c = widget.c;
    if (_focus.hasFocus && c.store.view.node(c.node.handle) != null) {
      c.store.view.note(c.node.keyPath, {'focus': true});
    }
  }

  /// The numbers a number field takes, for a person to read.
  String? _range(NodeContext c) => switch ((c.text('min'), c.text('max'))) {
    _ when widget.kind != TextFieldKind.number => null,
    (final min?, final max?) => '$min to $max',
    (final min?, null) => 'At least $min',
    (null, final max?) => 'At most $max',
    _ => null,
  };

  void _typed(String text) {
    if (text != _value) widget.c.fire(widget.event, [text]);
  }

  @override
  void dispose() {
    controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final label = c.text('label');
    final area = widget.kind == TextFieldKind.area;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: TextField(
        controller: controller,
        focusNode: _focus,
        enabled: c.store.usable(c.node, widget.event),
        readOnly:
            c.flag('read-only') ||
            !(c.handles(widget.event) || c.handles(widget.submitEvent)),
        obscureText: !area && c.a11y('secret') != null,
        minLines: area ? 3 : 1,
        maxLines: area ? 8 : 1,
        keyboardType: switch (widget.kind) {
          TextFieldKind.number => const TextInputType.numberWithOptions(
            signed: true,
            decimal: true,
          ),
          TextFieldKind.date => TextInputType.datetime,
          TextFieldKind.area => TextInputType.multiline,
          TextFieldKind.line => TextInputType.text,
        },
        inputFormatters: widget.kind == TextFieldKind.number
            ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9eE+\-.,]'))]
            : null,
        decoration: InputDecoration(
          labelText: label == null
              ? null
              : (c.flag('required') ? '$label *' : label),
          hintText:
              c.text('placeholder') ??
              (widget.kind == TextFieldKind.date ? 'YYYY-MM-DD' : null),
          helperText: c.text('description') ?? _range(c),
          errorText: c.text('error'),
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        onChanged: _typed,
        onSubmitted: area ? null : (text) => c.fire(widget.submitEvent, [text]),
      ),
    );
  }
}
