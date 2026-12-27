# The shell

A connect screen and one `UiView` of a ui-protocol run, for the Windows, macOS and Linux desktops and the web.

```
flutter build windows --release        # or macos, or linux, on that system
flutter build web --release --no-web-resources-cdn
```

- **Desktop:** `ui_flutter_shell --url=ws://127.0.0.1:7000/ws --connect [--principal=NAME] [--token-stdin]`. A token is the first line of standard input, never an option and never part of the URL. A pairing code is typed on the connect screen.
- **Web:** `ui-flutter:serve-shell` serves the build and the wire on one port (see the [README](../README.md#the-web-shell)); the page connects to `/ws` on its own origin. A token or a pairing code is typed on the connect screen, or the code comes in the page's fragment (`#pairing=CODE`), which is removed from the address at once; the code then waits in its field, and nothing is sent before Connect. What a pairing gives is kept in memory.
- When the link drops the shell keeps the view and returns on a new channel. A dial that is not answered within 10 seconds (`handshakeTimeout` of `ui_wire`) counts as failed, and the next one follows on the schedule.
- **A run that does not answer the hello** (0.10.0). After 20 seconds a bar says so, with `Keep waiting` and `Go back`. The shell keeps the connection, sends nothing again and shows a run that answers late. Going back closes the connection and forgets the token; a pairing code that was sent may be spent, and the connect screen says so. `ShellApp(answerLimit: …)` sets another time.

Tests: `flutter test`.

## Against a live run

`(asdf:test-system "ui-flutter")` with `UI_FLUTTER_LIVE=1` starts the runs, the shell and these tests by itself (see the [README](../README.md#tests)). By hand:

`integration_test/pictures_and_drag_test.dart` shows a declared picture, a drag with a mouse and one with the keys in a real window; `tests/live-test.lisp` gives it its runs. `desktop.yml` films it with `-f film=drag`.

`integration_test/live_run_test.dart` drives a debug build of the desktop shell with `WidgetTester` gestures and waits for what a Lisp run answers. Start two runs of the demo project `harness/ui-flutter` of [cl-stack-demos](https://github.com/egao1980/cl-stack-demos) (after `cl-repo sync`; `cl-repo.cmd` on Windows), each in its own terminal and on a free port:

```
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' --eval '(asdf:load-system :harness-demos-ui-flutter)' --eval '(harness-demos-ui-flutter:serve-gallery :counter :port 7461)'
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' --eval '(asdf:load-system :harness-demos-ui-flutter)' --eval '(harness-demos-ui-flutter:serve-gallery :form :port 7462)'
```

When both have printed their URL, in `app/`:

```
flutter test integration_test/live_run_test.dart -d windows --dart-define=UI_WIRE_URL=ws://127.0.0.1:7461/ws --dart-define=UI_WIRE_FORM_URL=ws://127.0.0.1:7462/ws
```

Use `-d macos` or `-d linux` there. A test without its URL is skipped; the pairing tests also want `UI_WIRE_PAIR_URL`, `UI_WIRE_PAIR_CODE`, `UI_WIRE_LINK_URL` and `UI_WIRE_LINK_CODE`, which the Lisp side gives. A run keeps its state, so start both again before the next time.