import 'dart:async';

import 'package:file/file.dart';
import 'package:local_server/src/model_engine.dart';
import 'package:local_server/src/model_index_reader.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:server_lifecycle/server_lifecycle.dart' show ProcessLock;
import 'package:tool_protocol/tool_protocol.dart';

part 'gpu_ledger.dart';

/// The model currently serving completions, with the index entry it was
/// loaded from.
final class HostedModel {
  const HostedModel({required this.entry, required this.model});

  final ModelIndexEntry entry;

  final LoadedModel model;
}

/// Holds at most one loaded model. Loads and unloads run one at a time, in
/// the order they were asked for, and a load always unloads the previous
/// model first so two never share memory. One that fails never holds up
/// the ones behind it.
final class ModelHost {
  ModelHost({
    required ModelEngine engine,
    required ModelIndexReader index,
    required GpuLedger gpu,
  }) : _engine = engine,
       _index = index,
       _gpu = gpu;

  final GpuLedger _gpu;
  GpuBlock? get gpuBlock => _reservation == null ? _gpu._abandoned : null;

  final ModelEngine _engine;
  final ModelIndexReader _index;
  final _statusChanges = StreamController<ModelStatus>.broadcast(sync: true);
  Future<void> _lane = Future.value();
  _HostState _state = const _Idle(ModelUnloaded());
  void Function()? _abandonLoad;
  var _disposed = false;

  ModelStatus get status => _state.status;

  Stream<ModelStatus> get statusChanges => _statusChanges.stream;

  HostedModel? get hosted => switch (_state) {
    _Serving(:final hosted) => hosted,
    _Idle() => null,
  };

  Future<ModelLoadOutcome> load(ModelLoadRequest request) =>
      _serially(() => _load(request));

  _Reservation? _reservation;

  /// The same model and leases remain assigned while admission is closed.
  Future<bool>? get admission => _reservation?.ready.future;

  Future<bool> unload() => _serially(() async {
    if (_reservation case final held? when !held.ready.isCompleted) {
      return false;
    }
    await _unload();
    return true;
  });

  /// Never implicitly reload a model when its owner disappears.
  Future<void> ownerLeft() => _serially(() async {
    if (_reservation != null) await _unload();
  });

  Future<GpuReply> control(GpuCommand command) => _serially(() async {
    if (_disposed) {
      return GpuRefused(id: command.id, message: 'The server is closing.');
    }
    return switch (command) {
      ReserveGpu() => _reserve(command),
      ReturnGpu() => _return(command),
      BindGpuCall() || ReleaseGpuCall() => _record(command),
      RecoverGpu(:final id, :final token) =>
        _reservation == null && _gpu._recover(token)
            ? GpuReturned(id: id)
            : GpuRefused(
                id: id,
                message: 'No matching abandoned reservation could be cleared.',
              ),
    };
  });

  GpuReply _record(GpuCommand command) {
    final id = command.id;
    final held = _reservation;
    if (held == null || held.id != id || held.ready.isCompleted) {
      return GpuRefused(id: id, message: 'No active reservation.');
    }
    final active = _gpu._reservation.identity;
    switch (command) {
      case BindGpuCall(:final identity) when active == null:
        if (_gpu._record(identity)) {
          return GpuCallRecorded(id: id, identity: identity, released: false);
        }
      case ReleaseGpuCall(:final identity) when active == identity:
        if (_gpu._record(null)) {
          return GpuCallRecorded(id: id, identity: identity, released: true);
        }
      default:
        return GpuRefused(id: id, message: 'GPU call mismatch.');
    }
    return held.failed('Could not persist GPU work.');
  }

  Future<GpuReply> _reserve(ReserveGpu command) async {
    final id = command.id;
    if (_reservation != null || command.maxSnapshotBytes < 1) {
      return GpuRefused(
        id: id,
        message: 'GPU busy or no snapshot memory available.',
      );
    }
    if (_gpu._blocked case final reason?) {
      return GpuRecoveryRequired(id: id, message: reason);
    }
    if (!_gpu._reserve()) {
      return GpuRefused(id: id, message: 'Could not save GPU reservation.');
    }
    final model = hosted?.model;
    final held = _reservation = _Reservation(id);
    if (model == null) return GpuReserved(id: id, snapshotBytes: 0);
    switch (await model.suspend(maxBytes: command.maxSnapshotBytes)) {
      case ModelEvicted(:final bytes):
        return GpuReserved(id: id, snapshotBytes: bytes);
      case EvictionRefused(:final message):
        _finishReservation(ready: true);
        return GpuRefused(id: id, message: message);
      case EvictionFailed(:final message):
        return held.failed(message);
    }
  }

