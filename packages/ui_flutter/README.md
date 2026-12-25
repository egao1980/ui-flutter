# ui_flutter

A ui-protocol run shown with Flutter's own (Material) widgets, over [`ui_wire`](../ui_wire). Not published.

| Library | Holds |
|---------|-------|
| `catalog.json`, `catalog.dart` | from a node class to a widget name, the props it reads, the events it fires, the prop each reports and its role; and the handlers it does not serve. Data; `tool/gen_catalog.dart` writes it into `src/catalog.g.dart` |
| `store.dart` | `UiStore`: a `WireView` with a listener per node |
| `node.dart` | `NodeWidget` (one per node, rebuilt only when its node changed), `NodeContext`, `UiScope` |
| `builders.dart`, `controls.dart`, `lists.dart` | the widgets |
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
- Every node reads `tooltip`, `busy`, `context-menu` and `a11y`.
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

## What is shown, and how it is checked

`catalog.json` covers every class the golden sessions create. `test/golden_widget_test.dart` plays the sessions against a mounted `UiView`, `test/gestures_test.dart` fires every event of the catalog with its gesture, and the Lisp suite holds the catalog's props, events, reported props and roles against the sessions and ui-protocol.

- `degraded` classes have no widget of their own: `image`, `icon` and `drawing-view` are a placeholder with their text, a `status-bar` is a stack, and a `tray` is not shown.
- A `popover` is shown where it is in the tree, not over its `anchor`.
- `tree` and `combobox` build every row they have. Rows the run did not send are asked for with a button; `collection` and `listbox` ask as they scroll.
- A handler nothing in the view fires is listed under `unsupported` in `catalog.json`, by class, with the reason: `{"ui-protocol:window": {"on-drop": "…"}}`. Today these are `on-drop` of a window and of a tree item, and `on-click` of a tray. A handler is never in `ignored`, and the Lisp suite counts and names the unsupported ones.
- `drag` does nothing, nor do a table's `selection-mode` and `selected`.
- View-owned props (`initial-value` and the like) are not read.

Tests, from this directory: `flutter test`.