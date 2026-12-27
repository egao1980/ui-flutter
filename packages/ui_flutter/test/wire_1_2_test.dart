// Wire 1.2 on the screen: a class the run says what it is, a declared asset,
// a node dragged onto another.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/ui_flutter.dart';

import 'rig.dart';

final Uint8List onePixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// The services of a view that loads assets from [bytes], by URL, and writes
/// down in [asked] what it was asked for.
ViewServices assetsOf(Map<String, Uint8List> bytes, List<String> asked) =>
    ViewServices(
      openUrl: (_) async => false,
      chooseFiles: (_) async => null,
      canChooseFiles: false,
      loadAsset: (uri) async {
        asked.add('$uri');
        return bytes['$uri'];
      },
    );

const logo = 'https://assets.example/logo.png';

List<Object?> window(List<Object?> body, int children) => [
  [
    'create',
    1,
    'ui-protocol:window',
    ['title', 'W'],
  ],
  ...body,
  for (var i = 0; i < children; i++) ['insert', 1, 2 + i, i],
  ['insert', 0, 1, 0],
];

void main() {
  test('the view says the classes it has a widget for', () {
    final catalog = Catalog.standard.withEntry('my:gauge', {'widget': 'gauge'});
    final named = catalog.capabilities['catalog'] as List;
    expect(named, containsAll(['ui-protocol:window', 'my:gauge']));
    // Shown by a rule, not by a widget: the run may know better.
    expect(named, isNot(contains('ui-protocol:drawing-view')));
  });

  group('a class the catalog lacks', () {
    testWidgets('is shown as the first class above it that has a widget', (
      tester,
    ) async {
      final rig = Rig(tester);
      await rig.start(
        window([
          [
            'create',
            2,
            'my-app:big-button',
            ['label', 'Go', 'on-click', kw('go')],
          ],
          [
            'create',
            3,
            'my-app:field',
            ['name', 'who', 'label', 'Who', 'value', '', 'on-change', kw('w')],
          ],
        ], 2),
        minor: 2,
        classes: [
          [
            'my-app:big-button',
            ['my-app:any-button', 'ui-protocol:button'],
          ],
          [
            'my-app:field',
            ['ui-protocol:text-input'],
          ],
        ],
      );
      rig.sent();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Go'));
      expect(rig.events().single, containsPair('event', 'click'));
      // What it reports is what that class reports: the field keeps the text.
      await tester.enterText(find.byType(TextField), 'Ada');
      await tester.pump();
      expect(rig.events().single, containsPair('payload', ['Ada']));
      expect(rig.view.node(3)!.props['value'], 'Ada');
    });

    testWidgets('of no known kind shows its children', (tester) async {
      final rig = Rig(tester);
      await rig.start(
        window([
          ['create', 2, 'my-app:panel', []],
          [
            'create',
            9,
            'ui-protocol:text',
            ['string', 'inside'],
          ],
          ['insert', 2, 9, 0],
        ], 1),
        minor: 2,
        classes: [
          ['my-app:panel', []],
        ],
      );
      expect(find.text('inside'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('assets', () {
    List<Object?> pictures(List<List<Object?>> props) => window([
      for (final (i, p) in props.indexed)
        ['create', 2 + i, 'ui-protocol:image', p],
    ], props.length);

    /// The picture is decoded outside the fake time of a widget test.
    Future<void> decode(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    testWidgets('an image and an icon show what the run declares', (
      tester,
    ) async {
      final asked = <String>[];
      final rig = Rig(tester, services: assetsOf({logo: onePixel}, asked));
      await rig.start(
        window([
          [
            'create',
            2,
            'ui-protocol:image',
            ['source', 'logo', 'alt', 'Our logo', 'width', 80, 'height', 40],
          ],
          [
            'create',
            3,
            'ui-protocol:icon',
            ['name', 'logo', 'label', null],
          ],
        ], 2),
        minor: 2,
        assets: [
          ['logo', logo],
        ],
      );
      await decode(tester);
      expect(find.byType(UnknownNode), findsNothing);
      final images = tester.widgetList<RawImage>(find.byType(RawImage));
      expect(images, hasLength(2));
      expect([for (final i in images) i.image], everyElement(isNotNull));
      expect(tester.getSize(find.byType(Image).first), const Size(80, 40));
      expect(find.bySemanticsLabel('Our logo'), findsOneWidget);
      // One name, one request, however many nodes show it.
      expect(asked, [logo]);
    });

    testWidgets(
      'no address is made from a name, and none is taken from a node',
      (tester) async {
        final asked = <String>[];
        final rig = Rig(tester, services: assetsOf(const {}, asked));
        await rig.start(
          pictures([
            ['source', 'other', 'alt', 'Other'],
            ['source', 'https://evil.example/x.png', 'alt', 'Address'],
            ['source', logo, 'alt', 'Declared, but by its name'],
            ['source', null, 'alt', 'None'],
            ['source', 7, 'alt', 'Number'],
          ]),
          minor: 2,
          assets: [
            ['logo', logo],
          ],
        );
        await decode(tester);
        expect(asked, isEmpty);
        expect(find.byType(UnknownNode), findsNWidgets(5));
        expect(find.text('Address'), findsOneWidget);
      },
    );

    testWidgets('a run of 1.1 has no assets', (tester) async {
      final asked = <String>[];
      final rig = Rig(tester, services: assetsOf({logo: onePixel}, asked));
      await rig.start(
        pictures([
          ['source', 'logo', 'alt', 'Our logo'],
        ]),
        minor: 1,
        assets: [
          ['logo', logo],
        ],
      );
      await decode(tester);
      expect(asked, isEmpty);
      expect(find.text('Our logo'), findsOneWidget);
    });

    testWidgets('the placeholder stands for what fails, and is no picture', (
      tester,
    ) async {
      const broken = 'https://assets.example/broken.png';
      const missing = 'https://assets.example/missing.png';
      final asked = <String>[];
      final rig = Rig(
        tester,
        services: assetsOf({
          broken: Uint8List.fromList([1, 2, 3, 4]),
        }, asked),
      );
      await rig.start(
        pictures([
          ['source', 'broken', 'alt', 'Broken'],
          ['source', 'missing', 'alt', 'Missing'],
        ]),
        minor: 2,
        assets: [
          ['broken', broken],
          ['missing', missing],
        ],
      );
      await decode(tester);
      expect(asked, [broken, missing]);
      expect(find.text('Broken'), findsOneWidget);
      expect(find.text('Missing'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('what throws is the placeholder too', (tester) async {
      final rig = Rig(
        tester,
        services: ViewServices(
          openUrl: (_) async => false,
          chooseFiles: (_) async => null,
          canChooseFiles: false,
          loadAsset: (_) => throw StateError('no network'),
        ),
      );
      await rig.start(
        pictures([
          ['source', 'logo', 'alt', 'Our logo'],
        ]),
        minor: 2,
        assets: [
          ['logo', logo],
        ],
      );
      await decode(tester);
      expect(find.text('Our logo'), findsOneWidget);
    });

    testWidgets('the next welcome tells the table anew', (tester) async {
      const second = 'https://assets.example/second.png';
      final asked = <String>[];
      final bytes = {second: onePixel};
      final rig = Rig(tester, services: assetsOf(bytes, asked));
      await rig.start(
        pictures([
          ['source', 'logo', 'alt', 'Our logo'],
        ]),
        minor: 2,
        assets: [
          ['logo', logo],
        ],
      );
      await decode(tester);
      expect(find.text('Our logo'), findsOneWidget);
      // Away and back at the same address: what failed is tried again.
      await rig.drop();
      await rig.connect();
      await rig.welcome(
        minor: 2,
        assets: [
          ['logo', logo],
        ],
      );
      await decode(tester);
      expect(asked, [logo, logo]);
      // Another address.
      await rig.drop();
      await rig.connect();
      await rig.welcome(
        minor: 2,
        assets: [
          ['logo', second],
        ],
      );
      await decode(tester);
      expect(asked, [logo, logo, second]);
      expect(find.text('Our logo'), findsNothing);
      // And none.
      await rig.drop();
      await rig.connect();
      await rig.welcome(minor: 2);
      await decode(tester);
      expect(find.text('Our logo'), findsOneWidget);
      expect(asked, hasLength(3));
    });
  });

  group('drag and drop', () {
    /// A stack `list` (2) that takes drops, with the texts `a` (3), `b` (4)
    /// and `c` (5), of which `a` and `b` can be dragged; and the text `bin`
    /// (6), which takes drops.
    List<Object?> board({List<Object?> bin = const [], String? direction}) => [
      ['create', 1, 'ui-protocol:window', []],
      [
        'create',
        2,
        'ui-protocol:stack',
        [
          'on-drop',
          kw('moved'),
          if (direction != null) ...['direction', kw(direction)],
        ],
      ],
      for (final (i, name) in ['a', 'b', 'c'].indexed) ...[
        [
          'create',
          3 + i,
          'ui-protocol:text',
          [
            'string',
            'row $name',
            'drag',
            name == 'c' ? null : [kw('item'), name],
          ],
        ],
        ['insert', 2, 3 + i, i],
      ],
      [
        'create',
        6,
        'ui-protocol:text',
        ['string', 'the bin', 'on-drop', kw('dropped'), ...bin],
      ],
      ['insert', 1, 2, 0],
      ['insert', 1, 6, 1],
      ['insert', 0, 1, 0],
    ];
    const keys = [
      [1, 'w'],
      [2, 'list'],
      [3, 'a'],
      [4, 'b'],
      [5, 'c'],
      [6, 'bin'],
    ];

    Future<void> drag(WidgetTester tester, Offset from, Offset to) async {
      final gesture = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, 25));
      await gesture.moveTo(to);
      await tester.pump();
      await gesture.up();
      await tester.pump();
    }

    Offset part(WidgetTester tester, String text, double y) {
      final r = tester.getRect(find.text(text));
      return Offset(r.left + 5, r.top + r.height * y);
    }

    testWidgets('a drop says what was dragged, where, and its source', (
      tester,
    ) async {
      final rig = Rig(tester);
      await rig.start(board(), keys: keys, minor: 2);
      rig.sent();
      await drag(
        tester,
        tester.getCenter(find.text('row a')),
        tester.getCenter(find.text('the bin')),
      );
      expect(rig.events().single, {
        'id': 1,
        'commit': 1,
        'handle': 6,
        'event': 'drop',
        'payload': [
          [kw('item'), 'a'],
          kw('on'),
          null,
        ],
        'source': 3,
      });
      expect(tester.takeException(), isNull);
    });

    testWidgets('before, after and on a child', (tester) async {
      final rig = Rig(tester);
      await rig.start(board(), keys: keys, minor: 2);
      rig.sent();
      for (final (y, position) in [
        (0.1, 'before'),
        (0.5, 'on'),
        (0.9, 'after'),
      ]) {
        await drag(
          tester,
          tester.getCenter(find.text('row a')),
          part(tester, 'row c', y),
        );
        final event = rig.events().single;
        expect(event, containsPair('handle', 2));
        expect(event['payload'], [
          [kw('item'), 'a'],
          kw(position),
          'c',
        ]);
      }
    });

    testWidgets('a finger scrolls, and drags after a long press', (
      tester,
    ) async {
      final rig = Rig(tester);
      await rig.start(board(), keys: keys, minor: 2);
      rig.sent();
      final from = tester.getCenter(find.text('row a'));
      final bin = tester.getCenter(find.text('the bin'));
      await tester.dragFrom(from, bin - from);
      await tester.pump();
      expect(rig.events(), isEmpty);
      final finger = await tester.startGesture(from);
      await tester.pump(const Duration(seconds: 1));
      await finger.moveTo(bin);
      await tester.pump();
      await finger.up();
      await tester.pump();
      expect(rig.events().single, containsPair('source', 3));
    });

    testWidgets('in a horizontal stack the sides count', (tester) async {
      final rig = Rig(tester);
      await rig.start(board(direction: 'horizontal'), keys: keys, minor: 2);
      rig.sent();
      final r = tester.getRect(find.text('row c'));
      await drag(
        tester,
        tester.getCenter(find.text('row a')),
        Offset(r.right - 2, r.top + 1),
      );
      expect((rig.events().single['payload'] as List).skip(1), [
        kw('after'),
        'c',
      ]);
    });

    testWidgets('a node with no drag is not picked up', (tester) async {
      final rig = Rig(tester);
      await rig.start(board(), keys: keys, minor: 2);
      rig.sent();
      await drag(
        tester,
        tester.getCenter(find.text('row c')),
        tester.getCenter(find.text('the bin')),
      );
      expect(rig.events(), isEmpty);
    });

    testWidgets('a disabled target takes nothing', (tester) async {
      final rig = Rig(tester);
      await rig.start(board(bin: ['enabled', null]), keys: keys, minor: 2);
      rig.sent();
      await drag(
        tester,
        tester.getCenter(find.text('row a')),
        tester.getCenter(find.text('the bin')),
      );
      expect(rig.events(), isEmpty);
    });

    testWidgets('a run of 1.1 gets the drop as before, with no source', (
      tester,
    ) async {
      final rig = Rig(tester);
      await rig.start(board(), keys: keys, minor: 1);
      rig.sent();
      await drag(
        tester,
        tester.getCenter(find.text('row a')),
        tester.getCenter(find.text('the bin')),
      );
      final event = rig.events().single;
      expect(event, containsPair('event', 'drop'));
      expect(event, isNot(contains('source')));
    });

    testWidgets('a drop waits for the link', (tester) async {
      final rig = Rig(tester);
      await rig.start(board(), keys: keys, minor: 2);
      await rig.drop();
      await drag(
        tester,
        tester.getCenter(find.text('row b')),
        tester.getCenter(find.text('the bin')),
      );
      expect(rig.view.outbox, [1]);
      await rig.connect();
      rig.sent();
      await rig.welcome(minor: 2);
      await rig.tree(board(), keys: keys);
      expect(rig.events().single, containsPair('source', 4));
    });

    testWidgets('a node that went while it was dragged is dropped nowhere', (
      tester,
    ) async {
      final rig = Rig(tester);
      await rig.start(board(), keys: keys, minor: 2);
      rig.sent();
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('row a')),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, 25));
      await rig.ops([
        ['remove', 2, 3],
        ['destroy', 3],
      ]);
      await gesture.moveTo(tester.getCenter(find.text('the bin')));
      await tester.pump();
      await gesture.up();
      await tester.pump(const Duration(seconds: 1));
      expect(rig.events(), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a drag of another view, or of the application, is not taken', (
      tester,
    ) async {
      final here = Rig(tester);
      final there = Rig(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              const Draggable<Object>(
                data: 'a text',
                feedback: SizedBox(),
                child: Text('foreign'),
              ),
              for (final rig in [here, there])
                Expanded(
                  child: UiView(
                    store: rig.store,
                    services: ViewServices.none,
                    reportFacts: false,
                  ),
                ),
            ],
          ),
        ),
      );
      for (final rig in [here, there]) {
        await rig.start(board(), keys: keys, minor: 2, mount: false);
        rig.sent();
      }
      final bin = tester.getCenter(find.text('the bin').last);
      await drag(tester, tester.getCenter(find.text('row a').first), bin);
      await drag(tester, tester.getCenter(find.text('foreign')), bin);
      expect(here.events(), isEmpty);
      expect(there.events(), isEmpty);
      // The same place takes one of its own.
      await drag(tester, tester.getCenter(find.text('row a').last), bin);
      expect(there.events().single, containsPair('source', 3));
    });
  });
}
