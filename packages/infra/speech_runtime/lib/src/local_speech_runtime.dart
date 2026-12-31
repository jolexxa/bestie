import 'dart:async';

import 'package:speech_protocol/speech_protocol.dart';
import 'package:speech_runtime/src/requests.dart';
import 'package:speech_runtime/src/speech_worker.dart';

/// Owns one worker for the duration of a call. Subscriptions survive hangup.
final class LocalSpeechRuntime implements SpeechRuntime {
  /// Creates an independent worker for each session or verification.
  LocalSpeechRuntime({
    Future<SpeechWorker> Function() spawn = spawnSpeechWorker,
  }) : _spawn = spawn;

  final Future<SpeechWorker> Function() _spawn;
  final _events = StreamController<SpeechEvent>.broadcast();
  _Connection? _connection;
  Future<void> _pending = Future.value();

  @override
  Stream<SpeechEvent> get events => _events.stream;

  Future<T> _enqueue<T extends Object>(
    SpeechRequest<T> request,
    Future<T> Function() run,
  ) {
    final next = _pending.then((_) async {
      try {
        return await run();
      } on Object catch (error) {
        return request.failed(error.toString());
      }
    });
    _pending = next.then<void>((_) {});
    return next;
  }

  Future<T> _send<T extends Object>(SpeechRequest<T> request) {
    return _enqueue(request, () async {
      final connection = _connection;
      if (connection == null || !connection.active) {
        return request.failed('Speech session closed.');
      }
      return connection.worker.send(request);
    });
  }

  @override
  Future<SpeechVerificationResult> verify(
    SpeechLibraries libraries,
    SpeechModels? models,
  ) async {
    if (models != null &&
        [
          models.asr,
          models.tts,
          models.voice,
        ].any((path) => path.trim().isEmpty)) {
      return const SpeechVerificationFailed(
        'A complete speech pack is required.',
      );
    }
    try {
      final worker = await _spawn();
      try {
        return await worker.send(Verify(libraries, models));
      } finally {
        await worker.close();
      }
    } on Object catch (error) {
      return SpeechVerificationFailed(error.toString());
    }
  }

  @override
  Future<SpeechOpenResult> open(SpeechConfiguration configuration) {
    final request = Open(configuration);
    return _enqueue(request, () async {
      if (_connection != null) return request.failed('Speech is already open.');
      final worker = await _spawn();
      final connection = _Connection(worker, configuration.sessionId, _events);
      try {
        final result = await connection.start(request);
        if (result is SpeechOpened) _connection = connection;
        return result;
      } finally {
        if (_connection == null) await connection.dispose();
      }
    });
  }

  @override
  Future<MuteResult> setMuted({required bool muted, required int generation}) =>
      _send(Mute(muted: muted, generation: generation));

  @override
  Future<SpeakResult> speak(
    int replyId,
    String text, {
    required String voice,
  }) => _send(Speak(replyId, text, voice: voice));

  @override
  Future<InterruptResult> interrupt(int replyId) => _send(Interrupt(replyId));

  @override
  Future<SpeechCloseResult> close() {
    const request = Close();
    return _enqueue(request, () async {
      final connection = _connection;
      _connection = null;
      if (connection == null) return const SpeechClosed();
      try {
        return await connection.stop();
      } finally {
        await connection.dispose();
      }
    });
  }
}

enum _TransportPhase { opening, active, lost, closing }

/// One event subscription belongs to one worker, even when the isolate exits
/// between requests.
final class _Connection {
  _Connection(this.worker, this._session, this._events);

  final SpeechWorker worker;
  final int _session;
  final Sink<SpeechEvent> _events;
  StreamSubscription<SpeechEvent>? _subscription;
  _TransportPhase _phase = _TransportPhase.opening;

  bool get active => _phase == _TransportPhase.active;

  Future<SpeechOpenResult> start(Open request) async {
    _subscription = worker.events.listen(
      _events.add,
      onDone: _exited,
    );
    final response = await worker.send(request);
    if (_phase == _TransportPhase.lost) {
      return request.failed('Speech worker exited during startup.');
    }
    if (response is SpeechOpened) _phase = _TransportPhase.active;
    return response;
  }

  void _exited() {
    switch (_phase) {
      case _TransportPhase.opening:
        _phase = _TransportPhase.lost;
      case _TransportPhase.active:
        _phase = _TransportPhase.lost;
        _events.add(SpeechUnavailable(_session, 'Speech worker exited.'));
      case _TransportPhase.lost:
      case _TransportPhase.closing:
        return;
    }
  }

  Future<SpeechCloseResult> stop() async {
    if (_phase == _TransportPhase.lost) return const SpeechClosed();
    _phase = _TransportPhase.closing;
    return worker.send(const Close());
  }

  Future<void> dispose() async {
    try {
      await _subscription?.cancel();
    } finally {
      await worker.close();
    }
  }
}
