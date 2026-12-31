part of 'local_audio_runtime.dart';

const _unavailable = DuplexFailed(AudioCheck.unavailable);

final class _UnavailableLease implements DuplexLease {
  const _UnavailableLease();

  @override
  Future<AudioCheck> check() async => AudioCheck.unavailable;

  @override
  Future<DuplexOpenResult> open({required bool handsFree}) async =>
      _unavailable;

  @override
  Future<void> close() async {}
}

sealed class _LeaseState {
  const _LeaseState();
}

final class _Reserved extends _LeaseState {
  const _Reserved();
}

final class _Activating extends _LeaseState {
  const _Activating();
}

final class _Submitted extends _LeaseState {
  const _Submitted(this.connection);
  final _Connection connection;
}

final class _Released extends _LeaseState {
  final done = Completer<void>();
}

final class _Lease implements DuplexLease {
  _Lease(this._owner, this._id);

  final LocalAudioRuntime _owner;
  final int _id;
  _LeaseState _phase = const _Reserved();

  @override
  Future<AudioCheck> check() async {
    if (_phase is! _Reserved) return AudioCheck.unavailable;
    final connection = await _owner._connect();
    if (_phase is! _Reserved || connection == null) {
      return AudioCheck.unavailable;
    }
    final result = await connection.send(const Check());
    return _phase is _Reserved ? result : AudioCheck.unavailable;
  }

  @override
  Future<DuplexOpenResult> open({required bool handsFree}) async {
    if (_phase is! _Reserved) return _unavailable;
    _phase = const _Activating();
    final connection = await _owner._connect();
    if (_phase is! _Activating || connection == null) return _unavailable;
    // A queued file load or output change must finish before we commit capture.
    final checked = await connection.send(const Check());
    if (_phase is! _Activating) return _unavailable;
    if (checked != AudioCheck.available) return DuplexFailed(checked);
    _phase = _Submitted(connection);
    final result = await connection.send(Connect(_id, handsFree: handsFree));
    return _phase is _Submitted ? result : _unavailable;
  }

  @override
  Future<void> close() {
    final previous = _phase;
    if (previous is _Released) return previous.done.future;
    final released = _Released();
    _phase = released;
    released.done.complete(_release(previous));
    return released.done.future;
  }

  Future<void> _release(_LeaseState previous) async {
    try {
      if (previous case _Submitted(:final connection)) {
        final released = await connection.send(Disconnect(_id));
        if (!released) await connection.close(SoundCompletion.failed);
      }
    } finally {
      _owner._lease = null;
    }
  }
}
