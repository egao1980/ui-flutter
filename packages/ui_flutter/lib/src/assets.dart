/// The assets a run declares (wire 1.2): loading one, and the widgets of
/// `image` and `icon`.
library;

import 'dart:typed_data';

// Material is still in the SDK; its replacement is a pub.dev package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ui_wire/ui_wire.dart';

import 'asset_stub.dart'
    if (dart.library.io) 'asset_io.dart'
    if (dart.library.js_interop) 'asset_web.dart'
    as platform;
import 'node.dart';

/// The bytes of one asset, at most.
const int maxAssetBytes = 8 * 1024 * 1024;

/// The time one asset may take.
const Duration assetTimeout = Duration(seconds: 20);

/// The width and the height a picture is decoded to, at most.
const int _maxPixels = 4096;

/// Loads the asset at [uri], or returns null: it is not there, it is too
/// large or too slow. The request has no cookie, no token and no referrer, and
/// follows no redirect. An address [isAssetUrl] refuses is not asked.
Future<Uint8List?> loadAsset(
  Uri uri, {
  int maxBytes = maxAssetBytes,
  Duration timeout = assetTimeout,
}) async {
  if (!isAssetUrl(uri.toString())) return null;
  try {
    return await platform.fetch(uri, maxBytes, timeout);
  } catch (_) {
    return null;
  }
}

/// A side of an image, when the run gives one that can be shown.
double? _side(NodeContext c, String name) {
  final n = c.number(name)?.toDouble();
  return n == null || !(n > 0) ? null : n.clamp(1, _maxPixels).toDouble();
}

/// The `source` of an image is the name of a declared asset. Any other, also
/// one that looks like an address, is not loaded: the placeholder is shown.
Widget imageBuilder(NodeContext c) => _Asset(
  c,
  name: c.prop('source'),
  label: c.text('alt'),
  width: _side(c, 'width'),
  height: _side(c, 'height'),
);

/// An icon with no label is a decoration: a screen reader does not hear it.
Widget iconBuilder(NodeContext c) {
  final icon = _Asset(
    c,
    name: c.prop('name'),
    label: c.text('label'),
    width: 24,
    height: 24,
  );
  return c.flag('label') ? icon : ExcludeSemantics(child: icon);
}

/// The picture of a declared asset; the placeholder while it is loaded and
/// when there is none.
class _Asset extends StatelessWidget {
  const _Asset(this.c, {this.name, this.label, this.width, this.height});
  final NodeContext c;
  final Object? name;
  final String? label;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final url = c.store.view.assets[name];
    if (url == null) return placeholderBuilder(c);
    return FutureBuilder(
      key: ValueKey<String>(url),
      future: c.store.asset(url, c.scope.services.loadAsset),
      builder: (context, loaded) {
        final bytes = loaded.data;
        if (bytes == null) return placeholderBuilder(c);
        return Image(
          image: ResizeImage(
            MemoryImage(bytes),
            width: _maxPixels,
            height: _maxPixels,
            policy: ResizeImagePolicy.fit,
          ),
          width: width,
          height: height,
          semanticLabel: label,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => placeholderBuilder(c),
        );
      },
    );
  }
}
