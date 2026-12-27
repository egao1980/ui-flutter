import 'dart:convert';

// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/ui_flutter.dart';
import 'package:ui_wire/ui_wire.dart';

/// A view under test: the suite's end of a memory channel, the wire view,
/// its store and the mounted `UiView`.
class Rig {
  Rig(
    this.tester, {
    this.builders = const {},
    this.services = ViewServices.none,
    Catalog? catalog,
    int? minor,
  }) {
    final (ours, theirs) = MemoryChannel.pair();
    suite = ours;
    final cat = catalog ?? Catalog.standard;
    view = WireView(
      capabilities: cat.capabilities,
      reportedProp: cat.reportedProp,
      minor: minor,
    );
    store = UiStore(view, catalog: cat);
    view.connect(theirs);
  }

  final WidgetTester tester;
  final Map<String, NodeBuilder> builders;
  final ViewServices services;
  late MemoryChannel suite;
  late final WireView view;
  late final UiStore store;
  int commit = 0;

  /// Everything the view sent since the last call, decoded.
  List<Map<String, Object?>> sent() {
    final out = <Map<String, Object?>>[];
    for (var text = suite.receive(); text != null; text = suite.receive()) {
      out.add((jsonDecode(text) as Map).cast<String, Object?>());
    }
    return out;
  }

  /// The events the view sent since the last call.
  List<Map<String, Object?>> events() => [
    for (final m in sent())
      if (m['type'] == 'events')
        for (final e in m['events'] as List) (e as Map).cast<String, Object?>(),
  ];

  Future<void> send(Map<String, Object?> message) async {
    suite.send(jsonEncode(message));
    view.pump();
    await tester.pump();
  }

  /// Mounts the view and sends `welcome` and a tree frame.
  Future<void> start(
    List<Object?> ops, {
    List<Object?> keys = const [],
    List<Object?>? rules,
    bool mount = true,
    int minor = 0,
    List<Object?>? assets,
    List<Object?>? classes,
  }) async {
    if (mount) {
      await tester.pumpWidget(
        MaterialApp(
          home: UiView(store: store, builders: builders, services: services),
        ),
      );
    }
    await welcome(minor: minor, assets: assets);
    await tree(ops, keys: keys, rules: rules, classes: classes);
    await tester.pump(const Duration(milliseconds: 200));
  }

  Future<void> welcome({
    int minor = 0,
    List<Object?>? assets,
    String run = 'r1',
  }) => send({
    'type': 'welcome',
    'version': [1, minor],
    'run': run,
    'view': 1,
    'class': 'full',
    'commit': 1,
    'assets': ?assets,
  });

  Future<void> tree(
    List<Object?> ops, {
    List<Object?> keys = const [],
    List<Object?>? rules,
    List<Object?>? classes,
  }) async {
    commit++;
    await send({
      'type': 'frame',
      'kind': 'tree',
      'commit': commit,
      'seen': 0,
      'ops': ops,
      'keys': keys,
      'rules': ?rules,
      'classes': ?classes,
    });
  }

  /// Sends an ops frame on the last commit.
  Future<void> ops(
    List<Object?> ops, {
    int seen = 0,
    List<Object?> keys = const [],
  }) async {
    await send({
      'type': 'frame',
      'kind': 'ops',
      'from': commit,
      'commit': commit + 1,
      'seen': seen,
      'ops': ops,
      'keys': keys,
    });
    commit++;
  }

  Future<void> result(int id, String status, {String? text}) => send({
    'type': 'results',
    'results': [
      {'id': id, 'status': status, 'text': ?text},
    ],
  });

  /// A new channel, on which the view says hello.
  Future<void> connect() async {
    final (ours, theirs) = MemoryChannel.pair();
    suite = ours;
    view.connect(theirs);
    await tester.pump();
  }

  /// Drops the channel, as a network would.
  Future<void> drop() async {
    suite.close();
    view.pump();
    await tester.pump();
  }
}

Map<String, Object?> kw(String name) => {r'$kw': name};

Map<String, Object?> cons(Object? car, Object? cdr) => {
  r'$cons': [car, cdr],
};

/// The window, the field, the button and the text of ui-wire's suite.
List<Object?> suiteTree() => [
  [
    'create',
    1,
    'ui-protocol:window',
    [
      'title',
      'Conformance',
      'on-close',
      null,
      'enabled',
      true,
      'visible',
      true,
      'a11y',
      null,
    ],
  ],
  [
    'create',
    2,
    'ui-protocol:text-input',
    [
      'name',
      'name',
      'label',
      'Name',
      'value',
      '',
      'placeholder',
      null,
      'required',
      null,
      'error',
      null,
      'on-change',
      [kw('name')],
    ],
  ],
  [
    'create',
    3,
    'ui-protocol:button',
    ['label', 'Save', 'on-click', kw('save'), 'enabled', true],
  ],
  [
    'create',
    4,
    'ui-protocol:text',
    ['string', '0'],
  ],
  ['insert', 1, 2, 0],
  ['insert', 1, 3, 1],
  ['insert', 1, 4, 2],
  ['insert', 0, 1, 0],
];

const suiteKeys = [
  [1, 'w'],
  [2, 'name'],
  [3, 'save'],
  [4, 'count'],
];
