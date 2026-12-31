import 'dart:async';
import 'dart:io' show FileSystemException;

import 'package:audio_protocol/audio_protocol.dart';
import 'package:audio_runtime/src/commands.dart';
import 'package:audio_runtime/src/native_audio.dart';
import 'package:audio_runtime/src/playheads.dart';
import 'package:audio_runtime/src/routes.dart';
import 'package:ffi/ffi.dart';
import 'package:file/file.dart' show FileSystem;
import 'package:file/local.dart';
import 'package:isolate_worker/isolate_worker.dart';
import 'package:miniaudio_dart/miniaudio_dart.dart';

/// Synchronous worker dispatch keeps the arena and all its resources confined
/// to one isolate. The native output callback runs independently.
final class AudioHandler {
  /// No libraries, files or devices are opened by construction.
  AudioHandler({
    NativeAudio Function(String, Arena) open = NativeAudio.open,
    FileSystem files = const LocalFileSystem(),
  }) : _open = open,
       _files = files;

  final NativeAudio Function(String, Arena) _open;
  final FileSystem _files;
  _Engine? _engine;

  /// Handle one complete command before processing any further requests.
  Object handle(AudioCommand<Object> request, IsolateRequestContext context) {
    final engine = _engine;
    return switch (request) {
      Initialize() => _initialize(request, context.events),
      Shutdown() => _shutdown(SoundCompletion.stopped),
      _ when engine == null => request.failure,
      Preload(:final paths) => engine.preload(paths),
      PrepareOutput() => engine.prepare(request.request),
      Play() => engine.play(request),
      Control() => engine.control(request),
      Check() => engine.routes.check(),
      Connect() => engine.connect(request),
      Disconnect(:final lease) => engine.disconnect(lease),
    };
  }

  AudioPreparationResult _initialize(
    Initialize request,
    IsolateEventSink events,
  ) {
    if (_engine != null) return AudioPreparationResult.ready;
    final arena = Arena();
    try {
      final audio = _open(request.library, arena);
      _engine = _Engine(
        audio,
        arena,
        _files,
        events,
        request.library,
        _shutdown,
      );
      return AudioPreparationResult.ready;
    } on Object {
      arena.releaseAll();
      return request.failure;
    }
  }

  bool _shutdown(SoundCompletion completion) {
    final engine = _engine;
    _engine = null;
    try {
      engine?.dispose(completion);
      return true;
    } on Object {
      return false;
    }
  }
}

sealed class _Asset {
  const _Asset();
}

final class _Loaded extends _Asset {
  const _Loaded();
}

final class _Unavailable extends _Asset {
  const _Unavailable(this.issue);
  final SoundIssue issue;
}

final class _Engine {
  _Engine(
    this._audio,
    this._arena,
    this._files,
    this._events,
    String adapterPath,
    this._shutdown,
  ) : routes = AudioRoutes(_audio.mixer, adapterPath),
      _tracks = Playheads(_audio.mixer, _events);

  final NativeAudio _audio;
  final IsolateEventSink _events;
  final void Function(SoundCompletion) _shutdown;
  final Arena _arena;
  final FileSystem _files;
  final _clips = <String, NativeClip>{};
  final AudioRoutes routes;
  final Playheads _tracks;
  Timer? _timer;

  _Asset _load(String path) {
    final cached = _clips[path];
    if (cached != null) return const _Loaded();
    try {
      final bytes = _files.file(path).readAsBytesSync();
      final clip = _audio.decode(bytes);
      if (clip == null) return const _Unavailable(SoundIssue.invalid);
      _clips[path] = clip;
      return const _Loaded();
    } on FileSystemException {
      return const _Unavailable(SoundIssue.missing);
    }
  }

  AudioPreparationResult preload(List<String> paths) {
    var result = AudioPreparationResult.ready;
    for (final path in paths) {
      if (_load(path) is _Unavailable) {
        result = AudioPreparationResult.incomplete;
      }
    }
    return result;
  }

  OutputReadiness prepare(Play command) {
    if (!(command.volume >= 0 && command.volume <= 1)) {
      return const Rejected(SoundIssue.invalid);
    }
    if (_audio.mixer.suppressed) return const Rejected(SoundIssue.suppressed);
    if (_load(command.path) case _Unavailable(:final issue)) {
      return Rejected(issue);
    }
    if (!routes.ensureOutput()) return command.failure;
    _monitor();
    return const OutputReady();
  }

  PlayReceipt play(Play command) {
    final clip = _clips[command.path];
    if (clip == null) return const Rejected(SoundIssue.missing);
    final result = _tracks.play(clip, command);
    if (!_reconcile()) return command.failure;
    return result;
  }

  PlaybackControlResult control(Control command) {
    final result = _tracks.control(command);
    if (!_reconcile()) return command.failure;
    return result;
  }

  DuplexOpenResult connect(Connect request) {
    final result = routes.connect(request.lease, handsFree: request.handsFree);
    _reconcile();
    return result;
  }

  bool disconnect(int lease) {
    routes.disconnect(lease);
    _reconcile();
    return true;
  }

  // The engine keeps its playheads when switching between output and duplex.
  bool _reconcile() {
    if (_tracks.audible && !routes.ensureOutput()) {
      _lost();
      return false;
    }
    _monitor();
    return true;
  }

  void _monitor() {
    if (routes.running) {
      _timer ??= Timer.periodic(const Duration(milliseconds: 20), _poll);
    } else {
      _stopPolling();
    }
  }

  void _poll(Timer timer) {
    try {
      if (!routes.healthy()) {
        _lost();
        return;
      }
      _tracks.poll();
      routes.drain(audible: _tracks.audible);
      if (!routes.running) _stopPolling();
    } on Object {
      _shutdown(SoundCompletion.failed);
      _events.emit(const EngineLost());
    }
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  void _lost() {
    _stopPolling();
    routes.idle();
    _tracks.finishAll(SoundCompletion.failed);
  }

  void dispose(SoundCompletion completion) {
    _stopPolling();
    try {
      routes.idle();
      _tracks.finishAll(completion);
    } finally {
      _arena.releaseAll();
    }
  }
}
