/// `dart run ui_wire:conformance_harness`: the Dart view end on standard
/// input and output, for the conformance player of `ui-flutter` in Lisp.
library;

import 'dart:convert';
import 'dart:io';

import 'package:ui_wire/ui_wire.dart';

Future<void> main() async {
  final code = await serveConformance(
    stdin
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter()),
    // Bytes, not `writeln`: UTF-8 and LF whatever the console's code page.
    (line) => stdout.add(utf8.encode('$line\n')),
  );
  await stdout.flush();
  if (code != 0) stderr.writeln('conformance_harness: stopped at a bad line');
  await stderr.flush();
  exit(code);
}
