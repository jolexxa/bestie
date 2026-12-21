import 'dart:async';

import 'package:built_in_server_client/built_in_server_client.dart';
import 'package:built_in_server_repository/src/models/built_in_server_status.dart';
import 'package:built_in_server_repository/src/models/gpu_access.dart';
import 'package:intentions/intentions.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:rxdart/rxdart.dart';

/// Owns this bestie's hold on the built-in inference server: starts and
/// stops it, says how it loads models, and reports what it is doing.
@repository
class BuiltInServerRepository {
  BuiltInServerRepository({
    required BuiltInServerClient client,
    required Stream<IndexPublicationResult> publications,
  }) : _client = client {
    _statusController = BehaviorSubject.seeded(_project());
    _subscriptions = [
      client.connectionChanges.listen((connection) {
        _connection = connection;
        _publish();
      }),
      client.modelStatusChanges.listen((model) {
        _model = model;
        _discardObsoleteFailure();
        _publish();
      }),
      publications.whereType<IndexPublished>().listen((publication) {
        _index = publication.index;
        if (_discardObsoleteFailure()) _publish();
      }),
      client.poolSnapshots.listen((pool) {
        _pool = pool;
        _publish();
      }),
    ];
  }

  final BuiltInServerClient _client;
  late final BehaviorSubject<BuiltInServerStatus> _statusController;
  late final List<StreamSubscription<Object>> _subscriptions;
  BuiltInServerConnection _connection = const BuiltInServerDisconnected();
  ModelStatus _model = const ModelUnloaded();
  PoolSnapshotEvent? _pool;
  ModelIndex? _index;

  /// What the server is doing, now and whenever it changes.
  Stream<BuiltInServerStatus> get statusStream => _statusController.stream;

  BuiltInServerStatus get status => _statusController.value;

  int _nextReservation = 0;
  final _reservation = BehaviorSubject<int?>.seeded(null);

  /// Includes requests still awaiting a grant or a return acknowledgement.
  bool get gpuBusy => _reservation.value != null;
  Stream<bool> get gpuBusyChanges => _reservation.map((id) => id != null);

  final _resumes = StreamController<ModelResume>.broadcast(sync: true);
  Stream<ModelResume> get resumes => _resumes.stream;

  Future<GpuAccess> reserveGpu({required int maxSnapshotBytes}) async {
    if (gpuBusy) return const GpuUnavailable('GPU reservation in progress.');
    final id = ++_nextReservation;
    _reservation.add(id);
    final reply = await _client
        .controlGpu(
          ReserveGpu(id: id, maxSnapshotBytes: maxSnapshotBytes),
        )
        .onError((error, _) => GpuRecoveryRequired(id: id, message: '$error'));
    if (reply is! GpuReserved) _reservation.add(null);
    return switch (reply) {
      GpuReserved(:final snapshotBytes) => GpuAcquired(
        id,
        evicted: snapshotBytes > 0,
      ),
      GpuRefused(:final message) => GpuUnavailable(message),
      GpuRecoveryRequired(:final message) => GpuUnavailable(
        'GPU reservation unconfirmed. Reload the local server. $message',
      ),
      GpuReturned() => const GpuUnavailable('The GPU was not reserved.'),
    };
  }

  Future<GpuRelease> returnGpu(
    GpuAcquired reservation, {
    bool confirmed = true,
  }) async {
    final id = reservation.id;
    if (reservation.evicted && confirmed) _resumes.add(ModelResumeStarted(id));
    final reply = await _client
        .controlGpu(
          ReturnGpu(id: id, confirmed: confirmed),
        )
        .onError((error, _) => GpuRecoveryRequired(id: id, message: '$error'));
    if (id == _reservation.value) _reservation.add(null);
    final result = switch (reply) {
      GpuReturned() => const GpuReleased(),
      GpuRefused(:final message) ||
      GpuRecoveryRequired(:final message) => GpuReleaseFailed(message),
      GpuReserved() => const GpuReleaseFailed('The GPU was not returned.'),
    };
    if (reservation.evicted) _resumes.add(ModelResumeFinished(id, result));
    return result;
  }

  /// Takes the server, finding or starting it first; the status says how
  /// that went.
  Future<void> start() => _client.attach();

  /// Unloads the model and lets the server go; a server left with nothing
  /// connected exits.
  Future<void> stop() => _client.release();

  /// Lets the server go and takes it again.
  Future<void> restart() async {
    await _client.release();
    await _client.attach();
  }

  /// Loads every model from now on the way [options] say.
  void configure(ModelLoadOptions options) => _client.configure(options);

  /// Lets the server go for good and closes every stream.
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _client.close();
    await _resumes.close();
    await _reservation.close();
    await _statusController.close();
  }

  bool _discardObsoleteFailure() {
    final index = _index;
    final failure = _model;
    if (index == null || failure is! ModelFailed) return false;
    for (final entry in index.models) {
      if (entry.localId == failure.localId &&
          entry.identity == failure.identity) {
        return false;
      }
    }
    _model = const ModelUnloaded();
    return true;
  }

  BuiltInServerStatus _project() =>
      BuiltInServerStatus.of(_connection, _model, _pool);

  void _publish() => _statusController.add(_project());
}
