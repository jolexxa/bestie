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
  SpeechWorker? _worker;
  StreamSubscription<SpeechEvent>? _subscription;
  Future<void> _pending = Future.value();

  @override
  Stream<SpeechEvent> get events => _events.stream;

  Future<T> _send<T extends Object>(SpeechRequest<T> command) {
    final next = _pending.then((_) async {
      try {
        if (command case Open()) {
          if (_worker != null) return command.failed('Speech is already open.');
          final worker = _worker = await _spawn();
          _subscription = worker.events.listen(_events.add);
        }
        final worker = _worker;
        if (worker == null) {
          if (command is Close) return const SpeechClosed() as T;
          return command.failed('Speech session closed.');
        }
        final response = await worker.send(command);
        if (response is SpeechOpenFailed || command is Close) await _detach();
        return response;
      } on Object catch (error) {
        if (command is Open || command is Close) await _detach();
        return command.failed(error.toString());
      }
    });
    _pending = next.then<void>((_) {});
    return next;
  }

  Future<void> _detach() async {
    final worker = _worker;
    _worker = null;
    await _subscription?.cancel();
    _subscription = null;
    await worker?.close();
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
          models.codec,
          models.tokenizer,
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
  Future<SpeechOpenResult> open(SpeechConfiguration configuration) =>
      _send(Open(configuration));

  @override
  Future<MuteResult> setMuted({required bool muted, required int generation}) =>
      _send(Mute(muted: muted, generation: generation));

  @override
  Future<SpeakResult> speak(int replyId, String text) =>
      _send(Speak(replyId, text));

  @override
  Future<InterruptResult> interrupt(int replyId) => _send(Interrupt(replyId));

  @override
  Future<SpeechCloseResult> close() => _send(const Close());
}
