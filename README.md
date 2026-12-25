# ui-flutter

A Flutter view end for [ui-protocol](https://github.com/egao1980/ui-protocol): a Flutter (Dart) application that connects to a run over [ui-wire](https://github.com/egao1980/ui-wire) and shows the streamed tree with Flutter's own widgets ([cl-stack#1200](https://github.com/egao1980/cl-stack/issues/1200)).

Contract: [ui.md, the Flutter view end](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md#uf-contract-the-flutter-view-end).

**Status:** in progress. Nothing is published.

| Part | Language | Holds | State |
|------|----------|-------|-------|
| `packages/ui_wire` | Dart, no Flutter | wire values and messages, channels, the view end, the conformance player | see its README |
| `packages/ui_flutter` | Dart, Flutter | the node store, the catalog, the `UiView` widget | the node classes ui-protocol 0.9.2's gallery uses, checked against sessions recorded in Lisp; see its README |
| `app/` | Dart, Flutter | the shell: Windows desktop and web first | builds for both; connects to a run over a WebSocket; see its README |
| `ui-flutter` (ASDF) | Lisp | launching the shell, golden sessions, the conformance harness for the Dart end | see below |

## The Lisp side

`(asdf:load-system "ui-flutter")`. Every condition is a `ui-flutter:ui-flutter-error`.

### Golden sessions

A golden session is a program of ui-protocol's gallery run with its script, with every message between the run and a view written down as a script of ui-wire's conformance suite. There are ten, in `packages/ui_wire/test/golden/`. `ui_wire` plays them against its view, `ui_flutter` against a mounted `UiView`, and the Lisp suite holds `catalog.json` against them.

The files are generated. After a change of ui-protocol or ui-wire, write them again and look at the diff:

```lisp
(ui-flutter:write-golden-sessions)               ; all ten, into packages/ui_wire/test/golden/
(ui-flutter:record-golden-session :counter)      ; one, as a JSON tree
```

### The conformance harness

`dart run ui_wire:conformance_harness` is the Dart view end as a process, so ui-wire's player in Lisp can test it:

```lisp
(ui-flutter:with-harness-process (process)
  (ui-wire.conformance:run-conformance-script
   script :harness (ui-flutter:make-dart-harness process :setup setup)))
```

`setup` is the script's `setup` member; without it the view is a plain one. One process serves any number of harnesses, one after the other: `make` and `close` release the view of before and close its channels, which then read `:eof` after what was sent. Only one thread at a time may receive from its channels or wait for an answer.

`dart` is looked for under `ui-flutter:*flutter-root*` (initially `FLUTTER_ROOT`), then on `PATH`.

The two sides exchange JSON objects, one per line, in UTF-8. Each has exactly one of the members `wire` and `ctl`:

| Line | From | Meaning |
|------|------|---------|
| `{"ctl":{"event":"ready","protocol":1}}` | Dart | the first line of the protocol; lines before it are ignored, and must be UTF-8 like the rest |
| `{"ctl":{"id":N,"op":OP,…}}` | Lisp | a request: `make` (`setup`), `connect`, `break` (`channel`), `do` (`step`), `settle`, `state`, `close` |
| `{"ctl":{"id":N,"ok":true,…}}` | Dart | its answer, after everything the request caused; `connect` adds `channel`, `state` adds `state` |
| `{"ctl":{"id":N,"ok":false,"error":TEXT}}` | Dart | the request failed; the process serves on |
| `{"wire":TEXT,"channel":K}` | both | a wire message on channel K, as a string |
| `{"ctl":{"event":"closed","channel":K}}` | Dart | channel K ended: the view closed it, or `close` or `make` released the view; not after a `break` |
| `{"ctl":{"event":"error","error":TEXT}}` | Dart | a line it does not know; the process ends with code 2 |

The process ends with code 0 when its standard input does.

### Launching the shell

```lisp
(defvar *shell* (ui-flutter:launch-shell "ws://127.0.0.1:7000/ws" :principal "Ada" :token (lambda () (read-token))))
(ui-flutter:shell-alive-p *shell*)
(ui-flutter:stop-shell *shell*)
```

It starts `*shell-executable*`, or the Windows shell built in `app/` (`flutter build windows`). The token is written to the shell's standard input and is kept nowhere: not in the command, the URL, the `shell` object or a condition. `:token` is a string of one line or a function of no arguments that returns one. A string is an argument of the call, so a backtrace shows it in the frames of `launch-shell` and its caller. A function is called once, when the shell is there to read, and keeps the token out of every frame's arguments. A token with a line end is refused, and a shell that does not read its token within `:token-timeout` seconds (10) is killed: `shell-token-timeout`. A URL without a host or with a control character is refused, and one with a query, a fragment or user info, where a credential could end up by mistake.

### Tests

`(asdf:test-system "ui-flutter")`. With `FLUTTER_ROOT` set (or `dart` and `flutter` on `PATH`) it also runs the Dart harness and the suites of both packages; without them those tests are skipped. The packages must have been fetched once, since `pub get` runs offline.

### Not built

- `serve-shell`, `launch-shell :target :web` (signals `shell-target-not-built`) and serving the web build's static files.
- Android.

## License

MIT, see [LICENSE](LICENSE).
