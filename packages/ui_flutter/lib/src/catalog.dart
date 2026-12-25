/// The catalog: from a node class to the widget that shows it, as data.
library;

import 'dart:convert';

import 'catalog.g.dart';

/// One class of the catalog.
final class CatalogEntry {
  CatalogEntry(this.nodeClass, Map<String, Object?> json)
    : widget = json['widget'] as String,
      props = [...(json['props'] as List? ?? const []).cast<String>()],
      ignored = [...(json['ignored'] as List? ?? const []).cast<String>()],
      provisional = [
        ...(json['provisional'] as List? ?? const []).cast<String>(),
      ],
      events = {
        for (final e in (json['events'] as Map? ?? const {}).entries)
          e.key as String: (e.value as Map).cast<String, Object?>(),
      };

  /// The class's wire name, `package:name`.
  final String nodeClass;

  /// The name of the widget builder.
  final String widget;

  /// The props the widget reads.
  final List<String> props;

  /// Props the widget knows and does nothing with.
  final List<String> ignored;

  /// What of this entry is a guess until recorded sessions pin it.
  final List<String> provisional;

  /// Event name to its row: `gesture`, and `reports` when the event reports
  /// a prop.
  final Map<String, Map<String, Object?>> events;

  /// The prop [event] reports, or null.
  String? reports(String event) => events[event]?['reports'] as String?;
}

/// The catalog an application shows a run with. An application extends it
/// with [withEntry].
final class Catalog {
  Catalog._(
    this.classes,
    this.common,
    this.degradeWithChildren,
    this.degradeLeaf,
  );

  /// Reads a catalog from its JSON text.
  factory Catalog.parse(String text) {
    final json = jsonDecode(text) as Map<String, Object?>;
    final degrade = (json['degrade'] as Map).cast<String, Object?>();
    return Catalog._(
      {
        for (final e in (json['classes'] as Map).entries)
          e.key as String: CatalogEntry(
            e.key as String,
            (e.value as Map).cast<String, Object?>(),
          ),
      },
      [...(json['common'] as List).cast<String>()],
      degrade['with-children'] as String,
      degrade['leaf'] as String,
    );
  }

  /// The catalog this package ships (`lib/catalog.json`).
  static final Catalog standard = Catalog.parse(catalogJson);

  final Map<String, CatalogEntry> classes;

  /// Props every class has.
  final List<String> common;

  /// The widget of a class the catalog lacks, with and without children.
  final String degradeWithChildren;
  final String degradeLeaf;

  CatalogEntry? operator [](String nodeClass) => classes[nodeClass];

  /// The prop an event of a class reports, or null: what a `WireView` is
  /// given as `reportedProp`.
  String? reportedProp(String nodeClass, String event) =>
      classes[nodeClass]?.reports(event);

  /// A catalog with one more class, or another widget for a class.
  Catalog withEntry(String nodeClass, Map<String, Object?> json) => Catalog._(
    {...classes, nodeClass: CatalogEntry(nodeClass, json)},
    common,
    degradeWithChildren,
    degradeLeaf,
  );
}
