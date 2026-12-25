/// The nodes that use a view service: `link` and `file-chooser`.
library;

// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'node.dart';
import 'services.dart';

/// A link: its `click` goes to the run, and an `href` with a scheme the
/// view opens (http, https, mailto) is opened outside the view.
Widget linkBuilder(NodeContext c) {
  final href = c.text('href');
  final uri = href == null ? null : Uri.tryParse(href);
  final opens = uri != null && openableSchemes.contains(uri.scheme);
  final usable =
      c.store.usable(c.node, 'click') && (opens || c.handles('click'));
  final color = usable ? c.theme.colorScheme.primary : c.theme.disabledColor;
  final label = Text(
    c.text('label') ?? href ?? '',
    style: TextStyle(
      color: color,
      decoration: TextDecoration.underline,
      decorationColor: color,
    ),
  );
  return Semantics(
    link: true,
    child: Tooltip(
      message: href ?? '',
      child: InkWell(
        onTap: usable
            ? () async {
                c.fire('click');
                if (!opens) return;
                final store = c.store;
                final opened = await c.scope.services.openUrl(uri);
                if (!opened) {
                  store.onNotice?.call((
                    kind: 'link',
                    text: 'Could not open $href',
                  ));
                }
              }
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: label,
        ),
      ),
    ),
  );
}

Widget fileChooserBuilder(NodeContext c) => FileChooserPanel(c);

/// A file chooser, shown while its node is in the tree. Where the view can
/// give paths, the platform's dialog opens once; the panel stays for
/// another try and for cancel. A view that cannot (a browser) shows the
/// panel with cancel only.
class FileChooserPanel extends StatefulWidget {
  const FileChooserPanel(this.c, {super.key});
  final NodeContext c;

  @override
  State<FileChooserPanel> createState() => _FileChooserPanelState();
}

class _FileChooserPanelState extends State<FileChooserPanel> {
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _can) _ask();
    });
  }

  bool get _can {
    final c = widget.c;
    return c.scope.services.canChooseFiles &&
        c.handles('choose') &&
        c.store.usable(c.node, 'choose');
  }

  Future<void> _ask() async {
    if (_asking) return;
    final c = widget.c;
    setState(() => _asking = true);
    List<String>? paths;
    try {
      paths = await c.scope.services.chooseFiles(FileRequest.of(c.node.props));
    } catch (_) {
      paths = null;
    }
    if (!mounted) return;
    setState(() => _asking = false);
    // The node may have changed while the dialog was open.
    final now = widget.c;
    if (paths == null) {
      now.fire('cancel');
    } else {
      now.fire('choose', [paths]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final can = _can;
    final mode = c.keyword('mode') ?? 'open';
    final title =
        c.text('title') ??
        switch (mode) {
          'save' => 'Save a file',
          'directory' => 'Choose a folder',
          _ => 'Choose a file',
        };
    return Stack(
      children: [
        const ModalBarrier(color: Colors.black45, dismissible: false),
        Center(
          child: AlertDialog(
            title: Text(title),
            content: Text(
              can
                  ? 'The file dialog of this computer answers.'
                  : c.scope.services.canChooseFiles
                  ? 'Not available now.'
                  : 'This view cannot give the program a file path.',
            ),
            actions: [
              TextButton(
                onPressed: c.firing('cancel'),
                child: const Text('Cancel'),
              ),
              if (can)
                FilledButton(
                  onPressed: _asking ? null : _ask,
                  child: Text(mode == 'save' ? 'Save…' : 'Choose…'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
