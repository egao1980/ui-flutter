# ui_flutter

A ui-protocol run shown with Flutter's own (Material) widgets, over [`ui_wire`](../ui_wire). Not published.

| Library | Holds |
|---------|-------|
| `catalog.json`, `catalog.dart` | from a node class to a widget name, the props it reads, the events it fires and the prop each reports. Data; `tool/gen_catalog.dart` writes it into `src/catalog.g.dart` |
| `store.dart` | `UiStore`: a `WireView` with a listener per node |
| `node.dart` | `NodeWidget` (one per node, rebuilt only when its node changed), `NodeContext`, `UiScope` |
| `builders.dart` | the widgets of the ui-protocol 0.7.0 vocabulary |
| `text_field.dart` | text input that holds the user's text through an IME composition |
| `ui_view.dart` | `UiView`: the window, the offline banner, the closed page, view facts |

```dart
final view = WireView(reportedProp: Catalog.standard.reportedProp);
final store = UiStore(view);
final channel = await connectWebSocket(uri);
channel.onActivity = store.pump;
view.connect(channel);
runApp(MaterialApp(home: UiView(store: store)));
```

- A frame's ops rebuild the widgets of the nodes they touched and no others; children carry their handle as key, so a child that stays keeps its state.
- A class the catalog lacks is shown as a stack when it has children and as a named placeholder when it has none. A prop of an unexpected shape throws nothing.
- A control fires only when the run handles the event (its `on-EVENT` prop is set), is disabled when `enabled` is NIL, and while the link is away when its offline rule is `block`.
- The view reports the facts `width`, `height`, `theme`, `platform`, `pointer`, `keyboard`, `text-scale`.

**Provisional.** `catalog.json` and `test/vocabulary_test.dart` are written from the contract's table and from the trees of ui-wire's conformance suite, not from sessions recorded in Lisp. The class and event names come from that suite where it has them (`window`, `text-input`, `button`, `text`, `alert`); the shapes of `tabs`, `options`, `columns`, `rows`, `pairs`, `buttons`, the form's submit payload and the `stack` direction are guesses. The golden sessions replace them.

Tests, from this directory: `flutter test`.