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

/// Create a live session inside the owning isolate.
typedef OpenAudio =
    AudioLoop Function(SpeechConfiguration, Arena, IsolateEventSink);

/// All native state, including the arena, must originate in the worker.
final class SpeechHandler {
  /// Create the command dispatcher before spawning the worker isolate.
  SpeechHandler({OpenAudio? open, NativeSpeech native = const NativeSpeech()})
    : _create = open,
      _native = native;
  final OpenAudio? _create;
  final NativeSpeech _native;
  Timer? _timer;
  Arena? _arena;
  AudioLoop? _loop;

  /// Process one command between bounded batches of audio frames.
  FutureOr<Object> handle(
    SpeechRequest<Object> request,
    IsolateRequestContext context,
  ) {
    return switch (request) {
      Verify() => runFixture(request.configuration, _native),
      Open() => _start(request, context),
      Close() => _close(),
      Mute() =>
        _loop?.mute(request) ?? request.failed('Speech session closed.'),
      Speak() =>
        _loop?.speak(request) ?? request.failed('Speech session closed.'),
      Interrupt() =>
        _loop?.interrupt(request.replyId) ??
            request.failed('Speech session closed.'),
    };
  }

  SpeechOpenResult _start(Open request, IsolateRequestContext context) {
    try {
      final arena = _arena = Arena();
      final config = request.configuration;
      final loop = _loop = (_create ?? _open)(config, arena, context.events);
      _timer = Timer.periodic(const Duration(milliseconds: 5), (_) {
        try {
          loop.tick();
        } on Object catch (error) {
          context.events.emit(
            SpeechUnavailable(config.sessionId, error.toString()),
          );
          _close();
        }
      });
      return SpeechOpened(handsFree: loop.handsFree);
    } on Object catch (error) {
      _close();
      return request.failed(error.toString());
    }
  }

  SpeechCloseResult _close() {
    _timer?.cancel();
    _timer = null;
    _loop?.dispose();
    _loop = null;
    _arena?.releaseAll();
    _arena = null;
    return const SpeechClosed();
  }

  AudioLoop _open(
    SpeechConfiguration config,
    Arena arena,
    IsolateEventSink events,
  ) {
    final models = _native.models(config, arena);
    EchoFilter? echo;
    try {
      echo = _native.echo(config.webrtc, arena);
    } on Object {
      echo = null;
    }
    const allowHandsFree = bool.fromEnvironment('BESTIE_HANDS_FREE');
    final device = _native.device(
      config.miniaudio,
      arena,
      muted: config.muted || !allowHandsFree || echo == null,
    );
    final loop = AudioLoop(
      config,
      arena,
      events,
      device,
      models,
      echo?.process,
      allowHandsFree: allowHandsFree,
    );
    final error = device.start();
    if (error != 0) {
      throw StateError(
        'Could not start audio ($error). '
        'Check your microphone permission and devices.',
      );
    }
    return loop;
  }
}

/// Exercise local speech on a worker with synthetic microphone and speaker
/// buffers. Supplying all four model paths also verifies a spoken round trip.
/// Throws on a failed diagnostic. No hardware device is opened.
Future<void> verifySpeechRuntime({
  required String miniaudio,
  required String webrtc,
  required String nemo,
  String? asr,
  String? tts,
  String? codec,
  String? tokenizer,
  Future<SpeechWorker> Function() spawn = spawnSpeechWorker,
}) async {
  final paths = [asr, tts, codec, tokenizer].nonNulls.toList();
  if (paths.isNotEmpty && (paths.length != 4 || paths.any((s) => s.isEmpty))) {
    throw ArgumentError('A complete speech pack is required.');
  }
  final request = Verify(
    SpeechConfiguration(
      sessionId: 1,
      generation: 1,
      muted: true,
      miniaudio: miniaudio,
      webrtc: webrtc,
      nemo: nemo,
      asr: asr ?? '',
      tts: tts ?? '',
      codec: codec ?? '',
      tokenizer: tokenizer ?? '',
    ),
  );
  final worker = await spawn();
  try {
    final result = await worker.send(request);
    if (result case SpeechOpenFailed(:final reason)) throw StateError(reason);
  } finally {
    await worker.close();
  }
}
