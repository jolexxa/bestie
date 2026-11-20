/// Singleton loopback servers: the lock that keeps one running, the lifetime
/// that decides when it stops, the launch that runs it from lock to
/// shutdown, and the discovery and spawning clients find or start it with.
library;

export 'src/client/loopback.dart';
export 'src/client/server_discovery.dart';
export 'src/client/server_health_probe.dart';
export 'src/client/server_spawn_command.dart';
export 'src/client/server_spawn_result.dart';
export 'src/client/server_spawner.dart';
export 'src/models/health_response.dart';
export 'src/models/server_exit_code.dart';
export 'src/models/server_lock_file.dart';
export 'src/models/server_stop_reason.dart';
export 'src/server/http/client_connection.dart';
export 'src/server/http/json_reply.dart';
export 'src/server/lifetime/server_lifetime.dart';
export 'src/server/line_server_log.dart';
export 'src/server/server_launch.dart';
export 'src/server/server_lock.dart';
export 'src/server/server_log.dart';
