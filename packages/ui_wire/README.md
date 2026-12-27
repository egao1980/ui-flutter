# ui_wire

The view end of [ui-wire](https://github.com/egao1980/ui-wire) in Dart, wire version 1.3: what a view outside the Lisp image does with the messages of a run. Pure Dart, no Flutter, no pub.dev package at run time. Not published (`publish_to: none`).

| Library | Holds |
|---------|-------|
| `values.dart` | wire values: `Kw`, `Sym`, `Ratio`, `Char`, `Cons`, `Vec`, `encodeValue`, `decodeValue` |
| `messages.dart` | the message table, `encodeMessage`, `decodeMessage`, ops, rules, results |
| `admission.dart` | what the view does with a message in a state; the rows are generated from `protocol.json` |
| `channel.dart` | `WireChannel`, `MemoryChannel`, `BufferedChannel` |
| `ws.dart` | `connectWebSocket(uri)`: `dart:io` on the VM and on desktop, the browser's `WebSocket` on the web. The handshake may take `timeout` (`handshakeTimeout`, 10 s); after it the connection is let go and a late answer opens nothing. A redirect is an error |
| `assets.dart` | `isAssetUrl`: which addresses of a welcome's `assets` count |
| `view.dart` | `WireView`: tree, frames, events, the outbox, the return, a new run; `assets`, the ancestors of a class, `drop` |
| `conformance.dart` | the player for ui-wire's `view/*.json` scripts, `ConformanceHarness`, `WireViewHarness` |
| `conformance_server.dart` | `ConformanceServer`, `serveConformance`: the view end behind a line protocol, for the player in Lisp. The process is `bin/conformance_harness.dart`; the protocol is in the [README of the repository](../../README.md#the-conformance-harness) |

```dart
final view = WireView(principal: 'Ada', token: token, reports: {'change': 'value'});
final channel = await connectWebSocket(Uri.parse('ws://127.0.0.1:7000/'));
channel.onActivity = view.pump;
view.onChange = () { /* redraw from view.tree; view.takeChanges() says what changed */ };
view.connect(channel);
// the user typed:
view.fire(['window', 'name'], 'change', ['Ada']);
```

`capabilities: {'catalog': [...]}` names the classes the view knows, so the run tells the ancestors of the others (`WireNode.isA`). `drop(source, target, payload)` fires a drop that names the dragged node. On a channel of 1.0 or 1.1 the keys of 1.2 are neither sent nor read.

`setFact`, `setFacts` (several in one message) and `note` send at once when connected. Every return says the last value of each fact and the last state of each note again, after the first frame and before the events that waited. The first `restoration` of the run on a channel leaves the view's notes alone, a later one replaces what was said again. The view keeps 1024 facts and 1024 notes for this: beyond that a withdrawn fact goes first, then the one reported longest ago.

`placeOf(handle)` is where a run of 1.3 put a child of a `constrained` container (the `layout` message), and `saysPlaces` whether this run speaks 1.3. A frame with ops keeps the places, a tree starts without any, and a message for a commit the view does not have is ignored. On a channel below 1.3 the message is unknown.

## Platforms

Everything but `src/ws_io.dart` is free of `dart:io`; `ws.dart` picks the transport with a conditional import. The browser transport is written against `dart:js_interop` only, so it compiles to JavaScript and to WebAssembly.

On the JavaScript build a number with no fraction is an `int` (`2.0` reads as `2`), as everywhere in Dart on JavaScript. Integers at or past 2^53 travel as `$int` and are `BigInt` on every platform.

## Tests

From this directory:

```
dart pub get
dart test                         # the VM
dart test -p chrome               # Chrome, JavaScript
dart test -p chrome -c dart2wasm  # Chrome, WebAssembly
```

`test/conformance/` is a copy of ui-wire's `tests/conformance/`: `protocol.json`, `values.json`, `view/`, `1.2/view/`, `1.3/view/` and `gallery/`, with `MANIFEST.sha256` naming the commit it was taken from. After a new copy: `dart run tool/gen_admission.dart`, then `dart format .`. It writes `lib/src/admission.g.dart` and `lib/src/conformance_scripts.g.dart` (the scripts and the values as constants, for the browser, which has no files). `test/data_test.dart` holds both against the files.

`gallery/` holds the programs of ui-protocol's gallery run with their scripts, recorded by ui-wire; `test/gallery_test.dart` plays them. They are never edited by hand. Their `setup` has `reported`, rows of a class, an event and the prop the event reports.