  Future<GpuReply> _return(ReturnGpu command) async {
    final id = command.id;
    final held = _reservation;
    if (held == null || held.id != id) {
      return GpuRefused(id: id, message: 'No matching GPU reservation.');
    }
    if (!command.confirmed || _gpu._reservation.identity != null) {
      return held.failed(
        'GPU work may still be running. '
        'Verify the job before running bestie gpu recover.',
      );
    }
    if (hosted case final current?) {
      if (!_index.unchanged(current.entry)) {
        return held.failed('The model or projector changed while suspended.');
      }
      if (await current.model.restore() case RestoreFailed(:final message)) {
        return held.failed(message);
      }
    }
    if (!_finishReservation(ready: true)) {
      return GpuRecoveryRequired(
        id: id,
        message: 'Could not clear the GPU reservation.',
      );
    }
    return GpuReturned(id: id);
  }

  bool _finishReservation({required bool ready}) {
    final held = _reservation;
    _reservation = null;
    if (held == null) return true;
    final released = _gpu._reservation.identity == null && _gpu._release();
    if (!held.ready.isCompleted) held.ready.complete(ready);
    return released;
  }

  /// Abandons a load in flight, unloads the model, and stops reporting
  /// status. The load in flight and the loads still waiting their turn are
  /// interrupted.
  Future<void> dispose() async {
    _disposed = true;
    _abandonLoad?.call();
    await _serially(_unload);
    await _statusChanges.close();
  }

