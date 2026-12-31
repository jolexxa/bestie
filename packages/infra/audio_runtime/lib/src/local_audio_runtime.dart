import 'dart:async';

import 'package:audio_protocol/audio_protocol.dart';
import 'package:audio_runtime/src/audio_handler.dart';
import 'package:audio_runtime/src/commands.dart';
import 'package:cancellation/cancellation.dart';
import 'package:isolate_worker/isolate_worker.dart';

part 'connection.dart';
part 'lease.dart';
part 'playback.dart';

typedef _Request = AudioCommand<Object>;

/// Inject a worker transport for platforms and tests.
typedef AudioWorkerSpawn =
    Future<IsolateSpawnResult<AudioCommand<Object>, Object>> Function({
      required IsolateCommandHandler<AudioCommand<Object>, Object>
      commandHandler,
      String? debugName,
    });

sealed class _Lifetime {
  const _Lifetime();
}

final class _Cold extends _Lifetime {
  const _Cold();
}

final class _Starting extends _Lifetime {
  final ready = Completer<_Connection?>();
}

final class _Disposed extends _Lifetime {
  final done = Completer<void>();
}

/// One worker per application. Output clients and a single duplex producer
/// share an engine while retaining independent lifetimes.
final class LocalAudioRuntime implements ClipOutput, DuplexPort {
  /// Load the resolved library in the worker at interactive startup.
  LocalAudioRuntime(
    this.adapterPath, {
    AudioWorkerSpawn spawn = IsolateWorker.spawn<_Request, Object>,
  }) : _spawn = spawn;

  @override
  final String adapterPath;
  final AudioWorkerSpawn _spawn;
  _Lifetime _state = const _Cold();
  _Lease? _lease;
  int _nextLease = 0;

  /// Warm the engine without touching input or output devices.
  Future<void> prepare() async {
    await _connect();
  }

  Future<_Connection?> _connect() {
    switch (_state) {
      case _Disposed():
        return Future.value();
      case final _Connection connection:
        return Future.value(connection);
      case _Starting(:final ready):
        return ready.future;
      case _Cold():
        final starting = _Starting();
        _state = starting;
        starting.ready.complete(_start(starting));
        return starting.ready.future;
    }
  }

  Future<_Connection?> _start(_Starting starting) async {
    try {
      final result = await _spawn(
        commandHandler: AudioHandler().handle,
        debugName: 'local-audio',
      );
      if (result is IsolateSpawnFailed) return null;
      final worker = (result as IsolateSpawnSucceeded<_Request, Object>).worker;
      final connection = _Connection(worker, _disconnected);
      if (_state == starting &&
          await connection.send(Initialize(adapterPath)) ==
              AudioPreparationResult.ready &&
          _state == starting) {
        _state = connection;
        return connection;
      }
      await connection.close();
      return null;
    } on Object {
      return null;
    } finally {
      if (_state == starting) _state = const _Cold();
    }
  }

  void _disconnected(_Connection connection) {
    if (_state == connection) _state = const _Cold();
  }

  @override
  Future<AudioPreparationResult> preload(List<String> paths) async {
    final request = Preload(List.unmodifiable(paths));
    final connection = await _connect();
    if (connection == null) return request.failure;
    return connection.send(request);
  }

  @override
  Future<PlayResult> play(
    String path, {
    bool loop = false,
    double volume = 1,
    CancellationToken cancellation = CancellationToken.none,
  }) async {
    if (cancellation.isCancellationRequested) return _cancelled;
    final connection = await _connect();
    if (cancellation.isCancellationRequested) return _cancelled;
    if (connection == null) return const SoundSkipped(SoundIssue.unavailable);
    return connection.play(
      Play(path, loop: loop, volume: volume),
      cancellation,
    );
  }

  @override
  DuplexLease reserve() {
    if (_lease != null || _state is _Disposed) return const _UnavailableLease();
    return _lease = _Lease(this, ++_nextLease);
  }

  /// Revoke capture before tearing down the engine and its clip storage.
  Future<void> dispose() {
    final previous = _state;
    if (previous is _Disposed) return previous.done.future;
    final disposed = _Disposed();
    _state = disposed;
    disposed.done.complete(_shutdown(previous));
    return disposed.done.future;
  }

  Future<void> _shutdown(_Lifetime previous) async {
    await _lease?.close();
    switch (previous) {
      case _Starting(:final ready):
        await ready.future;
      case final _Connection connection:
        await connection.close();
      case _Cold() || _Disposed():
        break;
    }
  }
}
