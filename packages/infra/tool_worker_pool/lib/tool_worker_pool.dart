import 'dart:async';

import 'package:isolate_worker/isolate_worker.dart';
import 'package:pool/pool.dart';
import 'package:process_host/process_host.dart';
import 'package:tool_protocol/tool_protocol.dart';
import 'package:worker_pool/worker_pool.dart';

final class ToolWorkRequest {
  const ToolWorkRequest(this.invocation, {this.sandbox}) : _ticket = 0;
  ToolWorkRequest._tagged(ToolWorkRequest source, this._ticket)
    : invocation = source.invocation,
      sandbox = source.sandbox;
  final int _ticket;

  void report(IsolateRequestContext context, JobProgress progress) =>
      context.events.emit(_Update(_ticket, progress));
  final ToolCallInvocation invocation;
  final Sandbox? sandbox;
}

final class _Update {
  const _Update(this.ticket, this.progress);
  final int ticket;
  final JobProgress progress;
}

/// Owned by the host through the final handoff, including the wait for a slot.
final class ToolWork {
  const ToolWork(this.request, this.dispatch, {this.progress});
  final ToolWorkRequest request;
  final ToolDispatch dispatch;
  final StreamController<JobProgress>? progress;

  void report(JobProgress event) {
    if (progress case final sink? when !sink.isClosed) sink.add(event);
  }
}

typedef ToolWorkStart = WorkStart<ToolWorkRequest>;
typedef ToolWorkReady = WorkReady<ToolWorkRequest>;
typedef ToolWorkRefused = WorkRefused<ToolWorkRequest>;
typedef ToolWorker = Worker<ToolWork, JobOutcome>;
typedef ToolWorkerCreateResult = WorkerStart<ToolWork, JobOutcome>;
typedef ToolWorkerCreated = WorkerReady<ToolWork, JobOutcome>;
typedef ToolWorkerCreateFailed = WorkerUnavailable<ToolWork, JobOutcome>;

/// Limits the number of results in flight, including publication after a
/// worker has returned to the pool.
final class ResultSlots {
  ResultSlots(int capacity) : _slots = Pool(capacity);
  final Pool _slots;
}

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

  final WorkerPool<ToolWork, JobOutcome> _pool;

  int get size => _pool.size;
  set size(int value) => _pool.size = value;
  Job run(
    Future<ToolWorkStart> start, {
    required ToolDispatch dispatch,
    String? lane,
    ResultSlots? staging,
    Future<ToolWorkStart> Function()? beforeRun,
  }) {
    final slot = staging?._slots.request();
    final updates = StreamController<JobProgress>.broadcast();
    WorkStart<ToolWork> observe(ToolWorkStart result) => switch (result) {
      ToolWorkReady(:final request) => WorkReady(
        ToolWork(request, dispatch, progress: updates),
      ),
      ToolWorkRefused(:final message) => WorkRefused(message),
    };
    final prepared = start.then((result) async {
      await slot;
      return observe(result);
    });
    final work = _pool.run(
      prepared,
      lane: lane,
      beforeRun: beforeRun == null
          ? null
          : () async => observe(await beforeRun()),
    );
    unawaited(work.settled.then((_) => updates.close()));
    return _PooledJob(work, updates.stream, slot);
  }

  Future<void> close() => _pool.close();
}

final class _PooledJob implements ProgressJob, StagedJob {
  _PooledJob(this._work, this.progress, this._slot);

  Future<PoolResource>? _slot;

  @override
  void release() {
    unawaited(_slot?.then((slot) => slot.release()));
    _slot = null;
  }

  @override
  final Stream<JobProgress> progress;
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
  int _ticket = 0;
  bool _closed = false;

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
  Future<JobOutcome> run(ToolWork work) async {
    await work.dispatch.resumed;
    if (_closed || !work.dispatch.current) {
      return const JobCanceled('Launch permission expired.');
    }
    final ticket = ++_ticket;
    final updates = _worker.events.listen((event) {
      if (event is _Update && event.ticket == ticket) {
        work.report(event.progress);
      }
    });
    try {
      final active = _active = _worker.sendCancellable(
        ToolWorkRequest._tagged(work.request, ticket),
      );
      return switch (await active.result) {
        IsolateSucceeded(:final value) => value,
        IsolateFailed(:final message) => JobFailed(message),
      };
    } finally {
      _active = null;
      await updates.cancel();
    }
  }

  @override
  Future<void> terminate() async {
    _closed = true;
    _active?.cancel();
    await _worker.close();
  }
}
