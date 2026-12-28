import 'dart:async';
import 'dart:collection';

abstract interface class Worker<I, O> {
  Future<O> run(I request);
  Future<void> terminate();
}

sealed class WorkerStart<I, O> {
  const WorkerStart();
}

final class WorkerReady<I, O> extends WorkerStart<I, O> {
  const WorkerReady(this.worker);
  final Worker<I, O> worker;
}

final class WorkerUnavailable<I, O> extends WorkerStart<I, O> {
  const WorkerUnavailable(this.message);
  final String message;
}

sealed class WorkStart<I> {
  const WorkStart();
}

final class WorkReady<I> extends WorkStart<I> {
  const WorkReady(this.request);
  final I request;
}

final class WorkRefused<I> extends WorkStart<I> {
  const WorkRefused(this.message);
  final String message;
}

abstract interface class Work<O> {
  Future<O> get settled;
  O? get outcome;
  void stop();
}

/// Calls enter their lane before preparation so a slow first request cannot
/// be overtaken by a faster one for the same resource.
final class WorkerPool<I extends Object, O extends Object> {
  WorkerPool({
    required Future<WorkerStart<I, O>> Function() spawnWorker,
    required int size,
    required O Function(String message) failure,
    required O cancelled,
  }) : _spawn = spawnWorker,
       _size = size,
       _failure = failure,
       _cancelled = cancelled;

  final Future<WorkerStart<I, O>> Function() _spawn;
  final O Function(String message) _failure;
  final O _cancelled;
  final _idle = <Worker<I, O>>[];
  final _waiting = Queue<_Pending<I, O>>();
  final _running = <_Pending<I, O>>{};
  final _cleanup = <Future<void>>{};
  Future<void>? _closing;
  int _size;

  int get size => _size;
  set size(int value) {
    if (_closing != null || value == _size) return;
    _size = value;
    while (_idle.isNotEmpty && _running.length + _idle.length > _size) {
      _retire(_idle.removeLast());
    }
    _pump();
  }

  Work<O> run(
    Future<WorkStart<I>> start, {
    String? lane,
    Future<WorkStart<I>> Function()? beforeRun,
  }) {
    final pending = _Pending<I, O>(lane, _stop, beforeRun);
    if (_closing != null) {
      pending.complete(_failure('The worker pool is shutting down.'));
    } else {
      _waiting.add(pending);
    }
    unawaited(_prepare(pending, start));
    return pending;
  }

  Future<void> _prepare(
    _Pending<I, O> pending,
    Future<WorkStart<I>> start,
  ) async {
    try {
      final result = await start;
      if (pending.done) return;
      switch (result) {
        case WorkReady(:final request):
          pending.request = request;
        case WorkRefused(:final message):
          _waiting.remove(pending);
          pending.complete(_failure(message));
      }
    } on Object catch (error) {
      if (pending.done) return;
      _waiting.remove(pending);
      pending.complete(_failure('$error'));
    }
    _pump();
  }

  void _pump() {
    if (_closing != null) return;
    final lanes = {for (final call in _running) ?call.lane};
    for (final pending in [..._waiting]) {
      final lane = pending.lane;
      if (lane != null && !lanes.add(lane)) continue;
      final request = pending.request;
      if (request == null) continue;
      if (_running.length >= _size) return;
      _waiting.remove(pending);
      _running.add(pending);
      if (_idle.isEmpty) {
        _track(_start(pending, request));
      } else {
        _dispatch(pending, request, _idle.removeLast());
      }
    }
  }

  Future<void> _start(_Pending<I, O> pending, I request) async {
    try {
      switch (await _spawn()) {
        case WorkerReady(:final worker):
          if (pending.done) {
            _release(pending, worker);
          } else {
            _dispatch(pending, request, worker);
          }
          return;
        case WorkerUnavailable(:final message):
          pending.complete(_failure(message));
      }
    } on Object catch (error) {
      pending.complete(_failure('$error'));
    }
    _running.remove(pending);
    _pump();
  }

  void _dispatch(_Pending<I, O> pending, I request, Worker<I, O> worker) {
    pending.worker = worker;
    unawaited(_run(pending, request, worker));
  }

  Future<void> _run(
    _Pending<I, O> pending,
    I request,
    Worker<I, O> worker,
  ) async {
    try {
      final prepare = pending.beforeRun;
      var input = request;
      if (prepare != null) {
        final decision = await prepare();
        if (pending.done) return;
        switch (decision) {
          case WorkRefused(:final message):
            pending.complete(_failure(message));
            _release(pending, worker);
            return;
          case WorkReady(:final request):
            input = request;
        }
      }
      final value = await worker.run(input);
      if (pending.done) return;
      pending.complete(value);
      _release(pending, worker);
    } on Object catch (error) {
      if (pending.done) return;
      pending.complete(_failure('$error'));
      _retire(worker, pending);
    }
  }

  void _release(_Pending<I, O> pending, Worker<I, O> worker) {
    _running.remove(pending);
    if (_closing != null || _running.length + _idle.length >= _size) {
      _retire(worker);
    } else {
      _idle.add(worker);
    }
    _pump();
  }

  void _stop(_Pending<I, O> pending) {
    if (pending.done) return;
    pending.complete(_cancelled);
    _waiting.remove(pending);
    if (pending.worker case final worker?) {
      _retire(worker, pending);
    }
    _pump();
  }

  void _retire(Worker<I, O> worker, [_Pending<I, O>? pending]) {
    _track(
      worker.terminate().whenComplete(() {
        if (pending != null) {
          _running.remove(pending);
          _pump();
        }
      }),
    );
  }

  void _track(Future<void> task) {
    _cleanup.add(task);
    unawaited(task.whenComplete(() => _cleanup.remove(task)));
  }

  Future<void> close() => _closing ??= Future.microtask(_close);

  Future<void> _close() async {
    [..._waiting, ..._running].forEach(_stop);
    _idle.forEach(_retire);
    _idle.clear();
    while (_cleanup.isNotEmpty) {
      await Future.wait([..._cleanup]);
    }
  }
}

final class _Pending<I, O> implements Work<O> {
  _Pending(this.lane, this._stop, this.beforeRun);

  final Future<WorkStart<I>> Function()? beforeRun;

  final String? lane;
  final void Function(_Pending<I, O>) _stop;
  final _answer = Completer<O>();
  Worker<I, O>? worker;
  I? request;
  O? _outcome;

  bool get done => _answer.isCompleted;

  @override
  O? get outcome => _outcome;

  @override
  Future<O> get settled => _answer.future;

  @override
  void stop() => _stop(this);

  void complete(O value) {
    if (done) return;
    _outcome = value;
    _answer.complete(value);
  }
}
