import 'launch.dart';

LaunchConfig launchConfig(List<String> args) =>
    LaunchConfig(url: wireUrlOf(Uri.base), connect: true);
