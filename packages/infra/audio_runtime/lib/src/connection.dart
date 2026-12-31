part of 'local_audio_runtime.dart';

const _cancelled = SoundSkipped(SoundIssue.cancelled);

/// Track identifiers never survive a worker restart.
final class _Connection extends _Lifetime {
  _Connection(this._worker, this._disconnected) {
    _subscription = _worker.events.cast<AudioEvent>().listen(
      _event,
      onDone: _lost,
    );
  }

  final IsolateWorker<_Request, Object> _worker;
  final void Function(_Connection) _disconnected;
  late final StreamSubscription<AudioEvent> _subscription;
  Future<void> _admissions = Future.value();
  final _playing = <int, _Playback>{};
  Future<void>? _closing;

  Future<T> send<T extends Object>(AudioCommand<T> command) async {
    if (_closing != null) return command.failure;
    try {
      final result = await _worker.send(command);
      if (_closing != null) return command.failure;
      if (result case IsolateSucceeded(:final value)) return value as T;
    } on Object {
      // A failed transport cannot reliably address any of its playheads.
    }
    _lost();
    return command.failure;
  }

  // Only admissions are serialized. Existing tracks continue independently.
  Future<PlayResult> play(Play request, CancellationToken cancellation) {
    final result = _admissions.then((_) => _admit(request, cancellation));
    _admissions = result.then<void>((_) {});
    return result;
  }

  Future<PlayResult> _admit(
    Play request,
    CancellationToken cancellation,
  ) async {
    if (cancellation.isCancellationRequested) return _cancelled;
    final readiness = await send(PrepareOutput(request));
    if (cancellation.isCancellationRequested) return _cancelled;
    if (readiness case Rejected(:final issue)) return SoundSkipped(issue);
    switch (await send(request)) {
      case Rejected(:final issue):
        return SoundSkipped(issue);
      case Accepted(:final id, :final duration):
        if (_closing != null) return const SoundSkipped(SoundIssue.unavailable);
        final playback = _Playback(this, id, duration);
        _playing[id] = playback;
        if (cancellation.isCancellationRequested) {
          await playback.stop();
          return _cancelled;
        }
        return SoundStarted(playback);
    }
  }

  void _event(AudioEvent event) {
    switch (event) {
      case EngineLost():
        _lost();
      case Progress():
        _playing[event.id]?._update(event);
      case Finished():
        _playing.remove(event.id)?._update(event);
    }
  }

  void _lost() => unawaited(close(SoundCompletion.failed));

  Future<void> close([SoundCompletion completion = SoundCompletion.stopped]) {
    if (_closing case final closing?) return closing;
    final done = Completer<void>();
    _closing = done.future;
    for (final track in _playing.values) {
      track._finish(completion);
    }
    _playing.clear();
    done.complete(_shutdown());
    return done.future;
  }

  Future<void> _shutdown() async {
    try {
      await _subscription.cancel();
      await _worker.send(const Shutdown());
    } on Object {
      // The isolate may already have exited.
    } finally {
      await _worker.close();
      _disconnected(this);
    }
  }
}
