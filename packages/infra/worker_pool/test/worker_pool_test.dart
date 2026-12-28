import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:worker_pool/worker_pool.dart';

class _Worker extends Mock implements Worker<int, String> {}

void main() {
  late _Worker worker;
  late WorkerPool<int, String> pool;
  late Completer<void> terminated;
  late Completer<String> output;
  Future<WorkStart<int>> ready(int number) async => WorkReady(number);
  late int starts;

  setUp(() {
    starts = 0;
    worker = _Worker();
    terminated = Completer<void>();
    output = Completer<String>();
    when(() => worker.terminate()).thenAnswer((_) => terminated.future);
    when(() => worker.run(any())).thenAnswer((_) => output.future);
    pool = WorkerPool(
      size: 1,
      spawnWorker: () async {
        starts++;
        return WorkerReady(worker);
      },
      cancelled: 'stopped',
      failure: (message) => message,
    );
  });

  tearDown(() async {
    if (!terminated.isCompleted) terminated.complete();
    await pool.close();
  });

  test('dispatch can replace a request after the worker is reserved', () async {
    final job = pool.run(ready(1), beforeRun: () => ready(2));
    output.complete('ok');
    expect(await job.settled, 'ok');
    verify(() => worker.run(2)).called(1);
    verifyNever(() => worker.run(1));
  });

  test('dispatch refusal frees the reserved worker', () async {
    final job = pool.run(
      ready(1),
      beforeRun: () async => const WorkRefused('revoked'),
    );
    expect(await job.settled, 'revoked');
    verifyNever(() => worker.run(any()));
    output.complete('ok');
    expect(await pool.run(ready(2)).settled, 'ok');
    expect(starts, 1);
  });

  test('stopping during dispatch prevents execution', () async {
    final gate = Completer<WorkStart<int>>();
    final job = pool.run(ready(1), beforeRun: () => gate.future);
    await pumpEventQueue();
    job.stop();
    gate.complete(const WorkReady(2));
    await pumpEventQueue();
    expect(await job.settled, 'stopped');
    verifyNever(() => worker.run(any()));
  });

  test('a cancelled worker holds its lane until it has terminated', () async {
    final first = pool.run(ready(1), lane: 'a');
    await pumpEventQueue();
    first.stop();
    final next = pool.run(ready(2), lane: 'a');
    await pumpEventQueue();
    expect(first.outcome, 'stopped');
    expect(starts, 1);
    terminated.complete();
    await pumpEventQueue();
    expect(starts, 2);
    output.complete('result');
    expect(await next.settled, 'result');
  });

  test('reserves a lane before asynchronous preparation', () async {
    final start = Completer<WorkStart<int>>();
    final first = pool.run(start.future, lane: 'a');
    final next = pool.run(ready(2), lane: 'a');
    await pumpEventQueue();
    expect(starts, 0);
    start.complete(const WorkRefused('refused'));
    expect(await first.settled, 'refused');
    output.complete('ok');
    expect(await next.settled, 'ok');
    expect(pool.size, 1);
    pool.size = 2;
    expect(pool.size, 2);
    pool.size = 1;
  });

  test('shutdown drains workers still starting', () async {
    final spawning = Completer<WorkerStart<int, String>>();
    final latePool = WorkerPool<int, String>(
      size: 1,
      spawnWorker: () => spawning.future,
      cancelled: 'stopped',
      failure: (message) => message,
    );
    final pending = latePool.run(ready(1));
    await pumpEventQueue();
    final closing = latePool.close();
    expect(await pending.settled, 'stopped');
    spawning.complete(WorkerReady(worker));
    await pumpEventQueue();
    verify(worker.terminate).called(1);
    terminated.complete();
    await closing;
    expect(await latePool.run(ready(2)).settled, contains('shutting down'));
  });

  test('reuses idle workers and retires surplus slots', () async {
    pool.size = 2;
    final a = pool.run(ready(1));
    final b = pool.run(ready(2));
    await pumpEventQueue();
    output.complete('ok');
    await Future.wait([a.settled, b.settled]);
    expect(await pool.run(ready(3)).settled, 'ok');
    expect(starts, 2);
    pool.size = 1;
    verify(worker.terminate).called(1);
  });

  test('worker exceptions retire the slot', () async {
    final result = pool.run(ready(1));
    await pumpEventQueue();
    output.completeError(StateError('failed'));
    expect(await result.settled, contains('failed'));
    verify(worker.terminate).called(1);
  });

  test('failed starts free capacity for the next request', () async {
    final unavailable = WorkerPool<int, String>(
      size: 1,
      spawnWorker: () async {
        if (starts++ == 0) throw StateError('oops');
        return const WorkerUnavailable('refused');
      },
      cancelled: 'stopped',
      failure: (message) => message,
    );
    expect(await unavailable.run(ready(1)).settled, contains('oops'));
    expect(await unavailable.run(ready(2)).settled, 'refused');
    expect(await unavailable.run(Future.error('failed')).settled, 'failed');
    await unavailable.close();
  });
}
