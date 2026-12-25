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
- A `form`'s `submit` carries one plist of the fields below it, in tree order: the name as a keyword, then the value. An empty field is `""`, a checkbox is there only while checked and gives its `value` prop (`"on"`), a `select-input` gives the chosen option's value, and a `submit-button` is no field. On the wire: `[{"$kw":"name"},"Grace",{"$kw":"age"},"",{"$kw":"news"},"on",{"$kw":"color"},"red"]`. Checked against a live run by `app/integration_test/live_run_test.dart`.
- The view reports the facts `width`, `height`, `theme`, `platform`, `pointer`, `keyboard`, `text-scale`.

## Plugins

Two plugins from pub.dev, both by flutter.dev, approved by the owner and pinned in `pubspec.yaml`; nothing else comes from pub.dev at run time but what they depend on (`app/pubspec.lock` has every version).

| Plugin | Version | Licence | Used for |
|--------|---------|---------|----------|
| `url_launcher` | 6.3.3 | BSD-3-Clause | a `link` whose `href` is `http`, `https` or `mailto` opens outside the view; any other scheme is not opened |
| `file_selector` | 1.1.0 | BSD-3-Clause | a `file-chooser` opens the computer's file dialog and reports the paths (`choose`) or `cancel` |

They sit behind `ViewServices`, which `UiView` takes: an application or a test gives its own. In a browser a page never learns a file's path, so there a `file-chooser` shows with cancel only.
**Provisional.** `catalog.json` and `test/vocabulary_test.dart` are written from the contract's table and from the trees of ui-wire's conformance suite, not from sessions recorded in Lisp. The class and event names come from that suite where it has them (`window`, `text-input`, `button`, `text`, `alert`); the shapes of `tabs`, `options`, `columns`, `rows`, `pairs`, `buttons` and the `stack` direction are guesses. The golden sessions replace them.

Tests, from this directory: `flutter test`.