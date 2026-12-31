/// Owns one live speech session and validates late recognition events.
library;

import 'dart:async';

import 'package:intentions/intentions.dart';
import 'package:speech_client/speech_client.dart';
import 'package:speech_protocol/speech_protocol.dart';

export 'package:speech_protocol/speech_protocol.dart';

@repository
class SpeechRepository {
  SpeechRepository(this._client);

  final SpeechClient _client;
  final _events = StreamController<SpeechEvent>.broadcast(sync: true);
  Stream<SpeechEvent> get events => _events.stream;
  StreamSubscription<SpeechEvent>? _subscription;
  int _session = 0;
  int _generation = 0;
  int? _finished;
  int? _reply;
  bool _muted = true;
  Future<SpeechOpenResult>? _starting;
  Future<SpeechCloseResult>? _stopping;
  Future<void> _controls = Future.value();

  Future<SpeechVerificationResult> verify(SpeechModels? models) =>
      _client.verify(models);

  Future<SpeechOpenResult> open(SpeechModels models, {bool muted = false}) {
    if (_subscription != null || _stopping != null || _events.isClosed) {
      return Future.value(
        const SpeechOpenFailed('Speech session unavailable.'),
      );
    }
    final session = ++_session;
    _muted = muted;
    _finished = null;
    _subscription = _client.events.listen(_onEvent);
    return _starting = _client
        .open(
          models,
          sessionId: session,
          generation: ++_generation,
          muted: muted,
        )
        .then((result) {
          if (_session != session) {
            return const SpeechOpenFailed('Call ended.');
          }
          if (result is! SpeechOpened || !result.handsFree) _muted = true;
          return result;
        });
  }

  void _onEvent(SpeechEvent event) {
    if (event.sessionId != _session || _subscription == null) return;
    switch (event) {
      case CaptureEvent():
        if (_muted || event.generation != _generation) return;
        if (event is UtteranceEvent && event.utteranceId <= (_finished ?? -1)) {
          return;
        }
        if (event is SpeechFinal) {
          _finished = event.utteranceId;
          if (event.text.trim().isEmpty) return;
        }
      case PlaybackEvent():
        if (event.replyId != _reply) return;
        if (event is! PlaybackStarted) _reply = null;
      case SpeechUnavailable():
        _muted = true;
        _generation++;
    }
    _events.add(event);
  }

  Future<MuteResult> setMuted({required bool muted}) {
    if (_subscription == null || _stopping != null) {
      return Future.value(const MuteFailed('Speech session closed.'));
    }
    _muted = true;
    _finished = null;
    final generation = ++_generation;
    final operation = _controls.then((_) async {
      if (_subscription == null) return const MuteFailed('Call ended.');
      final result = await _client.setMuted(
        muted: muted,
        generation: generation,
      );
      if (generation == _generation && result is MuteApplied) _muted = muted;
      return result;
    });
    _controls = operation.then<void>((_) {});
    return operation;
  }

  Future<SpeakResult> speak(int id, String text) async {
    if (_subscription == null || _stopping != null) {
      return const SpeakFailed('Speech session closed.');
    }
    final session = _session;
    _reply = id;
    final result = await _client.speak(id, text);
    if (session == _session && result is SpeakFailed && _reply == id) {
      _reply = null;
    }
    return result;
  }

  Future<InterruptResult> interrupt(int id) {
    if (id != _reply) return Future.value(const PlaybackStopped());
    _reply = null;
    return _client.interrupt(id);
  }

  Future<SpeechCloseResult> close() =>
      _stopping ??= _stop().whenComplete(() => _stopping = null);

  Future<SpeechCloseResult> _stop() async {
    final subscription = _subscription?.cancel();
    if (subscription == null) return const SpeechClosed();
    _subscription = null;
    _session++;
    _generation++;
    _muted = true;
    _reply = null;
    final starting = _starting;
    _starting = null;
    Object? failure;
    try {
      await Future.wait<void>([subscription, ?starting, _controls]);
    } on Object catch (error) {
      failure = error;
    }
    final result = await _client.close();
    if (failure == null || result is SpeechCloseFailed) return result;
    return SpeechCloseFailed(failure.toString());
  }

  Future<void> dispose() async {
    await close();
    await _events.close();
  }
}
