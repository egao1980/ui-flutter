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

class ShellApp extends StatelessWidget {
  const ShellApp({
    super.key,
    required this.config,
    this.connector = _webSocket,
    this.retry = const [1, 2, 5, 10],
  });

  final LaunchConfig config;
  final Connector connector;

  /// Seconds to wait before each try to return after the link dropped; the
  /// last one repeats.
  final List<int> retry;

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
      home: ShellHome(config: config, connector: connector, retry: retry),
    );
  }
}

class ShellHome extends StatefulWidget {
  const ShellHome({
    super.key,
    required this.config,
    required this.connector,
    required this.retry,
  });
  final LaunchConfig config;
  final Connector connector;
  final List<int> retry;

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

  /// The token, in memory only, for the returns of this session.
  String? _token;
  UiStore? _store;
  Uri? _uri;
  String? _error;
  bool _connecting = false;
  int _tries = 0;
  Timer? _again;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _token = widget.config.token;
    if (widget.config.connect) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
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
    super.dispose();
  }

  void _drop() {
    final store = _store;
    if (store == null) return;
    store.link.removeListener(_linkChanged);
    if (store.view.link != WireLink.detached) store.view.close();
    store.dispose();
    _store = null;
  }

  Future<void> _connect() async {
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
    if (_tokenField.text.isNotEmpty) _token = _tokenField.text;
    _tokenField.clear();
    setState(() {
      _connecting = true;
      _error = null;
    });
    final WireChannel channel;
    try {
      channel = await widget.connector(uri);
    } catch (_) {
      if (_closed) return;
      setState(() {
        _connecting = false;
        _error = 'No run answers at $uri';
      });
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
      reportedProp: catalog.reportedProp,
    );
    final store = UiStore(view, catalog: catalog);
    store.link.addListener(_linkChanged);
    channel.onActivity = store.pump;
    view.connect(channel);
    setState(() {
      _uri = uri;
      _store = store;
      _connecting = false;
      _tries = 0;
    });
    store.pump();
  }

  void _linkChanged() {
    final store = _store;
    if (store == null || _closed) return;
    final view = store.view;
    if (view.link == WireLink.detached && view.refusal != null) {
      final refusal = view.refusal!;
      final text = refusal['text'];
      // A refused token is not kept.
      _token = null;
      _drop();
      setState(
        () => _error =
            'Refused: ${refusal['reason']}${text == null ? '' : '. $text'}',
      );
    } else if (view.link == WireLink.away) {
      _scheduleReturn();
    } else if (view.link == WireLink.connected) {
      _tries = 0;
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
