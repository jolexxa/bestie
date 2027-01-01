part of 'model_host.dart';

/// A single reservation, updated only under the server lock. A torn or
/// unreadable record must never look like an idle device.
final class GpuLedger {
  GpuLedger(
    this._file,
    this._mint, {
    ProcessLock? Function(String) acquire = ProcessLock.tryAcquire,
  }) : _acquire = acquire {
    try {
      final type = _file.fileSystem.typeSync(_file.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) return;
      if (type != FileSystemEntityType.file) {
        _block = const GpuStateUnreadable('Invalid GPU recovery file.');
        return;
      }
      final hold = GpuHoldMapper.fromJson(_file.readAsStringSync());
      if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(hold.token)) {
        _block = const GpuStateUnreadable('Invalid GPU reservation token.');
        return;
      }
      _block = hold;
      // A fresh server has no model to restore. A batch between calls has
      // already accounted for all its launches.
      if (hold.identity == null) _release();
    } on Object {
      _block = const GpuStateUnreadable('Could not read GPU recovery state.');
    }
  }

  final File _file;
  final String Function() _mint;
  GpuBlock? _block;

  final ProcessLock? Function(String) _acquire;

  ProcessLock? _claim() =>
      _acquire(_file.parent.childFile(bestieGpuLaunchLock).path);

  GpuBlock? get _abandoned {
    if (_block is! GpuHold) return _block;
    final lock = _claim();
    if (lock == null) {
      return const GpuStateUnreadable(
        'Close the original Bestie process before verifying GPU work.',
      );
    }
    lock.release();
    return _block;
  }

  bool _recover(String token) {
    if (_block case GpuHold(token: final key) when key == token) {
      final lock = _claim();
      if (lock == null) return false;
      try {
        return _release();
      } finally {
        lock.release();
      }
    }
    return false;
  }

  GpuHold get _reservation => _block! as GpuHold;
  String? get _blocked => switch (_block) {
    GpuStateUnreadable(:final message) => message,
    GpuHold() => 'GPU reserved. After owner exit, run bestie gpu recover.',
    null => null,
  };

  bool _reserve() => _save(GpuHold(token: _mint()));
  bool _record(ToolCallIdentity? identity) =>
      _save(GpuHold(token: _reservation.token, identity: identity));

  bool _save(GpuHold next) {
    try {
      _file.fileSystem.file('${_file.path}.${_mint()}')
        ..createSync(exclusive: true)
        ..writeAsStringSync(next.toJson(), flush: true)
        ..renameSync(_file.path);
      _block = next;
      return true;
    } on FileSystemException {
      return false;
    }
  }

  bool _release() {
    try {
      _file.deleteSync();
      _block = null;
      return true;
    } on FileSystemException {
      return false;
    }
  }
}
