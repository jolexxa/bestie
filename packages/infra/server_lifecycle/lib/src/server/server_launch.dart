import 'dart:async';
import 'dart:io';

import 'package:server_lifecycle/src/models/server_exit_code.dart';
import 'package:server_lifecycle/src/models/server_lock_file.dart';
import 'package:server_lifecycle/src/models/server_stop_reason.dart';
import 'package:server_lifecycle/src/server/lifetime/server_lifetime.dart';
import 'package:server_lifecycle/src/server/server_lock.dart';
import 'package:server_lifecycle/src/server/server_log.dart';

/// What a server serves once it holds the lock and listens.
abstract interface class ServerApplication {
  /// Answers requests from [requests] until they end.
  Future<void> serve(Stream<HttpRequest> requests);

  /// Tells clients the server stops for [reason], before it stops listening.
  void announceClosing(ServerStopReason reason);

  /// Ends every connection and releases what the application holds, once the
  /// server has stopped listening.
  Future<void> close();
}

/// Starts the application a server runs, once the lock is held.
abstract interface class ServerStarter {
  /// Starts the application under [lifetime], which it counts connections
  /// with and requests shutdown through.
  Future<ServerStartResult> start(ServerLifetime lifetime, ServerLog log);
}

sealed class ServerStartResult {
  const ServerStartResult();
}

final class ServerStarted extends ServerStartResult {
  const ServerStarted(this.application);

  final ServerApplication application;
}

/// The application could not start, for a reason of its own.
final class ServerStartRefused extends ServerStartResult {
  const ServerStartRefused(this.failure);

  final ServerStartFailure failure;
}

/// Why an application could not start, with the exit code that says so.
abstract interface class ServerStartFailure {
  int get exitCode;

  String get message;
}

/// Runs one server for a lock path from lock to shutdown.
final class ServerLaunch {
  ServerLaunch({
    required this.lockPath,
    required this.protocolVersion,
    required ServerStarter starter,
    required ServerLog log,
    required this.pid,
    required Stream<void> shutdownRequests,
    Future<HttpServer> Function()? bind,
    DateTime Function()? now,
    this.startupGrace = ServerLifetime.defaultStartupGrace,
    this.idleTimeout,
    this.lockWait = defaultLockWait,
  }) : _starter = starter,
       _bind = bind ?? _bindLoopback,
       _log = log,
       _shutdownRequests = shutdownRequests,
       _now = now ?? DateTime.now;

  /// How long a server that is still letting go of the lock is waited for.
  static const defaultLockWait = Duration(seconds: 10);

  static const _lockRetry = Duration(milliseconds: 100);

  /// The lock this server holds while it runs, and publishes its port in.
  final String lockPath;

  /// The protocol version published beside the port.
  final int protocolVersion;

  /// How long to wait for a first connection before exiting.
  final Duration startupGrace;

  /// How long to wait with no connection before exiting; null exits the
  /// moment the last connection closes.
  final Duration? idleTimeout;

  /// How long to keep trying for a lock another server holds; a server
  /// shutting down holds it until it has let everything go.
  final Duration lockWait;

  final int pid;

  final ServerStarter _starter;
  final ServerLog _log;
  final Stream<void> _shutdownRequests;
  final Future<HttpServer> Function() _bind;
  final DateTime Function() _now;

  static Future<HttpServer> _bindLoopback() =>
      HttpServer.bind(InternetAddress.loopbackIPv4, 0);

  /// Takes the lock, starts the application, and serves until the lifetime
  /// ends or it is asked to stop. Nothing starts until the lock is held, and
  /// the application is closed however serving ends.
  Future<ServerExit> run() async {
    final exit = switch (await _acquireLock()) {
      ServerLockHeld(:final holder) => _alreadyRunning(holder),
      ServerLockOpenFailed(:final message) => _lockFailed(message),
      ServerLockAcquired(:final lock) => await _runLocked(lock),
    };
    _log.info('Stopped with exit code ${exit.exitCode}.');
    return exit;
  }

  /// The lock, retried for [lockWait] while another server holds it.
  Future<ServerLockAcquisition> _acquireLock() async {
    final deadline = _now().add(lockWait);
    var acquisition = ServerLock.acquire(lockPath);
    if (acquisition is ServerLockHeld) {
      _log.info('Waiting for the server holding $lockPath to let go.');
    }
    while (acquisition is ServerLockHeld && _now().isBefore(deadline)) {
      await Future<void>.delayed(_lockRetry);
      acquisition = ServerLock.acquire(lockPath);
    }
    return acquisition;
  }

  ServerExit _alreadyRunning(ServerLockFile? holder) {
    _log.error('Another server holds $lockPath (pid ${holder?.pid}).');
    return ServerAlreadyRunning(holder: holder);
  }

  ServerExit _lockFailed(String message) {
    _log.error('Could not open the lock: $message');
    return ServerLockFailed(message: message);
  }

  Future<ServerExit> _runLocked(ServerLock lock) async {
    final lifetime = ServerLifetime(
      startupGrace: startupGrace,
      idleTimeout: idleTimeout,
    );
    try {
      switch (await _starter.start(lifetime, _log)) {
        case ServerStartRefused(:final failure):
          return ServerFailedToStart(failure);
        case ServerStarted(:final application):
          final exit = await _serve(lock, lifetime, application);
          await application.close();
          return exit;
      }
    } finally {
      lifetime.dispose();
      lock.release();
    }
  }

  Future<ServerExit> _serve(
    ServerLock lock,
    ServerLifetime lifetime,
    ServerApplication application,
  ) async {
    final HttpServer http;
    try {
      http = await _bind();
    } on SocketException catch (error) {
      _log.error('Could not listen: ${error.message}');
      return ServerBindFailed(message: error.message);
    }
    lock.publish(
      ServerLockFile(
        pid: pid,
        port: http.port,
        protocolVersion: protocolVersion,
      ),
    );
    _log.info('Listening on 127.0.0.1:${http.port} (pid $pid).');

    lifetime.start();
    final shutdown = _shutdownRequests.listen(
      (_) => lifetime.requestShutdown(),
    );
    unawaited(application.serve(http));

    final reason = await lifetime.ended;
    _log.info('Shutting down (${reason.name}).');
    await shutdown.cancel();
    application.announceClosing(reason);
    await http.close();
    return ServerStopped(reason: reason);
  }
}

/// How a server run ended, with the process exit code it maps to.
sealed class ServerExit {
  const ServerExit();

  int get exitCode;
}

final class ServerStopped extends ServerExit {
  const ServerStopped({required this.reason});

  final ServerStopReason reason;

  @override
  int get exitCode => ServerExitCode.stopped.code;
}

/// Another server already holds the lock.
final class ServerAlreadyRunning extends ServerExit {
  const ServerAlreadyRunning({required this.holder});

  final ServerLockFile? holder;

  @override
  int get exitCode => ServerExitCode.alreadyRunning.code;
}

final class ServerLockFailed extends ServerExit {
  const ServerLockFailed({required this.message});

  final String message;

  @override
  int get exitCode => ServerExitCode.lockFailed.code;
}

/// The application refused to start; [failure] says why.
final class ServerFailedToStart extends ServerExit {
  const ServerFailedToStart(this.failure);

  final ServerStartFailure failure;

  @override
  int get exitCode => failure.exitCode;
}

final class ServerBindFailed extends ServerExit {
  const ServerBindFailed({required this.message});

  final String message;

  @override
  int get exitCode => ServerExitCode.bindFailed.code;
}
