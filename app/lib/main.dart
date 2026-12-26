import 'package:flutter/widgets.dart';

import 'launch.dart';
import 'shell.dart';

void main(List<String> args) {
  // The code leaves the address before anything is shown.
  final config = launchConfig(args);
  runApp(ShellApp(config: config, pairings: launchPairings()));
}
