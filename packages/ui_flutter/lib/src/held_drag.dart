/// Drag and drop without a pointer: a node is picked up with a key or by an
/// assistive technology, goes from place to place, and is put down. The keys,
/// the places and the words are those of "Drag and drop without a pointer" in
/// cl-stack's `docs/capabilities/ui.md`, the same for every backend.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:ui_wire/ui_wire.dart';

import 'node.dart';
import 'store.dart';

/// A place of a target, by the handles of its nodes: [position] is `before`,
/// `on` or `after` the [child], or `on` the target itself when that is null.
typedef DropPlace = ({int target, String position, int? child});

/// How long the last words stay when nothing is held any more.
const _wordsStay = Duration(seconds: 6);

/// The lists that build a row when it comes into sight.
const _lazy = {'collection', 'listbox'};

bool get _apple => switch (defaultTargetPlatform) {
  TargetPlatform.macOS || TargetPlatform.iOS => true,
  _ => false,
};

/// Whether [event] is the [letter] with the key for commands, alone.
bool _isCommand(
  KeyEvent event,
  LogicalKeyboardKey letter,
  PhysicalKeyboardKey place,
) {
  final keys = HardwareKeyboard.instance;
  final key = event.logicalKey;
  // A layout with no Latin letters has the letter where a Latin one has it.
  final same =
      key == letter || (key.keyId > 0x7f && event.physicalKey == place);
  return same &&
      keys.isControlPressed != _apple &&
      keys.isMetaPressed == _apple &&
      !keys.isAltPressed &&
      !keys.isShiftPressed;
}

