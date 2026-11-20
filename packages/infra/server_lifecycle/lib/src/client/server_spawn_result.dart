import 'package:process_host/process_host.dart';

/// How starting a server process went.
sealed class ServerSpawnResult {
  const ServerSpawnResult();
}

/// The server process runs; [exit] tells how it ends.
final class ServerSpawned extends ServerSpawnResult {
  const ServerSpawned({required this.pid, required this.exit});

  final int pid;

  final Future<ProcessExit> exit;
}

final class ServerSpawnRefused extends ServerSpawnResult {
  const ServerSpawnRefused(this.reason);

  final String reason;
}
