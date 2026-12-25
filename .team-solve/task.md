---
system: ui-flutter
test-system: ui-flutter/tests
brief: ../lane-cl-stack-ui-flutter-4c9e/docs/capabilities/ui.md
---

# `ui-flutter` 0.1.0: the Lisp side of slice UFL

Brief: `docs/capabilities/ui.md` in cl-stack, section **"UFL Lisp side contract
(`ui-flutter` 0.1.0)"** (the contract of this step), on top of **"UFL contract
(the Flutter view end)"** (the slice) and **"`ui-wire/ws` contract"** / **"UW
contract"** (the wire). Where the two UFL sections differ, the Lisp side
contract is the later one and wins; its "Changes to the UFL contract" list says
where.

## What exists (the contract; read-only)

- `tests/*.lisp`: the Rove tests, one package `ui-flutter/tests`, helpers in
  `tests/package.lisp`: `fixture-test` (5), `golden-test` (20), `catalog-test`
  (9), `harness-test` (20), `launch-test` (10), `dart-suite-test` (6). 70 tests.
  The 5 of `fixture-test` pass now and stay green; the others fail because the
  functions, the golden files and the Dart parts do not exist.
- `tests/stand-in/shell.lisp`, `tests/stand-in/harness.lisp`: stand-ins the
  tests run in a fresh image of the Lisp (SBCL) in place of the shell and of
  the Dart harness. Read their header comments: they say what the tests rely
  on (the argument order of the shell; ids of `ctl` requests counting from 1).
- `ui-flutter.asd`: the systems `ui-flutter` (0.1.0) and `ui-flutter/tests`.
  The component list of `ui-flutter/tests` is final. The list of `ui-flutter`
  is a skeleton: add files after `package`. Its `:depends-on` is the
  contract's; add a first-party cl-stack system only if the brief names it.
- `src/package.lisp`: the package `ui-flutter` with every exported symbol (55).
- The Dart packages as they are: `packages/ui_wire`, `packages/ui_flutter`,
  `app`. Their suites pass (format, analyze and tests) and stay green.
- `packages/ui_wire/test/conformance/`: the copy of ui-wire's suite with its
  manifest. Not edited by hand.

## What to build

Lisp, in `src/` (package `ui-flutter`), as the brief's tables say:

1. `conditions.lisp`: every condition of the conditions table, with readers
   and reports.
2. `tools.lisp`: `*flutter-root*`, `find-dart`, `find-flutter`.
3. `golden.lisp`: `golden-session-names`, `record-golden-session`,
   `golden-session-text`, `golden-sessions-directory`,
   `golden-session-pathname`, `write-golden-sessions`. "How a session is
   recorded" in the brief is the algorithm; every call it needs is exported by
   ui-wire, ui-protocol, its gallery and its headless backend.
4. `harness.lisp`: `+harness-protocol+`, `harness-process` and its functions,
   `with-harness-process`, `dart-harness`, `make-dart-harness`, the methods of
   ui-wire's six `conformance-*` generic functions and of `channel-send`,
   `channel-receive`, `channel-close`, `channel-open-p` on the harness's
   channel class (a subclass of `ui-wire:wire-channel`).
5. `launch.lisp`: `*shell-executable*`, `find-shell`, `launch-shell`, `shell`
   and its functions.

Files written by the Lisp side and committed:

6. `packages/ui_wire/test/golden/NAME.json`, ten files, written with
   `(ui-flutter:write-golden-sessions)`. Never edited by hand.

Dart, in `packages/ui_wire`:

7. `lib/src/conformance.dart`: the setup member `reported` (rows
   `[class, event, prop]`) becomes the view's `reportedProp`; `reports` stays.
8. `bin/conformance_harness.dart`: the line protocol of the brief on standard
   input and output, one `WireView` per `make`. The loop is a library function
   (lines in, lines out) so a test can drive it without a process.
9. `test/conformance_harness_test.dart`: the protocol, line by line, against
   that function, and once against the real process.
10. `test/golden_test.dart`: one test per golden session, named `golden NAME`
    (`golden counter` ...), playing the file with `playScript` against a
    `WireViewHarness`, state steps included.

Dart, in `packages/ui_flutter`:

11. `lib/catalog.json` in the form the brief gives (`role` on every entry, the
    map `degraded`, no `provisional`), with every class the golden sessions
    create either mapped or degraded, and the widgets to match: a class in
    `classes` has a widget that reads its `props`.
12. `lib/src/catalog.g.dart` written again with `tool/gen_catalog.dart`
    (`catalog_file_test.dart` holds it to the JSON), and `vocabulary_test.dart`
    extended first: every class in `classes` has a builder, every class in
    `degraded` renders by its rule, an event's gesture fires it.
13. `test/golden_widget_test.dart`: one `testWidgets` per golden session, named
    `golden NAME`: the session played with `playScript` against the wire view
    of a pumped `UiView` (`do fire` is `WireView.fire`, no gesture is
    synthesised), `pump` after each step, the report passes and no exception
    is pending.

Also: sections in `README.md` for the golden sessions (how to write them
again), the harness and its line protocol, `launch-shell`, and what is not
built (`serve-shell`, `:target :web`, static files, Android).

Order: Lisp tests exist. For Dart, the test file of an item is committed
before the code that makes it pass, in a commit of its own.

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
- **The toolchain.** Flutter 3.50.4 is at `D:\flutter`, the pub cache at
  `D:\pub-cache`. The image does not know either: its `PATH` has no usable
  `dart`. In the image, once:
  `(setf ui-flutter:*flutter-root* #p"D:/flutter/")` and
  `(setf (process-protocol:environment-variable "PUB_CACHE") "D:\\pub-cache")`
  and the same for `FLUTTER_SUPPRESS_ANALYTICS` = `true`. In a shell:
  `$env:FLUTTER_ROOT='D:\flutter'; $env:PUB_CACHE='D:\pub-cache'; $env:Path="D:\flutter\bin;$env:Path"; $env:FLUTTER_SUPPRESS_ANALYTICS='true'`.
  Without them the toolchain tests are skipped (Rove prints the reason): a run
  with skips is not a verdict on the Dart side.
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
- **The token.** It is written to the shell's standard input and nowhere
  else: not in the command, not in the URL, not in a slot of the handle, not
  in a condition's report, not in a log.
- `tests/`, this file and the brief are read-only. Do not delete, skip or
  weaken an assertion. A sealed test that cannot pass is reported to the
  coordinator with the reason.
- Do not push, do not open pull requests or issues, do not run queue commands,
  do not run `cl-repo`. Commits end with the line
  `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>` and carry no
  session id.
- Stop only the processes you started. Leave no `dart`, `flutter`, shell or
  stand-in process and no thread running when you return.
