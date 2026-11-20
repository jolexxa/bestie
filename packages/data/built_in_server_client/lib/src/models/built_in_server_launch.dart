import 'package:bestie_platform_abstractions/bestie_platform_abstractions.dart'
    show ProgramCommand;
import 'package:intentions/intentions.dart';
import 'package:server_lifecycle/server_lifecycle.dart';

/// How to start a server for one bestie directory.
@model
final class BuiltInServerLaunch {
  const BuiltInServerLaunch({
    required this.command,
    required this.bestieDir,
    required this.logFile,
  });

  final ProgramCommand command;

  /// The directory holding the model index and the lock file.
  final String bestieDir;

  /// Where the server appends its log.
  final String logFile;

  /// The full argument list for the server.
  List<String> get arguments => [
    ...command.arguments,
    '--bestie-dir',
    bestieDir,
    '--log',
    logFile,
  ];

  /// How the server process is started.
  ServerSpawnCommand get spawnCommand => ServerSpawnCommand(
    executable: command.executable,
    arguments: arguments,
    logFile: logFile,
  );
}
