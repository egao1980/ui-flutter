/// `UiView`: a run's tree as Flutter widgets.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ui_wire/ui_wire.dart';

import 'builders.dart';
import 'closed_words.dart';
import 'constrained.dart';
import 'held_drag.dart';
import 'node.dart';
import 'services.dart';
import 'store.dart';

/// The platform as the keyword a view reports in the fact `platform`.
String get platformName {
  if (kIsWeb) return 'web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.windows => 'windows',
    TargetPlatform.linux => 'linux',
    TargetPlatform.macOS => 'macos',
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    TargetPlatform.fuchsia => 'fuchsia',
  };
}

int _gcd(int a, int b) => b == 0 ? a : _gcd(b, a % b);

/// Shows the tree of [store]'s view below a `MaterialApp`.
///
/// One `window` root is shown at a time; with several the view has its own
/// switcher. While the link is away the tree stays and a banner says so.
/// A detached view shows a closed page.
class UiView extends StatefulWidget {
  const UiView({
    super.key,
    required this.store,
    this.builders = const {},
    this.services = ViewServices.platform,
    this.reportFacts = true,
    this.settle = const Duration(milliseconds: 150),
  });

  final UiStore store;

  /// Builders by widget name, added to (and replacing) the standard ones.
  final Map<String, NodeBuilder> builders;

  /// Opening links and asking for files; the platform's by default.
  final ViewServices services;

  /// Whether the view reports its facts (size, theme, platform, …).
  final bool reportFacts;

  /// How long a size must stay before it is reported.
  final Duration settle;

  @override
  State<UiView> createState() => _UiViewState();
}

class _UiViewState extends State<UiView> with WidgetsBindingObserver {
  late Map<String, NodeBuilder> _builders;
  final Map<String, Object?> _sent = {};
  Map<String, Object?> _facts = {};
  Timer? _settling;
  int _shown = 0;
  late Listenable _listen;
  late HeldDrag _held;
  LayoutReports? _layouts;

  UiStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    _builders = {...standardBuilders, ...widget.builders};
    _listen = Listenable.merge([store.roots, store.link]);
    _listen.addListener(_changed);
    _held = HeldDrag(store, () => _window);
    _layouts = widget.reportFacts ? LayoutReports(store) : null;
    store.onNotice = _notice;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(UiView old) {
    super.didUpdateWidget(old);
    _builders = {...standardBuilders, ...widget.builders};
    if (!identical(old.store, store)) {
      _listen.removeListener(_changed);
      old.store.onNotice = null;
      _listen = Listenable.merge([store.roots, store.link])
        ..addListener(_changed);
      store.onNotice = _notice;
      _layouts?.dispose();
      _layouts = widget.reportFacts ? LayoutReports(store) : null;
      final before = _held;
      _held = HeldDrag(store, () => _window);
      // The widgets below let go of it in this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
      _sent.clear();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _listen.removeListener(_changed);
    if (store.onNotice == _notice) store.onNotice = null;
    _settling?.cancel();
    _held.dispose();
    _layouts?.dispose();
    super.dispose();
  }

  void _changed() {
    // A return: the run has the facts of before; a new link gets them again
    // when they change. Nothing to resend here: the wire view keeps them.
    setState(() {});
  }

  void _notice(UiNotice notice) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(notice.text)));
  }

  /// The roots that are windows: a class shown as nothing, a tray icon, is
  /// none.
  List<WireNode> get _roots => [
    for (final n in store.view.tree)
      if (store.catalog.widgetOf(n) != 'nothing') n,
  ];

  WireNode? get _window {
    final roots = _roots;
    if (roots.isEmpty) return null;
    return roots[_shown < roots.length ? _shown : 0];
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final w = _window;
    if (w == null || store.view.link == WireLink.detached) return;
    if (state == AppLifecycleState.resumed) {
      if (store.handles(w, 'focus')) store.fire(w, 'focus', [true]);
    } else if (state == AppLifecycleState.inactive) {
      if (store.handles(w, 'focus')) store.fire(w, 'focus', [null]);
    }
  }

  /// Reports what changed of [facts]; the size waits until it settles.
  void _report(Map<String, Object?> facts) {
    _facts = facts;
    if (!widget.reportFacts) return;
    final sized =
        !wireEquals(_sent['width'], facts['width']) ||
        !wireEquals(_sent['height'], facts['height']);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _send(const {'width', 'height'}, skip: true);
    });
    if (sized) {
      _settling?.cancel();
      _settling = Timer(widget.settle, () {
        if (!mounted) return;
        final first = !_sent.containsKey('width');
        _send(const {'width', 'height'}, skip: false);
        final w = _window;
        if (!first &&
            w != null &&
            store.handles(w, 'resize') &&
            store.view.link != WireLink.detached) {
          store.fire(w, 'resize', [_facts['width'], _facts['height']]);
        }
      });
    }
  }

  void _send(Set<String> names, {required bool skip}) {
    if (store.view.link == WireLink.detached) return;
    for (final e in _facts.entries) {
      if (names.contains(e.key) == skip) continue;
      if (_sent.containsKey(e.key) && wireEquals(_sent[e.key], e.value)) {
        continue;
      }
      _sent[e.key] = e.value;
      store.view.setFact(Kw(e.key), e.value);
    }
  }

  Map<String, Object?> _measure(BuildContext context, BoxConstraints box) {
    final media = MediaQuery.of(context);
    final scale = (media.textScaler.scale(100)).round();
    final g = _gcd(scale, 100);
    final touch =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    return {
      if (box.hasBoundedWidth) 'width': box.maxWidth.round(),
      if (box.hasBoundedHeight) 'height': box.maxHeight.round(),
      'theme': Kw(
        Theme.of(context).brightness == Brightness.dark ? 'dark' : 'light',
      ),
      'platform': Kw(platformName),
      'pointer': Kw(touch ? 'coarse' : 'fine'),
      if (!touch) 'keyboard': true,
      'text-scale': g == 100 ? scale ~/ 100 : Ratio(scale ~/ g, 100 ~/ g),
    };
  }

  @override
  Widget build(BuildContext context) {
    return UiScope(
      store: store,
      builders: _builders,
      services: widget.services,
      held: _held,
      layouts: _layouts,
      child: LayoutBuilder(
        builder: (context, box) {
          _report(_measure(context, box));
          return _page(context);
        },
      ),
    );
  }

  Widget _page(BuildContext context) {
    final view = store.view;
    if (view.link == WireLink.detached) {
      final (:title, :text) = closedWords(view);
      return _Message(icon: Icons.link_off, title: title, text: text);
    }
    final roots = _roots;
    if (roots.isEmpty) {
      return _Message(
        icon: Icons.hourglass_empty,
        title: view.link == WireLink.connected ? 'Connected' : 'Connecting',
        text: 'Waiting for the run.',
      );
    }
    final shown = _shown < roots.length ? _shown : 0;
    final root = roots[shown];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (view.link != WireLink.connected)
          Semantics(
            liveRegion: true,
            child: Material(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Text(
                  'Offline. What you do is kept and sent when the link returns.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ),
          ),
        if (roots.length > 1)
          Material(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DropdownButton<int>(
                value: shown,
                isExpanded: true,
                items: [
                  for (var i = 0; i < roots.length; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text(
                        display(roots[i].props['title'] ?? 'Window ${i + 1}'),
                      ),
                    ),
                ],
                onChanged: (i) => setState(() => _shown = i ?? 0),
              ),
            ),
          ),
        Expanded(
          child: HeldDragLayer(
            held: _held,
            child: KeyedSubtree(
              key: ValueKey<int>(root.handle),
              child: Material(
                child: store.widgetOf(
                  root.handle,
                  () =>
                      NodeWidget(root.handle, key: ValueKey<int>(root.handle)),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Material(
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Icon(icon, size: 40),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          Text(text, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}
