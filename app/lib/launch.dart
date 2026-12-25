/// How the shell was started: the wire URL, who the user is, and a token.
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
    this.connect = false,
  });

  /// The wire URL (`ws:` or `wss:`), or null when the user must give it.
  final String? url;
  final String? principal;

  /// Never from the URL or the command line: standard input on the desktop,
  /// the connect screen everywhere.
  final String? token;

  /// Whether to connect at once.
  final bool connect;
}

/// Desktop: `--url=`, `--principal=`, `--connect`, and `--token-stdin`
/// (the token is the first line of standard input). Web: the wire is at
/// `/ws` of the page's own origin, and the shell connects at once.
LaunchConfig launchConfig(List<String> args) => impl.launchConfig(args);

/// The wire URL of a page: `/ws` on its origin, `wss` for `https`.
String wireUrlOf(Uri page) => Uri(
  scheme: page.scheme == 'https' ? 'wss' : 'ws',
  host: page.host,
  port: page.hasPort ? page.port : null,
  path: '/ws',
).toString();

/// The options of a command line. A token on it is refused.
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
    }
  }
  if (url != null && Uri.parse(url).hasQuery) {
    throw ArgumentError(
      'the wire URL takes no query: a token is not given in the URL',
    );
  }
  return LaunchConfig(
    url: url,
    principal: principal,
    token: token,
    connect: connect && url != null,
  );
}
