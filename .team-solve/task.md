---
system: ui-flutter
test-system: ui-flutter/tests
brief: ../lane-cl-stack-ui-flutter-4c9e/docs/capabilities/ui.md
---

# `ui-flutter` 0.2.0: `serve-shell` and the web shell (slice UFL3)

Brief: `docs/capabilities/ui.md` in cl-stack, section **"UFL web shell contract
(`serve-shell`, `ui-flutter` 0.2.0)"** (the contract of this step), on top of
**"UFL Lisp side contract (`ui-flutter` 0.1.0)"** (what exists), **"UFL contract
(the Flutter view end)"**, paragraph "The web shell" (the slice) and
**"`ui-wire/ws` contract"** (the listener). Where they differ, the web shell
contract is the later one and wins; its "Changes to the UFL contract" list says
where. Also: `README.md` of middleware-static and of browser-protocol (the
checkouts `../middleware-static` and `../browser-protocol`, or the installed
copies).

## What exists (the contract; read-only)

- `tests/serve-test.lisp` (14 tests), `tests/page-test.lisp` (7), four new tests
  and one changed in `tests/launch-test.lisp`, and their helpers at the end of
  `tests/package.lisp` (a small web build written to a temporary directory, raw
  HTTP requests over io-socket, a gallery run stepped by the test's thread, the
  built page in a headless browser over browser-protocol). 112 tests in all.
  The tests of 0.1.0 pass now and stay green, with one exception that this
  step makes green: `one-version` of `fixture-test` (the `.asd` says 0.2.0, the
  pubspecs still 0.1.0). `targets-that-are-not-built` and the third case of
  `a-failure-does-not-show-the-token` now ask for `:android`.
  The new tests use the macro `ufl:with-served-shell`: a test file compiled
  before the macro existed calls it as a function, so load the tests again
  (`(asdf:load-system "ui-flutter/tests" :force '("ui-flutter/tests"))`) once
  the macro is defined.
- `ui-flutter.asd`: `ui-flutter` 0.2.0 with its new dependencies, and
  `ui-flutter/tests` with its final component list and dependencies. The
  component list of `ui-flutter` is a skeleton: add files after `launch`.
- `src/package.lisp`: every exported symbol, the new ones under "the web shell
  (0.2.0)" and at the end of the conditions.
- `app/`: the shell. On the web it already takes the wire from its own origin
  and connects at once (`lib/launch_web.dart`, `wireUrlOf`), and
  `test/shell_test.dart` holds that. No Dart source changes in this step.

## What to build

Lisp, in `src/` (package `ui-flutter`), as the brief's tables say:

1. `conditions.lisp`: `web-build-error`, `web-build-not-found`,
   `web-build-not-self-contained`, `shell-option-error`, with readers and
   reports (the report of `shell-option-error` never shows the value).
2. A new file for the web shell (after `launch` in the `.asd`): `*web-build*`,
   `find-web-build`, `web-build-problems`, `shell-cache-control`,
   `*shell-content-security-policy*`, `serve-shell`, `served-shell` and its
   readers, `stop-served-shell`, `with-served-shell`. The files are served by
   `middleware-static:static-files-app` (`:cache-control`, `:etag :stat`), the
   three headers are added by middleware-headers' `response-headers-handler`,
   the listener is `ui-wire.ws:make-wire-listener … :app`.
3. `launch.lisp`: `*url-opener*`, `find-url-opener`, and `launch-shell` with
   `:target :web` (the order of the checks is in the API table). `:desktop`
   behaves as before.

Versions and the build:

4. `packages/ui_wire/pubspec.yaml`, `packages/ui_flutter/pubspec.yaml`,
   `app/pubspec.yaml`: 0.2.0, with their lock files as `pub get --offline`
   leaves them.
5. The web build, in `app/`:
   `flutter build web --release --no-web-resources-cdn`. `app/build/` is not
   committed. `serve-test`'s `the-built-shell` and all of `page-test` are
   skipped without it: a run with those skips is not a verdict.

Text:

6. `README.md`: a section for the web shell (build it, `serve-shell`,
   `with-served-shell`, the page and wire URLs, what is cached and the policy in
   two lines, `launch-shell :target :web`, the token on the connect screen),
   "Not built" brought up to date, the status table. `app/README.md`: the web
   line names `serve-shell`.

Order: the Lisp tests exist. Commit conditions and the web shell file, then
`launch-shell`, then versions, then the README, each when its tests pass.

## Rules for every agent

- **Lisp source only through the `lisp-code` MCP server.** `.lisp` and `.asd`
  files are read with `source-outline`, `source-read`, `source-find-*` and
  written with `edit` (op `new-file` for a new file; several changes in one
  call). No generic read, write, grep or shell text tool on Lisp source.
  Markdown, JSON, YAML and Dart use the ordinary file tools.
- **Every shell command goes through the wrapper**, from the workspace root
  `D:\work\cl-workspace`: `pwsh scripts/run_cmd.ps1 -- <command>` (git:
  `pwsh scripts/run_cmd.ps1 -C <dir> -- git ...`). PowerShell, not Git Bash. It
  prints the last ten lines and the path of the full log; read the log with the
  file reader. **Wrapper quirk:** an argument of the form `--name=X=ws://...`
  (a second `=` in it) breaks through the wrapper: write a space in place of
  the first `=` (`--name X=ws://...`).
