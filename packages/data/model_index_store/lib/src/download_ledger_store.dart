import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:intentions/intentions.dart';
import 'package:json_file/json_file.dart';
import 'package:model_index_store/src/download_ledger.dart';
import 'package:model_index_store/src/store_result.dart';

/// The download ledger at [path], which lets downloads outlive the app and
/// remembers where each downloaded model came from.
///
/// One process at a time should change it: [lock] takes an advisory lock on
/// a file beside it, held until [unlock].
@dataSource
class DownloadLedgerStore {
  DownloadLedgerStore({
    required this.path,
    FileSystem fileSystem = const LocalFileSystem(),
  }) : _fileSystem = fileSystem;

  final String path;
  final FileSystem _fileSystem;
  RandomAccessFile? _lock;

  String get lockPath => _fileSystem.path.join(
    _fileSystem.path.dirname(path),
    DownloadLedger.lockFileName,
  );

  Future<StoreReadResult<DownloadLedger>> read() =>
      readJsonFile(_fileSystem, path, DownloadLedgerMapper.fromJson);

  Future<StoreWriteResult> write(DownloadLedger ledger) =>
      writeJsonFile(_fileSystem, path, ledger.toMap());

  /// Moves the ledger to `<path>.corrupt-<at>`, keeping it for a person to
  /// look at while a fresh ledger takes its place.
  Future<StoreSetAsideResult> setAside(DateTime at) async {
    final stamp = at.toUtc().toIso8601String().replaceAll(':', '-');
    try {
      final moved = await _fileSystem.file(path).rename('$path.corrupt-$stamp');
      return StoreSetAside(moved.path);
    } on FileSystemException catch (error) {
      return StoreSetAsideFailed('${error.message}: $path');
    }
  }

  /// Takes the lock without waiting for it. Locking again while holding it
  /// changes nothing.
  Future<LedgerLockResult> lock() async {
    if (_lock != null) return const LedgerLockAcquired();
    final RandomAccessFile file;
    try {
      final lockFile = _fileSystem.file(lockPath);
      await lockFile.parent.create(recursive: true);
      file = await lockFile.open(mode: FileMode.append);
    } on FileSystemException catch (error) {
      return LedgerLockFailed('${error.message}: $lockPath');
    }
    try {
      _lock = await file.lock();
      return const LedgerLockAcquired();
    } on FileSystemException catch (error) {
      await file.close();
      return _contended(error)
          ? const LedgerLockHeld()
          : LedgerLockFailed('Cannot lock $lockPath: $error');
    }
  }

  Future<void> unlock() async {
    final lock = _lock;
    _lock = null;
    await lock?.close();
  }

  // POSIX EAGAIN / EACCES, Darwin EAGAIN and Windows ERROR_LOCK_VIOLATION.
  static bool _contended(FileSystemException error) =>
      const {11, 13, 35, 33}.contains(error.osError?.errorCode);

  final _reserved = <String>{};

  /// Reserve all destinations exclusively until publication or removal ends.
  Future<AssetLockResult> claim(Set<String> keys) =>
      _claim(keys, FileLock.exclusive);

  /// Other processes may read this asset but cannot replace it.
  Future<AssetLockResult> share(String key) => _claim({key}, FileLock.shared);

  /// Reserve locally before opening any file. Closing another descriptor
  /// for a locked file on POSIX would release this process's lock.
  Future<AssetLockResult> _claim(Set<String> keys, FileLock mode) async {
    if (keys.any(_reserved.contains)) return const AssetBusy();
    final ordered = keys.toList()..sort();
    _reserved.addAll(ordered);
    final handles = <RandomAccessFile>[];
    var released = false;
    Future<void> release() async {
      if (released) return;
      released = true;
      try {
        await Future.wait(handles.reversed.map((handle) => handle.close()));
      } finally {
        _reserved.removeAll(ordered);
      }
    }

    var acquired = false;
    try {
      final paths = _fileSystem.path;
      final directory = _fileSystem.directory(
        paths.join(paths.dirname(path), '.asset-locks'),
      );
      await directory.create(recursive: true);
      for (final key in ordered) {
        final name = sha256.convert(utf8.encode(key));
        final handle = await directory
            .childFile('$name.lock')
            .open(mode: FileMode.append);
        handles.add(handle);
        try {
          await handle.lock(mode);
        } on FileSystemException catch (error) {
          if (_contended(error)) return const AssetBusy();
          rethrow;
        }
      }
      acquired = true;
      return AssetClaimed(release);
    } on FileSystemException catch (error) {
      return AssetLockFailed('Cannot lock download files: $error');
    } finally {
      if (!acquired) await release();
    }
  }
}
