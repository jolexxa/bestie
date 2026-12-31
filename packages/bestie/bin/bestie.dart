import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:bestie/src/commands/bestie_command_runner.dart';
import 'package:bestie/src/commands/command_host.dart';
import 'package:file/local.dart';
import 'package:io/io.dart';
import 'package:platform/platform.dart' show LocalPlatform;

Future<void> main(List<String> args) async {
  const platform = LocalPlatform();
  final runner = BestieCommandRunner(
    CommandHost(
      platform: platform,
      fileSystem: const LocalFileSystem(),
      bundled: const bool.fromEnvironment('dart.vm.product'),
    ),
    isWindows: platform.isWindows,
    output: stdout,
    errors: stderr,
  );
  try {
    exitCode = await runner.run(args) ?? ExitCode.success.code;
  } on UsageException catch (error) {
    stderr.writeln(error);
    exitCode = ExitCode.usage.code;
  }
  // A supervised local server can outlive its launcher while serving others.
  await stdout.flush();
  await stderr.flush();
  exit(exitCode);
}
