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

/// Only the tagged request crosses the isolate boundary.
final class _ObservedRequest extends ToolWorkRequest {
  _ObservedRequest(ToolWorkRequest request, this.reportTo)
    : super(request.invocation, sandbox: request.sandbox);
  final void Function(JobProgress) reportTo;
}

typedef ToolWorkStart = WorkStart<ToolWorkRequest>;
typedef ToolWorkReady = WorkReady<ToolWorkRequest>;
typedef ToolWorkRefused = WorkRefused<ToolWorkRequest>;
typedef ToolWorker = Worker<ToolWorkRequest, JobOutcome>;
typedef ToolWorkerCreateResult = WorkerStart<ToolWorkRequest, JobOutcome>;
typedef ToolWorkerCreated = WorkerReady<ToolWorkRequest, JobOutcome>;
typedef ToolWorkerCreateFailed = WorkerUnavailable<ToolWorkRequest, JobOutcome>;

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

  final WorkerPool<ToolWorkRequest, JobOutcome> _pool;

  int get size => _pool.size;
  set size(int value) => _pool.size = value;
  Job run(
    Future<ToolWorkStart> start, {
    String? lane,
    ResultSlots? staging,
    Future<ToolWorkStart> Function()? beforeRun,
  }) {
    final slot = staging?._slots.request();
    final updates = StreamController<JobProgress>.broadcast();
    ToolWorkStart observe(ToolWorkStart result) => switch (result) {
      ToolWorkReady(:final request) => ToolWorkReady(
        _ObservedRequest(request, (progress) {
          if (!updates.isClosed) updates.add(progress);
        }),
      ),
      ToolWorkRefused() => result,
    };
    final prepared = start.then((result) async {
      await slot;
      return beforeRun == null ? observe(result) : result;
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
    final ticket = ++_ticket;
    final updates = _worker.events.listen((event) {
      if (request is _ObservedRequest &&
          event is _Update &&
          event.ticket == ticket) {
        request.reportTo(event.progress);
      }
    });
    try {
      final active = _active = _worker.sendCancellable(
        ToolWorkRequest._tagged(request, ticket),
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
    _active?.cancel();
    await _worker.close();
  }
}
