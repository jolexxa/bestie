import 'dart:async';
import 'dart:io';

import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:server_lifecycle/server_lifecycle.dart';
import 'package:test/test.dart';

import '../../helpers/lock_holder.dart';

final class _MockServerStarter extends Mock implements ServerStarter {}

final class _MockServerApplication extends Mock implements ServerApplication {}

final class _MockServerLog extends Mock implements ServerLog {}

final class _MockServerLifetime extends Mock implements ServerLifetime {}

final class _Refusal implements ServerStartFailure {
  const _Refusal();

  @override
  int get exitCode => 72;

  @override
  String get message => 'no dylib';
}

void main() {
  late Directory directory;
  late String lockPath;
  late _MockServerStarter starter;
  late _MockServerApplication application;
  late _MockServerLog log;
  late StreamController<void> shutdownRequests;
  late Completer<ServerLifetime> lifetimes;

  setUpAll(() {
    registerFallbackValue(const Stream<HttpRequest>.empty());
    registerFallbackValue(ServerStopReason.requested);
    registerFallbackValue(_MockServerLifetime());
    registerFallbackValue(_MockServerLog());
  });

  setUp(() {
    directory = Directory.systemTemp.createTempSync('server_launch_');
    lockPath = p.join(directory.path, 'run', ServerLockFile.fileName);
    application = _MockServerApplication();
    when(() => application.serve(any())).thenAnswer(
      (invocation) =>
          (invocation.positionalArguments.first as Stream<HttpRequest>)
              .drain<void>(),
    );
    when(application.close).thenAnswer((_) async {});
    log = _MockServerLog();
    lifetimes = Completer<ServerLifetime>();
    starter = _MockServerStarter();
    when(() => starter.start(any(), log)).thenAnswer((invocation) async {
      lifetimes.complete(
        invocation.positionalArguments.first as ServerLifetime,
      );
      return ServerStarted(application);
    });
    shutdownRequests = StreamController<void>.broadcast();
  });

  tearDown(() async {
    await shutdownRequests.close();
    directory.deleteSync(recursive: true);
  });

  ServerLaunch launch({
    Duration startupGrace = const Duration(minutes: 1),
    Duration? idleTimeout,
    Duration lockWait = Duration.zero,
    Future<HttpServer> Function()? bind,
  }) => ServerLaunch(
    lockPath: lockPath,
    protocolVersion: 3,
    startupGrace: startupGrace,
    idleTimeout: idleTimeout,
    lockWait: lockWait,
    starter: starter,
    log: log,
    pid: 1234,
    shutdownRequests: shutdownRequests.stream,
    bind: bind,
  );

  void expectLockFree() {
    final acquisition = ServerLock.acquire(lockPath);
    expect(acquisition, isA<ServerLockAcquired>());
    (acquisition as ServerLockAcquired).lock.release();
  }

  Future<ServerLockFile> published() async {
    final file = File(lockPath);
    while (!file.existsSync() || file.lengthSync() == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return ServerLockFileMapper.fromJson(file.readAsStringSync());
  }

  Matcher stoppedFor(ServerStopReason reason) => isA<ServerStopped>()
      .having((stopped) => stopped.reason, 'reason', reason)
      .having((stopped) => stopped.exitCode, 'exitCode', 0);

  test('defaults to a short startup grace and lock wait, and no idling', () {
    final server = ServerLaunch(
      lockPath: lockPath,
      protocolVersion: 3,
      starter: starter,
      log: log,
      pid: 1234,
      shutdownRequests: shutdownRequests.stream,
    );

    expect(server.startupGrace, const Duration(seconds: 30));
    expect(server.lockWait, const Duration(seconds: 10));
    expect(server.idleTimeout, isNull);
  });

  test('serves on loopback until asked to stop', () async {
    final running = launch().run();
    final holder = await published();
    final client = HttpClient();
    addTearDown(client.close);
    final request = await client.get('127.0.0.1', holder.port, '/');
    final requestSent = request.close();

    shutdownRequests.add(null);
    final exit = await running;
    await requestSent.then((_) {}, onError: (_) {});

    expect(holder.pid, 1234);
    expect(holder.protocolVersion, 3);
    expect(exit, stoppedFor(ServerStopReason.requested));
    verifyInOrder([
      () => application.serve(any()),
      () => application.announceClosing(ServerStopReason.requested),
      application.close,
    ]);
    verify(
      () => log.info('Listening on 127.0.0.1:${holder.port} (pid 1234).'),
    ).called(1);
    verify(() => log.info('Shutting down (requested).')).called(1);
    verify(() => log.info('Stopped with exit code 0.')).called(1);
    expectLockFree();
  });

  test('stops for the reason the application gives', () async {
    final running = launch().run();
    await published();

    (await lifetimes.future).requestShutdown(
      reason: ServerStopReason.dependencyLost,
    );

    expect(await running, stoppedFor(ServerStopReason.dependencyLost));
    verify(
      () => application.announceClosing(ServerStopReason.dependencyLost),
    ).called(1);
  });

  test('stops unclaimed when nothing connects within the grace', () async {
    final exit = await launch(
      startupGrace: const Duration(milliseconds: 200),
    ).run();

    expect(exit, stoppedFor(ServerStopReason.unclaimed));
    verify(application.close).called(1);
    expectLockFree();
  });

  test('stops as soon as its last connection closes', () async {
    final running = launch().run();
    await published();

    (await lifetimes.future)
      ..opened()
      ..closed();

    expect(await running, stoppedFor(ServerStopReason.drained));
    verify(() => log.info('Shutting down (drained).')).called(1);
  });

  test('stops once idle for its idle timeout', () async {
    final running = launch(
      idleTimeout: const Duration(milliseconds: 200),
    ).run();
    await published();

    (await lifetimes.future)
      ..opened()
      ..closed();

    expect(await running, stoppedFor(ServerStopReason.idle));
  });

  test('waits for a server that is letting go of the lock', () async {
    final server = launch(
      startupGrace: Duration.zero,
      lockWait: const Duration(seconds: 30),
    );
    final holder = await LockHolder.hold(lockPath);

    final running = server.run();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await holder.release();
    final exit = await running;

    expect(exit, isA<ServerStopped>());
    verify(
      () => log.info('Waiting for the server holding $lockPath to let go.'),
    ).called(1);
  });

  test('refuses to run beside another server', () async {
    final holder = await LockHolder.hold(lockPath);
    addTearDown(holder.release);

    final exit = await launch().run();

    expect(
      exit,
      isA<ServerAlreadyRunning>().having(
        (running) => running.holder?.pid,
        'holder pid',
        holder.pid,
      ),
    );
    expect(exit.exitCode, 75);
    verify(
      () => log.error('Another server holds $lockPath (pid ${holder.pid}).'),
    ).called(1);
    verifyNever(() => starter.start(any(), any()));
  });

  test('fails when the lock cannot be opened', () async {
    File(p.join(directory.path, 'run')).writeAsStringSync('in the way');

    final exit = await launch().run();

    expect(exit, isA<ServerLockFailed>());
    expect(exit.exitCode, 73);
    verifyNever(() => starter.start(any(), any()));
  });

  test('fails with the code the application refuses with', () async {
    when(() => starter.start(any(), log)).thenAnswer(
      (_) async => const ServerStartRefused(_Refusal()),
    );

    final exit = await launch().run();

    expect(
      exit,
      isA<ServerFailedToStart>().having(
        (failed) => failed.failure.message,
        'message',
        'no dylib',
      ),
    );
    expect(exit.exitCode, 72);
    expect(File(lockPath).lengthSync(), 0);
    expectLockFree();
  });

  test('fails when it cannot listen, closing the application', () async {
    final exit = await launch(
      bind: () async => throw const SocketException('no ports'),
    ).run();

    expect(
      exit,
      isA<ServerBindFailed>().having(
        (failed) => failed.message,
        'message',
        'no ports',
      ),
    );
    expect(exit.exitCode, 69);
    verify(() => log.error('Could not listen: no ports')).called(1);
    verifyNever(() => application.serve(any()));
    verify(application.close).called(1);
    expectLockFree();
  });
}
