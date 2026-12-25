import 'dart:io';

import 'launch.dart';

LaunchConfig launchConfig(List<String> args) => parseArgs(
  args,
  readLine: () {
    try {
      return stdin.readLineSync();
    } catch (_) {
      // No standard input (a desktop application started from a menu).
      return null;
    }
  },
);

Stream<String>? launchPairings() => null;
