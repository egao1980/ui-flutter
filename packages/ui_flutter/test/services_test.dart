// PROVISIONAL trees, as in vocabulary_test.dart: `link` and `file-chooser`
// are written from the capability brief, not recorded from a Lisp run.
import 'package:flutter_test/flutter_test.dart';
import 'package:ui_flutter/ui_flutter.dart';
import 'package:ui_wire/ui_wire.dart';

import 'rig.dart';

void main() {
  testWidgets(
    'a link opens http, https and mailto outside the view and nothing else',
    (tester) async {
      final opened = <Uri>[];
      final rig = Rig(
        tester,
        services: ViewServices(
          openUrl: (uri) async {
            opened.add(uri);
            return true;
          },
          chooseFiles: (_) async => null,
          canChooseFiles: false,
        ),
      );
      await rig.start([
        [
          'create',
          1,
          'ui-protocol:window',
          ['title', 'Links'],
        ],
        [
          'create',
          2,
          'ui-protocol:link',
          [
            'label',
            'Docs',
            'href',
            'https://example.org/docs',
            'on-click',
            kw('seen'),
          ],
        ],
        [
          'create',
          3,
          'ui-protocol:link',
          ['label', 'Script', 'href', 'javascript:alert(1)'],
        ],
        [
          'create',
          4,
          'ui-protocol:link',
          [
            'label',
            'Local',
            'href',
            'file:///C:/secret.txt',
            'on-click',
            kw('local'),
          ],
        ],
        [
          'create',
          5,
          'ui-protocol:link',
          ['label', 'Mail', 'href', 'mailto:ada@example.org'],
        ],
        for (var h = 2; h <= 5; h++) ['insert', 1, h, h - 2],
        ['insert', 0, 1, 0],
      ]);
      rig.sent();
      await tester.tap(find.text('Docs'));
      await tester.pump();
      expect(opened, [Uri.parse('https://example.org/docs')]);
      expect(rig.events().single, containsPair('handle', 2));
      // No handler and a scheme the view does not open: nothing to tap.
      await tester.tap(find.text('Script'), warnIfMissed: false);
      await tester.pump();
      // A handler, but a scheme the view does not open: the run hears, nothing opens.
      await tester.tap(find.text('Local'));
      await tester.pump();
      expect(rig.events().single, containsPair('handle', 4));
      await tester.tap(find.text('Mail'));
      await tester.pump();
      expect(opened.length, 2);
      expect(opened.last.scheme, 'mailto');
      expect(rig.events(), isEmpty);
    },
  );

  testWidgets('a link that cannot be opened says so', (tester) async {
    final rig = Rig(tester); // no services
    await rig.start([
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 'Links'],
      ],
      [
        'create',
        2,
        'ui-protocol:link',
        ['label', 'Docs', 'href', 'https://example.org/docs'],
      ],
      ['insert', 1, 2, 0],
      ['insert', 0, 1, 0],
    ]);
    await tester.tap(find.text('Docs'));
    await tester.pump();
    expect(
      find.text('Could not open https://example.org/docs'),
      findsOneWidget,
    );
  });

  testWidgets('a file chooser asks the platform once and reports the paths', (
    tester,
  ) async {
    final asked = <FileRequest>[];
    List<String>? answer = [r'C:\data\a.txt', r'C:\data\b.txt'];
    final rig = Rig(
      tester,
      services: ViewServices(
        openUrl: (_) async => false,
        chooseFiles: (request) async {
          asked.add(request);
          return answer;
        },
        canChooseFiles: true,
      ),
    );
    await rig.start([
      [
        'create',
        1,
        'ui-protocol:window',
        ['title', 'Files'],
      ],
      ['insert', 0, 1, 0],
    ]);
    rig.sent();
    List<Object?> chooser(int handle) => [
      [
        'create',
        handle,
        'ui-protocol:file-chooser',
        [
          'mode',
          kw('open'),
          'title',
          'Pick',
          'multiple',
          true,
          'initial-directory',
          r'C:\data',
          'filters',
          [
            ['Text', '*.txt', '*.md'],
            ['All', '*'],
          ],
          'on-choose',
          kw('picked'),
          'on-cancel',
          kw('none'),
        ],
      ],
      ['insert', 1, handle, 0],
    ];
    await rig.ops(chooser(2));
    await tester.pump();
    final request = asked.single;
    expect(
      (request.mode, request.title, request.multiple, request.initialDirectory),
      ('open', 'Pick', true, r'C:\data'),
    );
    expect(
      [
        for (final (name, patterns) in request.filters) [name, ...patterns],
      ],
      [
        ['Text', '*.txt', '*.md'],
        ['All', '*'],
      ],
    );
    expect(rig.events().single, {
      'id': 1,
      'commit': 2,
      'handle': 2,
      'event': 'choose',
      'payload': [
        [r'C:\data\a.txt', r'C:\data\b.txt'],
      ],
    });
    // It stays until the run takes it away.
    expect(find.text('Pick'), findsOneWidget);
    await rig.ops([
      ['remove', 1, 2],
      ['destroy', 2],
    ]);
    expect(find.text('Pick'), findsNothing);

    // The user closes the platform's dialog: cancel.
    answer = null;
    await rig.ops(chooser(3));
    await tester.pump();
    expect(rig.events().single, containsPair('event', 'cancel'));
  });

  testWidgets(
    'a view that cannot give paths shows the chooser with cancel only',
    (tester) async {
      final rig = Rig(tester); // no services, as in a browser
      await rig.start([
        [
          'create',
          1,
          'ui-protocol:window',
          ['title', 'Files'],
        ],
        [
          'create',
          2,
          'ui-protocol:file-chooser',
          [
            'mode',
            kw('save'),
            'on-choose',
            kw('picked'),
            'on-cancel',
            kw('none'),
          ],
        ],
        ['insert', 1, 2, 0],
        ['insert', 0, 1, 0],
      ]);
      rig.sent();
      expect(find.text('Save a file'), findsOneWidget);
      expect(find.text('Save…'), findsNothing);
      await tester.tap(find.text('Cancel'));
      expect(rig.events().single, {
        'id': 1,
        'commit': 1,
        'handle': 2,
        'event': 'cancel',
      });
    },
  );

  test(
    'filters become type groups: an extension per pattern, none for everything',
    () {
      final groups = typeGroups([
        ('Text', ['*.txt', '*.md']),
        ('All', ['*.*']),
      ]);
      expect(groups[0].label, 'Text');
      expect(groups[0].extensions, ['txt', 'md']);
      expect(groups[1].extensions, isNull);
      final request = FileRequest.of({
        'mode': const Kw('directory'),
        'filters': [
          const Cons('Lisp', ['*.lisp']),
        ],
      });
      expect(request.mode, 'directory');
      expect(
        [
          for (final (name, patterns) in request.filters) [name, ...patterns],
        ],
        [
          ['Lisp', '*.lisp'],
        ],
      );
      expect(request.multiple, isFalse);
    },
  );
}
