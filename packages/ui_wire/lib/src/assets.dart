/// The addresses a run may declare for its assets (wire 1.2).
library;

final RegExp _plain = RegExp(
  // A scheme, a host, a port, a path; no blank, user, query or fragment.
  r'^https?://(\[[0-9a-f:.]+\]|[^\s/?#@\\:\[\]]+)(:[0-9]{1,5})?(/[^\s?#\\]*)?$',
  caseSensitive: false,
);

/// Whether [url] is an address a view loads an asset from: http or https with
/// a host, and none of what could carry a credential or lead elsewhere: no
/// user, query or fragment, no `..` in its path, also not as `%2e`, and no
/// backslash.
bool isAssetUrl(String url) {
  final lower = url.toLowerCase();
  return _plain.hasMatch(url) &&
      !url.runes.any((c) => c < 0x20 || c == 0x7f) &&
      !lower.contains('%2e') &&
      !lower.contains('%5c') &&
      !'$url/'.contains('/../') &&
      (Uri.tryParse(url)?.host.isNotEmpty ?? false);
}
