part of '../speech_repository.dart';

@model
sealed class SpeechAcquisition {
  const SpeechAcquisition();
}

@model
final class SpeechRefused extends SpeechAcquisition {
  const SpeechRefused(this.reason);
  final String reason;
}

@model
final class SpeechAcquired extends SpeechAcquisition {
  const SpeechAcquired(this.session);
  final SpeechSession session;
}

/// A handle is valid for one connection, including its startup and teardown.
@model
abstract interface class SpeechSession {
  SpeechSessionState get state;
  Stream<SpeechSessionState> get stream;
  Stream<SpeechEvent> get events;

  Future<SpeechOpenResult> open(SpeechModels models, {bool muted = false});
  Future<MuteResult> setMuted({required bool muted});
  Future<SpeakResult> speak(int id, String text, {required String voice});
  Future<InterruptResult> interrupt(int id);
  Future<SpeechCloseResult> close();
}

@PartOf(SpeechRepository)
final class _DeviceSession implements SpeechSession {
  _DeviceSession(this._client, this._id) {
    _logic.start();
    _subscription = _client.events.listen(_onEvent);
    _binding = _logic.bind()
      ..onState<_State>((next) => _states.add(next.phase));
  }

  final SpeechClient _client;
  final int _id;
  final _logic = _SessionLogic();
  late final LogicBlockBinding<_State> _binding;
  final _states = StreamController<SpeechSessionState>.broadcast();
  final _events = StreamController<SpeechEvent>.broadcast(sync: true);
  late final StreamSubscription<SpeechEvent> _subscription;
  int _generation = 1;
  Future<void> _controls = Future.value();
  _Playback _playback = const _Silent();

  _State? get _current => _logic.isDisposed ? null : _logic.value;

  @override
  SpeechSessionState get state =>
      _logic.isDisposed ? SpeechSessionState.closed : _logic.value.phase;

  @override
  Stream<SpeechSessionState> get stream => _states.stream;

  @override
  Stream<SpeechEvent> get events => _events.stream;

  @override
  Future<SpeechOpenResult> open(SpeechModels models, {bool muted = false}) {
    if (_current is! _Reserved) {
      return Future.value(const SpeechOpenFailed('Session already used.'));
    }
    _logic.input(const _Open());
    final opening = _logic.opening;
    opening.result.complete(_start(models, muted: muted));
    return opening.result.future;
  }

  Future<SpeechOpenResult> _start(
    SpeechModels models, {
    required bool muted,
  }) async {
    final SpeechOpenResult result;
    try {
      result = await _client.open(
        models,
        sessionId: _id,
        generation: _generation,
        muted: muted,
      );
    } on Object catch (error) {
      if (_current is _Opening) _logic.input(const _Lost());
      return SpeechOpenFailed(error.toString());
    }
    if (_current is! _Opening) return const SpeechOpenFailed('Call ended.');
    switch (result) {
      case SpeechOpened(:final handsFree):
        _logic.input(_Ready(muted: muted || !handsFree));
      case SpeechOpenFailed():
        _logic.input(const _Lost());
    }
    return result;
  }

  void _onEvent(SpeechEvent event) {
    final current = _current;
    if (event.sessionId != _id || current is! _Attached) return;
    switch (event) {
      case CaptureEvent():
        if (current is! _Listening ||
            event.generation != _generation ||
            !current.accepts(event)) {
          return;
        }
      case PlaybackEvent():
        if (!_playback.matches(event.replyId)) return;
        _playback = event is PlaybackStarted
            ? _Playing(event.replyId)
            : const _Silent();
      case SpeechUnavailable():
        _logic.input(const _Lost());
        _playback = const _Silent();
    }
    _events.add(event);
  }

  @override
  Future<MuteResult> setMuted({required bool muted}) {
    if (_current is! _Online) {
      return Future.value(const MuteFailed('Microphone unavailable.'));
    }
    _logic.input(const _ChangeMicrophone());
    final generation = ++_generation;
    final operation = _controls.then((_) async {
      if (_current is! _Changing) return const MuteFailed('Call ended.');
      final result = await _client.setMuted(
        muted: muted,
        generation: generation,
      );
      if (_current is _Changing && generation == _generation) {
        _logic.input(_Ready(muted: muted || result is MuteFailed));
      }
      return result;
    });
    _controls = operation.then<void>((_) {});
    return operation;
  }

  @override
  Future<SpeakResult> speak(
    int id,
    String text, {
    required String voice,
  }) async {
    if (_current is! _Online) return const SpeakFailed('Speech unavailable.');
    final reply = _playback = _Queued(id);
    final result = await _client.speak(id, text, voice: voice);
    if (result is SpeakFailed && _playback == reply) {
      _playback = const _Silent();
    }
    return result;
  }

  @override
  Future<InterruptResult> interrupt(int id) {
    if (!_playback.matches(id)) return Future.value(const PlaybackStopped());
    _playback = const _Silent();
    return _client.interrupt(id);
  }

  @override
  Future<SpeechCloseResult> close() {
    final previous = _current;
    final closing = _logic.closing.result;
    if (previous is _Owned) {
      _logic.input(const _Close());
      _playback = const _Silent();
      closing.complete(_stop(previous));
    }
    return closing.future;
  }

  Future<SpeechCloseResult> _stop(_State previous) async {
    try {
      if (previous is _Reserved) {
        await _subscription.cancel();
        return const SpeechClosed();
      }
      Object? failure;
      try {
        await Future.wait<void>([
          Future.sync(() => _subscription.cancel()),
          _logic.opening.result.future,
          _controls,
        ]);
      } on Object catch (error) {
        failure = error;
      }
      final result = await _client.close();
      if (failure == null || result is SpeechCloseFailed) return result;
      return SpeechCloseFailed(failure.toString());
    } on Object catch (error) {
      return SpeechCloseFailed(error.toString());
    } finally {
      _binding.dispose();
      _logic.dispose();
      _states.add(SpeechSessionState.closed);
      unawaited(_states.close());
      unawaited(_events.close());
    }
  }
}

@model
sealed class _Playback {
  const _Playback();
  bool matches(int id);
}

@model
final class _Silent extends _Playback {
  const _Silent();
  @override
  bool matches(int id) => false;
}

@model
sealed class _Reply extends _Playback {
  const _Reply(this.id);
  final int id;
  @override
  bool matches(int id) => id == this.id;
}

@model
final class _Queued extends _Reply {
  const _Queued(super.id);
}

@model
final class _Playing extends _Reply {
  const _Playing(super.id);
}
