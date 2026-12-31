// Not required for test files
// ignore_for_file: prefer_const_constructors

import 'dart:async';
import 'dart:isolate';

import 'package:cancellation/cancellation.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:isolate_worker/src/isolate/isolate_protocol.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

void main() {
  group('IsolateWorker', () {
    test('spawns a worker and handles requests', () async {
      final result = await IsolateWorker.spawn<String, String>(
        commandHandler: (request, _) => request.toUpperCase(),
        debugName: 'uppercase-worker',
      );

      final worker = switch (result) {
        IsolateSpawnSucceeded(:final worker) => worker,
        IsolateSpawnFailed(:final message) => fail(message),
      };

      addTearDown(worker.close);

      final response = await worker.send('cow');

      expect(response, isA<IsolateSucceeded<String>>());
      expect((response as IsolateSucceeded<String>).value, equals('COW'));
    });

    test('handles multiple active requests before closing', () async {
      final result = await IsolateWorker.spawn<int, int>(
        commandHandler: (request, _) async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return request + 1;
        },
      );

      final worker = switch (result) {
        IsolateSpawnSucceeded(:final worker) => worker,
        IsolateSpawnFailed(:final message) => fail(message),
      };

      final first = worker.send(1);
      final second = worker.send(2);

      unawaited(worker.close());

      await expectLater(
        first,
        completion(
          isA<IsolateSucceeded<int>>().having((r) => r.value, 'value', 2),
        ),
      );
      await expectLater(
        second,
        completion(
          isA<IsolateSucceeded<int>>().having((r) => r.value, 'value', 3),
        ),
      );
    });

    test('reports remote failures', () async {
      final result = await IsolateWorker.spawn<String, String>(
        commandHandler: (_, _) => throw StateError('boom'),
      );

      final worker = switch (result) {
        IsolateSpawnSucceeded(:final worker) => worker,
        IsolateSpawnFailed(:final message) => fail(message),
      };

      addTearDown(worker.close);

      final response = await worker.send('cow');

      expect(response, isA<IsolateRemoteFailed<String>>());
      final failure = response as IsolateRemoteFailed<String>;
      expect(failure.message, contains('boom'));
      expect(failure.stackTrace, isNotEmpty);
    });

    test('reports closed workers and only closes once', () async {
      final result = await IsolateWorker.spawn<String, String>(
        commandHandler: (request, _) => request,
      );

      final worker = switch (result) {
        IsolateSpawnSucceeded(:final worker) => worker,
        IsolateSpawnFailed(:final message) => fail(message),
      };

      for (var i = 0; i < 2; i += 1) {
        unawaited(worker.close());
      }

      final response = await worker.send('cow');

      expect(response, isA<IsolateWorkerClosed<String>>());
      final failure = response as IsolateWorkerClosed<String>;
      expect(failure.message, equals('IsolateWorker is closed.'));
      expect(failure.stackTrace, isEmpty);
    });

    test('cancellable sends after close return closed runs', () async {
      final result = await IsolateWorker.spawn<String, String>(
        commandHandler: (request, _) => request,
      );

      final worker = switch (result) {
        IsolateSpawnSucceeded(:final worker) => worker,
        IsolateSpawnFailed(:final message) => fail(message),
      };

      unawaited(worker.close());
      final run = worker.sendCancellable('cow')..cancel();
      final response = await run.result;

      expect(response, isA<IsolateWorkerClosed<String>>());
    });

    test('the default worker context never requests cancellation', () {
      expect(
        IsolateRequestContext.none.cancellationToken,
        same(CancellationToken.none),
      );
    });

    test('ignores responses for inactive requests', () async {
      final result = await IsolateWorker.spawn<String, String>(
        commandHandler: (request, _) => request,
        isolateSpawner: UnmatchedResponseIsolateSpawner(),
      );

      final worker = switch (result) {
        IsolateSpawnSucceeded(:final worker) => worker,
        IsolateSpawnFailed(:final message) => fail(message),
      };

      addTearDown(worker.close);

      await Future<void>.delayed(Duration.zero);
      unawaited(worker.close());

      final response = await worker.send('cow');

      expect(response, isA<IsolateWorkerClosed<String>>());
    });

    test('the default spawner observes an immediate exit', () async {
      final isolate = await const DartIsolateSpawner().spawn<void>(
        (_) => Isolate.exit(),
        null,
      );
      addTearDown(isolate.cleanup);
      await isolate.onExit;
    });

    test('an exit before the handshake reports a startup failure', () async {
      final isolate = _MockSpawnedIsolate();
      when(() => isolate.onExit).thenAnswer((_) => Future.value());
      final result = await IsolateWorker.spawn<String, String>(
        commandHandler: (request, _) => request,
        isolateSpawner: _TestSpawner((_) => isolate),
      );
      expect(
        result,
        isA<IsolateSpawnFailed<String, String>>().having(
          (failure) => failure.message,
          'reason',
          contains('handshake'),
        ),
      );
      verify(isolate.cleanup).called(1);
      verifyNever(isolate.kill);
    });

    test(
      'a real isolate exiting inside a handler settles its request',
      () async {
        final result = await IsolateWorker.spawn<String, String>(
          commandHandler: (_, _) => Isolate.exit(),
        );
        final worker = (result as IsolateSpawnSucceeded<String, String>).worker;
        addTearDown(worker.close);
        final done = worker.events.drain<void>();
        expect(await worker.send('exit'), isA<IsolateRemoteFailed<String>>());
        await done;
        expect(await worker.send('late'), isA<IsolateWorkerClosed<String>>());
      },
    );

    test(
      'an unexpected exit resolves every request and cleans up once',
      () async {
        final exited = Completer<void>();
        final isolate = _MockSpawnedIsolate();
        when(() => isolate.onExit).thenAnswer((_) => exited.future);
        final commands = ReceivePort();
        addTearDown(commands.close);
        final result = await IsolateWorker.spawn<int, int>(
          commandHandler: (request, _) => request,
          isolateSpawner: _TestSpawner((responses) {
            responses.send(commands.sendPort);
            return isolate;
          }),
        );
        final worker = (result as IsolateSpawnSucceeded<int, int>).worker;
        final done = worker.events.drain<void>();
        final first = worker.sendCancellable(1);
        final second = worker.send(2);
        exited.complete();
        final failure = isA<IsolateRemoteFailed<int>>().having(
          (result) => result.message,
          'reason',
          contains('exited'),
        );
        expect(await first.result, failure);
        expect(await second, failure);
        first.cancel();
        expect(await worker.send(3), isA<IsolateWorkerClosed<int>>());
        await done;
        await worker.close();
        await worker.close();
        verify(isolate.cleanup).called(1);
        verifyNever(isolate.kill);
      },
    );

    test('idle exit closes events and refuses new requests', () async {
      final exited = Completer<void>();
      final isolate = _MockSpawnedIsolate();
      when(() => isolate.onExit).thenAnswer((_) => exited.future);
      final commands = ReceivePort();
      addTearDown(commands.close);
      final result = await IsolateWorker.spawn<int, int>(
        commandHandler: (request, _) => request,
        isolateSpawner: _TestSpawner((responses) {
          responses.send(commands.sendPort);
          return isolate;
        }),
      );
      final worker = (result as IsolateSpawnSucceeded<int, int>).worker;
      final done = worker.events.drain<void>();
      exited.complete();
      await done;
      expect(await worker.send(1), isA<IsolateWorkerClosed<int>>());
      await worker.close();
      verify(isolate.cleanup).called(1);
    });

    test('a non-sendable handler fails without leaving an exit port', () async {
      final local = ReceivePort();
      addTearDown(local.close);
      final result = await IsolateWorker.spawn<int, SendPort>(
        commandHandler: (_, _) => local.sendPort,
      );
      expect(result, isA<IsolateSpawnFailed<int, SendPort>>());
    });

    test('reports spawn failures', () async {
      final result = await IsolateWorker.spawn<String, String>(
        commandHandler: (request, _) => request,
        isolateSpawner: ThrowingIsolateSpawner(),
      );

      expect(result, isA<IsolateSpawnFailed<String, String>>());
      final failure = result as IsolateSpawnFailed<String, String>;
      expect(failure.message, contains('spawn failed'));
      expect(failure.stackTrace, isNotEmpty);
    });

    test('force-kills a wedged isolate on close timeout', () async {
      final spawner = WedgedIsolateSpawner();
      final result = await IsolateWorker.spawn<String, String>(
        commandHandler: (request, _) => request,
        isolateSpawner: spawner,
      );
      final worker = (result as IsolateSpawnSucceeded<String, String>).worker;

      await worker.close(timeout: const Duration(milliseconds: 20));

      expect(spawner.killed, isTrue);
    });

    test('force-kills a real isolate stuck in a busy handler', () async {
      final result = await IsolateWorker.spawn<String, String>(
        commandHandler: (request, _) {
          while (true) {}
        },
        debugName: 'busy-worker',
      );
      final worker = (result as IsolateSpawnSucceeded<String, String>).worker;

      final pending = worker.send('spin');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await worker.close(timeout: const Duration(milliseconds: 50));

      expect(await pending, isA<IsolateWorkerClosed<String>>());
    });

    test('a context without an event sink drops what is emitted', () {
      expect(
        () => IsolateRequestContext.none.events.emit('cow'),
        returnsNormally,
      );
    });

    test('closed worker resolves pending sends after a force-kill', () async {
      final spawner = WedgedIsolateSpawner();
      final result = await IsolateWorker.spawn<String, String>(
        commandHandler: (request, _) => request,
        isolateSpawner: spawner,
      );
      final worker = (result as IsolateSpawnSucceeded<String, String>).worker;

      final pending = worker.send('cow');
      await worker.close(timeout: const Duration(milliseconds: 20));

      expect(await pending, isA<IsolateWorkerClosed<String>>());
    });

    test('delivers events pushed from the remote isolate', () async {
      final result = await IsolateWorker.spawn<String, String>(
        commandHandler: (request, context) {
          context.events
            ..emit('event:$request')
            ..emit('event2:$request');
          return request.toUpperCase();
        },
      );

      final worker = switch (result) {
        IsolateSpawnSucceeded(:final worker) => worker,
        IsolateSpawnFailed(:final message) => fail(message),
      };
      addTearDown(worker.close);

      final events = <Object?>[];
      worker.events.listen(events.add);

      final response = await worker.send('cow');
      expect((response as IsolateSucceeded<String>).value, equals('COW'));

      await Future<void>.delayed(Duration.zero);
      expect(events, equals(<Object?>['event:cow', 'event2:cow']));
    });

    test('sends and receives objects', () async {
      final result = await IsolateWorker.spawn<int, int>(
        commandHandler: (request, _) => request * 2,
      );

      final worker = switch (result) {
        IsolateSpawnSucceeded(:final worker) => worker,
        IsolateSpawnFailed(:final message) => fail(message),
      };
      addTearDown(worker.close);

      final response = await worker.send(21);

      expect((response as IsolateSucceeded<int>).value, equals(42));
    });

    test('cancels active requests through the request context', () async {
      final result = await IsolateWorker.spawn<String, String>(
        commandHandler: (request, context) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return context.cancellationToken.isCancellationRequested
              ? 'cancelled:$request'
              : 'completed:$request';
        },
      );

      final worker = switch (result) {
        IsolateSpawnSucceeded(:final worker) => worker,
        IsolateSpawnFailed(:final message) => fail(message),
      };
      addTearDown(worker.close);

      final run = worker.sendCancellable('cow')..cancel();

      await expectLater(
        run.result,
        completion(
          isA<IsolateSucceeded<String>>().having(
            (result) => result.value,
            'value',
            'cancelled:cow',
          ),
        ),
      );
    });
  });
}

