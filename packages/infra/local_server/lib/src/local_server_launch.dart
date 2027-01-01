import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:file/file.dart';
import 'package:local_server/src/local_server.dart';
import 'package:local_server/src/model_engine.dart';
import 'package:local_server/src/model_host.dart';
import 'package:local_server/src/model_index_reader.dart';
import 'package:local_server/src/owner_session.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:path/path.dart' as p;
import 'package:server_lifecycle/server_lifecycle.dart';

/// The server for [bestieDir], from lock to shutdown: its lock under `run/`,
/// bestie's protocol, and the chat server, started once the lock is held.
ServerLaunch localServerLaunch({
  required String bestieDir,
  required ModelEngineStarter engineStarter,
  required ServerLog log,
  required FileSystem fileSystem,
  required String serverVersion,
  required int pid,
  required Stream<void> shutdownRequests,
  Future<HttpServer> Function()? bind,
  Random? random,
  DateTime Function()? now,
  Duration startupGrace = ServerLifetime.defaultStartupGrace,
  Duration lockWait = ServerLaunch.defaultLockWait,
}) => ServerLaunch(
  lockPath: LocalServerStarter.lockPathIn(bestieDir),
  protocolVersion: bestieProtocolVersion,
  starter: LocalServerStarter(
    bestieDir: bestieDir,
    engineStarter: engineStarter,
    fileSystem: fileSystem,
    serverVersion: serverVersion,
    pid: pid,
    random: random,
    now: now,
  ),
  log: log,
  pid: pid,
  shutdownRequests: shutdownRequests,
  bind: bind,
  now: now,
  startupGrace: startupGrace,
  lockWait: lockWait,
);

/// Starts the engine, then the chat server over it, once the server holds
/// its lock.
final class LocalServerStarter implements ServerStarter {
  LocalServerStarter({
    required this.bestieDir,
    required ModelEngineStarter engineStarter,
    required FileSystem fileSystem,
    required this.serverVersion,
    required this.pid,
    Random? random,
    DateTime Function()? now,
  }) : _engineStarter = engineStarter,
       _fileSystem = fileSystem,
       _random = random ?? Random.secure(),
       _now = now ?? DateTime.now;

  /// Where the server for [bestieDir] holds its lock.
  static String lockPathIn(String bestieDir) =>
      p.join(bestieDir, 'run', ServerLockFile.fileName);

  final String bestieDir;

  final String serverVersion;

  final int pid;

  final ModelEngineStarter _engineStarter;
  final FileSystem _fileSystem;
  final Random _random;
  final DateTime Function() _now;

  String get indexPath => p.join(bestieDir, 'models', ModelIndex.fileName);

  @override
  Future<ServerStartResult> start(
    ServerLifetime lifetime,
    ServerLog log,
  ) async {
    switch (await _engineStarter.start(log)) {
      case ModelEngineLibrariesMissing(:final message):
        log.error(message);
        return ServerStartRefused(ServerLibrariesMissing(message: message));
      case ModelEngineFailedToStart(:final message):
        log.error('Could not start the engine: $message');
        return ServerStartRefused(ServerEngineFailed(message: message));
      case ModelEngineStarted(:final engine):
        final index = ModelIndexReader(
          fileSystem: _fileSystem,
          path: indexPath,
        );
        return ServerStarted(
          _LocalServerApplication(
            engine: engine,
            lifetime: lifetime,
            log: log,
            server: LocalServer(
              host: ModelHost(
                engine: engine,
                index: index,
                gpu: GpuLedger(
                  _fileSystem.file(p.join(bestieDir, 'gpu-reservation.json')),
                  _mintId,
                ),
              ),
              index: index,
              owners: OwnerSessions(mintToken: _mintId),
              lifetime: lifetime,
              log: log,
              serverVersion: serverVersion,
              pid: pid,
              now: _now,
              mintCompletionId: _mintId,
            ),
          ),
        );
    }
  }

  String _mintId() => [
    for (var index = 0; index < 16; index++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// The chat server and the engine it loads models with, closed together.
final class _LocalServerApplication implements ServerApplication {
  _LocalServerApplication({
    required ModelEngine engine,
    required ServerLifetime lifetime,
    required ServerLog log,
    required LocalServer server,
  }) : _engine = engine,
       _lifetime = lifetime,
       _log = log,
       _server = server;

  final ModelEngine _engine;
  final ServerLifetime _lifetime;
  final ServerLog _log;
  final LocalServer _server;

  /// Serves, stopping the server should the engine be lost.
  @override
  Future<void> serve(Stream<HttpRequest> requests) {
    unawaited(
      _engine.lost.then((reason) {
        _log.error('The engine is gone: $reason');
        _lifetime.requestShutdown(reason: ServerStopReason.dependencyLost);
      }),
    );
    return _server.serve(requests);
  }

  @override
  void announceClosing(ServerStopReason reason) =>
      _server.announceClosing(reason);

  @override
  Future<void> close() async {
    await _server.close();
    await _engine.close();
  }
}

/// Why the chat server could not start.
sealed class LocalServerStartFailure implements ServerStartFailure {
  const LocalServerStartFailure({required this.message});

  @override
  final String message;
}

/// The native libraries the engine needs are missing.
final class ServerLibrariesMissing extends LocalServerStartFailure {
  const ServerLibrariesMissing({required super.message});

  @override
  int get exitCode => BestieServerExitCode.librariesMissing.code;
}

final class ServerEngineFailed extends LocalServerStartFailure {
  const ServerEngineFailed({required super.message});

  @override
  int get exitCode => BestieServerExitCode.engineFailed.code;
}
