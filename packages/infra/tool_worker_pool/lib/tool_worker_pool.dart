import 'dart:async';

import 'package:isolate_worker/isolate_worker.dart';
import 'package:process_host/process_host.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:worker_pool/worker_pool.dart';

final class ToolWorkRequest {
  const ToolWorkRequest(this.invocation, {this.sandbox});
  final ToolCallInvocation invocation;
  final Sandbox? sandbox;
}

typedef ToolWorkStart = WorkStart<ToolWorkRequest>;
typedef ToolWorkReady = WorkReady<ToolWorkRequest>;
typedef ToolWorkRefused = WorkRefused<ToolWorkRequest>;
typedef ToolWorker = Worker<ToolWorkRequest, JobOutcome>;
typedef ToolWorkerCreateResult = WorkerStart<ToolWorkRequest, JobOutcome>;
typedef ToolWorkerCreated = WorkerReady<ToolWorkRequest, JobOutcome>;
typedef ToolWorkerCreateFailed = WorkerUnavailable<ToolWorkRequest, JobOutcome>;

class ToolWorkerPool {
  ToolWorkerPool({
    required Future<ToolWorkerCreateResult> Function() spawnWorker,
    required int size,
  }) : _pool = WorkerPool(
         spawnWorker: spawnWorker,
         size: size,
         failure: JobFailed.new,
         cancelled: const JobCanceled('Tool call stopped.'),
       );

  final WorkerPool<ToolWorkRequest, JobOutcome> _pool;

  int get size => _pool.size;
  set size(int value) => _pool.size = value;
  Job run(Future<ToolWorkStart> start, {String? lane}) =>
      _PooledJob(_pool.run(start, lane: lane));

  Future<void> close() => _pool.close();
}

final class _PooledJob implements Job {
  const _PooledJob(this._work);
  final Work<JobOutcome> _work;
  @override
  JobOutcome? get outcome => _work.outcome;
  @override
  Future<JobOutcome> get settled => _work.settled;
  @override
  Future<String> get inBackground => Completer<String>().future;
  @override
  void stop() => _work.stop();
}

final class ToolIsolateWorker implements ToolWorker {
  ToolIsolateWorker._(this._worker);

  final IsolateWorker<ToolWorkRequest, JobOutcome> _worker;
  IsolateRequestRun<JobOutcome>? _active;

  static Future<ToolWorkerCreateResult> spawn({
    required IsolateCommandHandler<ToolWorkRequest, JobOutcome> handler,
    IsolateSpawner isolateSpawner = const DartIsolateSpawner(),
  }) async {
    final result = await IsolateWorker.spawn<ToolWorkRequest, JobOutcome>(
      commandHandler: handler,
      isolateSpawner: isolateSpawner,
      debugName: 'bestie-tools',
    );
    return switch (result) {
      IsolateSpawnSucceeded(:final worker) => ToolWorkerCreated(
        ToolIsolateWorker._(worker),
      ),
      IsolateSpawnFailed(:final message) => ToolWorkerCreateFailed(message),
    };
  }

  @override
  Future<JobOutcome> run(ToolWorkRequest request) async {
    final active = _active = _worker.sendCancellable(request);
    final result = await active.result;
    _active = null;
    return switch (result) {
      IsolateSucceeded(:final value) => value,
      IsolateFailed(:final message) => JobFailed(message),
    };
  }

  @override
  Future<void> terminate() async {
    _active?.cancel();
    await _worker.close();
  }
}