bool _isPress(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.enter ||
    key == LogicalKeyboardKey.numpadEnter ||
    key == LogicalKeyboardKey.space;

bool _secret(WireNode node) {
  for (WireNode? n = node; n != null; n = n.parent) {
    if (a11yOf(n, 'secret') != null) return true;
  }
  return false;
}

/// What a node is called, or null: the label for the accessibility tree, else
/// what it shows of itself, else, with [inside], the name of the first node in
/// it that has one. Nothing a secret node shows is its name.
String? nameOfNode(WireNode node, {bool inside = false}) {
  String? text(Object? v) {
    if (v is! String || v.trim().isEmpty) return null;
    final line = v.trim();
    return line.length > 80 ? '${line.characters.take(79)}…' : line;
  }

  if (text(a11yOf(node, 'label')) case final label?) return label;
  if (_secret(node)) return null;
  for (final prop in const ['label', 'title', 'string', 'text', 'alt']) {
    // What a person typed is no name.
    if (prop == 'text' && node.props.containsKey('on-search')) continue;
    if (text(node.props[prop]) case final name?) return name;
  }
  if (inside) {
    for (final child in node.children) {
      if (nameOfNode(child, inside: true) case final name?) return name;
    }
  }
  return null;
}

String _sentence(String text) =>
    '${text.characters.first.toUpperCase()}${text.characters.skip(1)}';

/// The node of a view that is held, if there is one, and where it would land.
/// One for each `UiView`.
class HeldDrag extends ChangeNotifier {
  HeldDrag(this.store, this._window) {
    store.changes.addListener(_treeChanged);
  }

  final UiStore store;

  /// The window that is shown.
  final WireNode? Function() _window;

  /// Has the focus while a node is held: every key is the drag's then.
  final FocusNode _focus = FocusNode(
    debugLabel: 'held node',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// The widgets of the nodes that are built, by handle.
  final Map<int, BuildContext> _built = {};
  final Map<int, _DragKeysState> _keys = {};

  int? _held;
  String? _run;
  String _name = '';
  DropPlace? _place;
  String _words = '';
  bool _live = true;
  Timer? _forgetWords;
  bool _over = false;

  /// What had the focus when the node was picked up.
  FocusNode? _from;

  /// After a drop: what got the focus back, and the nodes to look for when the
  /// run builds something else in its place.
  ({FocusNode stop, int node, int target})? _watched;
  ({FocusNode stop, int node, int target})? get _watch => _watched;
  set _watch(({FocusNode stop, int node, int target})? watch) {
    _watched?.stop.removeListener(_stopChanged);
    _watched = watch;
    watch?.stop.addListener(_stopChanged);
  }

  /// The key that ended the drag, while it is down: its repeats are for nobody.
  LogicalKeyboardKey? _spent;

  bool get holding => _held != null;
  DropPlace? get place => _place;

  void built(int handle, BuildContext context) => _built[handle] = context;
  void gone(int handle, BuildContext context) {
    if (identical(_built[handle], context)) _built.remove(handle);
  }

  @override
  void dispose() {
    _over = true;
    _watch = null;
    store.changes.removeListener(_treeChanged);
    _forgetWords?.cancel();
    _focus.dispose();
    super.dispose();
  }

  // ---- what is there ----

  static bool _visible(WireNode n) =>
      !n.props.containsKey('visible') || n.props['visible'] != null;

  String _widget(WireNode n) => store.catalog.widgetOf(n);

  bool _modal(WireNode n) => switch (_widget(n)) {
    'alert' || 'file-chooser' => true,
    'dialog' => !n.props.containsKey('modal') || n.props['modal'] != null,
    _ => false,
  };

  /// The nodes a person can get to below [root], in tree order: those that are
  /// built, and the rows a lazy list will build when they come into sight.
  List<WireNode> _reachable(WireNode root) {
    final out = <WireNode>[];
    void walk(WireNode n, bool later) {
      final here = _built.containsKey(n.handle);
      if (!_visible(n) || !(here || later)) return;
      out.add(n);
      for (final child in n.children) {
        walk(child, !here || _lazy.contains(_widget(n)));
      }
    }

    walk(root, false);
    return out;
  }

  List<WireNode> _targets(WireNode held) {
    final window = _window();
    if (window == null) return const [];
    final all = _reachable(window);
    final modal = all.where(_modal).lastOrNull;
    return [
      for (final n in modal == null ? all : _reachable(modal))
        if (store.handles(n, 'drop') &&
            _widget(n) != 'window' &&
            n.handle != held.handle &&
            store.usable(n, 'drop'))
          n,
    ];
  }

  List<WireNode> _children(WireNode target) {
    final later =
        !_built.containsKey(target.handle) || _lazy.contains(_widget(target));
    return [
      for (final n in target.children)
        if (_visible(n) && (later || _built.containsKey(n.handle))) n,
    ];
  }

  /// "After" a child and "before" the next one are the same gap: the latter.
  List<DropPlace> _places(WireNode target) {
    DropPlace at(String position, [WireNode? child]) =>
        (target: target.handle, position: position, child: child?.handle);
    final children = _children(target);
    return [
      at('on'),
      for (final n in children) ...[
        at('before', n),
        if (n.handle != _held) at('on', n),
      ],
      if (children.isNotEmpty) at('after', children.last),
    ];
  }

  /// The gap after the node itself, where it is now; else the first target.
  DropPlace _start(WireNode held, List<WireNode> targets) {
    for (final target in targets) {
      if (!identical(target, held.parent)) continue;
      final children = _children(target);
      final i = children.indexOf(held);
      if (i < 0) break;
      final last = i + 1 == children.length;
      return (
        target: target.handle,
        position: last ? 'after' : 'before',
        child: children[last ? i : i + 1].handle,
      );
    }
    return (target: targets.first.handle, position: 'on', child: null);
  }

  /// `before row b, in Tasks`.
  String _where(DropPlace place) {
    final target = store.view.node(place.target)!;
    final name = nameOfNode(target);
    if (place.child == null) return 'on ${name ?? 'the group'}';
    final child = store.view.node(place.child!)!;
    return '${place.position} ${nameOfNode(child, inside: true) ?? 'an item'}'
        '${name == null ? '' : ', in $name'}';
  }

  // ---- what is said ----

  void _say(String words, {bool live = true}) {
    _forgetWords?.cancel();
    _forgetWords = null;
    _words = words;
    _live = live;
    if (!holding && words.isNotEmpty) {
      _forgetWords = Timer(_wordsStay, () => _say(''));
    }
    notifyListeners();
  }

  // ---- picking up, moving, putting down ----

  void pickUp(WireNode node) {
    if (holding || !identical(store.view.node(node.handle), node)) return;
    _name = nameOfNode(node, inside: true) ?? 'an item';
    _watch = null;
    final targets = _targets(node);
    if (targets.isEmpty) return _say('Nothing here takes $_name.');
    final had = FocusManager.instance.primaryFocus;
    _from = had is FocusScopeNode ? null : had;
    _held = node.handle;
    _run = store.view.runId;
    _place = _start(node, targets);
    _focus.canRequestFocus = true;
    // The bar that has the node is built with the words.
    _focus.requestFocus();
    _say(
      'Holding $_name. ${_sentence(_where(_place!))}. '
      'Tab and arrow keys move, Enter puts it down, Escape lets go.',
    );
    _reveal();
  }

  void _go(DropPlace place) {
    if (place == _place) return;
    _place = place;
    _say('${_sentence(_where(place))}.');
    _reveal();
  }

  /// To the place [step] further in this target, or to its first or last.
  void _move({int step = 0, bool? end}) {
    if (!_stillThere()) return;
    final places = _places(store.view.node(_place!.target)!);
    final i = end == null
        ? (places.indexOf(_place!) + step).clamp(0, places.length - 1)
        : (end ? places.length - 1 : 0);
    _go(places[i]);
  }

  void _moveTarget(int step) {
    if (!_stillThere()) return;
    final targets = _targets(store.view.node(_held!)!);
    final i = targets.indexWhere((n) => n.handle == _place!.target);
    final next = targets[(i + step) % targets.length];
    _go((target: next.handle, position: 'on', child: null));
  }

  void _putDown() {
    if (!_stillThere()) return;
    final place = _place!;
    final source = store.view.node(_held!)!;
    final target = store.view.node(place.target)!;
    final child = place.child == null ? null : store.view.node(place.child!);
    final name = _sentence0(_name);
    final where = _where(place);
    _end(watch: target.handle);
    final outcome = store.drop(
      source,
      target,
      position: place.position,
      key: child?.key,
    );
    switch (outcome) {
      case FireOutcome(status: 'sent'):
        // Not said aloud: the answer is on its way.
        _say('Putting $_name down $where.', live: false);
      case FireOutcome(status: 'queued'):
        _say('$name will be put down $where when the link returns.');
      default:
        _say('$name was not put down.');
    }
    if (outcome?.id case final id?) {
      store.whenKnown(id, (result) {
        if (_over || holding) return;
        _say(
          result.status == 'refused'
              ? '$name was not put down: ${refusalText(result)}'
              : '$name was put down $where.',
        );
      });
    }
  }

  /// A name that begins a sentence stays as it is; what stands for none is
  /// written as a sentence begins.
  static String _sentence0(String name) => name == 'an item' ? 'An item' : name;

  /// The person took the pointer: where the focus goes is theirs.
  void _pressed() {
    _watch = null;
    letGo();
  }

  void letGo({bool refocus = true}) {
    if (!holding) return;
    _end(refocus: refocus);
    _say('Let go of $_name.');
  }

  /// Nothing is held from here on. The focus goes back to the node; with
  /// [watch], the handle of the target, also when the run moves it.
  void _end({bool refocus = true, int? watch}) {
    final held = _held!;
    final from = _from;
    _held = null;
    _place = null;
    _from = null;
    if (refocus) {
      final stop = from != null && from.parent != null
          ? from
          : _keys[held]?._stop();
      stop?.requestFocus();
      if (watch != null && stop != null) {
        _watch = (stop: stop, node: held, target: watch);
      }
    }
    _focus.canRequestFocus = false;
  }

  // ---- the tree changes ----

  void _treeChanged() {
    if (!holding && _watch == null) return;
    // What is built is known after the frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_over) return;
      if (holding) _stillThere();
      _followFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Whether the node is still held at a place that is there, after going to
  /// the nearest one that is.
  bool _stillThere() {
    if (!holding) return false;
    final view = store.view;
    if (view.link == WireLink.detached) {
      _end(refocus: false);
      _say('');
      return false;
    }
    final node = view.node(_held!);
    if (node == null || view.runId != _run) {
      final target = _place!.target;
      _end(refocus: false);
      _focusIn(target);
      _say('$_name is gone.');
      return false;
    }
    final targets = _targets(node);
    if (targets.isEmpty || node.props['drag'] == null) {
      _end();
      _say(
        targets.isEmpty ? 'Nothing here takes $_name.' : 'Let go of $_name.',
      );
      return false;
    }
    final target = targets.where((n) => n.handle == _place!.target).firstOrNull;
    if (target == null) {
      _go((target: targets.first.handle, position: 'on', child: null));
    } else if (!_places(target).contains(_place)) {
      // The gap after a child is the one before the next, once there is one.
      final children = _children(target);
      final i = children.indexWhere((n) => n.handle == _place!.child);
      _go(
        _place!.position == 'after' && i >= 0 && i + 1 < children.length
            ? (
                target: target.handle,
                position: 'before',
                child: children[i + 1].handle,
              )
            : (target: target.handle, position: 'on', child: null),
      );
    }
    return true;
  }

  void _followFocus() {
    final watch = _watch;
    if (watch == null) return;
    if (watch.stop.parent != null) {
      // Still there; elsewhere than on it, the person went on.
      if (!watch.stop.hasFocus) _watch = null;
      return;
    }
    final stop = _keys[watch.node]?._stop();
    if (stop != null) {
      stop.requestFocus();
      _watch = (stop: stop, node: watch.node, target: watch.target);
    } else {
      _watch = null;
      _focusIn(watch.target);
    }
  }

  /// A browser takes the focus off an element that is moved in its page, as
  /// the node is when the run puts it in its new place. Nobody else has it
  /// then, and it goes back, once and while the words of the drop are there.
  void _stopChanged() {
    final stop = _watch!.stop;
    if (stop.hasFocus || stop.parent == null) return;
    _watch = null;
    final life = WidgetsBinding.instance.lifecycleState;
    if (_words.isEmpty ||
        FocusManager.instance.primaryFocus is! FocusScopeNode ||
        (life != null && life != AppLifecycleState.resumed)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_over && !holding && stop.parent != null) stop.requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Gives the focus to the first thing in the node [handle] that takes it.
  void _focusIn(int handle) {
    final root = _built[handle];
    if (root == null) return;
    for (final node in FocusManager.instance.rootScope.descendants) {
      final at = node.context;
      if (at == null || !_isStop(node)) continue;
      var inside = identical(at, root);
      at.visitAncestorElements((e) {
        inside = inside || identical(e, root);
        return !inside;
      });
      if (inside) return node.requestFocus();
    }
  }

  // ---- bringing the place into sight ----

  /// A lazy list is scrolled a step a frame until it has built the row.
  void _reveal([int steps = 0]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_over || !holding) return;
      final place = _place!;
      final handle = place.child ?? place.target;
      if (_built[handle] case final context?) {
        for (final policy in const [
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ]) {
          Scrollable.ensureVisible(context, alignmentPolicy: policy);
        }
        // For the mark, which is drawn where the place is now.
        notifyListeners();
      } else if (steps < 500 && _scrollTowards(handle)) {
        _reveal(steps + 1);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _scrollTowards(int handle) {
    WireNode? row = store.view.node(handle);
    while (row?.parent != null && !_built.containsKey(row!.parent!.handle)) {
      row = row.parent;
    }
    final list = row?.parent;
    if (row == null || list == null) return false;
    ScrollableState? scrollable;
    void find(Element e) {
      if (scrollable != null) return;
      if (e is StatefulElement && e.state is ScrollableState) {
        scrollable = e.state as ScrollableState;
      } else {
        e.visitChildElements(find);
      }
    }

    find(_built[list.handle]! as Element);
    final position = scrollable?.position;
    if (position == null || !position.hasContentDimensions) return false;
    final first = list.children.indexWhere((n) => _built.containsKey(n.handle));
    final back = first >= 0 && list.children.indexOf(row) < first;
    final to =
        (position.pixels + (back ? -0.8 : 0.8) * position.viewportDimension)
            .clamp(position.minScrollExtent, position.maxScrollExtent);
    if (to == position.pixels) return false;
    position.jumpTo(to);
    return true;
  }

  // ---- keys ----

  KeyEventResult _key(KeyEvent event) {
    if (!holding) return KeyEventResult.ignored;
    if (event is KeyUpEvent) return KeyEventResult.handled;
    final key = event.logicalKey;
    final back = HardwareKeyboard.instance.isShiftPressed;
    if (key == LogicalKeyboardKey.tab) {
      _moveTarget(back ? -1 : 1);
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowRight) {
      _move(step: 1);
    } else if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowLeft) {
      _move(step: -1);
    } else if (key == LogicalKeyboardKey.home) {
      _move(end: false);
    } else if (key == LogicalKeyboardKey.end) {
      _move(end: true);
    } else if (event is KeyDownEvent) {
      if (key == LogicalKeyboardKey.escape) {
        _spent = key;
        letGo();
      } else if (_isPress(key) ||
          _isCommand(
            event,
            LogicalKeyboardKey.keyV,
            PhysicalKeyboardKey.keyV,
          )) {
        _spent = key;
        _putDown();
      }
    }
    return KeyEventResult.handled;
  }

  /// Keys on their way up from what has the focus in the view.
  KeyEventResult _passing(KeyEvent event) {
    if (event.logicalKey != _spent) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    _spent = null;
    return KeyEventResult.ignored;
  }

  void _focusChanged(bool has) {
    // Another window in front takes the focus for a while and gives it back.
    final life = WidgetsBinding.instance.lifecycleState;
    if (has || !holding) return;
    if (life != null && life != AppLifecycleState.resumed) return;
    letGo(refocus: false);
  }
}

bool _isStop(FocusNode node) =>
    node is! FocusScopeNode && node.canRequestFocus && !node.skipTraversal;

/// The page of a view above the bar that says what is held.
class HeldDragLayer extends StatelessWidget {
  const HeldDragLayer({super.key, required this.held, required this.child});
  final HeldDrag held;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onKeyEvent: (_, event) => held._passing(event),
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => held._pressed(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: child),
          ListenableBuilder(
            listenable: held,
            builder: (context, _) =>
                held._words.isEmpty ? const SizedBox.shrink() : _bar(context),
          ),
        ],
      ),
    ),
  );

  Widget _bar(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final holding = held.holding;
    return Focus(
      focusNode: held._focus,
      includeSemantics: false,
      canRequestFocus: holding,
      skipTraversal: true,
      onKeyEvent: (_, event) => held._key(event),
      onFocusChange: held._focusChanged,
      child: Semantics(
        key: const ValueKey('drag-words'),
        container: true,
        liveRegion: held._live,
        focusable: holding ? true : null,
        focused: holding ? true : null,
        label: held._words,
        onIncrease: holding ? () => held._move(step: 1) : null,
        onDecrease: holding ? () => held._move(step: -1) : null,
        onTap: holding ? held._putDown : null,
        onDismiss: holding ? held.letGo : null,
        child: ExcludeSemantics(
          child: Material(
            color: colors.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                held._words,
                style: TextStyle(color: colors.onSecondaryContainer),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// [child], which shows [node], with the keys that pick the node up. What can
/// have the focus in it keeps it; with nothing there, or a text field alone,
/// the node gets a stop of its own.
class DragKeys extends StatefulWidget {
  const DragKeys(this.held, this.node, {super.key, required this.child});
  final HeldDrag held;
  final WireNode node;
  final Widget child;

  @override
  State<DragKeys> createState() => _DragKeysState();
}

class _DragKeysState extends State<DragKeys> {
  final FocusNode _node = FocusNode(debugLabel: 'draggable node');

  /// Keeps the state of what is inside when what is around it changes.
  final GlobalKey _inside = GlobalKey();
  bool _own = false;

  /// The stops that are this node's: not those of a draggable node in it, and
  /// not a text field, whose keys are its own.
  FocusNode? _inner() {
    for (final n in _node.descendants) {
      final at = n.context;
      if (at == null || !_isStop(n)) continue;
      if (at.findAncestorStateOfType<_DragKeysState>() != this) continue;
      if (_isTextField(n)) continue;
      return n;
    }
    return null;
  }

  static bool _isTextField(FocusNode? n) =>
      n?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

  FocusNode? _stop() => _own ? _node : _inner();

  void _look() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final own = _inner() == null;
    if (own != _own) setState(() => _own = own);
  });

  @override
  void initState() {
    super.initState();
    widget.held._keys[widget.node.handle] = this;
    // What is inside changes without a build of this one.
    widget.held.store.changes.addListener(_look);
    _look();
  }

  @override
  void didUpdateWidget(DragKeys old) {
    super.didUpdateWidget(old);
    _forget(old);
    widget.held._keys[widget.node.handle] = this;
    widget.held.store.changes.addListener(_look);
    _look();
  }

  void _forget(DragKeys of) {
    of.held.store.changes.removeListener(_look);
    if (identical(of.held._keys[of.node.handle], this)) {
      of.held._keys.remove(of.node.handle);
    }
  }

  @override
  void dispose() {
    _forget(widget);
    _node.dispose();
    super.dispose();
  }

  void _pickUp() => widget.held.pickUp(widget.node);

  KeyEventResult _key(KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (_node.hasPrimaryFocus && _isPress(event.logicalKey) ||
        _isCommand(event, LogicalKeyboardKey.keyX, PhysicalKeyboardKey.keyX) &&
            !_isTextField(FocusManager.instance.primaryFocus)) {
      _pickUp();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    Widget built = Semantics(
      container: true,
      hint: 'Can be moved: ${_apple ? 'Command' : 'Ctrl'}+X picks it up.',
      onTap: _own ? _pickUp : null,
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Pick up'): _pickUp,
      },
      child: Focus(
        focusNode: _node,
        canRequestFocus: _own,
        skipTraversal: !_own,
        includeSemantics: _own,
        onKeyEvent: (_, event) => _key(event),
        child: ListenableBuilder(
          listenable: _node,
          builder: (context, child) => DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: _node.hasPrimaryFocus
                  ? Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: 2,
                    )
                  : null,
            ),
            child: child,
          ),
          child: KeyedSubtree(key: _inside, child: widget.child),
        ),
      ),
    );
    // One thing to an assistive technology: the button says that it moves.
    if (!_own && widget.node.children.isEmpty) {
      built = MergeSemantics(child: built);
    }
    return built;
  }
}
