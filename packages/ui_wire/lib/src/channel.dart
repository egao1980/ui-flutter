/// Channels: whole messages, each one JSON document as a string, in order.
library;

import 'dart:async';
import 'dart:collection';

/// A send on a channel that is closed.
class WireChannelClosed implements Exception {
  @override
  String toString() => 'ui_wire: the channel is closed';
}

/// What the wire needs of a transport. Reading never waits: a transport
/// that receives on its own time keeps what came and calls [onActivity].
abstract interface class WireChannel {
  /// Sends one message. Throws [WireChannelClosed] on a closed channel.
  void send(String text);

  /// The next message, or null when none is waiting.
  String? receive();

  /// Whether a message can still be sent.
  bool get isOpen;

  /// Whether the channel is closed and everything sent to this end was read.
  bool get isEof;

  /// Closes the channel. The peer still reads what was sent. Idempotent.
  void close();

  /// Called, outside any call into the channel, when a message became
  /// readable or the channel closed.
  void Function()? onActivity;
}

class _Shared {
  bool closed = false;
}

/// One end of a pair in one isolate.
final class MemoryChannel implements WireChannel {
  MemoryChannel._(this._shared);

  /// Two connected ends.
  static (MemoryChannel, MemoryChannel) pair() {
    final shared = _Shared();
    final a = MemoryChannel._(shared);
    final b = MemoryChannel._(shared);
    a._peer = b;
    b._peer = a;
    return (a, b);
  }

  final _Shared _shared;
  late final MemoryChannel _peer;
  final Queue<String> _inbox = Queue();

  @override
  void Function()? onActivity;

  void _wake() {
    final f = onActivity;
    if (f != null) scheduleMicrotask(f);
  }

  @override
  void send(String text) {
    if (_shared.closed) throw WireChannelClosed();
    _peer._inbox.add(text);
    _peer._wake();
  }

  @override
  String? receive() => _inbox.isEmpty ? null : _inbox.removeFirst();

  @override
  bool get isOpen => !_shared.closed;

  @override
  bool get isEof => _shared.closed && _inbox.isEmpty;

  @override
  void close() {
    if (_shared.closed) return;
    _shared.closed = true;
    _wake();
    _peer._wake();
  }
}

/// A channel over a transport that receives on its own time: what came is
/// kept until it is read. The transport calls [deliver] and
/// [transportClosed].
final class BufferedChannel implements WireChannel {
  BufferedChannel({
    required void Function(String text) onSend,
    required void Function() onClose,
  })
    // ignore: prefer_initializing_formals
    : _onSend = onSend,
       // ignore: prefer_initializing_formals
       _onClose = onClose;

  final void Function(String text) _onSend;
  final void Function() _onClose;
  final Queue<String> _inbox = Queue();
  bool _closed = false;

  @override
  void Function()? onActivity;

  /// The transport read one message.
  void deliver(String text) {
    _inbox.add(text);
    onActivity?.call();
  }

  /// The transport is closed, by the peer or by a failure.
  void transportClosed() {
    if (_closed) return;
    _closed = true;
    onActivity?.call();
  }

  @override
  void send(String text) {
    if (_closed) throw WireChannelClosed();
    _onSend(text);
  }

  @override
  String? receive() => _inbox.isEmpty ? null : _inbox.removeFirst();

  @override
  bool get isOpen => !_closed;

  @override
  bool get isEof => _closed && _inbox.isEmpty;

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _onClose();
  }
}