- **One named `lisp-image` connection** for the whole step: load the checkout,
  reproduce one case, edit, `repl-compile` the changed forms, run that case
  again on the same connection. No temporary driver scripts, no new process per
  change. Pass the connection's name on every `repl-*` call: other lanes have
  images of their own on the same server; never use or stop theirs.
- **Starting the image.** `repl-spawn` with `command: "ros +Q run --"` and
  `directory` the checkout's directory name. The image then has no systems:
  evaluate the form in `.team-solve/registry.lisp` once (read that one file
  with the ordinary reader and pass its text to `repl-eval`): it puts this
  checkout, the ui-wire lane checkout and the newest version of every
  installed stack system on the ASDF registry. Then
  `(asdf:load-system "ui-flutter/tests")`. Run one test with
  `(rove:run-test 'ui-flutter/tests::NAME)`; run the suite with
  `(rove:run-suite :ui-flutter/tests)` as a job or on a thread of its own: with
  the toolchain it takes minutes, and one eval call must stay under a minute.
  Loading prints a line per file: wrap a load in
  `(let ((*standard-output* (make-broadcast-stream))) …)`.
- **The toolchain.** Flutter 3.50.4 is at `D:\flutter`, the pub cache at
  `D:\pub-cache`. The image does not know either: its `PATH` has no usable
  `dart`. In the image, once:
  `(setf ui-flutter:*flutter-root* #p"D:/flutter/")` and
  `(setf (process-protocol:environment-variable "PUB_CACHE") "D:\\pub-cache")`
  and the same for `FLUTTER_SUPPRESS_ANALYTICS` = `true`. In a shell:
  `$env:FLUTTER_ROOT='D:\flutter'; $env:PUB_CACHE='D:\pub-cache'; $env:Path="D:\flutter\bin;$env:Path"; $env:FLUTTER_SUPPRESS_ANALYTICS='true'`.
  Without them the toolchain tests are skipped (Rove prints the reason): a run
  with skips is not a verdict on the Dart side.
- **The web build is made with `--no-web-resources-cdn`**, in `app/` of this
  checkout (about a minute), and again after any change under `app/` or
  `packages/`. Another directory is used with
  `(setf ui-flutter:*web-build* #p"…/build/web/")`.
- **Browsers.** The page tests start Chrome and Edge headless through
  browser-protocol (`with-browser`), each with a profile of its own, and close
  them. A browser a test or a probe of yours started is stopped by it, on every
  path out. Never close, attach to or signal a browser you did not start: the
  owner's own Chrome and Edge run on this machine. Nothing is downloaded: no
  chromedriver, no browser build.
- **No private static-file, HTTP or CDP code.** Files are served by
  middleware-static, headers added by middleware-headers, the listener is
  `ui-wire/ws`'s, a browser is driven with browser-protocol's exported
  functions (`with-browser`, `navigate`, `eval-js`, `cdp-call`, `on-cdp-event`,
  `screenshot`). Nothing in `src/` opens a file of the build to send it, parses
  a request, writes a response or builds a CDP message. What middleware-static,
  middleware-headers, browser-protocol or `ui-wire/ws` lacks goes to
  `.team-solve/notes.md` for the coordinator, with a reproduction. It is not
  worked around.
- **Dart.** No new pub package: `pubspec.yaml` dependencies stay as they are,
  every `pub get` is `--offline`. `dart format` on every file touched;
  `dart analyze --fatal-infos` (ui_wire) and `flutter analyze` (ui_flutter)
  clean. A Dart test is committed before the Dart code it tests, in a
  separate commit. `ui_wire` stays pure Dart (no Flutter import).
- **Tests before implementation, in separate commits.** The Lisp tests are the
  contract and are there. A new Dart test file is its own commit.
- **Public interface only.** Outside its own system code uses only what a
  system exports: no `pkg::internal`, no `find-symbol`, in `src/` and in
  tests. What is missing from ui-wire, ui-protocol, process-protocol,
  json-protocol or another library is written in `.team-solve/notes.md` as an
  issue for the coordinator to file. It is not worked around.
- **Own stack first.** Processes are process-protocol's (`launch` with
  `:process-group t` so a stop reaches the whole tree, `wait`, `kill`,
  `alive-p`, `exit-code`, `stdin`, `stdout`, `stderr`); no
  `uiop:launch-program`, `uiop:run-program` or `sb-ext:run-program`. JSON is
  json-protocol. Threads are bordeaux-threads. No new third-party dependency.
- **Errors are conditions with restarts** (skill cl-stack-conditions): typed
  conditions under `ui-flutter-error`, standard restart names (`use-value`,
  `continue`), no `ignore-errors` and no catch-all `error` handler in `src/`.
- **The token.** It is written to the desktop shell's standard input and
  nowhere else: not in the command, not in the URL, not in a slot of the
  handle, not in a condition's report, not in a log. The web target takes
  none: a page URL never carries a token, a principal or a pairing code, in
  its query or in its fragment.
- `tests/`, this file and the brief are read-only. Do not delete, skip or
  weaken an assertion. A sealed test that cannot pass is reported to the
  coordinator with the reason.
- Commit messages are written to a file under `.team-solve/` (not the shared
  scratchpad) and committed with `git commit -F`. Do not push, do not open
  pull requests or issues, do not run queue commands, do not run `cl-repo`.
  Commits end with the line
  `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>` and carry no
  session id.
- Stop only the processes you started. Leave no `dart`, `flutter`, shell,
  stand-in or browser process, no listener and no thread running when you
  return.
