import 'package:meta/meta.dart';

/// How to start a server process.
@immutable
final class ServerSpawnCommand {
  const ServerSpawnCommand({
    required this.executable,
    required this.arguments,
    required this.logFile,
  });

  final String executable;

  /// The full argument list, already pointing the server at [logFile].
  final List<String> arguments;

  /// Where the server appends its log.
  final String logFile;
}
