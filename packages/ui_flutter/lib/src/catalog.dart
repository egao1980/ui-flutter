/// The catalog: from a node class to the widget that shows it, as data.
library;

import 'dart:convert';

import 'package:ui_wire/ui_wire.dart';

import 'catalog.g.dart';

/// One class of the catalog.
final class CatalogEntry {
  CatalogEntry(this.nodeClass, Map<String, Object?> json)
    : widget = json['widget'] as String,
      props = [...(json['props'] as List? ?? const []).cast<String>()],
      ignored = [...(json['ignored'] as List? ?? const []).cast<String>()],
      role = json['role'] as String?,
      events = _events(json['events']);

  /// The class's wire name, `package:name`.
  final String nodeClass;

  /// The name of the widget builder.
  final String widget;

  /// The props the widget reads.
  final List<String> props;

  /// Props the widget knows and does nothing with. A handler is never one:
  /// see [Catalog.unsupported].
  final List<String> ignored;

  /// The role ui-protocol gives the class, or null for a class of an
  /// application that names none.
  final String? role;

  /// Event name to its row: `gesture`, and `reports` when the event reports
  /// a prop.
  final Map<String, Map<String, Object?>> events;

  /// The prop [event] reports, or null.
  String? reports(String event) => events[event]?['reports'] as String?;
}

Map<String, Map<String, Object?>> _events(Object? json) => {
  for (final e in (json as Map? ?? const {}).entries)
    e.key as String: (e.value as Map).cast<String, Object?>(),
};

/// The catalog an application shows a run with. An application extends it
/// with [withEntry].
final class Catalog {
  Catalog._(
    this.classes,
    this.degraded,
    this.unsupported,
    this.common,
    this.commonEvents,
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
      (json['degraded'] as Map? ?? const {}).cast<String, String>(),
      {
        for (final e in (json['unsupported'] as Map? ?? const {}).entries)
          e.key as String: (e.value as Map).cast<String, String>(),
      },
      [...(json['common'] as List).cast<String>()],
      _events(json['common-events']),
      degrade['with-children'] as String,
      degrade['leaf'] as String,
    );
  }

  /// The catalog this package ships (`lib/catalog.json`).
  static final Catalog standard = Catalog.parse(catalogJson);

  final Map<String, CatalogEntry> classes;

  /// The classes shown by a rule and not by a widget of their own: `stack`
  /// (the children), `placeholder` or `nothing`.
  final Map<String, String> degraded;

  /// By class, the handler props of a run that nothing in the view fires,
  /// each with the reason.
  final Map<String, Map<String, String>> unsupported;

  /// Props every class has.
  final List<String> common;

  /// The events every class but `window` has, as [CatalogEntry.events].
  final Map<String, Map<String, Object?>> commonEvents;

  /// The widget of a class the catalog lacks, with and without children.
  final String degradeWithChildren;
  final String degradeLeaf;

  CatalogEntry? operator [](String nodeClass) => classes[nodeClass];

  /// The entry [node] is shown by: that of its class, else that of the
  /// nearest class the run says it is a kind of. Null when there is none, and
  /// for a class shown by a rule.
  CatalogEntry? entryOf(WireNode node) {
    if (degraded.containsKey(node.nodeClass)) return classes[node.nodeClass];
    for (final name in [node.nodeClass, ...node.ancestors]) {
      if (classes[name] case final entry?) return entry;
    }
    return null;
  }

  /// The name of the builder that shows [node].
  String widgetOf(WireNode node) =>
      entryOf(node)?.widget ?? degraded[node.nodeClass] ?? fallback(node);

  /// What a `WireView` is given as `capabilities`: the classes this catalog
  /// has a widget for. A run of 1.2 tells what any other is a kind of.
  Map<String, Object?> get capabilities => {
    'catalog': [...classes.keys],
  };

  /// The name of the builder for a class nothing is known of.
  String fallback(WireNode node) =>
      node.children.isEmpty ? degradeLeaf : degradeWithChildren;

  /// The prop an event of a class reports, or null: what a `WireView` is
  /// given as `reportedProp`.
  String? reportedProp(String nodeClass, String event) =>
      classes[nodeClass]?.reports(event);

  /// A catalog with one more class, or another widget for a class.
  Catalog withEntry(String nodeClass, Map<String, Object?> json) => Catalog._(
    {...classes, nodeClass: CatalogEntry(nodeClass, json)},
    degraded,
    unsupported,
    common,
    commonEvents,
    degradeWithChildren,
    degradeLeaf,
  );
}
