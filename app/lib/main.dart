import 'package:flutter/widgets.dart';

import 'launch.dart';
import 'shell.dart';

void main(List<String> args) {
  runApp(ShellApp(config: launchConfig(args)));
}
