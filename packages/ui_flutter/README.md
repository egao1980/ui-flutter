# ui_flutter

A ui-protocol run shown with Flutter's own (Material) widgets, over [`ui_wire`](../ui_wire). Not published.

| Library | Holds |
|---------|-------|
| `catalog.json`, `catalog.dart` | from a node class to a widget name, the props it reads, the events it fires, the prop each reports and its role; and the handlers it does not serve. Data; `tool/gen_catalog.dart` writes it into `src/catalog.g.dart` |
| `store.dart` | `UiStore`: a `WireView` with a listener per node |
| `node.dart` | `NodeWidget` (one per node, rebuilt only when its node changed), `NodeContext`, `UiScope` |
| `builders.dart`, `controls.dart`, `lists.dart` | the widgets |
| `assets.dart` | `loadAsset`, and the widgets of `image` and `icon` |
| `drag.dart` | dragging a node and dropping it on another, by pointer |
| `held_drag.dart` | the same without one: `HeldDrag`, one for each `UiView`, holds the node, moves it among the places and says so |
| `constrained.dart` | a `constrained` container whose run says where the children go (wire 1.3), and `LayoutReports`, which says their sizes |
| `text_field.dart` | text input that holds the user's text through an IME composition |
| `ui_view.dart` | `UiView`: the window, the offline banner, the closed page, view facts |

```dart
final view = WireView(
  capabilities: Catalog.standard.capabilities,
  reportedProp: Catalog.standard.reportedProp,
);
final store = UiStore(view);
final channel = await connectWebSocket(uri);
channel.onActivity = store.pump;
view.connect(channel);
runApp(MaterialApp(home: UiView(store: store)));
```

- A frame's ops rebuild the widgets of the nodes they touched and no others; children carry their handle as key, so a child that stays keeps its state.
- Every node reads `tooltip`, `busy`, `context-menu`, `a11y` and `drag`, and takes a drop when it has `on-drop`.
- A class the catalog lacks is shown as its nearest ancestor in the catalog, when the run tells its ancestors (wire 1.2). Else it is shown as a stack when it has children and as a named placeholder when it has none. A prop of an unexpected shape throws nothing.
- A control fires only when the run handles the event (its `on-EVENT` prop is set), is disabled when `enabled` is NIL, and while the link is away when its offline rule is `block`.
- A `form`'s `submit` carries one plist of the fields below it, in tree order: the name as a keyword, then the value. An empty field is `""`, a checkbox is there only while checked and gives its `value` prop (`"on"`), a `select-input` gives the chosen option's value, and a `submit-button` is no field. On the wire: `[{"$kw":"name"},"Grace",{"$kw":"age"},"",{"$kw":"news"},"on",{"$kw":"color"},"red"]`. Checked against a live run by `app/integration_test/live_run_test.dart`.
- The view reports the facts `width`, `height`, `theme`, `platform`, `pointer`, `keyboard`, `text-scale`.

## A `constrained` container

It is a stack until the run says where the children go, which takes wire 1.3 on both ends.

- The view says `layout:PATH:WHAT` facts, integers: `width` and `height` of a container that is in no other, and `min-width`, `natural-width` and `natural-height` of each child that is no container. A field has no natural width: what is typed moves nothing. A child that builds itself from its size (`split`, `collection`) has none.
- The first container of the only window is as high as what the window has left. Any other is as high as its children in a stack, whatever the answers say.
- One report is under way at a time. The next goes when an answer or a frame came, or after 100 ms. A height that follows an answer's width is said at most twice after one resize or frame, so sizes that chase each other end.
- Nothing is said of a secret node, and what is around one is measured with a fixed size in its place: 160 by 24, a field 200 by 56.
- What is gone is withdrawn before anything new is said. Of a layout with more than 1000 facts nothing is said, since a run takes 1024: about 330 children.
- A child is cut off at its rectangle and the container at its own edge. A child without a rectangle stands below the others.

## Plugins

Two plugins from pub.dev, both by flutter.dev, approved by the owner and pinned in `pubspec.yaml`; nothing else comes from pub.dev at run time but what they depend on (`app/pubspec.lock` has every version).

| Plugin | Version | Licence | Used for |
|--------|---------|---------|----------|
| `url_launcher` | 6.3.3 | BSD-3-Clause | a `link` whose `href` is `http`, `https` or `mailto` opens outside the view; any other scheme is not opened |
| `file_selector` | 1.1.0 | BSD-3-Clause | a `file-chooser` opens the computer's file dialog and reports the paths (`choose`) or `cancel` |

They sit behind `ViewServices`, which `UiView` takes: an application or a test gives its own. So does `loadAsset`, which needs no plugin: `dart:io` on a desktop, `fetch` in a browser. In a browser a page never learns a file's path, so there a `file-chooser` shows with cancel only.

## What is shown, and how it is checked

`catalog.json` covers every class ui-wire's gallery sessions create. `test/gallery_widget_test.dart` plays the sessions against a mounted `UiView`, `test/gestures_test.dart` fires every event of the catalog with its gesture, and the Lisp suite holds the catalog's props, events, reported props and roles against the sessions and ui-protocol.

- `degraded` classes have no widget of their own: a `drawing-view` is a placeholder with its text, a `status-bar` is a stack, and a `tray` is not shown.
- An `image` and an `icon` show a declared asset, else a placeholder with their text. The picture is decoded to at most 4096 pixels a side.
- A `popover` is shown where it is in the tree, not over its `anchor`.
- `tree` and `combobox` build every row they have. Rows the run did not send are asked for with a button; `collection` and `listbox` ask as they scroll.
- A handler nothing in the view fires is listed under `unsupported` in `catalog.json`, by class, with the reason: `{"ui-protocol:window": {"on-drop": "…"}}`. Today these are `on-drop` of a window and `on-click` of a tray. A handler is never in `ignored`, and the Lisp suite counts and names the unsupported ones.
- A drag ends in the view it began in: one to another view, and one from another program, does nothing.
- Without a pointer, the view cannot say beforehand that the run's rules would refuse a place ([ui-protocol#116](https://github.com/egao1980/ui-protocol/issues/116)): the refusal comes after the drop.
- A table's `selection-mode` and `selected` do nothing.
- View-owned props (`initial-value` and the like) are not read.

Tests, from this directory: `flutter test`.