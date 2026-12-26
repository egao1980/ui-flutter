# The shell

A connect screen and one `UiView` of a ui-protocol run, for Windows desktop and the web.

```
flutter build windows --release
flutter build web --release --no-web-resources-cdn
```

- **Desktop:** `ui_flutter_shell.exe --url=ws://127.0.0.1:7000/ws --connect [--principal=NAME] [--token-stdin]`. A token is the first line of standard input, never an option and never part of the URL. A pairing code is typed on the connect screen.
- **Web:** `ui-flutter:serve-shell` serves the build and the wire on one port (see the [README](../README.md#the-web-shell)); the page connects to `/ws` on its own origin. A token or a pairing code is typed on the connect screen, or the code comes in the page's fragment (`#pairing=CODE`), which is removed from the address at once; the code then waits in its field, and nothing is sent before Connect. What a pairing gives is kept in memory.
- When the link drops the shell keeps the view and returns on a new channel.

Tests: `flutter test`.

## Against a live run

`integration_test/live_run_test.dart` drives the Windows build with `WidgetTester` gestures and waits for what a Lisp run answers. Start two runs of the demo project `harness/ui-flutter` of [cl-stack-demos](https://github.com/egao1980/cl-stack-demos) (after `cl-repo sync`; `cl-repo.cmd` on Windows), each in its own terminal and on a free port:

```
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' --eval '(asdf:load-system :harness-demos-ui-flutter)' --eval '(harness-demos-ui-flutter:serve-gallery :counter :port 7461)'
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' --eval '(asdf:load-system :harness-demos-ui-flutter)' --eval '(harness-demos-ui-flutter:serve-gallery :form :port 7462)'
```

When both have printed their URL, in `app/`:

```
flutter test integration_test/live_run_test.dart -d windows --dart-define=UI_WIRE_URL=ws://127.0.0.1:7461/ws --dart-define=UI_WIRE_FORM_URL=ws://127.0.0.1:7462/ws
```

A test without its URL is skipped. A run keeps its state, so start both again before the next time.