final class UnmatchedResponseIsolateSpawner implements IsolateSpawner {
  const UnmatchedResponseIsolateSpawner();

  @override
  Future<SpawnedIsolate> spawn<Message>(
    void Function(Message message) entryPoint,
    Message message, {
    String? debugName,
  }) async {
    final responses = (message as IsolateStartMessage<Object>).responses;
    final commands = ReceivePort();

    final isolate = _FakeSpawnedIsolate(commands);
    commands.listen((_) => isolate.exit());
    responses.send(commands.sendPort);
    scheduleMicrotask(() {
      // A response correlated to an id the host never issued must be dropped.
      responses.send(IsolateResponseSuccess(id: 7, payload: 'ignored'));
    });

    return isolate;
  }
}

final class ThrowingIsolateSpawner implements IsolateSpawner {
  const ThrowingIsolateSpawner();

  @override
  Future<SpawnedIsolate> spawn<Message>(
    void Function(Message message) entryPoint,
    Message message, {
    String? debugName,
  }) {
    throw StateError('spawn failed');
  }
}

final class WedgedIsolateSpawner implements IsolateSpawner {
  WedgedIsolateSpawner();

  _FakeSpawnedIsolate? _isolate;

  bool get killed => _isolate?.killed ?? false;

  @override
  Future<SpawnedIsolate> spawn<Message>(
    void Function(Message message) entryPoint,
    Message message, {
    String? debugName,
  }) async {
    final responses = (message as IsolateStartMessage<Object>).responses;
    final commands = ReceivePort()..listen((_) {});
    responses.send(commands.sendPort);
    return _isolate = _FakeSpawnedIsolate(commands);
  }
}

final class _FakeSpawnedIsolate implements SpawnedIsolate {
  _FakeSpawnedIsolate(this.commands);

  final ReceivePort commands;
  void exit() => _exit.complete();

  final Completer<void> _exit = Completer<void>();
  bool killed = false;

  @override
  Future<void> get onExit => _exit.future;

  @override
  void kill() {
    killed = true;
    if (!_exit.isCompleted) _exit.complete();
  }

  @override
  void cleanup() => commands.close();
}

class _MockSpawnedIsolate extends Mock implements SpawnedIsolate {}

/// The generic entry point must receive the caller's exact message type.
final class _TestSpawner implements IsolateSpawner {
  const _TestSpawner(this.start);

  final SpawnedIsolate Function(SendPort responses) start;

  @override
  Future<SpawnedIsolate> spawn<Message>(
    void Function(Message message) entryPoint,
    Message message, {
    String? debugName,
  }) async => start((message as IsolateStartMessage<Object>).responses);
}
