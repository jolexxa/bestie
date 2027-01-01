import 'dart:async';

import 'package:built_in_server_client/built_in_server_client.dart';
import 'package:built_in_server_repository/src/models/built_in_server_status.dart';
import 'package:built_in_server_repository/src/models/gpu_access.dart';
import 'package:intentions/intentions.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:rxdart/rxdart.dart';
import 'package:tool_protocol/tool_protocol.dart';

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
        if (connection case BuiltInServerAttached(:final gpuBlock)) {
          _reservation.add(
            gpuBlock == null ? null : const GpuUnavailable(_recover),
          );
        }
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
  static const _recover = 'Verify the previous job and run bestie gpu recover.';
  final _reservation = BehaviorSubject<GpuAccess?>.seeded(null);

  /// Includes requests still awaiting a grant or a return acknowledgement.
  bool get gpuBusy => _reservation.value != null;
  Stream<bool> get gpuBusyChanges =>
      _reservation.map((state) => state != null).distinct();

  final _resumes = StreamController<ModelResume>.broadcast(sync: true);
  Stream<ModelResume> get resumes => _resumes.stream;

  Future<GpuReply> _control(GpuCommand command) => _client
      .controlGpu(command)
      .onError(
        (error, _) => GpuRecoveryRequired(id: command.id, message: '$error'),
      );

  Future<GpuAccess> reserveGpu({required int maxSnapshotBytes}) async {
    if (_reservation.value case final pending?) {
      return pending is GpuUnavailable
          ? pending
          : const GpuUnavailable('The GPU is in use.');
    }
    final id = ++_nextReservation;
    final busy = GpuUnavailable('GPU reservation $id in progress.');
    _reservation.add(busy);
    final reply = await _control(
      ReserveGpu(id: id, maxSnapshotBytes: maxSnapshotBytes),
    );
    if (!identical(_reservation.value, busy)) {
      return const GpuUnavailable('Server changed during reservation.');
    }
    final result = switch (reply) {
      GpuReserved(:final snapshotBytes) => GpuAcquired(
        id,
        evicted: snapshotBytes > 0,
      ),
      GpuRefused(:final message) => GpuUnavailable(message),
      GpuRecoveryRequired(:final message) => GpuUnavailable(
        '$message $_recover',
      ),
      _ => const GpuUnavailable('The GPU was not reserved.'),
    };
    _reservation.add(reply is GpuRefused ? null : result);
    return result;
  }

  Future<bool> bindGpuCall(
    GpuAcquired reservation,
    ToolCallIdentity identity,
  ) =>
      _record(reservation, BindGpuCall(id: reservation.id, identity: identity));

  Future<bool> releaseGpuCall(
    GpuAcquired reservation,
    ToolCallIdentity identity,
  ) => _record(
    reservation,
    ReleaseGpuCall(id: reservation.id, identity: identity),
  );

  Future<bool> _record(GpuAcquired reservation, GpuCommand command) async =>
      identical(_reservation.value, reservation) &&
      await _control(command) is GpuCallRecorded &&
      identical(_reservation.value, reservation);

  Future<GpuRelease> returnGpu(
    GpuAcquired reservation, {
    bool confirmed = true,
  }) async {
    final id = reservation.id;
    if (!identical(_reservation.value, reservation)) {
      return const GpuReleaseFailed('No matching GPU reservation.');
    }
    if (reservation.evicted && confirmed) _resumes.add(ModelResumeStarted(id));
    final reply = await _control(ReturnGpu(id: id, confirmed: confirmed));
    final result = switch (reply) {
      GpuReturned() when confirmed => const GpuReleased(),
      GpuRefused(:final message) ||
      GpuRecoveryRequired(:final message) => GpuReleaseFailed(message),
      _ => const GpuReleaseFailed('The GPU was not returned.'),
    };
    if (identical(_reservation.value, reservation)) {
      _reservation.add(
        result is GpuReleased ? null : const GpuUnavailable(_recover),
      );
    }
    if (reservation.evicted) _resumes.add(ModelResumeFinished(id, result));
    return result;
  }

  Future<GpuRecovery> inspectGpu() async => switch (await _client.attach()) {
    BuiltInServerAttached(gpuBlock: final GpuHold hold) =>
      GpuVerificationNeeded(hold),
    BuiltInServerAttached(gpuBlock: GpuStateUnreadable(:final message)) =>
      GpuRecoveryFailed(message),
    BuiltInServerAttached() => const GpuRecoveryComplete(
      'No abandoned GPU reservation.',
    ),
    _ => const GpuRecoveryFailed(
      'Close other Bestie instances and check the local server.',
    ),
  };

  Future<GpuRecovery> recoverGpu(GpuVerificationNeeded verified) async {
    final current = _reservation.value;
    final reply = await _control(
      RecoverGpu(id: ++_nextReservation, token: verified.hold.token),
    );
    if (reply is! GpuReturned || !identical(_reservation.value, current)) {
      return const GpuRecoveryFailed('Could not confirm release.');
    }
    _reservation.add(null);
    return const GpuRecoveryComplete('GPU reservation released.');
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
