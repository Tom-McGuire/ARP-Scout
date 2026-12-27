import 'dart:io';

import 'package:arp_scout/cli/arp_scout_cli_runner.dart';

Future<void> main(List<String> args) async {
  final runner = ArpScoutCliRunner();
  exitCode = await runner.run(args);
}
