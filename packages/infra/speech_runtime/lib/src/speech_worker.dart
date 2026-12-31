import 'dart:async';

import 'package:ffi/ffi.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:nemo_speech_dart/nemo_speech_dart.dart';
import 'package:ptts_dart/ptts_dart.dart';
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

/// All native state, including the arena, must originate in the worker.
final class SpeechHandler {
  /// Create the command dispatcher before spawning the worker isolate.
  SpeechHandler({NativeSpeech native = const NativeSpeech()})
    : _native = native;

  final NativeSpeech _native;
  _Session? _session;

  /// Process one command between bounded batches of audio frames.
  FutureOr<Object> handle(
    SpeechRequest<Object> request,
    IsolateRequestContext context,
  ) {
    final current = _session;
    final loop = current is _RunningAudio ? current.loop : null;
    return switch (request) {
      Verify() => runFixture(request, _native),
      Prepare() => _prepare(request),
      Attach() => _attach(request, context.events),
      Close() => _close(),
      Mute() => loop?.mute(request) ?? request.failed('Speech session closed.'),
      Speak() =>
        loop?.speak(request) ?? request.failed('Speech session closed.'),
      Interrupt() =>
        loop?.interrupt(request.replyId) ??
            request.failed('Speech session closed.'),
    };
  }

  PreparationResult _prepare(Prepare request) {
    if (_session != null) return request.failed('Speech is already open.');
    final arena = Arena();
    final config = request.configuration;
    try {
      final echo = _echoPolicy(config.libraries.webrtc, arena);
      _session = _Loaded(
        arena,
        config,
        _native.recognizer(config, arena),
        _native.synthesizer(config, arena),
        echo,
      );
      return Prepared(handsFree: echo.handsFree);
    } on Object catch (error) {
      arena.releaseAll();
      return request.failed(_failureMessage(error));
    }
  }

  SpeechOpenResult _attach(Attach request, IsolateEventSink events) {
    final loaded = _session;
    if (loaded is! _Loaded) return request.failed('Speech is not prepared.');
    final endpoint = request.endpoint;
    final config = loaded.config;
    try {
      final device = _native.attach(
        endpoint.adapterPath,
        loaded.arena,
        token: endpoint.token,
      );
      final loop = AudioLoop(
        config,
        loaded.arena,
        events,
        device,
        loaded.recognizer,
        loaded.synthesizer,
        loaded.echo,
        watchdog: Stopwatch(),
      );
      _session = _RunningAudio(
        loaded,
        loop,
        events,
        _close,
      );
      device.setMuted(muted: loaded.echo.startsMuted(config));
      return SpeechOpened(
        handsFree: loop.handsFree,
        inputName: endpoint.inputName,
        outputName: endpoint.outputName,
      );
    } on Object catch (error) {
      _close();
      return request.failed(_failureMessage(error));
    }
  }

  SpeechCloseResult _close() {
    final session = _session;
    _session = null;
    session?.dispose();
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
}

String _failureMessage(Object error) =>
    error is StateError ? error.message : error.toString();

sealed class _Session {
  void dispose();
}

final class _Loaded implements _Session {
  _Loaded(
    this.arena,
    this.config,
    this.recognizer,
    this.synthesizer,
    this.echo,
  );

  final Arena arena;
  final SpeechConfiguration config;
  final SpeechRecognizer recognizer;
  final SpeechSynthesizer synthesizer;
  final EchoPolicy echo;

  @override
  void dispose() => arena.releaseAll();
}

/// The pump consumes a dedicated endpoint while the hardware stays shared.
final class _RunningAudio implements _Session {
  _RunningAudio(this._loaded, this.loop, this._events, this._stop) {
    _timer = Timer.periodic(const Duration(milliseconds: 5), _tick);
  }

  final _Loaded _loaded;
  final AudioLoop loop;
  final IsolateEventSink _events;
  final void Function() _stop;
  late final Timer _timer;

  void _tick(Timer timer) {
    try {
      loop.tick();
    } on Object catch (error) {
      _events.emit(
        SpeechUnavailable(_loaded.config.sessionId, _failureMessage(error)),
      );
      _stop();
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    try {
      loop.dispose();
    } finally {
      _loaded.dispose();
    }
  }
}
