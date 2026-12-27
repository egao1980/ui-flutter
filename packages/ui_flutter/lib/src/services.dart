/// What a view does on its own machine for a node: opening a link, asking
/// for files, loading a declared asset. The defaults use the `url_launcher` and `file_selector`
/// plugins; a test or an application gives its own.
library;

import 'package:file_selector/file_selector.dart' as fs;
import 'package:flutter/foundation.dart';
import 'package:ui_wire/ui_wire.dart';
import 'package:url_launcher/url_launcher.dart' as launcher;

import 'assets.dart' as assets;

/// What a `file-chooser` node asks for.
class FileRequest {
  const FileRequest({
    this.mode = 'open',
    this.title,
    this.filters = const [],
    this.multiple = false,
    this.initialDirectory,
  });

  /// Reads the props of a node. `filters` is an alist: each entry a list
  /// (or a cons) of a name and patterns.
  factory FileRequest.of(Map<String, Object?> props) {
    final mode = props['mode'];
    final filters = <(String, List<String>)>[];
    final raw = props['filters'];
    for (final entry in raw is List ? raw : const []) {
      final (Object? name, Object? rest) = switch (entry) {
        Cons(:final car, :final cdr) => (car, cdr),
        [final first, ...final others] => (first, others),
        _ => (null, null),
      };
      if (name is! String) continue;
      final patterns = <String>[];
      void take(Object? v) {
        if (v is String) {
          patterns.add(v);
        } else if (v is List) {
          v.forEach(take);
        }
      }

      take(rest);
      filters.add((name, patterns));
    }
    final dir = props['directory'];
    final title = props['title'];
    return FileRequest(
      mode: mode is Kw ? mode.name : (mode is String ? mode : 'open'),
      title: title is String ? title : null,
      filters: filters,
      multiple: props['multiple'] != null,
      initialDirectory: dir is String ? dir : null,
    );
  }

  /// `open`, `save` or `directory`.
  final String mode;
  final String? title;

  /// A name and its patterns (`*.txt`), in order.
  final List<(String, List<String>)> filters;
  final bool multiple;
  final String? initialDirectory;
}

/// The schemes of a link the view opens itself.
const Set<String> openableSchemes = {'http', 'https', 'mailto'};

/// The services of a view.
class ViewServices {
  const ViewServices({
    required this.openUrl,
    required this.chooseFiles,
    required this.canChooseFiles,
    this.loadAsset = assets.loadAsset,
  });

  /// Opens a link outside the view. False when it could not.
  final Future<bool> Function(Uri uri) openUrl;

  /// Asks the user for paths. Null when the user cancelled.
  final Future<List<String>?> Function(FileRequest request) chooseFiles;

  /// Whether this view can give a run paths at all. A browser cannot: a
  /// page never learns the path of a file.
  final bool canChooseFiles;

  /// Loads a declared asset, or gives null: the placeholder is shown. It is
  /// called with the URLs of the last `welcome` and no others.
  final Future<Uint8List?> Function(Uri uri) loadAsset;

  /// The services of the platform, through the plugins.
  static const ViewServices platform = ViewServices(
    openUrl: _open,
    chooseFiles: _choose,
    canChooseFiles: !kIsWeb,
  );

  /// No services: a link is not opened, a chooser can only be cancelled, no
  /// asset is loaded.
  static const ViewServices none = ViewServices(
    openUrl: _noOpen,
    chooseFiles: _noChoose,
    canChooseFiles: false,
    loadAsset: _noAsset,
  );
}

Future<bool> _noOpen(Uri uri) async => false;
Future<List<String>?> _noChoose(FileRequest request) async => null;
Future<Uint8List?> _noAsset(Uri uri) async => null;

Future<bool> _open(Uri uri) async {
  if (!openableSchemes.contains(uri.scheme)) return false;
  try {
    return await launcher.launchUrl(
      uri,
      mode: launcher.LaunchMode.externalApplication,
    );
  } catch (_) {
    return false;
  }
}

/// `*.txt` is the extension `txt`; `*` and `*.*` accept everything.
List<fs.XTypeGroup> typeGroups(List<(String, List<String>)> filters) => [
  for (final (name, patterns) in filters)
    fs.XTypeGroup(
      label: name,
      extensions: patterns.any((p) => p == '*' || p == '*.*')
          ? null
          : [
              for (final p in patterns)
                if (p.startsWith('*.') && p.length > 2) p.substring(2),
            ],
    ),
];

Future<List<String>?> _choose(FileRequest request) async {
  final groups = typeGroups(request.filters);
  switch (request.mode) {
    case 'directory':
      final dir = await fs.getDirectoryPath(
        initialDirectory: request.initialDirectory,
        confirmButtonText: request.title,
      );
      return dir == null ? null : [dir];
    case 'save':
      final where = await fs.getSaveLocation(
        acceptedTypeGroups: groups,
        initialDirectory: request.initialDirectory,
        confirmButtonText: request.title,
      );
      return where == null ? null : [where.path];
    default:
      if (request.multiple) {
        final files = await fs.openFiles(
          acceptedTypeGroups: groups,
          initialDirectory: request.initialDirectory,
          confirmButtonText: request.title,
        );
        return files.isEmpty ? null : [for (final f in files) f.path];
      }
      final file = await fs.openFile(
        acceptedTypeGroups: groups,
        initialDirectory: request.initialDirectory,
        confirmButtonText: request.title,
      );
      return file == null ? null : [file.path];
  }
}
