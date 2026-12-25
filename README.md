# ui-flutter

A Flutter view end for [ui-protocol](https://github.com/egao1980/ui-protocol): a Flutter (Dart) application that connects to a run over [ui-wire](https://github.com/egao1980/ui-wire) and shows the streamed tree with Flutter's own widgets ([cl-stack#1200](https://github.com/egao1980/cl-stack/issues/1200)).

Contract: [ui.md, the Flutter view end](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md#uf-contract-the-flutter-view-end).

**Status:** in progress. Nothing is published.

| Part | Language | Holds | State |
|------|----------|-------|-------|
| `packages/ui_wire` | Dart, no Flutter | wire values and messages, channels, the view end, the conformance player | see its README |
| `packages/ui_flutter` | Dart, Flutter | the node store, the catalog, the `UiView` widget | the ui-protocol 0.7.0 vocabulary, provisional until sessions recorded in Lisp replace the hand-written ones; see its README |
| `app/` | Dart, Flutter | the shell: Windows desktop and web first | builds for both; connects to a stand-in server only, until `ui-wire/ws` exists |
| `ui-flutter` (ASDF) | Lisp | launching the shell, golden sessions, the conformance harness for the Dart end | a skeleton |

## License

MIT, see [LICENSE](LICENSE).
