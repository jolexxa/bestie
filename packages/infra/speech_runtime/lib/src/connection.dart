part of 'local_speech_runtime.dart';

sealed class _Phase {
  const _Phase();
}

final class _Opening extends _Phase {
  const _Opening();
}

final class _Active extends _Phase {
  const _Active(this.worker);
  final SpeechWorker worker;
}

final class _Closing extends _Phase {
  final result = Completer<SpeechCloseResult>();
}

/// One lease covers preflight, model loading, activation and all later turns.
final class _Connection {
  _Connection(this._lease, this._config, this._events);

  final DuplexLease _lease;
  final SpeechConfiguration _config;
  final Sink<SpeechEvent> _events;
  _Phase _phase = const _Opening();
  SpeechWorker? _worker;
  StreamSubscription<SpeechEvent>? _subscription;
  Future<void> _pending = Future.value();

  Future<SpeechOpenResult> open(Future<SpeechWorker> Function() spawn) {
    final result = _open(spawn);
    _pending = result.then<void>((_) {});
    return result;
  }

  static const _cancelled = SpeechOpenFailed('Call ended during startup.');

  SpeechOpenFailed _failure(AudioCheck reason) {
    if (reason == AudioCheck.blocked) return const MicrophoneBlocked();
    return const SpeechOpenFailed(
      'Could not start audio. Check your microphone permission and devices.',
    );
  }

  Future<SpeechOpenResult> _open(Future<SpeechWorker> Function() spawn) async {
    try {
      final permission = await _lease.check();
      if (_phase is! _Opening) return _cancelled;
      if (permission != AudioCheck.available) return _failure(permission);

      final worker = _worker = await spawn();
      if (_phase is! _Opening) return _cancelled;
      _subscription = worker.events.listen(_receive, onDone: _exited);
      final prepared = await worker.send(Prepare(_config));
      if (_phase is! _Opening) return _cancelled;
      final DuplexOpenResult route;
      switch (prepared) {
        case PreparationFailed(:final reason):
          return SpeechOpenFailed(reason);
        case Prepared(:final handsFree):
          route = await _lease.open(handsFree: handsFree);
      }
      if (_phase is! _Opening) return _cancelled;
      final SpeechOpenResult response;
      switch (route) {
        case DuplexFailed(:final reason):
          return _failure(reason);
        case DuplexOpened():
          response = await worker.send(Attach(route));
      }
      if (_phase is! _Opening) return _cancelled;
      if (response is SpeechOpened) _phase = _Active(worker);
      return response;
    } on Object catch (error) {
      return SpeechOpenFailed(error.toString());
    }
  }

  void _receive(SpeechEvent event) {
    if (_phase is _Active) _events.add(event);
    if (event is SpeechUnavailable) unawaited(close());
  }

  void _exited() {
    if (_phase is _Active) {
      _events.add(
        SpeechUnavailable(_config.sessionId, 'Speech worker exited.'),
      );
    }
    unawaited(close(exited: true));
  }

  Future<T> send<T extends Object>(SpeechRequest<T> request) {
    final next = _pending.then<T>((_) async {
      final phase = _phase;
      if (phase is! _Active) return request.failed('Speech session closed.');
      try {
        return await phase.worker.send(request);
      } on Object catch (error) {
        return request.failed(error.toString());
      }
    });
    _pending = next.then<void>((_) {});
    return next;
  }

  Future<SpeechCloseResult> close({bool exited = false}) {
    final current = _phase;
    if (current is _Closing) return current.result.future;
    final closing = _Closing();
    _phase = closing;
    closing.result.complete(_stop(exited: exited));
    return closing.result.future;
  }

  Future<SpeechCloseResult> _stop({required bool exited}) async {
    // Revoke capture before waiting for any outstanding worker response.
    try {
      late SpeechCloseResult result;
      await Future.wait<void>([
        Future.sync(_lease.close),
        _drain(exited: exited).then<void>((value) => result = value),
      ]);
      return result;
    } on Object catch (error) {
      return SpeechCloseFailed(error.toString());
    }
  }

  Future<SpeechCloseResult> _drain({required bool exited}) async {
    await _pending;
    final worker = _worker;
    if (worker == null) return const SpeechClosed();
    try {
      if (exited) return const SpeechClosed();
      return await worker.send(const Close());
    } finally {
      try {
        await _subscription?.cancel();
      } finally {
        await worker.close();
      }
    }
  }
}
