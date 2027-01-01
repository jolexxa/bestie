part of 'model_host.dart';

/// A single reservation, updated only under the server lock. A torn or
/// unreadable record must never look like an idle device.
final class GpuLedger {
  GpuLedger(this._file, this._mint) {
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
