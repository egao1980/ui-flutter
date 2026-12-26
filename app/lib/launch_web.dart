import 'dart:async';
import 'dart:js_interop';

import 'package:flutter_web_plugins/url_strategy.dart';

import 'launch.dart';

@JS('history.replaceState')
external void _replaceState(JSAny? state, String unused, String url);

@JS('addEventListener')
external void _addEventListener(String type, JSFunction listener);

/// Takes the pairing code of the page's address, and the fragment out of it.
/// Empty when the address speaks of a pairing and no code can be read.
String? _takePairing() {
  final found = pairingIn(Uri.base);
  if (found == null) return null;
  _replaceState(null, '', found.clean.toString());
  return found.code ?? '';
}

LaunchConfig launchConfig(List<String> args) {
  final pairing = _takePairing();
  // Flutter would take the next fragment for a route and print its name.
  setUrlStrategy(null);
  return LaunchConfig(
    url: wireUrlOf(Uri.base),
    pairing: pairing,
    connect: true,
  );
}

Stream<String>? launchPairings() {
  final codes = StreamController<String>();
  _addEventListener(
    'hashchange',
    ((JSAny _) {
      final code = _takePairing();
      if (code != null) codes.add(code);
    }).toJS,
  );
  return codes.stream;
}
