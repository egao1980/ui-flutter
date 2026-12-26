/// How the shell was started: the wire URL, who the user is, a token, a code.
library;

import 'launch_stub.dart'
    if (dart.library.io) 'launch_io.dart'
    if (dart.library.js_interop) 'launch_web.dart'
    as impl;

class LaunchConfig {
  const LaunchConfig({
    this.url,
    this.principal,
    this.token,
    this.pairing,
    this.connect = false,
  });

  /// The wire URL (`ws:` or `wss:`), or null when the user must give it.
  final String? url;
  final String? principal;

  /// Never from the URL or the command line: standard input on the desktop,
  /// the connect screen everywhere.
  final String? token;

  /// What a pairing link brought, from the fragment of a page only: a code as
  /// far as anybody knows, empty when it could not be read. Null: no link.
  final String? pairing;

  /// Whether to connect at once. A shell opened by a pairing link does not: it
  /// sends nothing before the person presses Connect.
  final bool connect;
}

/// Desktop: `--url=`, `--principal=`, `--connect`, and `--token-stdin`
/// (the token is the first line of standard input). Web: the wire is at
/// `/ws` of the page's own origin, and the shell connects at once, unless a
/// pairing link opened it.
LaunchConfig launchConfig(List<String> args) => impl.launchConfig(args);

/// What pairing links opened while the page is there already bring, each as in
/// [LaunchConfig.pairing]; null where there is no page.
Stream<String>? launchPairings() => impl.launchPairings();

/// What the fragment `#pairing=CODE` of [page] holds, and the address
/// without it; null when it says nothing of a pairing. `code` is null when
/// the fragment has another shape or cannot be read: it has to leave the
/// address all the same.
({String? code, Uri clean})? pairingIn(Uri page) {
  const key = 'pairing=';
  final fragment = page.fragment;
  if (!fragment.toLowerCase().contains('pairing')) return null;
  String? code;
  try {
    if (fragment.startsWith(key)) {
      code = Uri.decodeComponent(
        fragment.substring(key.length).split('&').first,
      );
    }
  } on ArgumentError {
    code = null; // no escape
  } on FormatException {
    code = null; // no UTF-8
  }
  return (
    code: code == null || code.isEmpty ? null : code,
    clean: page.removeFragment(),
  );
}

/// Whether [text] has the form of a pairing code, as the run reads what is
/// typed: eight letters or digits without U, in either case, with blanks and
/// hyphens anywhere. (The run takes O for 0, and I and L for 1.)
bool isPairingCode(String text) =>
    RegExp(r'^[ -]*(?:[0-9A-TV-Za-tv-z][ -]*){8}$').hasMatch(text);

/// The wire URL of a page: `/ws` on its origin, `wss` for `https`.
String wireUrlOf(Uri page) => Uri(
  scheme: page.scheme == 'https' ? 'wss' : 'ws',
  host: page.host,
  port: page.hasPort ? page.port : null,
  path: '/ws',
).toString();

/// The options of a command line. A token or a pairing code on it is refused.
LaunchConfig parseArgs(List<String> args, {String? Function()? readLine}) {
  String? url, principal, token;
  var connect = false;
  for (final arg in args) {
    if (arg.startsWith('--url=')) {
      url = arg.substring(6);
    } else if (arg.startsWith('--principal=')) {
      principal = arg.substring(12);
    } else if (arg == '--connect') {
      connect = true;
    } else if (arg == '--token-stdin') {
      token = readLine?.call()?.trim();
      if (token != null && token.isEmpty) token = null;
    } else if (arg.startsWith('--token')) {
      throw ArgumentError(
        'a token is not given on the command line: use --token-stdin',
      );
    } else if (arg.startsWith('--pairing')) {
      throw ArgumentError(
        'a pairing code is not given on the command line: type it',
      );
    }
  }
  final uri = url == null ? null : Uri.parse(url);
  if (uri != null && (uri.hasQuery || uri.hasFragment)) {
    throw ArgumentError(
      'the wire URL takes no query and no fragment: a token or a code is not given in the URL',
    );
  }
  return LaunchConfig(
    url: url,
    principal: principal,
    token: token,
    connect: connect && url != null,
  );
}