  Future<T> _serially<T>(Future<T> Function() operation) {
    final result = _lane.then((_) => operation());
    _lane = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  Future<ModelLoadOutcome> _load(ModelLoadRequest request) async {
    if (_reservation != null) {
      return _invalid('The GPU is reserved.');
    }
    if (_gpu._blocked case final reason?) return _invalid(reason);
    if (request.maxAgents < 1) {
      return _invalid('max_agents must be at least 1.');
    }
    if (request.contextCap case final cap? when cap < 1) {
      return _invalid('context_cap must be at least 1.');
    }
    if (_disposed) return const ModelLoadInterrupted();
    final ModelIndexEntry entry;
    switch (await _index.read()) {
      case final ModelIndexRead read:
        final found = read.entryFor(request.localId);
        if (found == null) return _unknownModel(request.localId);
        if (found.unavailableProjectorId != null ||
            found.projector != null && !found.profileId.supportsImagePrompts) {
          return _invalid(
            'The selected projector is missing or incompatible. '
            'Choose another projector or disable it.',
          );
        }
        if (found.identity != request.identity || !_index.unchanged(found)) {
          return _invalid(
            'The model, profile or projector changed. '
            'Rescan models and retry.',
          );
        }
        if (_disposed) return const ModelLoadInterrupted();
        entry = found;
      case ModelIndexMissing():
        return _unknownModel(request.localId);
      case ModelIndexMalformed(:final message):
        return ModelLoadRejected(
          reason: ModelLoadRejection.indexUnreadable,
          message: message,
        );
    }

    await _unload();
    if (_disposed) return const ModelLoadInterrupted();
    _publish(
      _Idle(
        ModelFitting(localId: entry.localId, projectorId: entry.projector?.id),
      ),
    );
    return _follow(
      entry,
      ModelEngineRequest(
        entry: entry,
        projectorPath: entry.projector?.file.path,
        maxAgents: request.maxAgents,
        contextCap: request.contextCap,
        kvCacheType: request.kvCacheType,
      ),
    );
  }

  /// Follows the engine's load until it settles or is abandoned.
  Future<ModelLoadOutcome> _follow(
    ModelIndexEntry entry,
    ModelEngineRequest request,
  ) {
    final outcome = Completer<ModelLoadOutcome>();
    late final StreamSubscription<ModelEngineEvent> events;
    void settle(ModelLoadOutcome Function() result) {
      if (outcome.isCompleted) return;
      _abandonLoad = null;
      unawaited(events.cancel());
      outcome.complete(result());
    }

    events = Stream.fromFuture(Future.sync(() => _engine.load(request)))
        .asyncExpand((events) => events)
        .listen(
          (event) => switch (event) {
            ModelEngineFitted() => _publish(
              _Idle(
                ModelLoading(
                  localId: entry.localId,
                  projectorId: entry.projector?.id,
                  progress: 0,
                ),
              ),
            ),
            ModelEngineProgressed(:final progress) => _progressed(
              entry,
              progress,
            ),
            ModelEngineLoaded(:final model) => settle(
              () => _ready(entry, model),
            ),
            ModelEngineFailed(:final reason) => settle(
              () => _failed(entry, reason),
            ),
          },
          onError: (Object error) => settle(() => _failed(entry, '$error')),
          onDone: () => settle(
            () => _failed(
              entry,
              'The engine stopped before the model loaded.',
            ),
          ),
        );
    _abandonLoad = () => settle(_interrupted);
    return outcome.future;
  }

  void _progressed(ModelIndexEntry entry, double progress) {
    if (_percent(progress) <= _percent(_loadingProgress)) return;
    _publish(
      _Idle(
        ModelLoading(
          localId: entry.localId,
          projectorId: entry.projector?.id,
          progress: progress,
        ),
      ),
    );
  }

  static ModelLoadOutcome _invalid(String message) => ModelLoadRejected(
    reason: ModelLoadRejection.invalidRequest,
    message: message,
  );

  ModelLoadOutcome _unknownModel(String localId) => ModelLoadRejected(
    reason: ModelLoadRejection.unknownModel,
    message: 'No installed model has the id $localId.',
  );

  ModelLoadOutcome _ready(ModelIndexEntry entry, LoadedModel model) {
    final ready = ModelReady(
      identity: entry.identity,
      contextSize: model.runtime.contextSize,
      maxAgents: model.runtime.maxAgents,
      deviceBytes: model.deviceBytes,
      placement: model.placement,
    );
    _publish(_Serving(ready, HostedModel(entry: entry, model: model)));
    return ModelLoadSucceeded(ready);
  }

  ModelLoadOutcome _interrupted() {
    _publish(const _Idle(ModelUnloaded()));
    return const ModelLoadInterrupted();
  }

  ModelLoadOutcome _failed(ModelIndexEntry entry, String reason) {
    _publish(_Idle(ModelFailed(identity: entry.identity, reason: reason)));
    return ModelLoadFailed(reason: reason);
  }

  Future<void> _unload() async {
    _finishReservation(ready: false);
    final hosted = this.hosted;
    if (hosted == null) return;
    _publish(const _Idle(ModelUnloaded()));
    await hosted.model.runtime.dispose();
    await hosted.model.unload();
  }

  double get _loadingProgress => switch (_state.status) {
    ModelLoading(:final progress) => progress,
    _ => 0,
  };

  /// Whole percent, so loading reports at most a hundred steps.
  static int _percent(double progress) => (progress * 100).floor();

  void _publish(_HostState state) {
    _state = state;
    if (!_statusChanges.isClosed) _statusChanges.add(state.status);
  }
}

final class _Reservation {
  _Reservation(this.id);
  final int id;
  final ready = Completer<bool>();

  GpuRecoveryRequired failed(String message) {
    if (!ready.isCompleted) ready.complete(false);
    return GpuRecoveryRequired(id: id, message: message);
  }
}

/// What the host holds, and the status it reports for it.
sealed class _HostState {
  const _HostState(this.status);

  final ModelStatus status;
}

/// No model serves completions: none is loaded, one is on its way, or the
/// last one failed.
final class _Idle extends _HostState {
  const _Idle(super.status);
}

final class _Serving extends _HostState {
  const _Serving(ModelReady super.status, this.hosted);

  final HostedModel hosted;
}

sealed class ModelLoadOutcome {
  const ModelLoadOutcome();
}

final class ModelLoadSucceeded extends ModelLoadOutcome {
  const ModelLoadSucceeded(this.ready);

  final ModelReady ready;
}

/// The load was refused before anything was unloaded.
final class ModelLoadRejected extends ModelLoadOutcome {
  const ModelLoadRejected({required this.reason, required this.message});

  final ModelLoadRejection reason;

  final String message;
}

enum ModelLoadRejection { invalidRequest, unknownModel, indexUnreadable }

/// The previous model was unloaded, but this one could not be loaded.
final class ModelLoadFailed extends ModelLoadOutcome {
  const ModelLoadFailed({required this.reason});

  final String reason;
}

/// The host shut down before the model loaded.
final class ModelLoadInterrupted extends ModelLoadOutcome {
  const ModelLoadInterrupted();
}
