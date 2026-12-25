# The shell

A connect screen and one `UiView` of a ui-protocol run, for Windows desktop and the web.

```
flutter build windows --release
flutter build web --release --no-web-resources-cdn
```

- **Desktop:** `ui_flutter_shell.exe --url=ws://127.0.0.1:7000/ws --connect [--principal=NAME] [--token-stdin]`. A token is the first line of standard input, never an option and never part of the URL.
- **Web:** the page connects to `/ws` on its own origin. A token is typed on the connect screen and kept in memory.
- When the link drops the shell keeps the view and returns on a new channel.

Tests: `flutter test`.