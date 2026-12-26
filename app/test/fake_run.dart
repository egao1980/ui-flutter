import 'dart:convert';

import 'package:ui_wire/ui_wire.dart';

/// A run's end of memory channels, one per connect.
class FakeRun {
  final List<MemoryChannel> ends = [];
  final List<Uri> uris = [];
  bool refuse = false;

  /// The channel is closed by the time the shell has it.
  bool dead = false;

  /// What a dial waits for.
  Future<void>? hold;

  Future<WireChannel> connect(Uri uri) async {
    await hold;
    if (refuse) throw StateError('no listener');
    final (ours, theirs) = MemoryChannel.pair();
    ends.add(ours);
    uris.add(uri);
    if (dead) theirs.close();
    return theirs;
  }

  Map<String, Object?> next() =>
      (jsonDecode(ends.last.receive()!) as Map).cast<String, Object?>();
  void send(Map<String, Object?> m) => ends.last.send(jsonEncode(m));
}

const welcome = {
  'type': 'welcome',
  'version': [1, 0],
  'run': 'r1',
  'view': 7,
  'class': 'full',
  'commit': 1,
};
Map<String, Object?> tree(int commit) => {
  'type': 'frame',
  'kind': 'tree',
  'commit': commit,
  'seen': 0,
  'ops': [
    [
      'create',
      1,
      'ui-protocol:window',
      ['title', 'Live'],
    ],
    [
      'create',
      2,
      'ui-protocol:button',
      [
        'label',
        'Go',
        'on-click',
        {r'$kw': 'go'},
      ],
    ],
    ['insert', 1, 2, 0],
    ['insert', 0, 1, 0],
  ],
  'keys': [
    [1, 'w'],
    [2, 'go'],
  ],
};
