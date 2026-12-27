/// The shell: a connect screen and one `UiView`.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ui_flutter/ui_flutter.dart';
import 'package:ui_wire/ui_wire.dart';

import 'launch.dart';

/// Opens the channel to a run.
typedef Connector = Future<WireChannel> Function(Uri uri);

Future<WireChannel> _webSocket(Uri uri) => connectWebSocket(uri);

/// How long a run may take to answer the hello before the shell tells the
/// person that it has not. A run that is busy answers late, so nothing else
/// happens then.
const Duration helloLimit = Duration(seconds: 20);

class ShellApp extends StatelessWidget {
  const ShellApp({
    super.key,
    required this.config,
    this.connector = _webSocket,
    this.retry = const [1, 2, 5, 10],
    this.pairings,
    this.answerLimit = helloLimit,
  });

  final LaunchConfig config;
  final Connector connector;

  /// After how long without an answer to the hello the person is asked whether
  /// to wait on or go back, and again after each such time.
  final Duration answerLimit;

  /// Seconds to wait before each try to return after the link dropped; the
  /// last one repeats.
  final List<int> retry;

  /// What pairing links bring while the shell runs, each as in
  /// [LaunchConfig.pairing].
  final Stream<String>? pairings;

  @override
  Widget build(BuildContext context) {
    // The web build carries Roboto, so the page asks no font host.
    const family = kIsWeb ? 'Roboto' : null;
    return MaterialApp(
      title: 'ui-flutter',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, fontFamily: family),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        brightness: Brightness.dark,
        fontFamily: family,
      ),
      home: ShellHome(
        config: config,
        connector: connector,
        retry: retry,
        pairings: pairings,
        answerLimit: answerLimit,
      ),
    );
  }
}

class ShellHome extends StatefulWidget {
  const ShellHome({
    super.key,
    required this.config,
    required this.connector,
    required this.retry,
    this.pairings,
    required this.answerLimit,
  });
  final Duration answerLimit;
  final LaunchConfig config;
  final Connector connector;
  final List<int> retry;
  final Stream<String>? pairings;

  @override
  State<ShellHome> createState() => _ShellHomeState();
}

class _ShellHomeState extends State<ShellHome> {
  late final TextEditingController _url = TextEditingController(
    text: widget.config.url ?? 'ws://127.0.0.1:7000/ws',
  );
  late final TextEditingController _principal = TextEditingController(
    text: widget.config.principal ?? '',
  );
  final TextEditingController _tokenField = TextEditingController();
  final TextEditingController _pairingField = TextEditingController();
  StreamSubscription<String>? _pairings;

  /// What the last pairing link brought, until the person presses Connect: its
  /// code, or empty when there was none to read. A shell that has one does not
  /// begin a connection by itself.
  String? _link;

  /// The run took the view and gave no credential for the code.
  bool _notPaired = false;

  /// The token, in memory only, for the returns of this session.
  String? _token;
  UiStore? _store;
  Uri? _uri;
  String? _error;
  bool _connecting = false;
  int _tries = 0;
  Timer? _again;
  bool _closed = false;

  /// Runs while a hello waits for its answer.
  Timer? _answer;

  /// How often [ShellHome.answerLimit] has passed for this hello, and whether
  /// the person was told and has not chosen yet.
  int _limitsPassed = 0;
  bool _unanswered = false;

