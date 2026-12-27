# ui-flutter

A Flutter view end for [ui-protocol](https://github.com/egao1980/ui-protocol): a Flutter (Dart) application that connects to a run over [ui-wire](https://github.com/egao1980/ui-wire) and shows the streamed tree with Flutter's own widgets ([cl-stack#1200](https://github.com/egao1980/cl-stack/issues/1200)).

Contract: [ui.md, the Flutter view end](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md#uf-contract-the-flutter-view-end).

**Status:** in progress. The Lisp system is on the cl-repo registry; the Dart packages and the shell are built from this repository.

| Part | Language | Holds | State |
|------|----------|-------|-------|
| `packages/ui_wire` | Dart, no Flutter | wire values and messages, channels, the view end, the conformance player | see its README |
| `packages/ui_flutter` | Dart, Flutter | the node store, the catalog, the `UiView` widget | the node classes ui-protocol's gallery uses, checked against ui-wire's gallery sessions; see its README |
| `app/` | Dart, Flutter | the shell: Windows, macOS and Linux desktops, and the web | connects to a run over a WebSocket; what was built and run where: [below](#the-desktop-shells) |
| `ui-flutter` (ASDF) | Lisp | serving the web shell beside the wire, launching the shell or its page, the conformance harness for the Dart end | 0.12.1; see below |

## Secrets

A field marked `:a11y (:secret t)`, or below a node that is, shows marks as a person types; a `textarea` too (0.6.0), one mark a character. Its text is not copied, not read by a screen reader and not learned by a keyboard. It needs a run on ui-protocol 0.14.0 or later, which puts the mark on every node below a secret container.

## Alerts (0.12.1)

An alert has the focus when it appears, on its first button, so put the safe answer first. It starts there again when it asks something else: another `text`, `title`, `kind` or button list, a handler included, or the same words after an answer. A redraw that changes none of these leaves the choice where the person put it.

A press answers the question that is drawn, once. After an answer the buttons wait until the run says what became of it; when the program keeps the alert, it can be answered again then. An answer whose result is lost with the connection is sent again on a return to the same run, and given up when another run is in its place.

When someone else answers and the next question has the same words and the same handlers, the view is told of no change. Give each question a key of its own, or its number in the handlers.

## Pictures, drag and drop, and classes of your own (0.9.0, wire 1.2)

With ui-wire 0.9.0 or later on the run's side:

- **Pictures.** The `source` of an `image` and the `name` of an `icon` are names. The run declares where they are, and the view loads those and nothing else:

  ```lisp
  (ui-wire:make-wire-endpoint *run* :assets '(("logo" . "https://assets.example/logo.png")))
  ```

  A request has no cookie, token or referrer, and a redirect is not followed. A name that is not declared, an address in `source`, and a picture that is missing, too large (8 MiB), too slow (20 s) or no picture show the placeholder with the `alt` text. For the page, see [the origins of the assets](#the-web-shell).
- **Drag and drop.** A node with `drag` can be dragged to one with `on-drop` in the same view: at once with a mouse or a pen, after a long press with a finger. The first quarter of a child stands for `:before`, the last for `:after`, the rest for `:on`. The run learns which node was dragged. Without a pointer it is the next point. Drops from other programs, `on-drop` of a window and a drag to another view are not served.
- **Drag and drop without a pointer** (0.10.0). It needs nothing from the program. `Ctrl+X` (`Command+X` on Apple's systems) picks up the node at the focus; so do Enter and Space on one with no action of its own. Tab goes from target to target, the arrows, Home and End from place to place, Enter, Space or `Ctrl+V` puts it down, Escape lets go. In a text field `Ctrl+X` stays cut. A bar below the page says what is held and where it would land, and is a live region; an assistive technology picks up and moves with its own actions. The run gets the same `drop`, with its source, and what its rules refuse is said with their reason. The keys and words are the same for every backend: [ui.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md#drag-and-drop-without-a-pointer). `Ctrl+X` and `Ctrl+V` are the view's only where a node can be dragged or is held.
- **Classes of your own.** A class the view does not know is drawn as its nearest known ancestor, which the run tells with the first node of it. Without one it is a stack or a placeholder, as before.
- **What the view reported is said again on a return** (0.12.0): the last value of each fact and the last state of each note, also those that went out just before the link broke. A run that started again learns the size and the theme too. When another changed a note's entry in the run's record meanwhile, that stays.
- **`constrained` containers are laid out by the run** (0.12.0, wire 1.3). The view says how large they and their children are, and the run, which has the solver, answers where the children go: again when the window is resized or a text wraps. The run asks for it with [ui-layout](https://github.com/egao1980/ui-layout) 0.7.0 and `:after-turn` of the endpoint, five lines in the [README of ui-wire](https://github.com/egao1980/ui-wire#readme). Without them, or with a ui-wire before 0.13.0, such a container is a stack, as before.

A run on an older ui-wire gets what it got before: no assets, no source, no ancestors.

## The Lisp side

`(asdf:load-system "ui-flutter")`. Every condition is a `ui-flutter:ui-flutter-error`.

### Golden sessions

They are ui-wire's now, as gallery sessions. 0.9.0 has no `golden-session-names`, `record-golden-session`, `golden-session-text`, `golden-sessions-directory`, `golden-session-pathname`, `write-golden-sessions`, `golden-session-unknown` or `form-fields`. Load `ui-wire/sessions` and use `gallery-session-names`, `record-gallery-session`, `gallery-session-text`, `gallery-sessions-directory`, `gallery-session-pathname`, `write-gallery-sessions` and `gallery-session-unknown` of the package `ui-wire.sessions`. `form-fields` has no successor.

### The conformance harness

`packages/ui_wire/bin/conformance_harness.dart` is the Dart view end as a process, so ui-wire's player in Lisp can test it:

```lisp
(ui-flutter:with-harness-process (process)
  (ui-wire.conformance:run-conformance-script
   script :harness (ui-flutter:make-dart-harness process :setup setup)))
```

`setup` is the script's `setup` member; without it the view is a plain one. One process serves any number of harnesses, one after the other: `make` and `close` release the view of before and close its channels, which then read `:eof` after what was sent. Only one thread at a time may receive from its channels or wait for an answer.

`dart` is looked for under `ui-flutter:*flutter-root*` (initially `FLUTTER_ROOT`), then on `PATH`.

The process runs in a copy of its program in the user's cache directory (0.8.0), so an installed package stays as it was installed and may be read-only. `(ui-flutter:harness-directory)` makes the copy, if it is not there and whole, and returns its place: `ui-flutter/VERSION-DIGEST/` under `XDG_CACHE_HOME`, else under `~/.cache/`, on Windows under `cache\` of the local application data. `ui_wire` needs no other package to run, so pub resolves and fetches nothing. Copies of older versions stay; delete them when you like. `:directory` runs `dart run ui_wire:conformance_harness` in a package of your own instead, and pub writes into that one.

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

### Launching the desktop shell

```lisp
(defvar *shell* (ui-flutter:launch-shell "ws://127.0.0.1:7000/ws" :principal "Ada" :token (lambda () (read-token))))
(ui-flutter:shell-alive-p *shell*)
(ui-flutter:stop-shell *shell*)
```

It starts `*shell-executable*`, or this machine's shell built in `app/` (`flutter build windows`, `macos` or `linux`), whose place `(ui-flutter:built-shell-pathname)` names. It looks nowhere else, and the published package holds no build: with the installed package, build the shell in a checkout and set `*shell-executable*` to it. `shell-not-found` says where it looked. The token is written to the shell's standard input and is kept nowhere: not in the command, the URL, the `shell` object or a condition. `:token` is a string of one line or a function of no arguments that returns one. A string is an argument of the call, so a backtrace shows it in the frames of `launch-shell` and its caller. A function is called once, when the shell is there to read, and keeps the token out of every frame's arguments. A token with a line end is refused, and a shell that does not read its token within `:token-timeout` seconds (10) is killed: `shell-token-timeout`.

The URL of a shell, and of a page below, is checked before anything starts (`shell-url-error`, restart `use-value`). It needs a host. A query, a fragment or user info is refused, since a credential could end up there by mistake. So is every character a command line would quote or expand: blanks, control characters, quotes, backslashes, `&`, `|`, `^`, `<`, `>`, a `%` that does not begin a two-digit escape, and anything that is not ASCII. Give a host in another script in its `xn--` form.

### The desktop shells

| Platform | Built and run | Where |
|---|---|---|
| Windows x86-64 | by hand, with the live tests | a Windows 11 workstation |
| macOS arm64 | [`desktop.yml`](.github/workflows/desktop.yml), with the live tests | GitHub's `macos-latest`, a hosted machine |
| Linux x86-64 | `desktop.yml`, with the live tests | GitHub's `ubuntu-latest`, in the stack's CI container, under Xvfb with Mesa's software GL |

Not run: Linux on a real desktop, on Wayland or on arm64, and Intel Macs. The shells are not signed for distribution, not notarised, and there is no store package or installer.

- **macOS** needs a full Xcode to build. The application is sandboxed: it may dial out and open the files the person picks. A first start makes its container, `~/Library/Containers/dev.clstack.uiFlutterShell`.
- **Linux** needs `clang cmake ninja-build pkg-config libgtk-3-dev` to build (Debian and Ubuntu's names).

`desktop.yml` is started by hand (`gh workflow run desktop.yml --ref BRANCH`). It fetches Flutter 3.50.4 with a pinned digest, and never runs on a self-hosted machine, since the tests open the shell's window.

### The web shell

Build the page once, in `app/`:

```
flutter build web --release --no-web-resources-cdn
```

Then serve it beside the wire of an endpoint (ui-wire's `wire-endpoint`), on one port:

```lisp
(defvar *served* (ui-flutter:serve-shell endpoint))    ; 127.0.0.1, any free port
(ui-flutter:served-shell-url *served*)                 ; "http://127.0.0.1:PORT/", the page
(ui-flutter:served-shell-wire-url *served*)            ; "ws://127.0.0.1:PORT/ws", the wire
(ui-flutter:launch-shell (ui-flutter:served-shell-url *served*) :target :web)
(ui-flutter:stop-served-shell *served*)

(ui-flutter:with-served-shell (served endpoint :port 7000)
  …)                                                   ; stopped on every way out
```

The page takes the wire from its own origin and connects at once, unless a pairing link opened it. `serve-shell` looks for the build in `:build`, else in `ui-flutter:*web-build*`, else in `app/build/web/`. `:asset-origins` is below. Its other keys (`:host`, `:port`, `:hosts`, `:origins`, `:on-accept`, `:backend`) are those of ui-wire's `make-wire-listener`. With `:host "0.0.0.0"` or `"::"` it listens on every address, and the two URLs name the loopback address, which a browser on this machine can open; put `"127.0.0.1"` (or `"::1"`) in `:hosts` too, or the wire refuses that page.

This server speaks cleartext. For an endpoint with a credential store and a `:host` or one of `:hosts` off loopback, `serve-shell` passes on ui-wire's `wire-listener-cleartext`, and nothing listens. Put a proxy that ends TLS in front (or mount the listener's app in a server with TLS) and take the restart `continue` for that one call.

- **The build is checked first.** No `index.html`: `web-build-not-found` (restart `use-value`). A file of the loader, the program or CanvasKit missing, a build made without `--no-web-resources-cdn`, which would ask a CDN, or a `flutter_bootstrap.js` of your own that sets `canvasKitBaseUrl` or names an `http:` or `https:` address: `web-build-not-self-contained` (restart `continue`: serve it anyway). `(ui-flutter:web-build-problems directory)` gives the list. It is a look at the text, not a proof.
- **Caching.** Every file is `no-cache` with an `ETag`, so a browser asks again and gets a 304; the icons may be kept for a day.
- **Policy.** Every file is sent with `ui-flutter:*shell-content-security-policy*`, read when `serve-shell` is called: scripts, styles, fonts and connections of the page's own origin only.
- **The origins of the assets.** The page fetches a declared asset, so the policy has to name its origin. `serve-shell` takes the origins from the assets the endpoint declares and adds them to `connect-src` (0.11.0): scheme, host and port, never the path. `:asset-origins '("https://more.example")` adds others. An origin is `http://` or `https://` with a host and at most a port; anything else, and a declared URL that does not begin with one, is `asset-origin-error` (restart `continue`: serve without it). Whoever can ask for the page reads these origins in its headers, before any sign-in. A server on another origin also has to send `Access-Control-Allow-Origin`; without it the placeholder is shown. The desktop shells need neither.
- **A file that cannot be read**, because a build is writing it, is a 500 with the same headers, `no-store` and a fixed text. The reason is a warning in the server's log.

`launch-shell :target :web` checks the URL and hands it to process-protocol's `open-url`: the system's program for URLs gets it as its only added argument, and the value is `T` (0.7.0; before, a `shell` around the opener's process). `process-protocol:*url-opener*` names another program. One that is not there or fails is `process-protocol:url-opener-error`, restart `use-value`. `ui-flutter:*url-opener*` and `find-url-opener` are gone, and `:executable` is the desktop shell's only (`shell-option-error`).

A page URL carries no token: `:token` and `:principal` are refused (`shell-option-error`, restart `continue`: open the page without). When the endpoint has an `:authenticate`, the page's first hello is refused and it shows the connect screen; the token typed there is kept in the page's memory and sent in the next hello.

### Pairing (0.3.0; a link waits for Connect since 0.4.0)

An endpoint with a [credential store](https://github.com/egao1980/ui-wire#credentials-and-pairing-030-wire-11) gives a shell a token of its own for a one-time code:

```lisp
(defvar *store* (ui-wire:make-credential-store))
(defvar *served* (ui-flutter:serve-shell (ui-wire:make-wire-endpoint *run* :credentials *store*)))
(ui-wire:issue-pairing-code *store* "phone")   ; "K7QX-2M9D", 120 seconds, once
(ui-wire:pairing-url (ui-flutter:served-shell-url *served*) "K7QX-2M9D")
;; => "http://127.0.0.1:PORT/#pairing=K7QX-2M9D"
```

- Type the code on the connect screen, or open the pairing URL in a browser. The page takes the code out of its address before it shows anything, fills it into its field beside the address it would connect to, and says that a link brought it. **Nothing is sent, not even a dial, until the person presses Connect** (or Enter in a field), since anybody can write a link: one could waste a try of the live code, or put the person into a view under another's name. The same holds for a link opened in a tab where the page is already; a connected page does not take it.
- A reload does not bring the code back. A link that holds no code (`#pairing=HELLO`) is said in words, and the page waits with an empty field.
- The token is kept in memory until you disconnect; it is not stored. When the link drops, the shell returns with it as the same view.
- A code that is not accepted, and a credential that has expired or was revoked, are said in words, with what to do next.
- A code that was said when the link broke is not tried again: it may be spent.
- `launch-shell` takes no code, and its page URL no fragment.

A text in a script the built-in font does not cover makes Flutter ask `fonts.gstatic.com`, which the policy refuses.

### Tests

`(asdf:test-system "ui-flutter")`. With `FLUTTER_ROOT` set (or `dart` and `flutter` on `PATH`) it also runs the Dart harness and the suites of both packages; without them those tests are skipped. The packages must have been fetched once, since `pub get` runs offline. The tests of the built page need the web build in `app/build/web/` and Chrome or Edge, which they start headless; without them they are skipped too.

The live tests open the desktop shell's window, so they run only with `UI_FLUTTER_LIVE=1`, after `flutter build` in `app/`: `launch-shell` on a run that asks for a token; clicks, a form, a typed pairing code and the code of a link that waits for Connect (`live_run_test.dart`); and a shell that returns by itself when another run takes the port (`demo_recording_test.dart`).

### Not built, and not in the package

- A built shell. `find-shell` finds one only in a checkout where it was built.
- Android (`launch-shell :target :android` signals `shell-target-not-built`).
- A stored credential: what a pairing gives is kept in memory only, and a shell that was closed pairs again. The platform's own store needs a plugin.
- `wss` from the listener's own server.
- Fonts for other scripts.

## License

MIT, see [LICENSE](LICENSE).
