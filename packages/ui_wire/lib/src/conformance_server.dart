/// The Dart view end behind a line protocol, for a player in another
/// process: `ui-flutter` plays ui-wire's scripts from Lisp against it.
///
/// One JSON object per line, each with exactly one of `wire` (a message on a
/// numbered channel, as a string) and `ctl` (a request, its answer, or an
/// event). The table is in ui.md, "The line protocol".
library;

import 'dart:convert';

import 'channel.dart';
import 'conformance.dart';

/// Serves one [ConformanceHarness] after the other. Reads and writes
/// nothing: [handle] takes a line and returns the lines it causes.
class ConformanceServer {
  /// The number of the line protocol.
  static const int protocol = 1;

  /// The first line to write.
  static final String ready = _ctl({'event': 'ready', 'protocol': protocol});

  ConformanceHarness? _harness;

  /// The suite's ends of the channels of the view that are not closed.
  final Map<int, WireChannel> _channels = {};
  int _lastChannel = 0;
  bool _failed = false;

  /// Whether a line of no known shape came. Nothing more is to be read.
  bool get failed => _failed;

  static String _ctl(Map<String, Object?> members) =>
      jsonEncode({'ctl': members});

  /// Handles one line. The answer to a request is the last line returned,
  /// after all the view wrote because of it.
  List<String> handle(String line) {
    final Object? tree;
    try {
      tree = jsonDecode(line);
    } on FormatException {
      return _bad(line);
    }
    switch (tree) {
      case {'wire': _, 'ctl': _}:
        return _bad(line);
      case {'wire': final String text, 'channel': final int number}
          when number > 0 && number <= _lastChannel:
        // A line that crossed the end of its channel is dropped.
        final channel = _channels[number];
        if (channel != null && channel.isOpen) channel.send(text);
        return _written();
      case {'ctl': {'id': final int id, 'op': final String op}}:
        return _request(id, op, ((tree as Map)['ctl'] as Map).cast());
      default:
        return _bad(line);
    }
  }

  List<String> _bad(String line) {
    _failed = true;
    return [
      _ctl({'event': 'error', 'error': 'a line of no known shape: $line'}),
    ];
  }

  List<String> _request(int id, String op, Map<String, Object?> request) {
    Map<String, Object?> answer;
    try {
      answer = {'id': id, 'ok': true, ..._perform(op, request)};
      // An answer that is no JSON is a refusal, not the end of the process.
      jsonEncode(answer);
    } catch (e) {
      answer = {'id': id, 'ok': false, 'error': '$e'};
    }
    return [..._written(), _ctl(answer)];
  }

  ConformanceHarness get _view =>
      _harness ?? (throw StateError('there is no view: make comes first'));

  /// Performs a request; the members its answer carries.
  Map<String, Object?> _perform(String op, Map<String, Object?> request) {
    switch (op) {
      case 'make':
        final setup = _object(request, 'setup');
        _release();
        _harness = WireViewHarness(setup);
      case 'connect':
        final channel = _view.connect();
        _channels[++_lastChannel] = channel;
        return {'channel': _lastChannel};
      case 'break':
        final channel = _channels.remove(request['channel']);
        if (channel == null) {
          throw ArgumentError('no open channel ${request['channel']}');
        }
        channel.close();
      case 'do':
        final step = _object(request, 'step');
        _view.perform(step['do'] as String, step);
      case 'settle':
        _view.settle();
      case 'state':
        return {'state': _view.state()};
      case 'close':
        _view;
        _release();
      default:
        throw UnsupportedError('no op $op');
    }
    return const {};
  }

  Map<String, Object?> _object(Map<String, Object?> request, String member) {
    final value = request[member];
    if (value is! Map) throw ArgumentError('$member is no object');
    return value.cast();
  }

  /// Lets the view go. Its channels end with it: [_written] says so of each,
  /// after what the view still wrote.
  void _release() {
    _harness?.close();
    _harness = null;
    for (final channel in _channels.values) {
      channel.close();
    }
  }

  /// The lines of what the view wrote and closed since the last call.
  List<String> _written() {
    final lines = <String>[];
    for (final MapEntry(key: number, value: channel)
        in _channels.entries.toList()) {
      for (var text = channel.receive(); text != null;) {
        lines.add(jsonEncode({'wire': text, 'channel': number}));
        text = channel.receive();
      }
      if (channel.isEof) {
        lines.add(_ctl({'event': 'closed', 'channel': number}));
        _channels.remove(number);
      }
    }
    return lines;
  }
}

/// The loop of the process: [write] takes each line to write, the first is
/// `ready`. Returns the exit code: 0 at the end of [lines], 2 after a line of
/// no known shape.
Future<int> serveConformance(
  Stream<String> lines,
  void Function(String line) write,
) async {
  final server = ConformanceServer();
  write(ConformanceServer.ready);
  await for (final line in lines) {
    server.handle(line).forEach(write);
    if (server.failed) return 2;
  }
  return 0;
}
