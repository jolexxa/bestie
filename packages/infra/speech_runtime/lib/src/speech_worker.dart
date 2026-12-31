import 'dart:async';

import 'package:ffi/ffi.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:speech_protocol/speech_protocol.dart';
import 'package:speech_runtime/src/audio_loop.dart';
import 'package:speech_runtime/src/fixture.dart';
import 'package:speech_runtime/src/native_speech.dart';
import 'package:speech_runtime/src/requests.dart';

/// One session’s isolated audio transport.
abstract interface class SpeechWorker {
  /// Events arriving independently of command responses.
  Stream<SpeechEvent> get events;

  /// Submit one control and wait for its acknowledgement.
  Future<T> send<T extends Object>(SpeechRequest<T> request);

  /// Stop the transport after the session has closed.
  Future<void> close();
}

/// Start a new worker without opening any audio devices yet.
Future<SpeechWorker> spawnSpeechWorker({
  Future<IsolateSpawnResult<SpeechRequest<Object>, Object>> Function({
        required IsolateCommandHandler<SpeechRequest<Object>, Object>
        commandHandler,
        String? debugName,
      })
      spawn =
      IsolateWorker.spawn<SpeechRequest<Object>, Object>,
}) async {
  final result = await spawn(
    commandHandler: SpeechHandler().handle,
    debugName: 'local-speech',
  );
  return switch (result) {
    IsolateSpawnSucceeded(:final worker) => IsolateSpeechWorker(worker),
    IsolateSpawnFailed(:final message) => throw StateError(message),
  };
}

/// Typed transport backed by a Dart isolate.
class IsolateSpeechWorker implements SpeechWorker {
  /// Route unsolicited events separately from the control channel.
  IsolateSpeechWorker(this._worker);
  final IsolateWorker<SpeechRequest<Object>, Object> _worker;

  @override
  Stream<SpeechEvent> get events => _worker.events.cast<SpeechEvent>();

  @override
  Future<T> send<T extends Object>(SpeechRequest<T> request) async {
    final result = await _worker.send(request);
    return switch (result) {
      IsolateSucceeded(:final value) => value as T,
      IsolateFailed(:final message) => request.failed(message),
    };
  }

  @override
  Future<void> close() => _worker.close();
}

/// Preparing the native resources does not start capture.
sealed class AudioPreparation {
  const AudioPreparation();

  /// An initialized loop, ready to open the hardware.
  const factory AudioPreparation.ready(AudioLoop loop) = _AudioPrepared;
}

final class _AudioPrepared extends AudioPreparation {
  const _AudioPrepared(this.loop);

  final AudioLoop loop;
}

final class _AudioRefused extends AudioPreparation {
  const _AudioRefused(this.failure);

  final SpeechOpenFailed failure;
}

/// Allocate one call in its owning isolate.
typedef OpenAudio =
    AudioPreparation Function(SpeechConfiguration, Arena, IsolateEventSink);

/// All native state, including the arena, must originate in the worker.
final class SpeechHandler {
  /// Create the command dispatcher before spawning the worker isolate.
  SpeechHandler({OpenAudio? open, NativeSpeech native = const NativeSpeech()})
    : _create = open,
      _native = native;
  final OpenAudio? _create;
  final NativeSpeech _native;
  _RunningAudio? _audio;

  /// Process one command between bounded batches of audio frames.
  FutureOr<Object> handle(
    SpeechRequest<Object> request,
    IsolateRequestContext context,
  ) {
    return switch (request) {
      Verify() => runFixture(request, _native),
      Open() => _start(request, context),
      Close() => _close(),
      Mute() =>
        _audio?.loop.mute(request) ?? request.failed('Speech session closed.'),
      Speak() =>
        _audio?.loop.speak(request) ?? request.failed('Speech session closed.'),
      Interrupt() =>
        _audio?.loop.interrupt(request.replyId) ??
            request.failed('Speech session closed.'),
    };
  }

  SpeechOpenResult _start(Open request, IsolateRequestContext context) {
    if (_audio != null) return request.failed('Speech is already open.');
    final arena = Arena();
    try {
      final config = request.configuration;
      final prepare = _create ?? _open;
      switch (prepare(config, arena, context.events)) {
        case _AudioRefused(:final failure):
          return failure;
        case _AudioPrepared(:final loop):
          final result = loop.start();
          if (result is SpeechOpenFailed) {
            loop.dispose();
            return result;
          }
          _audio = _RunningAudio(
            arena,
            loop,
            config.sessionId,
            context.events,
            _close,
          );
          return result;
      }
    } on Object catch (error) {
      return request.failed(_failureMessage(error));
    } finally {
      if (_audio == null) arena.releaseAll();
    }
  }

  SpeechCloseResult _close() {
    final audio = _audio;
    _audio = null;
    audio?.dispose();
    return const SpeechClosed();
  }

  EchoPolicy _echoPolicy(String path, Arena arena) {
    try {
      final filter = _native.echo(path, arena);
      return EchoPolicy.filteredHandsFree(filter);
    } on Object {
      return const EchoPolicy.unfilteredTalk();
    }
  }

  AudioPreparation _open(
    SpeechConfiguration config,
    Arena arena,
    IsolateEventSink events,
  ) {
    final echo = _echoPolicy(config.libraries.webrtc, arena);
    final device = _native.device(
      config.libraries.miniaudio,
      arena,
      muted: echo.startsMuted(config),
    );
    if (device.microphoneBlocked) {
      return const _AudioRefused(MicrophoneBlocked());
    }
    return AudioPreparation.ready(
      AudioLoop(
        config,
        arena,
        events,
        device,
        _native.recognizer(config, arena),
        _native.synthesizer(config, arena),
        echo,
        watchdog: Stopwatch(),
      ),
    );
  }
}

String _failureMessage(Object error) =>
    error is StateError ? error.message : error.toString();

/// A session owns the device pump and the native allocations as a unit.
final class _RunningAudio {
  _RunningAudio(
    this._arena,
    this.loop,
    this._session,
    this._events,
    this._stop,
  ) {
    _timer = Timer.periodic(const Duration(milliseconds: 5), _tick);
  }

  final Arena _arena;
  final AudioLoop loop;
  final int _session;
  final IsolateEventSink _events;
  final void Function() _stop;
  late final Timer _timer;

  void _tick(Timer timer) {
    try {
      loop.tick();
    } on Object catch (error) {
      _events.emit(SpeechUnavailable(_session, _failureMessage(error)));
      _stop();
    }
  }

  void dispose() {
    _timer.cancel();
    try {
      loop.dispose();
    } finally {
      _arena.releaseAll();
    }
  }
}
