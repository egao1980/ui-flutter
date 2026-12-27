/// A view on the wire at a URL that says nothing for a while and then clicks a
/// node: `dart run test/support/idle_view.dart URL SECONDS KEY...`. Exit 0 when
/// the run answered on the same connection. For the Lisp suite.
library;

import 'dart:io';

import 'package:ui_wire/ui_wire.dart';

Future<void> main(List<String> arguments) async {
  final [url, seconds, ...path] = arguments;
  final channel = await connectWebSocket(Uri.parse(url));
  final view = WireView()..connect(channel);
  channel.onActivity = view.pump;
  view.pump();

  Future<void> until(String what, bool Function() holds) async {
    final clock = Stopwatch()..start();
    while (!holds()) {
      if (view.link != WireLink.connected && view.tree.isNotEmpty) {
        fail('the connection ended before $what');
      }
      if (clock.elapsed > const Duration(seconds: 30)) fail('no $what');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  await until('tree', () => view.tree.isNotEmpty);
  stdout.writeln('idle');
  await Future<void>.delayed(Duration(seconds: int.parse(seconds)));
  if (view.link != WireLink.connected) fail('the connection ended while idle');
  view.fire(path, 'click');
  await until('result', () => view.results.isNotEmpty);
  stdout.writeln(view.results.single.status);
  exit(view.results.single.status == 'applied' ? 0 : 1);
}

Never fail(String reason) {
  stderr.writeln('idle_view: $reason');
  exit(1);
}