  @override
  void initState() {
    super.initState();
    _token = widget.config.token;
    if (widget.config.pairing case final code?) _takeLink(code);
    _pairings = widget.pairings?.listen(_pairingCame);
    if (widget.config.connect) {
      // After the links that came before anybody listened.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => scheduleMicrotask(() {
          if (!_closed && _link == null) _connect();
        }),
      );
    }
  }

  @override
  void dispose() {
    _closed = true;
    _again?.cancel();
    _drop();
    _url.dispose();
    _principal.dispose();
    _tokenField.dispose();
    _pairings?.cancel();
    _pairingField.dispose();
    super.dispose();
  }

  void _drop() {
    final store = _store;
    if (store == null) return;
    _answered();
    store.link.removeListener(_linkChanged);
    if (store.view.link != WireLink.detached) store.view.close();
    store.dispose();
    _store = null;
  }

  /// Counts the time from a hello, or from the choice to wait on. Passing the
  /// limit closes nothing and dials nothing: the code or token was sent, and a
  /// second dial could waste it.
  void _awaitAnswer() {
    _answer?.cancel();
    _answer = Timer(widget.answerLimit, () {
      if (_closed) return;
      setState(() {
        _limitsPassed++;
        _unanswered = true;
      });
    });
  }

  void _answered() {
    _answer?.cancel();
    _answer = null;
    _limitsPassed = 0;
    _unanswered = false;
  }

  void _keepWaiting() {
    setState(() => _unanswered = false);
    _awaitAnswer();
  }

  /// Back to the connect screen, with what became of what was sent.
  void _goBack() {
    final view = _store!.view;
    final lost = view.askedToPair
        ? ' The pairing code may be spent: ask for a new one.'
        : view.paired
        ? ' This device has to be paired again.'
        : view.token != null
        ? ' Give the token again to connect.'
        : '';
    _disconnect();
    _failed('You went back before the run answered.$lost');
  }

  /// A pairing link sends nothing by itself: its code waits in its field for
  /// Connect. Whoever wrote the link may want a try wasted, or the person in a
  /// view under a name that is not theirs.
  void _takeLink(String code) {
    _link = isPairingCode(code) ? code : '';
    _pairingField.text = _link!;
    // What was said before is about something else.
    _error = null;
  }

  /// Says how a connection ended. A link may have come while it was made: the
  /// words are not about its code.
  void _failed(String text) =>
      setState(() => _error = _link == null ? text : 'Before this link: $text');

  /// What to say of the link, while its code is the one in the field and
  /// nothing is on its way.
  String? _linkWords() {
    if (_link == null || _connecting || _pairingField.text != _link) {
      return null;
    }
    return _link!.isEmpty
        ? 'The link holds no pairing code that can be read. Type the code the run shows, or ask for a new link.'
        : 'A link brought this pairing code. Nothing is sent until you press Connect. Go on only if you asked for the code and know the address.';
  }

  /// A link opened in a page that is there already, since any page can change
  /// the address of a tab it opened. A shell that is connected does not take it.
  void _pairingCame(String code) {
    final link = _store?.view.link;
    if (link == WireLink.connected) return;
    if (link == WireLink.detached) _disconnect();
    _url.text = widget.config.url ?? _url.text;
    setState(() => _takeLink(code));
  }

  Future<void> _connect() async {
    if (_connecting || _store != null) return;
    final Uri uri;
    try {
      uri = Uri.parse(_url.text.trim());
      if (uri.scheme != 'ws' && uri.scheme != 'wss') {
        throw const FormatException();
      }
    } on FormatException {
      setState(() => _error = 'The address must start with ws:// or wss://');
      return;
    }
    if (uri.hasQuery || uri.hasFragment || uri.userInfo.isNotEmpty) {
      setState(
        () => _error = 'The address takes no query, fragment or password. A token goes in its own field.',
      );
      return;
    }
    final typed = _pairingField.text;
    final code = typed.trim();
    if (_tokenField.text.isNotEmpty) _token = _tokenField.text;
    if (code.isNotEmpty) _token = null;
    _tokenField.clear();
    setState(() {
      _connecting = true;
      _error = null;
      _link = null;
    });
    final WireChannel channel;
    try {
      channel = await widget.connector(uri);
    } catch (_) {
      if (_closed) return;
      _connecting = false;
      _failed('No run answers at $uri');
      return;
    }
    if (_closed) {
      channel.close();
      return;
    }
    final catalog = Catalog.standard;
    final name = _principal.text.trim();
    final view = WireView(
      principal: name.isEmpty ? null : name,
      token: _token,
      pairing: code.isEmpty ? null : code,
      capabilities: catalog.capabilities,
      reportedProp: catalog.reportedProp,
    );
    final store = UiStore(view, catalog: catalog);
    store.link.addListener(_linkChanged);
    channel.onActivity = store.pump;
    view.connect(channel);
    // Another one may have come while this one was on its way.
    if (_pairingField.text == typed) {
      _pairingField.clear();
      // The same link twice: its code is on its way.
      if (_link == typed) _link = null;
    }
    setState(() {
      _notPaired = false;
      _uri = uri;
      _store = store;
      _connecting = false;
      _tries = 0;
    });
    _awaitAnswer();
    store.pump();
    // Closed before anybody listened.
    if (identical(store, _store) && view.link == WireLink.away) _linkChanged();
  }

  void _linkChanged() {
    final store = _store;
    if (store == null || _closed) return;
    final view = store.view;
    if (view.link == WireLink.connecting) {
      _awaitAnswer();
      return;
    }
    if (_unanswered) setState(() {});
    _answered();
    if (view.link == WireLink.detached && view.refusal != null) {
      final (:title, :text) = closedWords(view);
      // A refused token is not kept.
      _token = null;
      _drop();
      _failed(text.isEmpty ? title : '$title. $text');
    } else if (view.link == WireLink.away) {
      if (view.askedToPair && view.version == null) {
        // Said, and not answered: nobody knows whether the run took it.
        _drop();
        _failed(
          'The link broke before the run answered. The pairing code may be spent: ask for a new one.',
        );
      } else {
        _scheduleReturn();
      }
    } else if (view.link == WireLink.connected) {
      _tries = 0;
      _pairingField.clear();
      _link = null;
      if (view.askedToPair && view.token == null && !_notPaired) {
        setState(() => _notPaired = true);
      }
    }
  }

  void _scheduleReturn() {
    if (_again != null || widget.retry.isEmpty) return;
    final wait = widget
        .retry[_tries < widget.retry.length ? _tries : widget.retry.length - 1];
    _tries++;
    _again = Timer(Duration(seconds: wait), () async {
      _again = null;
      final store = _store;
      final uri = _uri;
      if (store == null ||
          uri == null ||
          _closed ||
          store.view.link != WireLink.away) {
        return;
      }
      try {
        final channel = await widget.connector(uri);
        if (_closed || !identical(store, _store)) {
          channel.close();
          return;
        }
        channel.onActivity = store.pump;
        // The same view on a new channel: the wire's return.
        store.view.connect(channel);
        store.pump();
        if (identical(store, _store) && store.view.link == WireLink.away) {
          _scheduleReturn();
        }
      } catch (_) {
        if (!_closed && identical(store, _store)) _scheduleReturn();
      }
    });
  }

  void _disconnect() {
    _again?.cancel();
    _again = null;
    _token = null;
    _drop();
    setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    if (store == null) return _connectScreen(context);
    return ListenableBuilder(
      listenable: store.link,
      builder: (context, _) => Stack(
        children: [
          UiView(store: store),
          if (_unanswered)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _unansweredBar(context, store.view),
            ),
          if (_notPaired && store.view.link != WireLink.detached)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _notPairedBar(context),
            ),
          if (store.view.link == WireLink.detached)
            Positioned(
              left: 0,
              right: 0,
              bottom: 32,
              child: Center(
                child: FilledButton(
                  onPressed: _disconnect,
                  child: const Text('Connect again'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _unansweredBar(BuildContext context, WireView view) {
    final waited = widget.answerLimit * _limitsPassed;
    final words = [
      'The run took the connection and has not answered for ${waited.inSeconds} seconds. It may be busy.',
      if (view.askedToPair)
        'The pairing code was sent and may be spent.'
      else if (view.token != null)
        view.paired
            ? 'The credential of this device was sent.'
            : 'The token was sent.',
      if (view.outbox.isNotEmpty)
        'What you did meanwhile is kept, and lost if you go back.',
    ].join(' ');
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          children: [
            Semantics(liveRegion: true, child: Text(words)),
            Wrap(
              spacing: 8,
              children: [
                TextButton(onPressed: _goBack, child: const Text('Go back')),
                FilledButton(
                  onPressed: _keepWaiting,
                  child: const Text('Keep waiting'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _notPairedBar(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Connected, but not paired: the run gave no credential.',
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _notPaired = false),
          ),
        ],
      ),
    ),
  );

  Widget _connectScreen(BuildContext context) => Scaffold(
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                'Connect to a run',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              ListenableBuilder(
                listenable: _pairingField,
                builder: (context, _) => switch (_linkWords()) {
                  null => const SizedBox.shrink(),
                  final words => Semantics(
                    liveRegion: true,
                    child: Text(words),
                  ),
                },
              ),
              TextField(
                key: const ValueKey('url'),
                controller: _url,
                decoration: const InputDecoration(
                  labelText: 'Address',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
                autocorrect: false,
                onSubmitted: (_) => _connect(),
              ),
              TextField(
                key: const ValueKey('principal'),
                controller: _principal,
                decoration: const InputDecoration(
                  labelText: 'Name (optional)',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _connect(),
              ),
              TextField(
                key: const ValueKey('pairing'),
                controller: _pairingField,
                decoration: const InputDecoration(
                  labelText: 'Pairing code (if the run shows one)',
                  border: OutlineInputBorder(),
                  helperText: 'What it gives this device is kept in memory until you disconnect, not stored.',
                  helperMaxLines: 2,
                ),
                enableSuggestions: false,
                autocorrect: false,
                onSubmitted: (_) => _connect(),
              ),
              TextField(
                key: const ValueKey('token'),
                controller: _tokenField,
                decoration: InputDecoration(
                  labelText: 'Token (if the run asks for one)',
                  border: const OutlineInputBorder(),
                  helperText: _token == null
                      ? null
                      : 'A token was given at the start.',
                ),
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                onSubmitted: (_) => _connect(),
              ),
              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              FilledButton(
                onPressed: _connecting ? null : _connect,
                child: Text(_connecting ? 'Connecting…' : 'Connect'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
