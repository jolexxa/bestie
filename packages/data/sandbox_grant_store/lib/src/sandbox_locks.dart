import 'package:file/file.dart';
import 'package:intentions/intentions.dart';

/// Byte zero serializes changes. Each session owns a separate random byte
/// for its lifetime. Windows releases both locks when their owner exits.
@dataSource
class SandboxLocks {
  const SandboxLocks(this.file);

  final File file;

  Future<SandboxLease> transaction() async {
    file.parent.createSync(recursive: true);
    final handle = file.openSync(mode: FileMode.append);
    try {
      await handle.lock(FileLock.blockingExclusive, 0, 1);
      return SandboxLease(handle);
    } on Object {
      handle.closeSync();
      rethrow;
    }
  }

  /// Only a sharing conflict proves another owner holds the lease.
  SandboxLease? trySession(int id) {
    if (id <= 0 || id >= 1 << 48) throw ArgumentError.value(id);
    final handle = file.openSync(mode: FileMode.append);
    try {
      handle.lockSync(FileLock.exclusive, id, id + 1);
      return SandboxLease(handle);
    } on FileSystemException catch (error) {
      handle.closeSync();
      if (error.osError?.errorCode == 33) return null;
      rethrow;
    }
  }
}

@model
class SandboxLease {
  SandboxLease(this._handle);
  final RandomAccessFile _handle;
  void release() => _handle.closeSync();
}
