import 'dart:async';

import 'package:audio_protocol/audio_protocol.dart';
import 'package:speech_protocol/speech_protocol.dart';
import 'package:speech_runtime/src/requests.dart';
import 'package:speech_runtime/src/speech_worker.dart';

part 'connection.dart';

/// Isolated diagnostics without access to a live audio route.
base class SpeechVerifier {
  SpeechVerifier._(this._adapterPath, this._spawn);

  final String _adapterPath;

  final Future<SpeechWorker> Function() _spawn;

  /// Check the adapters and optionally exercise a full synthetic call.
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
        return await worker.send(Verify(_adapterPath, libraries, models));
      } finally {
        await worker.close();
      }
    } on Object catch (error) {
      return SpeechVerificationFailed(error.toString());
    }
  }
}

/// Owns a single live connection. Event listeners survive hangup.
final class LocalSpeechRuntime extends SpeechVerifier implements SpeechRuntime {
  /// Borrow a route only after the caller explicitly requests one.
  LocalSpeechRuntime({
    required DuplexPort audio,
    Future<SpeechWorker> Function() spawn = spawnSpeechWorker,
  }) : _audio = audio,
       super._(audio.adapterPath, spawn);

  /// Create a verifier with no live controls.
  static SpeechVerifier offline({
    required String adapterPath,
    Future<SpeechWorker> Function() spawn = spawnSpeechWorker,
  }) => SpeechVerifier._(adapterPath, spawn);

  final DuplexPort _audio;
  final _events = StreamController<SpeechEvent>.broadcast();
  _Connection? _connection;

  @override
  Stream<SpeechEvent> get events => _events.stream;

  @override
  Future<SpeechOpenResult> open(SpeechConfiguration configuration) async {
    if (_connection != null) {
      return const SpeechOpenFailed('Speech is already open.');
    }
    final DuplexLease lease;
    try {
      lease = _audio.reserve();
    } on Object catch (error) {
      return SpeechOpenFailed(error.toString());
    }
    final connection = _connection = _Connection(
      lease,
      configuration,
      _events,
    );
    final result = await connection.open(_spawn);
    if (result is SpeechOpenFailed) await _release(connection);
    return result;
  }

  Future<T> _send<T extends Object>(SpeechRequest<T> request) =>
      _connection?.send(request) ??
      Future.value(request.failed('Speech session closed.'));

  @override
  Future<MuteResult> setMuted({required bool muted, required int generation}) =>
      _send(Mute(muted: muted, generation: generation));

  @override
  Future<SpeakResult> speak(
    int replyId,
    String text, {
    required SpeechOutput output,
  }) => _send(Speak(replyId, text, output: output));

  @override
  Future<InterruptResult> interrupt(int replyId) => _send(Interrupt(replyId));

  @override
  Future<SpeechCloseResult> close() {
    final connection = _connection;
    if (connection == null) return Future.value(const SpeechClosed());
    return _release(connection);
  }

  Future<SpeechCloseResult> _release(_Connection connection) async {
    final result = await connection.close();
    if (identical(_connection, connection)) _connection = null;
    return result;
  }
}
